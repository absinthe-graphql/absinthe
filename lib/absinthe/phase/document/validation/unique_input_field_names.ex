defmodule Absinthe.Phase.Document.Validation.UniqueInputFieldNames do
  @moduledoc false

  # Validates document to ensure that all input fields have unique names.

  alias Absinthe.{Blueprint, Phase}

  use Absinthe.Phase

  @doc """
  Run the validation.
  """
  @spec run(Blueprint.t(), Keyword.t()) :: Phase.result_t()
  def run(input, _options \\ []) do
    result = Blueprint.prewalk(input, &handle_node/1)
    {:ok, result}
  end

  # Find input objects
  @spec handle_node(Blueprint.node_t()) :: Blueprint.node_t()
  defp handle_node(%{normalized: %Blueprint.Input.Object{} = node} = parent) do
    counts = Enum.frequencies_by(node.fields, & &1.name)
    fields = Enum.map(node.fields, &process(&1, counts))
    node = %{node | fields: fields}
    %{parent | normalized: node}
  end

  defp handle_node(node) do
    node
  end

  # Check an input field, finding any duplicates
  @spec process(Blueprint.Input.Field.t(), %{String.t() => pos_integer}) ::
          Blueprint.Input.Field.t()
  defp process(field, counts) do
    if Map.fetch!(counts, field.name) > 1 do
      field
      |> flag_invalid(:duplicate_name)
      |> put_error(error(field))
    else
      field
    end
  end

  # Generate an error for an input field
  @spec error(Blueprint.Input.Field.t()) :: Phase.Error.t()
  defp error(node) do
    %Phase.Error{
      phase: __MODULE__,
      message: error_message(),
      locations: [node.source_location]
    }
  end

  @doc """
  Generate the error message.
  """
  @spec error_message :: String.t()
  def error_message do
    "Duplicate input field name."
  end
end
