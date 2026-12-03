defmodule Absinthe.Phase.Document.Validation.UniqueOperationNames do
  @moduledoc false

  # Validates document to ensure that all operations have unique names.

  alias Absinthe.{Blueprint, Phase}

  use Absinthe.Phase

  @doc """
  Run the validation.
  """
  @spec run(Blueprint.t(), Keyword.t()) :: Phase.result_t()
  def run(input, _options \\ []) do
    counts = Enum.frequencies_by(input.operations, & &1.name)

    operations =
      for operation <- input.operations do
        process(operation, counts)
      end

    result = %{input | operations: operations}
    {:ok, result}
  end

  @spec process(Blueprint.Document.Operation.t(), %{(String.t() | nil) => pos_integer}) ::
          Blueprint.Document.Operation.t()
  defp process(%{name: nil} = operation, _) do
    operation
  end

  defp process(operation, counts) do
    if Map.fetch!(counts, operation.name) > 1 do
      operation
      |> flag_invalid(:duplicate_name)
      |> put_error(error(operation))
    else
      operation
    end
  end

  # Generate an error for a duplicate operation.
  @spec error(Blueprint.Document.Operation.t()) :: Phase.Error.t()
  defp error(node) do
    %Phase.Error{
      phase: __MODULE__,
      message: error_message(node.name),
      locations: [node.source_location]
    }
  end

  @doc """
  Generate an error message for a duplicate operation.
  """
  @spec error_message(String.t()) :: String.t()
  def error_message(name) do
    ~s(There can only be one operation named "#{name}".)
  end
end
