defmodule Absinthe.Phase.Document.Variables do
  @moduledoc false

  # Sets the value of each variable, on its `VariableDefinition.t` and in the
  # `provided_values` of its operation:
  #
  # - `nil` when no value is given and the variable has no default value.
  # - `%Blueprint.Input.Null{}` when the value given, or the default value, is null.
  # - Otherwise an `Input.Coerced.t` that holds the value given, or else the
  #   default value. `Arguments.Normalize` puts it at each use of the variable,
  #   and `Arguments.Parse` coerces it once for each type the variable is used at.
  #
  # Note that no validation occurs in this phase.

  use Absinthe.Phase
  alias Absinthe.Blueprint
  alias Absinthe.Blueprint.Input

  @spec run(Blueprint.t(), Keyword.t()) :: {:ok, Blueprint.t()}
  def run(input, options \\ []) do
    variables = options[:variables] || %{}
    {:ok, update_operations(input, variables)}
  end

  def update_operations(input, variables) do
    operations =
      for op <- input.operations do
        update_operation(op, variables)
      end

    %{input | operations: operations}
  end

  def update_operation(%{variable_definitions: variable_definitions} = operation, variables) do
    {variable_definitions, provided_values} =
      Enum.map_reduce(variable_definitions, %{}, fn node, acc ->
        provided_value = calculate_value(node, variables)

        {
          %{node | provided_value: provided_value},
          Map.put(acc, node.name, provided_value)
        }
      end)

    %{operation | variable_definitions: variable_definitions, provided_values: provided_values}
  end

  defp calculate_value(node, variables) do
    case Map.fetch(variables, node.name) do
      {:ok, nil} ->
        %Input.Null{}

      {:ok, %Input.Null{} = null} ->
        null

      {:ok, value} ->
        %Input.Coerced{name: node.name, raw: value, definition_location: node.source_location}

      :error ->
        default_value(node)
    end
  end

  defp default_value(%{default_value: nil}), do: nil
  defp default_value(%{default_value: %Input.Null{} = null}), do: null

  defp default_value(%{default_value: value} = node),
    do: %Input.Coerced{name: node.name, raw: value, definition_location: node.source_location}
end
