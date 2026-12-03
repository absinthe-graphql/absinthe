defmodule Absinthe.Phase.Document.Validation.NoUndefinedVariables do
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
    # Each operation paired with the names it uses but does not define.
    scopes = Enum.map(input.operations, &{&1, undefined_names(&1)})

    # A variable node is only reported against the operations that actually
    # contain it: its own operation, or every operation that (transitively)
    # spreads the fragment it appears in. Errors are therefore bounded by real
    # (node, operation) pairs, and each check is a set lookup.
    operations = Enum.map(scopes, fn {op, _} = scope -> walk(op, [scope]) end)

    scopes_by_fragment = scopes_by_fragment_name(scopes)

    fragments =
      Enum.map(input.fragments, fn fragment ->
        walk(fragment, Map.get(scopes_by_fragment, fragment.name, []))
      end)

    {:ok, %{input | operations: operations, fragments: fragments}}
  end

  @typep scope :: {Blueprint.Document.Operation.t(), MapSet.t(String.t())}

  @spec undefined_names(Blueprint.Document.Operation.t()) :: MapSet.t(String.t())
  defp undefined_names(op) do
    defined = MapSet.new(op.variable_definitions, & &1.name)

    for use <- op.variable_uses,
        not MapSet.member?(defined, use.name),
        into: MapSet.new(),
        do: use.name
  end

  # Fragment name => scopes of the operations that use it, in operation order.
  @spec scopes_by_fragment_name([scope]) :: %{String.t() => [scope]}
  defp scopes_by_fragment_name(scopes) do
    scopes
    |> Enum.flat_map(fn {op, _} = scope ->
      op.fragment_uses
      |> Enum.map(& &1.name)
      |> Enum.uniq()
      |> Enum.map(&{&1, scope})
    end)
    |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
  end

  defp walk(node, scopes) do
    Blueprint.prewalk(node, &handle_node(&1, scopes))
  end

  defp handle_node(%Blueprint.Input.Variable{} = node, scopes) do
    errors =
      for {op, undefined} <- scopes,
          MapSet.member?(undefined, node.name),
          do: error(node, op)

    node = %{node | errors: errors ++ node.errors}

    case errors do
      [] ->
        node

      _ ->
        flag_invalid(node, :no_definition)
    end
  end

  defp handle_node(node, _) do
    node
  end

  # Generate the error for the node
  @spec error(Blueprint.Input.Variable.t(), Blueprint.Document.Operation.t()) :: Phase.Error.t()
  defp error(node, operation) do
    %Phase.Error{
      phase: __MODULE__,
      message: error_message(node.name, operation.name),
      locations: [node.source_location, operation.source_location]
    }
  end

  @doc """
  Generate an error message for an undefined variable.
  """
  @spec error_message(String.t(), nil | String.t()) :: String.t()
  def error_message(name, nil) do
    ~s(Variable "#{name}" is not defined.)
  end

  def error_message(name, operation_name) do
    ~s(Variable "#{name}" is not defined by operation "#{operation_name}".)
  end
end
