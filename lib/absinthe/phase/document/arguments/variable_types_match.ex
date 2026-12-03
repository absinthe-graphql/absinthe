defmodule Absinthe.Phase.Document.Arguments.VariableTypesMatch do
  @moduledoc false

  # Implements: 5.8.5. All Variable Usages are Allowed
  # Specifically, it implements "Variable usages must be compatible with the arguments they are passed to."
  # See relevant counter-example: https://spec.graphql.org/draft/#example-2028e

  use Absinthe.Phase

  alias Absinthe.Blueprint
  alias Absinthe.Blueprint.Document.Operation
  alias Absinthe.Type

  def run(blueprint, _) do
    blueprint =
      blueprint
      |> check_operations()
      |> check_fragments()

    {:ok, blueprint}
  end

  def check_operations(%Blueprint{} = blueprint) do
    blueprint
    |> Map.update!(:operations, fn operations ->
      Enum.map(operations, &check_variable_types/1)
    end)
  end

  # A single fragment may be used by multiple operations.
  # Each operation may define its own variables.
  # This checks that each fragment is simultaneously consistent with the
  # variables defined in each of the operations which use that fragment.
  #
  # Each fragment is walked once, checking every variable usage against each
  # operation that uses it, rather than walked once per operation: a large
  # fragment spread by many operations would otherwise cost their product.
  def check_fragments(%Blueprint{} = blueprint) do
    scopes_by_fragment = scopes_by_fragment_name(blueprint.operations)

    blueprint
    |> Map.update!(:fragments, fn fragments ->
      Enum.map(fragments, fn fragment ->
        case Map.get(scopes_by_fragment, fragment.name, []) do
          [] -> fragment
          scopes -> Blueprint.prewalk(fragment, &check_variable_type_in_scopes(&1, scopes))
        end
      end)
    end)
  end

  # Map each fragment name to {operation name, variable definitions} for the
  # operations that use it, in operation order.
  defp scopes_by_fragment_name(operations) do
    operations
    |> Enum.flat_map(fn op ->
      scope = {op.name, variable_defs(op)}

      op.fragment_uses
      |> Enum.map(& &1.name)
      |> Enum.uniq()
      |> Enum.map(&{&1, scope})
    end)
    |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
  end

  defp variable_defs(op), do: Map.new(op.variable_definitions, &{&1.name, &1})

  def check_variable_types(%Operation{} = op) do
    variable_defs = variable_defs(op)
    Blueprint.prewalk(op, &check_variable_type(&1, op.name, variable_defs))
  end

  # Apply the per-operation check for each operation in turn. Halting is only
  # used to skip a node's children, so the node halts if any operation halts.
  # Only nodes passing a variable depend on the operation, so other nodes are
  # checked once rather than once per operation.
  defp check_variable_type_in_scopes(node, scopes) do
    if variable_input?(node) do
      Enum.reduce(scopes, node, fn
        {operation_name, variable_defs}, {:halt, node} ->
          {:halt, unwrap(check_variable_type(node, operation_name, variable_defs))}

        {operation_name, variable_defs}, node ->
          check_variable_type(node, operation_name, variable_defs)
      end)
    else
      check_variable_type(node, nil, %{})
    end
  end

  defp variable_input?(%{schema_node: nil}), do: false

  defp variable_input?(%struct{
         input_value: %Blueprint.Input.Value{raw: %{content: %Blueprint.Input.Variable{}}}
       })
       when struct in [Blueprint.Input.Field, Blueprint.Input.Argument] do
    true
  end

  defp variable_input?(_), do: false

  defp unwrap({:halt, node}), do: node
  defp unwrap(node), do: node

  defp check_variable_type(%{schema_node: nil} = node, _, _) do
    {:halt, node}
  end

  defp check_variable_type(
         %Absinthe.Blueprint.Input.Field{
           input_value: %Blueprint.Input.Value{
             raw: %{content: %Blueprint.Input.Variable{} = variable}
           }
         } = node,
         operation_name,
         variable_defs
       ) do
    compare_variable_with_definition(variable, node, operation_name, variable_defs)
  end

  defp check_variable_type(
         %Absinthe.Blueprint.Input.Argument{
           input_value: %Blueprint.Input.Value{
             raw: %{content: %Blueprint.Input.Variable{} = variable}
           }
         } = node,
         operation_name,
         variable_defs
       ) do
    compare_variable_with_definition(variable, node, operation_name, variable_defs)
  end

  defp check_variable_type(node, _, _) do
    node
  end

  defp compare_variable_with_definition(variable, node, operation_name, variable_defs) do
    location_type = node.input_value.schema_node
    location_definition = node.schema_node

    case Map.get(variable_defs, variable.name) do
      %{schema_node: variable_type} = variable_definition ->
        if types_compatible?(
             variable_type,
             location_type,
             variable_definition,
             location_definition
           ) do
          node
        else
          variable =
            put_error(
              variable,
              error(operation_name, variable, variable_definition, location_type)
            )

          {:halt, put_in(node.input_value.raw.content, variable)}
        end

      _ ->
        node
    end
  end

  def types_compatible?(type, type, _, _) do
    true
  end

  def types_compatible?(
        %Type.NonNull{of_type: nullable_variable_type},
        location_type,
        variable_definition,
        location_definition
      ) do
    types_compatible?(
      nullable_variable_type,
      location_type,
      variable_definition,
      location_definition
    )
  end

  def types_compatible?(
        %Type.List{of_type: item_variable_type},
        %Type.List{
          of_type: item_location_type
        },
        variable_definition,
        location_definition
      ) do
    types_compatible?(
      item_variable_type,
      item_location_type,
      variable_definition,
      location_definition
    )
  end

  # https://github.com/graphql/graphql-spec/blame/October2021/spec/Section%205%20--%20Validation.md#L1885-L1893
  # if argument has default value the variable can be nullable
  def types_compatible?(nullable_type, %Type.NonNull{of_type: nullable_type}, _, %{
        default_value: default_value
      })
      when not is_nil(default_value) do
    true
  end

  # https://github.com/graphql/graphql-spec/blame/main/spec/Section%205%20--%20Validation.md#L2000-L2005
  # This behavior is explicitly supported for compatibility with earlier editions of this specification.
  def types_compatible?(
        nullable_type,
        %Type.NonNull{of_type: nullable_type},
        %{
          default_value: value
        },
        _
      )
      when is_struct(value) do
    true
  end

  def types_compatible?(_, _, _, _) do
    false
  end

  defp error(operation_name, variable, variable_definition, location_type) do
    # need to rely on the type reference here, since the schema node may not be available
    # as the type could not exist in the schema
    variable_name = Absinthe.Blueprint.TypeReference.name(variable_definition.type)

    %Absinthe.Phase.Error{
      phase: __MODULE__,
      message:
        error_message(
          operation_name,
          variable,
          variable_name,
          Absinthe.Type.name(location_type)
        ),
      locations: [variable.source_location]
    }
  end

  def error_message(op, variable, variable_name, location_type) do
    start =
      case op || "" do
        "" -> "Variable"
        op -> "In operation `#{op}`, variable"
      end

    "#{start} `#{Blueprint.Input.inspect(variable)}` of type `#{variable_name}` found as input to argument of type `#{location_type}`."
  end
end
