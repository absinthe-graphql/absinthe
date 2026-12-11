defmodule Absinthe.Phase.Document.Arguments.Parse do
  @moduledoc false

  # Parses Leaf Node inputs, and takes the data or the errors of each use of a
  # variable from the variable's coerced value.

  alias Absinthe.Blueprint.Input
  alias Absinthe.{Blueprint, Type}
  alias Absinthe.Phase.Document.Variables.Coerce
  use Absinthe.Phase

  def run(input, options \\ []) do
    context = options[:context] || %{}
    coerce_options = %{schema: input.schema, adapter: input.adapter, context: context}

    # What is made of a variable's value for one of its uses is made once and kept
    # here for its other uses.
    {result, _built} =
      Blueprint.prewalk(input, %{}, fn
        %Input.Value{normalized: %Input.Coerced{}} = node, built ->
          use_variable(node, built, coerce_options)

        %Input.Value{normalized: %struct{} = normalized} = node, built
        when struct in [Input.List, Input.Object] ->
          {given, built} = variable_nodes(normalized, node.schema_node, built)
          {handle_node(node, given, context), built}

        node, built ->
          {handle_node(node, context), built}
      end)

    {:ok, result}
  end

  # A variable's value is coerced against the type at its use, as the parse
  # functions of scalars and the messages see the type at the use, but once for
  # each type and definition location. A use inside a value given for an
  # open-ended scalar has no type.
  defp use_variable(%{normalized: value, schema_node: type} = node, built, options) do
    key = {value.name, value.definition_location, type && Type.name(type)}

    {{result, shown}, built} =
      case built do
        %{^key => coerced} ->
          {coerced, built}

        _ ->
          coerced = {Coerce.coerce_tagged(value.raw, type, options), Coerce.show(value.raw, type)}
          {coerced, Map.put(built, key, coerced)}
      end

    {apply_result(node, %{value | result: result, shown: shown}), built}
  end

  # An open-ended scalar is given the nodes of the values of the variables in
  # its value, as it was before variables were coerced. The value keeps the
  # variables, so that the phases after this one don't walk their values at
  # each use.
  defp variable_nodes(normalized, schema_node, built) do
    case Type.unwrap_non_null(schema_node) do
      %Type.Scalar{open_ended: true} ->
        Blueprint.prewalk(normalized, built, fn
          %Input.Coerced{name: name, raw: raw, definition_location: definition_location}, built ->
            key = {name, definition_location, :node}

            case built do
              %{^key => node} ->
                {:halt, node, built}

              _ ->
                node = Coerce.input_node(raw)
                {:halt, node, Map.put(built, key, node)}
            end

          node, built ->
            {node, built}
        end)

      _ ->
        {normalized, built}
    end
  end

  defp apply_result(node, %{result: {:ok, data, _lines, _one_of}} = value) do
    %{node | normalized: value, data: data}
  end

  defp apply_result(node, %{result: {:error, flag, _lines, _one_of}} = value) do
    value =
      case flag do
        {flag, reason} -> flag_invalid(value, flag, reason)
        flag -> flag_invalid(value, flag)
      end

    %{node | normalized: value}
  end

  defp handle_node(%{normalized: nil} = node, _context) do
    node
  end

  defp handle_node(%Input.Value{normalized: normalized} = node, context) do
    handle_node(node, normalized, context)
  end

  defp handle_node(node, _context), do: node

  # `given` is what the node's scalar is given for its value
  defp handle_node(%Input.Value{normalized: normalized} = node, given, context) do
    case build_value(given, node.schema_node, context) do
      {:ok, value} ->
        %{node | data: value}

      :not_leaf_node ->
        node

      {:error, flag} ->
        %{node | normalized: normalized |> flag_invalid(flag)}

      {:error, flag, reason} ->
        normalized = normalized |> flag_invalid(flag, reason)
        %{node | normalized: normalized}
    end
  end

  defp build_value(%Input.Null{}, %Type.NonNull{}, _) do
    {:error, :non_null}
  end

  defp build_value(%{__struct__: struct} = normalized, %Type.Scalar{} = schema_node, context)
       when struct in [Input.Boolean, Input.Float, Input.Integer, Input.String, Input.Null] do
    case Type.Scalar.parse(schema_node, normalized, context) do
      :error ->
        {:error, :bad_parse}

      {:error, reason} ->
        {:error, :bad_parse, reason}

      {:ok, val} ->
        {:ok, val}
    end
  end

  defp build_value(
         %{__struct__: struct} = normalized,
         %Type.Scalar{open_ended: true} = schema_node,
         context
       )
       when struct in [Input.Object, Input.List] do
    case Type.Scalar.parse(schema_node, normalized, context) do
      :error ->
        {:error, :bad_parse}

      {:error, reason} ->
        {:error, :bad_parse, reason}

      {:ok, val} ->
        {:ok, val}
    end
  end

  defp build_value(_normalized, %Type.Scalar{}, _context) do
    {:error, :bad_parse}
  end

  defp build_value(%{value: value} = _normalized, nil = _schema_node, _context) do
    {:ok, value}
  end

  defp build_value(%Input.Null{}, %Type.Enum{}, _) do
    {:ok, nil}
  end

  defp build_value(normalized, %Type.Enum{} = schema_node, _) do
    case Type.Enum.parse(schema_node, normalized) do
      {:ok, %{value: value}} ->
        {:ok, value}

      :error ->
        {:error, :bad_parse}
    end
  end

  defp build_value(normalized, %Type.NonNull{of_type: inner_type}, context) do
    build_value(normalized, inner_type, context)
  end

  defp build_value(%{__struct__: struct}, %Type.InputObject{}, _)
       when struct in [Input.Boolean, Input.Float, Input.Integer, Input.String, Input.Enum] do
    {:error, :bad_parse}
  end

  defp build_value(_, _, _) do
    :not_leaf_node
  end
end
