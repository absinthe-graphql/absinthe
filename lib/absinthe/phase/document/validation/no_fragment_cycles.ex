defmodule Absinthe.Phase.Document.Validation.NoFragmentCycles do
  @moduledoc false

  # Ensure that document doesn't have any fragment cycles that could
  # result in a loop during execution.
  #
  # Note that if this phase fails, an error should immediately be given to
  # the user.

  alias Absinthe.{Blueprint, Phase}

  use Absinthe.Phase

  @doc """
  Run the validation.
  """
  @spec run(Blueprint.t(), Keyword.t()) :: Phase.result_t()
  def run(input, options \\ []) do
    do_run(input, Map.new(options))
  end

  @spec do_run(Blueprint.t(), %{validation_result_phase: Phase.t()}) :: Phase.result_t()
  def do_run(input, %{validation_result_phase: abort_phase}) do
    {fragments, error_count} = check(input.fragments)
    result = %{input | fragments: fragments}

    if error_count > 0 do
      {:jump, result, abort_phase}
    else
      {:ok, result}
    end
  end

  # Check a list of fragments for cycles. Each set of fragments that spread
  # each other in a cycle gets one error, at the first of them in the document.
  # Without cycles, the fragments come back with the ones they spread first.
  @spec check([Blueprint.Document.Fragment.Named.t()]) ::
          {[Blueprint.Document.Fragment.Named.t()], integer}
  defp check(fragments) do
    # The blueprint holds the fragments in reverse document order.
    fragments = Enum.reverse(fragments)
    names = fragments |> Enum.map(& &1.name) |> Enum.uniq()
    position = names |> Enum.with_index() |> Map.new()

    spreads =
      fragments
      |> Enum.group_by(& &1.name, &spread_names/1)
      |> Map.new(fn {name, lists} -> {name, lists |> Enum.concat() |> Enum.uniq()} end)

    components = components(names, spreads)

    cycles =
      for component <- components, cyclic?(component, spreads), into: %{} do
        name = Enum.min_by(component, &Map.fetch!(position, &1))
        {name, cycle(name, component, spreads)}
      end

    if cycles == %{} do
      definitions = Map.new(fragments, &{&1.name, &1})
      {components |> Enum.concat() |> Enum.map(&Map.fetch!(definitions, &1)), 0}
    else
      # Only the first definition of a name gets its error, so that repeating
      # a definition does not repeat the message.
      {fragments, _cycles} =
        Enum.map_reduce(fragments, cycles, fn fragment, cycles ->
          {cycle, cycles} = Map.pop(cycles, fragment.name, false)
          errors = cycle_errors(fragment, cycle)
          {update_in(fragment.errors, &(errors ++ &1)), cycles}
        end)

      {fragments, map_size(cycles)}
    end
  end

  # The names of the fragments a fragment spreads, once each, in document order.
  defp spread_names(fragment) do
    {_, names} =
      Blueprint.prewalk(fragment, [], fn
        %Blueprint.Document.Fragment.Spread{name: name} = spread, names ->
          {spread, [name | names]}

        node, names ->
          {node, names}
      end)

    Enum.reverse(names)
  end

  # The strongly connected components of the spreads, by Tarjan's algorithm,
  # each after the components it spreads. A spread of an unknown fragment is
  # left to `KnownFragmentNames`.
  defp components(names, spreads) do
    state = %{index: %{}, low: %{}, stack: [], on_stack: MapSet.new(), components: []}

    names
    |> Enum.reduce(state, fn name, state ->
      if Map.has_key?(state.index, name), do: state, else: connect(name, spreads, state)
    end)
    |> Map.fetch!(:components)
    |> Enum.reverse()
  end

  defp connect(name, spreads, state) do
    index = map_size(state.index)

    state = %{
      state
      | index: Map.put(state.index, name, index),
        low: Map.put(state.low, name, index),
        stack: [name | state.stack],
        on_stack: MapSet.put(state.on_stack, name)
    }

    state =
      spreads
      |> Map.fetch!(name)
      |> Enum.reduce(state, fn next, state ->
        cond do
          not Map.has_key?(spreads, next) ->
            state

          not Map.has_key?(state.index, next) ->
            state = connect(next, spreads, state)
            %{state | low: Map.update!(state.low, name, &min(&1, Map.fetch!(state.low, next)))}

          MapSet.member?(state.on_stack, next) ->
            %{state | low: Map.update!(state.low, name, &min(&1, Map.fetch!(state.index, next)))}

          true ->
            state
        end
      end)

    if Map.fetch!(state.low, name) == index do
      {component, stack} = pop_component(state.stack, name, [])

      %{
        state
        | stack: stack,
          on_stack: Enum.reduce(component, state.on_stack, &MapSet.delete(&2, &1)),
          components: [component | state.components]
      }
    else
      state
    end
  end

  defp pop_component([name | stack], name, component), do: {[name | component], stack}

  defp pop_component([other | stack], name, component),
    do: pop_component(stack, name, [other | component])

  defp cyclic?([name], spreads), do: name in Map.fetch!(spreads, name)
  defp cyclic?(_component, _spreads), do: true

  # A cycle from a fragment back to itself, through the fragments of its
  # component: depth first in the order of the spreads, visiting each once.
  defp cycle(name, component, spreads) do
    if name in Map.fetch!(spreads, name) do
      [name]
    else
      find_cycle(
        [{name, Map.fetch!(spreads, name)}],
        name,
        MapSet.new(component),
        MapSet.new([name]),
        spreads
      )
    end
  end

  defp find_cycle([{fragment, [target | _]} | stack], target, _members, _seen, _spreads) do
    Enum.reduce([{fragment, []} | stack], [target], fn {name, _}, path -> [name | path] end)
  end

  defp find_cycle([{fragment, [next | rest]} | stack], target, members, seen, spreads) do
    if MapSet.member?(seen, next) or not MapSet.member?(members, next) do
      find_cycle([{fragment, rest} | stack], target, members, seen, spreads)
    else
      stack = [{next, Map.fetch!(spreads, next)}, {fragment, rest} | stack]
      find_cycle(stack, target, members, MapSet.put(seen, next), spreads)
    end
  end

  defp find_cycle([{_fragment, []} | stack], target, members, seen, spreads) do
    find_cycle(stack, target, members, seen, spreads)
  end

  # Generate an error for a cyclic reference
  @spec cycle_errors(Blueprint.Document.Fragment.Named.t(), false | [String.t()]) :: [
          Phase.Error.t()
        ]
  defp cycle_errors(_, false) do
    []
  end

  defp cycle_errors(fragment, cycles) do
    [cycle_error(fragment, error_message(fragment.name, cycles))]
  end

  @doc """
  Generate the error message.
  """
  @spec error_message(String.t(), [String.t()]) :: String.t()
  def error_message(fragment_name, [fragment_name]) do
    ~s(Cannot spread fragment "#{fragment_name}" within itself.)
  end

  def error_message(fragment_name, [_fragment_name | cycles]) do
    deps = Enum.map(cycles, &~s("#{&1}")) |> Enum.join(", ")
    ~s(Cannot spread fragment "#{fragment_name}" within itself via #{deps}.)
  end

  # Generate the error for a fragment cycle
  @spec cycle_error(Blueprint.Document.Fragment.Named.t(), String.t()) :: Phase.Error.t()
  defp cycle_error(fragment, message) do
    %Phase.Error{
      message: message,
      phase: __MODULE__,
      locations: [
        %{line: fragment.source_location.line, column: fragment.source_location.column}
      ]
    }
  end
end
