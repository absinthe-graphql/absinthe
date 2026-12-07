defmodule Absinthe.Phase.Document.Validation.OverlappingFieldsCanBeMerged do
  @moduledoc false

  # Validates document to ensure that fields selected under the same response key
  # can be merged into one ("Field Selection Merging" in the spec).
  #
  # Rather than comparing every pair of fields, the fields of a selection set are
  # merged by response key, like the projector merges them at execution, and each
  # field is checked against what was merged before it. A merged group of fields
  # keeps, per parent type, one field to compare names and arguments with, and the
  # merged subselections of its fields.
  #
  # Merged selection sets are shared: the selection set of a field or a fragment
  # is merged once, and merging two sets walks only the smaller one. A merged set
  # remembers the larger set it was built on and the response keys added to it,
  # so two sets built on the same one only walk what was added to each, and two
  # sets built on large different ones merge those once and add the rest.
  # Merging a set with itself, or two sets already merged, costs nothing. This
  # keeps validation close to linear in the size of the document, however often
  # fragments are spread.

  alias Absinthe.{Blueprint, Phase, Schema, Type}

  use Absinthe.Phase

  @empty %{ref: :empty, base: nil, delta: %{}, groups: %{}, owner: nil}

  @doc """
  Run the validation.
  """
  @spec run(Blueprint.t(), Keyword.t()) :: Phase.result_t()
  def run(input, _options \\ []) do
    # First definition wins for duplicated names, matching FieldsOnCorrectType.
    definitions =
      input.fragments
      |> Enum.reverse()
      |> Map.new(&{&1.name, &1})

    context = %{schema: input.schema, definitions: definitions}
    state = %{fields: %{}, fragments: %{}, merged: %{}, compared: %{}, conflicts: [], owner: nil}

    state =
      Enum.reduce(Map.keys(definitions), state, fn name, state ->
        {_, state} = fragment_set(name, context, state)
        state
      end)

    state =
      Enum.reduce(input.operations, state, fn
        %{schema_node: nil}, state ->
          state

        %{selections: selections, schema_node: type}, state ->
          {_, state} = selection_set(selections, type, context, %{state | owner: make_ref()})
          state
      end)

    errors =
      state.conflicts
      |> List.flatten()
      |> Enum.map(fn {response_key, reason, locations} ->
        {response_key, reason, locations |> Enum.uniq() |> Enum.sort_by(&location_order/1)}
      end)
      |> Enum.uniq()
      |> Enum.group_by(
        fn {_, _, [location | _]} -> location end,
        fn {response_key, reason, locations} ->
          %Phase.Error{
            phase: __MODULE__,
            message: error_message(response_key, reason),
            locations: locations
          }
        end
      )

    if errors == %{} do
      {:ok, input}
    else
      {:ok, Blueprint.prewalk(input, &put_conflicts(&1, errors))}
    end
  end

  @doc """
  Generate an error message for fields that cannot be merged.
  """
  @spec error_message(String.t(), String.t()) :: String.t()
  def error_message(response_key, reason) do
    ~s(Fields "#{response_key}" conflict because #{reason}. ) <>
      "Use different aliases on the fields to fetch both if this was intentional."
  end

  defp put_conflicts(%Blueprint.Document.Field{source_location: location} = node, errors)
       when is_map_key(errors, location) do
    Enum.reduce(Map.fetch!(errors, location), flag_invalid(node, :conflicting_fields), fn
      error, node -> put_error(node, error)
    end)
  end

  defp put_conflicts(node, _), do: node

  # The merged fields of a selection set. Conflicts between them are recorded in
  # the state.
  defp selection_set(selections, type, context, state) do
    {fields, names} = collect(selections, type, {[], []})

    {own, conflicts, state} =
      fields
      |> Enum.reverse()
      |> Enum.reduce({@empty, [], state}, fn entry, {set, conflicts, state} ->
        {group, state} = field_group(entry, context, state)

        field_set = %{
          ref: make_ref(),
          base: nil,
          delta: %{},
          groups: %{group.key => group},
          owner: state.owner
        }

        {set, new_conflicts, state} = merge(set, field_set, context, state)
        {set, [new_conflicts | conflicts], state}
      end)

    # The sets the own fields were merged into one by one are not shared.
    own = %{own | base: nil, delta: %{}}

    {fragments, state} =
      names
      |> Enum.uniq()
      |> Enum.map_reduce(state, &fragment_set(&1, context, &2))

    # Largest first, so that sets spread together in many places are merged once.
    {spread, conflicts, state} =
      fragments
      |> Enum.sort_by(&map_size(&1.groups), :desc)
      |> Enum.reduce({@empty, conflicts, state}, fn fragment, {set, conflicts, state} ->
        {set, new_conflicts, state} = merge(set, fragment, context, state)
        {set, [new_conflicts | conflicts], state}
      end)

    {set, new_conflicts, state} = merge(own, spread, context, state)
    {set, %{state | conflicts: [new_conflicts, conflicts | state.conflicts]}}
  end

  # The fields of a selection set, through inline fragments, each with the type
  # it is selected on, and the names of the fragments it spreads.
  defp collect(selections, type, acc) do
    Enum.reduce(selections, acc, fn
      %Blueprint.Document.Field{schema_node: nil}, acc ->
        acc

      %Blueprint.Document.Field{} = field, {fields, names} ->
        {[{field, type} | fields], names}

      %Blueprint.Document.Fragment.Inline{schema_node: nil}, acc ->
        acc

      %Blueprint.Document.Fragment.Inline{schema_node: type, selections: selections}, acc ->
        collect(selections, type, acc)

      %Blueprint.Document.Fragment.Spread{name: name}, {fields, names} ->
        {fields, [name | names]}
    end)
  end

  defp fragment_set(name, context, state) do
    case {state.fragments, context.definitions} do
      {%{^name => set}, _} ->
        {set, state}

      {_, %{^name => %{schema_node: %{} = type, selections: selections}}} ->
        # A fragment cycle (reported by NoFragmentCycles) ends here.
        state = put_in(state.fragments[name], @empty)

        {set, fragment_state} =
          selection_set(selections, type, context, %{state | owner: make_ref()})

        {set, %{fragment_state | owner: state.owner} |> put_in([:fragments, name], set)}

      # Unknown fragments are reported by KnownFragmentNames.
      _ ->
        {@empty, put_in(state.fragments[name], @empty)}
    end
  end

  # A group holding a single field. Fields selected on different object types
  # never apply to the same object, so a group keeps a field and the merged
  # subselections per parent type; interfaces and unions share one entry.
  defp field_group({field, parent} = entry, context, state) do
    parent = parent_class(parent)
    shape = shape(field.schema_node.type, context.schema)

    {subselections, state} =
      if leaf?(shape) do
        {%{}, state}
      else
        {set, state} = field_set(entry, context, state)
        {%{parent => set}, state}
      end

    group = %{
      key: field.alias || field.name,
      shape: {shape, entry},
      fields: %{parent => entry},
      subselections: subselections
    }

    {group, state}
  end

  defp field_set({field, _} = entry, context, state) do
    key = id(entry)

    case state.fields do
      %{^key => set} ->
        {set, state}

      _ ->
        {set, state} =
          case Schema.lookup_type(context.schema, field.schema_node.type) do
            nil -> {@empty, state}
            type -> selection_set(field.selections, type, context, state)
          end

        {set, put_in(state.fields[key], set)}
    end
  end

  defp parent_class(%Type.Object{identifier: identifier}), do: identifier
  defp parent_class(_), do: :abstract

  # Whether fields on these parent types can apply to the same object.
  defp overlapping?(parent, parent), do: true
  defp overlapping?(:abstract, _), do: true
  defp overlapping?(_, :abstract), do: true
  defp overlapping?(_, _), do: false

  # Merges two sets of fields, returning the conflicts between them as
  # `{response_key, reason, locations}`.
  defp merge(%{ref: :empty}, set, _context, state), do: {set, [], state}
  defp merge(set, %{ref: :empty}, _context, state), do: {set, [], state}
  defp merge(%{ref: :empty}, set, _context, state), do: {set, [], state}
  defp merge(%{ref: ref} = set, %{ref: ref}, _context, state), do: {set, [], state}
  defp merge(%{ref: ref}, %{base: %{ref: ref}} = set, _context, state), do: {set, [], state}
  defp merge(%{base: %{ref: ref}} = set, %{ref: ref}, _context, state), do: {set, [], state}

  defp merge(set, other, context, state) do
    key = pair(set.ref, other.ref)

    case state.merged do
      %{^key => merged} ->
        {merged, [], state}

      _ ->
        {merged, conflicts, state} =
          cond do
            same_base?(set, other) ->
              # Both hold their base already: only what was added to the smaller
              # one is merged into the larger one.
              {small, large} = by_size(set, other, & &1.delta)

              {groups, conflicts, state} =
                small.groups
                |> Map.take(Map.keys(small.delta))
                |> add_groups(large.groups, large.delta, context, state)

              {%{base: set.base, delta: Map.merge(large.delta, small.delta), groups: groups},
               conflicts, state}

            peeled = peel(set, other, state) ->
              # Merging the bases of the sets with little added to them, once for
              # every two sets, then adding that little, costs less than walking
              # either set.
              {base, conflicts, state} =
                merge(unpeel(set, peeled), unpeel(other, peeled), context, state)

              {groups, conflicts, state} =
                Enum.reduce(peeled, {base.groups, conflicts, state}, fn
                  peeled, {groups, conflicts, state} ->
                    {groups, new_conflicts, state} =
                      peeled.groups
                      |> Map.take(Map.keys(peeled.delta))
                      |> add_groups(groups, nil, context, state)

                    {groups, [new_conflicts | conflicts], state}
                end)

              delta = Enum.reduce(peeled, %{}, &Map.merge(&2, &1.delta))
              {%{base: base, delta: delta, groups: groups}, conflicts, state}

            true ->
              {small, large} = by_size(set, other, & &1.groups)

              {groups, conflicts, state} =
                add_groups(small.groups, large.groups, nil, context, state)

              delta = Map.new(small.groups, fn {response_key, _} -> {response_key, true} end)
              {%{base: large, delta: delta, groups: groups}, conflicts, state}
          end

        owner = if state.owner in [set.owner, other.owner], do: state.owner
        merged = Map.merge(merged, %{ref: make_ref(), owner: owner})
        {merged, conflicts, put_in(state.merged[key], merged)}
    end
  end

  defp same_base?(%{base: %{ref: ref}}, %{base: %{ref: ref}}), do: true
  defp same_base?(_set, _other), do: false

  # Of two sets, both when what was added on top of their bases costs less than
  # walking the smaller set, or else the one with the least added, when that costs
  # less. A set made outside the operation or fragment being checked is not peeled
  # against one made inside it: that would repeat the walk down its bases for each
  # of them.
  defp peel(set, other, state) do
    walk = min(map_size(set.groups), map_size(other.groups))
    local = state.owner in [set.owner, other.owner]
    sets = [set, other] |> Enum.filter(& &1.base) |> Enum.sort_by(&map_size(&1.delta))

    case sets do
      [small, large] when map_size(small.delta) + map_size(large.delta) < walk ->
        sets

      _ ->
        peelable? = &(map_size(&1.delta) < walk and (&1.owner == state.owner or not local))
        if peeled = Enum.find(sets, peelable?), do: [peeled]
    end
  end

  defp unpeel(set, peeled) do
    if Enum.any?(peeled, &(&1.ref == set.ref)), do: set.base, else: set
  end

  # Adds groups to the groups of a set. Given the response keys added to the set
  # on top of the base both were built on, a group for another key already holds
  # the set's.
  defp add_groups(groups, set_groups, added, context, state) do
    Enum.reduce(groups, {set_groups, [], state}, fn
      {response_key, group}, {groups, conflicts, state} ->
        case groups do
          %{^response_key => other} when added == nil or is_map_key(added, response_key) ->
            {group, new_conflicts, state} = merge_groups(other, group, context, state)
            {%{groups | response_key => group}, [new_conflicts | conflicts], state}

          _ ->
            {Map.put(groups, response_key, group), conflicts, state}
        end
    end)
  end

  defp merge_groups(group, other, context, state) do
    case conflict(group, other, :full, context.schema) do
      {reason, fields} ->
        {group, [{group.key, reason, locations(fields)}], state}

      nil ->
        # Subselections on the same parent type are merged, the others compared.
        {subselections, conflicts, state} =
          Enum.reduce(other.subselections, {group.subselections, [], state}, fn
            {parent, set}, {subselections, conflicts, state} ->
              case subselections do
                %{^parent => existing} ->
                  {set, new_conflicts, state} = merge(existing, set, context, state)
                  {%{subselections | parent => set}, [new_conflicts | conflicts], state}

                _ ->
                  {Map.put(subselections, parent, set), conflicts, state}
              end
          end)

        {new_conflicts, state} =
          compare_subselections(group, other, :full, false, context, state)

        # The first fields in the document stand for the group in error messages.
        merged = %{
          group
          | shape: Enum.min_by([group.shape, other.shape], &id(elem(&1, 1))),
            fields:
              Map.merge(group.fields, other.fields, fn _, entry, other ->
                Enum.min_by([entry, other], &id/1)
              end),
            subselections: subselections
        }

        {merged, subfield_conflicts(group, other, [new_conflicts | conflicts]), state}
    end
  end

  # Compares two sets of fields without merging them. In `:full` mode, fields on
  # overlapping parent types must have the same name and arguments; in `:shape`
  # mode, only their response shapes must match.
  defp compare(%{ref: :empty}, _set, _mode, _context, state), do: {[], state}
  defp compare(_set, %{ref: :empty}, _mode, _context, state), do: {[], state}
  defp compare(%{ref: ref}, %{ref: ref}, _mode, _context, state), do: {[], state}
  defp compare(%{ref: ref}, %{base: %{ref: ref}}, _mode, _context, state), do: {[], state}
  defp compare(%{base: %{ref: ref}}, %{ref: ref}, _mode, _context, state), do: {[], state}

  defp compare(set, other, mode, context, state) do
    key = {mode, pair(set.ref, other.ref)}

    if Map.has_key?(state.compared, key) do
      {[], state}
    else
      state = put_in(state.compared[key], true)

      # Fields added to a set were checked against its base when it was merged.
      {response_keys, conflicts, state} =
        cond do
          same_base?(set, other) ->
            {small, large} = by_size(set, other, & &1.delta)
            {Map.keys(Map.take(large.delta, Map.keys(small.delta))), [], state}

          peeled = peel(set, other, state) ->
            {conflicts, state} =
              compare(unpeel(set, peeled), unpeel(other, peeled), mode, context, state)

            {peeled |> Enum.flat_map(&Map.keys(&1.delta)) |> Enum.uniq(), conflicts, state}

          true ->
            {small, _large} = by_size(set, other, & &1.groups)
            {Map.keys(small.groups), [], state}
        end

      Enum.reduce(response_keys, {conflicts, state}, fn response_key, {conflicts, state} ->
        case {set.groups, other.groups} do
          {%{^response_key => group}, %{^response_key => other_group}} ->
            {new_conflicts, state} = compare_groups(group, other_group, mode, context, state)
            {[new_conflicts | conflicts], state}

          _ ->
            {conflicts, state}
        end
      end)
    end
  end

  defp compare_groups(group, other, mode, context, state) do
    case conflict(group, other, mode, context.schema) do
      {reason, fields} ->
        {[{group.key, reason, locations(fields)}], state}

      nil ->
        {conflicts, state} = compare_subselections(group, other, mode, true, context, state)
        {subfield_conflicts(group, other, conflicts), state}
    end
  end

  # Compares the subselections of two groups, parent type by parent type. Those
  # on the same parent type are left out when they are merged instead.
  defp compare_subselections(group, other, mode, same_parent?, context, state) do
    for {parent, set} <- group.subselections,
        {other_parent, other_set} <- other.subselections,
        same_parent? or parent != other_parent,
        reduce: {[], state} do
      {conflicts, state} ->
        mode = if mode == :full and overlapping?(parent, other_parent), do: :full, else: :shape
        {new_conflicts, state} = compare(set, other_set, mode, context, state)
        {[new_conflicts | conflicts], state}
    end
  end

  # Conflicts are gathered in nested lists, flattened when they are used.
  defp subfield_conflicts(group, other, conflicts) do
    case List.flatten(conflicts) do
      [] -> []
      conflicts -> wrap_conflicts(group, other, conflicts)
    end
  end

  defp wrap_conflicts(group, other, conflicts) do
    conflicts =
      Enum.sort_by(conflicts, fn {_, _, locations} ->
        locations |> Enum.map(&location_order/1) |> Enum.min()
      end)

    reason =
      Enum.map_join(conflicts, " and ", fn {subfield_key, reason, _} ->
        ~s(subfields "#{subfield_key}" conflict because #{reason})
      end)

    locations =
      locations([elem(group.shape, 1), elem(other.shape, 1)]) ++
        Enum.flat_map(conflicts, &elem(&1, 2))

    [{group.key, reason, locations}]
  end

  defp conflict(group, other, mode, schema) do
    field_conflict =
      if mode == :full do
        Enum.find_value(group.fields, fn {parent, entry} ->
          Enum.find_value(other.fields, fn {other_parent, other_entry} ->
            if overlapping?(parent, other_parent), do: field_conflict(entry, other_entry)
          end)
        end)
      end

    field_conflict || shape_conflict(group.shape, other.shape, schema)
  end

  defp field_conflict(entry, other) do
    [{first, _}, {second, _}] = fields = Enum.sort_by([entry, other], &id/1)

    cond do
      first.name != second.name ->
        {~s("#{first.name}" and "#{second.name}" are different fields), fields}

      arguments(first) != arguments(second) ->
        {"they have differing arguments", fields}

      true ->
        nil
    end
  end

  # Arguments are compared as written, so the result does not depend on the
  # values of variables.
  defp arguments(field) do
    field.arguments
    |> Enum.map(fn argument -> {argument.name, literal(argument.input_value.raw)} end)
    |> Enum.sort()
  end

  # Input object fields are compared regardless of their order.
  defp literal(%Blueprint.Input.Object{fields: fields}) do
    {Blueprint.Input.Object,
     fields |> Enum.map(&{&1.name, literal(&1.input_value)}) |> Enum.sort()}
  end

  defp literal(%struct{} = node) do
    fields =
      node
      |> Map.from_struct()
      |> Map.drop([:source_location, :schema_node, :flags, :errors, :normalized, :data])
      |> Map.new(fn {key, value} -> {key, literal(value)} end)

    {struct, fields}
  end

  defp literal(values) when is_list(values), do: Enum.map(values, &literal/1)
  defp literal(value), do: value

  defp shape_conflict({shape, _}, {shape, _}, _schema), do: nil

  defp shape_conflict({_, entry}, {_, other}, schema) do
    [{first, _}, {second, _}] = fields = Enum.sort_by([entry, other], &id/1)

    {~s(they return conflicting types "#{Type.name(first.schema_node.type, schema)}" and ) <>
       ~s("#{Type.name(second.schema_node.type, schema)}"), fields}
  end

  defp shape(%Type.NonNull{of_type: type}, schema), do: {:non_null, shape(type, schema)}
  defp shape(%Type.List{of_type: type}, schema), do: {:list, shape(type, schema)}

  defp shape(type, schema) do
    case Schema.lookup_type(schema, type) do
      %Type.Scalar{identifier: identifier} -> {:leaf, identifier}
      %Type.Enum{identifier: identifier} -> {:leaf, identifier}
      _ -> :composite
    end
  end

  defp leaf?({:leaf, _}), do: true
  defp leaf?({_, shape}), do: leaf?(shape)
  defp leaf?(:composite), do: false

  defp by_size(set, other, size) do
    if map_size(size.(set)) <= map_size(size.(other)), do: {set, other}, else: {other, set}
  end

  defp pair(ref, other) when ref <= other, do: {ref, other}
  defp pair(ref, other), do: {other, ref}

  defp id({%{source_location: %{line: line, column: column}}, _}), do: {line, column}
  defp id({field, _}), do: field

  defp locations(fields), do: Enum.map(fields, fn {field, _} -> field.source_location end)

  defp location_order(%{line: line, column: column}), do: {line, column}
  defp location_order(_), do: {0, 0}
end
