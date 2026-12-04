defmodule Absinthe.Type.BuiltIns.SemanticNonNull do
  @moduledoc false
  use Absinthe.Schema.Notation

  alias Absinthe.Blueprint

  directive :semantic_non_null do
    description """
    Indicates that a position is semantically non-null: it is only null if there is a matching error in the `errors` array.
    """

    arg :levels, non_null(list_of(non_null(:integer))),
      default_value: [0],
      description:
        "The list levels that are semantically non-null. 0 is the field itself, 1 is the items of a list, and so on."

    repeatable false
    on [:field_definition]
  end

  def definition do
    Blueprint.Schema.lookup_directive(__absinthe_blueprint__(), :semantic_non_null)
  end

  @spec exposed_by?(Blueprint.t()) :: boolean
  def exposed_by?(blueprint) do
    applied?(blueprint) and
      is_nil(Blueprint.Schema.lookup_directive(blueprint, :semantic_non_null))
  end

  defp applied?(blueprint) do
    {_, applied?} =
      Blueprint.prewalk(blueprint, false, fn
        %Blueprint.Directive{schema_node: %{definition: __MODULE__}} = node, _ -> {node, true}
        node, applied? -> {node, applied?}
      end)

    applied?
  end
end
