defmodule Absinthe.Phase.Document.Validation.ArgumentsOfCorrectType do
  @moduledoc false

  # Validates document to ensure that all arguments are of the correct type.

  alias Absinthe.{Blueprint, Phase, Phase.Document.Validation.Utils, Schema, Type}
  alias Absinthe.Phase.Document.Variables.Coerce

  use Absinthe.Phase

  @max_lines 20
  @max_shown 200

  @doc """
  Run this validation.
  """
  @spec run(Blueprint.t(), Keyword.t()) :: Phase.result_t()
  def run(input, _options \\ []) do
    result = Blueprint.prewalk(input, &handle_node(&1, input.schema))

    {:ok, result}
  end

  # Check arguments, objects, fields, and lists
  @spec handle_node(Blueprint.node_t(), Schema.t()) :: Blueprint.node_t()
  # handled by Phase.Document.Validation.KnownArgumentNames
  defp handle_node(%Blueprint.Input.Argument{schema_node: nil} = node, _schema) do
    {:halt, node}
  end

  # handled by Phase.Document.Validation.ProvidedNonNullArguments
  defp handle_node(%Blueprint.Input.Argument{input_value: %{normalized: nil}} = node, _schema) do
    {:halt, node}
  end

  defp handle_node(%Blueprint.Input.Argument{flags: %{invalid: _}} = node, schema) do
    {descendant_errors, _state} =
      collect_child_errors(node.input_value, schema, %{count: 0, untyped: 0})

    message =
      error_message(
        node.name,
        Blueprint.Input.inspect(node.input_value, @max_shown),
        descendant_errors |> List.flatten() |> Enum.reverse()
      )

    error = error(node, message)

    node = node |> put_error(error)

    {:halt, node}
  end

  defp handle_node(node, _) do
    node
  end

  defp collect_child_errors(_node, _schema, %{count: count, untyped: untyped} = state)
       when count >= @max_lines and untyped >= @max_lines do
    {[], state}
  end

  defp collect_child_errors(
         %Blueprint.Input.List{schema_node: nil},
         _schema,
         %{untyped: untyped} = state
       )
       when untyped >= @max_lines do
    {[], state}
  end

  defp collect_child_errors(%Blueprint.Input.List{} = node, schema, state) do
    untyped_parent? = is_nil(node.schema_node)

    node.items
    |> Enum.with_index()
    |> Enum.reduce_while({[], state}, fn {item, idx}, {acc, state} ->
      if (untyped_parent? and state.untyped >= @max_lines) or
           (state.count >= @max_lines and state.untyped >= @max_lines) do
        {:halt, {acc, state}}
      else
        {acc, state} = collect_list_item(item.normalized, idx, schema, acc, state)
        {:cont, {acc, state}}
      end
    end)
  end

  defp collect_child_errors(%Blueprint.Input.Object{} = node, schema, state) do
    untyped_parent? = untyped_object_parent?(node.schema_node)

    if untyped_parent? and state.untyped >= @max_lines do
      {[], state}
    else
      node.fields
      |> Enum.reduce_while({[], state}, fn child, {acc, state} ->
        if (untyped_parent? and state.untyped >= @max_lines) or
             (state.count >= @max_lines and state.untyped >= @max_lines) do
          {:halt, {acc, state}}
        else
          {acc, state} =
            collect_object_field(child, node.schema_node, untyped_parent?, schema, acc, state)

          {:cont, {acc, state}}
        end
      end)
    end
  end

  defp collect_child_errors(
         %Blueprint.Input.Value{normalized: %{flags: %{invalid: {_, reason}}} = norm},
         schema,
         %{count: count} = state
       )
       when count < @max_lines do
    state = %{state | count: count + 1}
    {child_lines, state} = collect_child_errors(norm, schema, state)
    {[child_lines, reason], state}
  end

  defp collect_child_errors(%Blueprint.Input.Value{normalized: norm}, schema, state) do
    collect_child_errors(norm, schema, state)
  end

  # The lines for a variable's value, found once when it was coerced. Those of a
  # valid value are built here.
  defp collect_child_errors(
         %Blueprint.Input.Coerced{result: {:ok, _, lines, _}},
         _schema,
         %{untyped: untyped} = state
       ) do
    remaining = max(0, @max_lines - untyped)
    taken = lines |> Enum.take(remaining) |> Enum.map(& &1.())
    {Enum.reverse(taken), %{state | untyped: untyped + length(taken)}}
  end

  defp collect_child_errors(
         %Blueprint.Input.Coerced{result: {:error, _, lines, _}},
         _schema,
         state
       ) do
    Enum.reduce_while(lines, {[], state}, fn
      _, {acc, %{count: count, untyped: untyped} = state}
      when count >= @max_lines and untyped >= @max_lines ->
        {:halt, {acc, state}}

      {:untyped, line}, {acc, %{untyped: untyped} = state} when untyped < @max_lines ->
        {:cont, {[line | acc], %{state | untyped: untyped + 1}}}

      {:untyped, _line}, {acc, state} ->
        {:cont, {acc, state}}

      line, {acc, %{count: count} = state} when count < @max_lines ->
        {:cont, {[line | acc], %{state | count: count + 1}}}

      _line, {acc, state} ->
        {:cont, {acc, state}}
    end)
  end

  defp collect_child_errors(_node, _schema, state) do
    {[], state}
  end

  defp collect_list_item(
         %Blueprint.Input.Coerced{flags: %{invalid: invalid_flag}} = child,
         idx,
         schema,
         acc,
         state
       ) do
    case Coerce.node_type(child.raw, child.schema_node) do
      nil ->
        {child_lines, state} = collect_child_errors(child, schema, state)
        {[child_lines | acc], state}

      child_type ->
        {acc, state} =
          if state.count < @max_lines do
            line =
              value_error_message(
                idx,
                Type.name(child_type),
                Blueprint.Input.inspect(child, @max_shown),
                custom_error(invalid_flag)
              )

            {[line | acc], %{state | count: state.count + 1}}
          else
            {acc, state}
          end

        {child_lines, state} = collect_child_errors(child, schema, state)
        {[child_lines | acc], state}
    end
  end

  defp collect_list_item(%{schema_node: nil} = child, _idx, schema, acc, state) do
    if state.untyped < @max_lines do
      {child_lines, state} = collect_child_errors(child, schema, state)
      {[child_lines | acc], state}
    else
      {acc, state}
    end
  end

  defp collect_list_item(%{flags: %{invalid: invalid_flag}} = child, idx, schema, acc, state) do
    {acc, state} =
      if state.count < @max_lines do
        child_type_name =
          child.schema_node
          |> Type.value_type(schema)
          |> Type.name(schema)

        child_inspected_value = Blueprint.Input.inspect(child, @max_shown)

        line =
          value_error_message(
            idx,
            child_type_name,
            child_inspected_value,
            custom_error(invalid_flag)
          )

        {[line | acc], %{state | count: state.count + 1}}
      else
        {acc, state}
      end

    {child_lines, state} = collect_child_errors(child, schema, state)
    {[child_lines | acc], state}
  end

  defp collect_list_item(child, _idx, schema, acc, state) do
    {child_lines, state} = collect_child_errors(child, schema, state)
    {[child_lines | acc], state}
  end

  defp collect_object_field(
         %{flags: %{invalid: _}, schema_node: nil} = child,
         _parent_schema_node,
         true,
         _schema,
         acc,
         %{untyped: untyped} = state
       ) do
    if untyped < @max_lines do
      name = Blueprint.Input.truncate(child.name, @max_shown)
      {[unknown_field_error_message(name, []) | acc], %{state | untyped: untyped + 1}}
    else
      {acc, state}
    end
  end

  defp collect_object_field(
         %{flags: %{invalid: _}, schema_node: nil} = child,
         parent_schema_node,
         false,
         _schema,
         acc,
         %{count: count} = state
       ) do
    if count < @max_lines do
      field_suggestions = suggested_field_names(parent_schema_node, child.name)
      name = Blueprint.Input.truncate(child.name, @max_shown)
      {[unknown_field_error_message(name, field_suggestions) | acc], %{state | count: count + 1}}
    else
      {acc, state}
    end
  end

  defp collect_object_field(
         %{flags: %{invalid: invalid_flag}} = child,
         _parent_schema_node,
         _untyped_parent?,
         schema,
         acc,
         state
       ) do
    {acc, state} =
      if state.count < @max_lines do
        child_type_name =
          Type.value_type(child.schema_node, schema)
          |> Type.name(schema)

        child_inspected_value = Blueprint.Input.inspect(child.input_value, @max_shown)

        line =
          value_error_message(
            Blueprint.Input.truncate(child.name, @max_shown),
            child_type_name,
            child_inspected_value,
            custom_error(invalid_flag)
          )

        {[line | acc], %{state | count: state.count + 1}}
      else
        {acc, state}
      end

    case child.schema_node do
      %Type.Scalar{} ->
        {acc, state}

      %Type.Enum{} ->
        {acc, state}

      _ ->
        {child_lines, state} = collect_child_errors(child.input_value, schema, state)
        {[child_lines | acc], state}
    end
  end

  defp collect_object_field(
         child,
         _parent_schema_node,
         _untyped_parent?,
         schema,
         acc,
         state
       ) do
    {child_lines, state} = collect_child_errors(child.input_value.normalized, schema, state)
    {[child_lines | acc], state}
  end

  defp untyped_object_parent?(schema_node) do
    case Type.unwrap(schema_node) do
      %Type.Scalar{} -> true
      %Type.Enum{} -> true
      nil -> true
      _ -> false
    end
  end

  defp suggested_field_names(schema_node, name) do
    schema_node.fields
    |> Map.values()
    |> Enum.map(& &1.name)
    |> Absinthe.Utils.Suggestion.sort_list(name)
  end

  # Generate the error for the node
  @spec error(Blueprint.node_t(), String.t()) :: Phase.Error.t()
  defp error(node, message) do
    %Phase.Error{
      phase: __MODULE__,
      message: message,
      locations: [node.source_location]
    }
  end

  def error_message(arg_name, inspected_value, verbose_errors \\ [])

  def error_message(arg_name, inspected_value, []) do
    ~s(Argument "#{arg_name}" has invalid value #{inspected_value}.)
  end

  def error_message(arg_name, inspected_value, verbose_errors) do
    error_message(arg_name, inspected_value) <> "
" <> Enum.join(verbose_errors, "
")
  end

  def value_error_message(id, expected_type_name, inspected_value, custom_error \\ nil)

  def value_error_message(id, expected_type_name, inspected_value, custom_error)
      when is_integer(id) do
    ~s(In element ##{id + 1}: ) <>
      expected_type_error_message(expected_type_name, inspected_value, custom_error)
  end

  def value_error_message(id, expected_type_name, inspected_value, custom_error) do
    ~s(In field "#{id}": ) <>
      expected_type_error_message(expected_type_name, inspected_value, custom_error)
  end

  def unknown_field_error_message(field_name, suggestions \\ [])

  def unknown_field_error_message(field_name, []) do
    ~s(In field "#{field_name}": Unknown field.)
  end

  def unknown_field_error_message(field_name, suggestions) do
    ~s(In field "#{field_name}": Unknown field.) <>
      Utils.MessageSuggestions.suggest_message(suggestions)
  end

  defp expected_type_error_message(expected_type_name, inspected_value, nil) do
    ~s(Expected type "#{expected_type_name}", found #{inspected_value}.)
  end

  defp expected_type_error_message(expected_type_name, inspected_value, custom_error) do
    ~s(Expected type "#{expected_type_name}", found #{inspected_value}.
#{custom_error})
  end

  defp custom_error({_, reason}), do: reason
  defp custom_error(_), do: nil
end
