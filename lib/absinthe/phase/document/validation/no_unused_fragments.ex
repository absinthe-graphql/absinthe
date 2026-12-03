defmodule Absinthe.Phase.Document.Validation.NoUnusedFragments do
  @moduledoc false

  # Validates document to ensure that all named fragments are used.

  alias Absinthe.{Blueprint, Phase}

  use Absinthe.Phase

  @doc """
  Run the validation.
  """
  @spec run(Blueprint.t(), Keyword.t()) :: Phase.result_t()
  def run(input, _options \\ []) do
    used = for op <- input.operations, use <- op.fragment_uses, into: MapSet.new(), do: use.name
    result = Blueprint.prewalk(input, &handle_node(&1, used))
    {:ok, result}
  end

  defp handle_node(%Blueprint.Document.Fragment.Named{} = node, used) do
    if MapSet.member?(used, node.name) do
      node
    else
      node
      |> flag_invalid(:not_used)
      |> put_error(error(node))
    end
  end

  defp handle_node(node, _) do
    node
  end

  # Generate the error for the node
  @spec error(Blueprint.Document.Fragment.Named.t()) :: Phase.Error.t()
  defp error(node) do
    %Phase.Error{
      phase: __MODULE__,
      message: error_message(node.name),
      locations: [node.source_location]
    }
  end

  @doc """
  Generate an error message for an unused fragment.
  """
  @spec error_message(String.t()) :: String.t()
  def error_message(name) do
    ~s(Fragment "#{name}" is never used.)
  end
end
