defmodule Absinthe.Phase.Document.Uses do
  @moduledoc false

  # Tracks uses of:
  # - Variables
  # - Fragments

  use Absinthe.Phase
  alias Absinthe.Blueprint

  # The variables and fragment spreads a fragment contains directly, in walk
  # order. Computed once per fragment so that an operation spreading it does
  # not have to walk its (possibly large) selection set again.
  @typep event ::
           {:variable, Blueprint.Input.Variable.Use.t()}
           | {:spread, String.t()}

  @typep fragment_info :: {Blueprint.Document.Fragment.Named.t(), [event]}

  @typep acc_t :: %{
           fragments_available: %{String.t() => fragment_info},
           fragments_seen: MapSet.t(String.t()),
           fragments: [Blueprint.Document.Fragment.Named.Use.t()],
           variables: [Blueprint.Input.Variable.Use.t()]
         }

  @spec run(Blueprint.t(), Keyword.t()) :: {:ok, Blueprint.t()}
  def run(input, _options \\ []) do
    # When fragment names are duplicated, the first definition wins (matching
    # the previous Enum.find lookup); UniqueFragmentNames reports the duplicate.
    fragments_available =
      input.fragments
      |> Enum.reverse()
      |> Map.new(&{&1.name, &1})
      |> Map.new(fn {name, fragment} -> {name, {fragment, events(fragment)}} end)

    ops = Enum.map(input.operations, &add_uses(&1, fragments_available))
    node = %{input | operations: ops}
    {:ok, node}
  end

  @spec events(Blueprint.Document.Fragment.Named.t()) :: [event]
  defp events(fragment) do
    {_, events} =
      Blueprint.prewalk(fragment, [], fn
        %Blueprint.Document.Fragment.Spread{} = node, acc ->
          {node, [{:spread, node.name} | acc]}

        %Blueprint.Input.Variable{} = node, acc ->
          {node, [{:variable, Blueprint.Input.Variable.to_use(node)} | acc]}

        node, acc ->
          {node, acc}
      end)

    :lists.reverse(events)
  end

  @spec add_uses(Blueprint.Document.Operation.t(), %{String.t() => fragment_info}) ::
          Blueprint.Document.Operation.t()
  defp add_uses(%Blueprint.Document.Operation{} = node, fragments_available) do
    acc = %{
      fragments_available: fragments_available,
      fragments_seen: MapSet.new(),
      fragments: [],
      variables: []
    }

    {_, acc} = Blueprint.prewalk(node, acc, &handle_use/2)

    %{
      node
      | fragment_uses: acc.fragments ++ node.fragment_uses,
        variable_uses: acc.variables ++ node.variable_uses
    }
  end

  @spec handle_use(Blueprint.node_t(), acc_t) :: {Blueprint.node_t(), acc_t}
  defp handle_use(%Blueprint.Document.Fragment.Spread{} = node, acc) do
    {node, spread(node.name, acc)}
  end

  defp handle_use(%Blueprint.Input.Variable{} = node, acc) do
    {node, put_variable(acc, Blueprint.Input.Variable.to_use(node))}
  end

  defp handle_use(node, acc) do
    {node, acc}
  end

  # Record a fragment the first time it is spread, then replay the variables and
  # nested spreads it contains, in the order a walk of the fragment would visit
  # them.
  @spec spread(String.t(), acc_t) :: acc_t
  defp spread(name, acc) do
    with false <- MapSet.member?(acc.fragments_seen, name),
         {:ok, {fragment, events}} <- Map.fetch(acc.fragments_available, name) do
      acc = put_fragment(acc, fragment)

      Enum.reduce(events, acc, fn
        {:variable, use}, acc -> put_variable(acc, use)
        {:spread, name}, acc -> spread(name, acc)
      end)
    else
      _ -> acc
    end
  end

  @spec put_variable(acc_t, Blueprint.Input.Variable.Use.t()) :: acc_t
  defp put_variable(acc, use) do
    %{acc | variables: [use | acc.variables]}
  end

  @spec put_fragment(acc_t, Blueprint.Document.Fragment.Named.t()) :: acc_t
  defp put_fragment(acc, fragment) do
    ref = Blueprint.Document.Fragment.Named.to_use(fragment)

    %{
      acc
      | fragments: [ref | acc.fragments],
        fragments_seen: MapSet.put(acc.fragments_seen, fragment.name)
    }
  end
end
