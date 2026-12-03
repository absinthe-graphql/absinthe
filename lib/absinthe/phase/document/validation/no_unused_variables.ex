defmodule Absinthe.Phase.Document.Validation.NoUnusedVariables do
  @moduledoc false

  # Validates document to ensure that the only variables that are used in a
  # document are defined on the operation.

  alias Absinthe.{Blueprint, Phase}

  use Absinthe.Phase

  @doc """
  Run the validation.
  """
  @spec run(Blueprint.t(), Keyword.t()) :: Phase.result_t()
  def run(input, _options \\ []) do
    operations = Enum.map(input.operations, &process_operation/1)
    {:ok, %{input | operations: operations}}
  end

  # Variable definitions belong to exactly one operation, so each is checked
  # only against the uses of its own operation. Uses are indexed once per
  # operation to keep this linear in the size of the document.
  @spec process_operation(Blueprint.Document.Operation.t()) :: Blueprint.Document.Operation.t()
  defp process_operation(op) do
    used = MapSet.new(op.variable_uses, & &1.name)

    variable_definitions =
      Enum.map(op.variable_definitions, fn node ->
        if MapSet.member?(used, node.name) do
          node
        else
          node
          |> put_error(error(node, op))
          |> flag_invalid(:unused)
        end
      end)

    %{op | variable_definitions: variable_definitions}
  end

  # Generate the error for the node
  @spec error(Blueprint.Document.VariableDefinition.t(), Blueprint.Document.Operation.t()) ::
          Phase.Error.t()
  defp error(node, operation) do
    %Phase.Error{
      phase: __MODULE__,
      message: error_message(node.name, operation.name),
      locations: Enum.uniq([node.source_location, operation.source_location])
    }
  end

  @doc """
  Generate an error message for an unused variable.
  """
  @spec error_message(String.t(), nil | String.t()) :: String.t()
  def error_message(name, nil) do
    ~s(Variable "#{name}" is never used.)
  end

  def error_message(name, operation_name) do
    ~s(Variable "#{name}" is never used in operation "#{operation_name}".)
  end
end
