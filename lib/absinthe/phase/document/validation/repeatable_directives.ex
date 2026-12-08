defmodule Absinthe.Phase.Document.Validation.RepeatableDirectives do
  @moduledoc false

  alias Absinthe.{Blueprint, Phase}

  use Absinthe.Phase

  @doc """
  Run the validation.
  """
  @spec run(Blueprint.t(), Keyword.t()) :: Phase.result_t()
  def run(input, _options \\ []) do
    result = Blueprint.postwalk(input, &handle_node/1)
    {:ok, result}
  end

  defp handle_node(%Blueprint.Directive{} = node) do
    node
  end

  defp handle_node(%{directives: []} = node) do
    node
  end

  defp handle_node(%{directives: _} = node) do
    node
    |> check_directives
    |> inherit_invalid(node.directives, :bad_directive)
  end

  defp handle_node(node) do
    node
  end

  defp check_directives(node) do
    # Counted once per node, so the check is linear in the number of directives.
    counts =
      node.directives
      |> Enum.reject(&is_nil(&1.schema_node))
      |> Enum.frequencies_by(& &1.schema_node.identifier)

    directives =
      for directive <- node.directives do
        case directive do
          %{schema_node: nil} ->
            directive

          %{schema_node: %{repeatable: true}} ->
            directive

          %{schema_node: %{identifier: identifier}} ->
            check_duplicates(directive, Map.fetch!(counts, identifier))
        end
      end

    %{node | directives: directives}
  end

  # Generate the error for the node
  @spec error_repeated(Blueprint.node_t()) :: Phase.Error.t()
  defp error_repeated(node) do
    %Phase.Error{
      phase: __MODULE__,
      message: "Directive `#{node.name}' cannot be applied repeatedly.",
      locations: [node.source_location]
    }
  end

  defp check_duplicates(directive, 1) do
    directive
  end

  defp check_duplicates(directive, _count) do
    directive
    |> flag_invalid(:duplicate_directive)
    |> put_error(error_repeated(directive))
  end
end
