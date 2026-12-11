defmodule Absinthe.Phase.Document.Validation.OneOfDirective do
  @moduledoc false

  # Document validation phase that ensures that only one value is provided for input types
  # that have the oneOf directive set

  use Absinthe.Phase

  alias Absinthe.Blueprint
  alias Absinthe.Blueprint.Input.{Coerced, Object}
  alias Absinthe.Phase.Error
  alias Absinthe.Type

  def run(blueprint, _options \\ []) do
    {blueprint, _reported} = Blueprint.prewalk(blueprint, MapSet.new(), &process/2)
    {:ok, blueprint}
  end

  defp process(
         %Object{schema_node: %Type.InputObject{__private__: private} = schema_node} = node,
         reported
       ) do
    if Keyword.has_key?(private, :one_of) and field_count(node.fields) != 1 do
      {put_error(node, error(schema_node.name, node.source_location)), reported}
    else
      {node, reported}
    end
  end

  # The input objects in a variable's value that `Arguments.Parse` found when it
  # coerced the value. `Document.Result` drops repeats of an error, so they are
  # reported at the first use of the variable at each type only.
  defp process(%Coerced{result: {_, _, _, [_ | _] = one_of}} = node, reported) do
    key = {node.name, node.definition_location, Type.name(node.schema_node)}

    if MapSet.member?(reported, key) do
      {node, reported}
    else
      # `Validation.Result` lists the errors of a node from the last one put
      node =
        one_of
        |> Enum.reverse()
        |> Enum.reduce(node, fn {type_name, location}, node ->
          put_error(node, error(type_name, location))
        end)

      {node, MapSet.put(reported, key)}
    end
  end

  defp process(node, reported), do: {node, reported}

  defp error(type_name, location) do
    message =
      ~s[The Input Type "#{type_name}" has the @oneOf directive. It must have exactly one non-null field.]

    %Error{locations: [location], message: message, phase: __MODULE__}
  end

  defp field_count(fields) do
    fields
    |> Enum.map(fn field ->
      get_in(field, Enum.map(~w[input_value normalized __struct__]a, &Access.key/1))
    end)
    |> Enum.count(&(&1 != Absinthe.Blueprint.Input.Null))
  end
end
