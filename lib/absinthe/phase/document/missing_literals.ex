defmodule Absinthe.Phase.Document.MissingLiterals do
  @moduledoc false

  # Fills out missing arguments and input object fields.
  #
  # Filling out means inserting a stubbed `Input.Argument` or `Input.Field` struct.
  #
  # Only those arguments which are non null and / or have a default value are filled
  # out.
  #
  # If an argument or input object field is non null and missing, it is marked invalid

  use Absinthe.Phase
  alias Absinthe.{Blueprint, Type}

  @spec run(Blueprint.t(), Keyword.t()) :: {:ok, Blueprint.t()}
  def run(input, _options \\ []) do
    node = Blueprint.prewalk(input, &populate_node(&1, input.adapter, input.schema))
    {:ok, node}
  end

  defp populate_node(%{schema_node: nil} = node, _adapter, _schema), do: node

  defp populate_node(
         %{arguments: arguments, schema_node: %{args: schema_args}} = node,
         adapter,
         schema
       ) do
    arguments =
      fill_missing_nodes(
        Blueprint.Input.Argument,
        arguments,
        schema_args,
        node.source_location,
        adapter,
        schema
      )

    %{node | arguments: arguments}
  end

  defp populate_node(
         %Blueprint.Input.Object{fields: fields, schema_node: %{fields: schema_fields}} = node,
         adapter,
         schema
       ) do
    fields =
      fill_missing_nodes(
        Blueprint.Input.Field,
        fields,
        schema_fields,
        node.source_location,
        adapter,
        schema
      )

    %{node | fields: fields}
  end

  defp populate_node(
         %Blueprint.Input.Object{schema_node: %{of_type: type}} = node,
         adapter,
         schema
       ) do
    %{node | schema_node: type}
    |> populate_node(adapter, schema)
  end

  defp populate_node(node, _adapter, _schema), do: node

  defp fill_missing_nodes(type, arguments, schema_args, source_location, adapter, schema) do
    missing_schema_args = find_missing_schema_nodes(arguments, schema_args)

    missing_schema_args
    |> Map.values()
    |> Enum.reduce(arguments, fn schema_node, arguments ->
      case fill(schema_node) do
        :skip ->
          arguments

        fill ->
          arg =
            build_node(
              type,
              schema_node,
              schema_node.default_value,
              source_location,
              adapter,
              schema
            )

          [if(fill == :missing, do: flag_invalid(arg, :missing), else: arg) | arguments]
      end
    end)
  end

  @doc """
  What fills an argument or an input object field that is not given: its
  default value, a node flagged as missing, or nothing.
  """
  @spec fill(Type.Argument.t() | Type.Field.t()) :: :default | :missing | :skip
  # If it's deprecated without a default, ignore it
  def fill(%{deprecation: %{}, default_value: nil}), do: :skip
  def fill(%{default_value: value}) when not is_nil(value), do: :default
  # It isn't deprecated, it is non-null, and there's no default value. It's missing
  def fill(%{type: %Type.NonNull{}}), do: :missing
  # No default value, and it's allowed to be null. Ignore it.
  def fill(_schema_node), do: :skip

  # Given the set of possible schema args, return only those not supplied in
  # the document argument / fields
  defp find_missing_schema_nodes(nodes, schema_nodes) do
    nodes
    |> Enum.filter(& &1.schema_node)
    |> Enum.reduce(schema_nodes, fn
      %{schema_node: %{identifier: id}}, acc ->
        Map.delete(acc, id)

      _, acc ->
        acc
    end)
  end

  defp build_node(type, schema_node_arg, default, source_location, adapter, schema) do
    struct!(type, %{
      name: schema_node_arg.name |> build_name(adapter, type),
      input_value: %Blueprint.Input.Value{
        data: default,
        normalized:
          if(is_nil(default), do: nil, else: %Blueprint.Input.Generated{by: __MODULE__}),
        raw: nil,
        schema_node: Type.expand(schema_node_arg.type, schema)
      },
      schema_node: schema_node_arg,
      source_location: source_location
    })
  end

  defp build_name(name, adapter, Blueprint.Input.Argument) do
    adapter.to_external_name(name, :argument)
  end

  defp build_name(name, adapter, Blueprint.Input.Field) do
    adapter.to_external_name(name, :field)
  end
end
