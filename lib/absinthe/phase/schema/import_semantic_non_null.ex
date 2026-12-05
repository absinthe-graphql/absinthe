defmodule Absinthe.Phase.Schema.ImportSemanticNonNull do
  @moduledoc false

  # A prototype that defines its own `semantic_non_null` keeps it instead of the built-in.

  use Absinthe.Phase
  alias Absinthe.Blueprint

  def pipeline(pipeline) do
    Absinthe.Pipeline.insert_before(pipeline, Absinthe.Phase.Schema.TypeImports, __MODULE__)
  end

  def run(blueprint, _opts) do
    {:ok, Blueprint.prewalk(blueprint, &handle_node/1)}
  end

  defp handle_node(
         %Blueprint.Schema.SchemaDefinition{directive_definitions: definitions} = schema
       ) do
    if Enum.any?(definitions, &(&1.identifier == :semantic_non_null)) do
      {:halt, schema}
    else
      definition = Absinthe.Type.BuiltIns.SemanticNonNull.definition()
      {:halt, %{schema | directive_definitions: [definition | definitions]}}
    end
  end

  defp handle_node(node), do: node
end
