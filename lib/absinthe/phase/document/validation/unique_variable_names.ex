defmodule Absinthe.Phase.Document.Validation.UniqueVariableNames do
  @moduledoc false

  # Validates document to ensure that all variable definitions for an operation
  # have unique names.

  alias Absinthe.{Blueprint, Phase}

  use Absinthe.Phase

  @doc """
  Run the validation.
  """
  @spec run(Blueprint.t(), Keyword.t()) :: Phase.result_t()
  def run(input, _options \\ []) do
    operations =
      for operation <- input.operations do
        counts = Enum.frequencies_by(operation.variable_definitions, & &1.name)

        variable_definitions =
          for variable <- operation.variable_definitions do
            process(variable, counts)
          end

        %{operation | variable_definitions: variable_definitions}
      end

    result = %{input | operations: operations}
    {:ok, result}
  end

  @spec process(Blueprint.Document.VariableDefinition.t(), %{String.t() => pos_integer}) ::
          Blueprint.Document.VariableDefinition.t()
  defp process(variable_definition, counts) do
    if Map.fetch!(counts, variable_definition.name) > 1 do
      variable_definition
      |> flag_invalid(:duplicate_name)
      |> put_error(error(variable_definition))
    else
      variable_definition
    end
  end

  # Generate an error for a duplicate variable_definition.
  @spec error(Blueprint.Document.VariableDefinition.t()) :: Phase.Error.t()
  defp error(node) do
    %Phase.Error{
      phase: __MODULE__,
      message: error_message(node.name),
      locations: [node.source_location]
    }
  end

  @doc """
  Generate an error message for a duplicate variable definition.
  """
  @spec error_message(String.t()) :: String.t()
  def error_message(name) do
    ~s(There can only be one variable named "#{name}".)
  end
end
