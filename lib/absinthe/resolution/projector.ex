defmodule Absinthe.Resolution.Projector do
  @moduledoc false

  alias Absinthe.{Blueprint, Type}

  @doc """
  Project one layer down from where we are right now.

  Projection amounts to collecting the next set of fields to operate on, based on
  the current field. This is a non trivial operation because you have to handle
  the various type conditions that come along with fragments / inline fragments,
  field merging, and other wonderful stuff like that.
  """
  def project(selections, %{identifier: parent_ident} = parent_type, path, cache, exec) do
    project_with_key(selections, parent_type, cache_key(path, parent_ident), cache, exec)
  end

  @doc false
  def project_with_key(selections, parent_type, key, cache, exec) do
    case Map.fetch(cache, key) do
      {:ok, fields} ->
        {fields, cache}

      _ ->
        fields =
          selections
          |> collect(parent_type, exec)
          |> rectify_order

        {fields, Map.put(cache, key, fields)}
    end
  end

  @doc """
  Builds the cache key for a projection at `path` under `parent_ident`.

  List indices are dropped from the path, so every element of a list maps to the
  same key. That's what lets a projection (and the resolution phase's emitter
  cache) be computed once for the whole list instead of once per element.
  """
  def cache_key(path, parent_ident) do
    cache_key_from_projection_path(projection_path(path), parent_ident)
  end

  # Prefix the field segments with the concrete type to distinguish projections
  # at the same path through an interface or union.
  @doc false
  def cache_key_from_projection_path(projection_path, parent_ident) do
    [parent_ident | projection_path]
  end

  @doc false
  def projection_path(path) do
    for node <- path, segment = projection_path_segment(node), do: segment
  end

  @doc false
  def projection_path_segment(%{parent_type: %{identifier: id}, name: name, alias: field_alias}) do
    {id, field_alias || name}
  end

  def projection_path_segment(_node), do: nil

  @doc false
  def prepend_cache_node(node, path) do
    case projection_path_segment(node) do
      nil -> path
      segment -> [segment | path]
    end
  end

  defp response_key(%{alias: nil, name: name}), do: name
  defp response_key(%{alias: alias}), do: alias
  defp response_key(%{name: name}), do: name

  # A fragment is collected once per selection set, as in CollectFields
  # (GraphQL, section 6.3.2): spreading it again adds only fields that are
  # already there, and expanding every spread would take time exponential in
  # the number of fragments that each spread the next more than once.
  defp collect(selections, parent_type, %{fragments: fragments, schema: schema}) do
    {acc, _index, _visited} =
      do_collect(selections, fragments, parent_type, schema, 0, %{}, %{})

    acc
  end

  defp do_collect([], _, _, _, index, acc, visited), do: {acc, index, visited}

  defp do_collect([selection | selections], fragments, parent_type, schema, index, acc, visited) do
    case selection do
      %{flags: %{skip: _}} ->
        do_collect(selections, fragments, parent_type, schema, index, acc, visited)

      %Blueprint.Document.Field{} = field ->
        field = update_schema_node(field, parent_type)
        key = response_key(field)

        acc =
          Map.update(acc, key, {index, [field]}, fn {existing_index, fields} ->
            {existing_index, [field | fields]}
          end)

        do_collect(selections, fragments, parent_type, schema, index + 1, acc, visited)

      %Blueprint.Document.Fragment.Inline{
        type_condition: %{schema_node: condition},
        selections: inner_selections
      } ->
        {acc, index, visited} =
          conditionally_collect(
            condition,
            inner_selections,
            fragments,
            parent_type,
            schema,
            index,
            acc,
            visited
          )

        do_collect(selections, fragments, parent_type, schema, index, acc, visited)

      %Blueprint.Document.Fragment.Spread{name: name} ->
        if Map.has_key?(visited, name) do
          do_collect(selections, fragments, parent_type, schema, index, acc, visited)
        else
          %{type_condition: condition, selections: inner_selections} =
            Map.fetch!(fragments, name)

          {acc, index, visited} =
            conditionally_collect(
              condition,
              inner_selections,
              fragments,
              parent_type,
              schema,
              index,
              acc,
              Map.put(visited, name, true)
            )

          do_collect(selections, fragments, parent_type, schema, index, acc, visited)
        end
    end
  end

  defp rectify_order(grouped_fields) do
    grouped_fields
    |> Enum.sort(fn {_, {i1, _}}, {_, {i2, _}} ->
      i1 <= i2
    end)
    |> Enum.map(fn
      {_k, {_index, [field]}} ->
        field

      {_k, {_index, [%{selections: selections} = field | rest]}} ->
        %{field | selections: flatten(rest, selections)}
    end)
  end

  defp flatten([], acc), do: acc

  defp flatten([%{selections: selections} | fields], acc) do
    flatten(fields, selections ++ acc)
  end

  defp conditionally_collect(
         condition,
         selections,
         fragments,
         parent_type,
         schema,
         index,
         acc,
         visited
       ) do
    condition
    |> normalize_condition(schema)
    |> passes_type_condition?(parent_type)
    |> case do
      true -> do_collect(selections, fragments, parent_type, schema, index, acc, visited)
      false -> {acc, index, visited}
    end
  end

  # necessary when the field in question is on an abstract type. We also record
  # the concrete parent type on the field here: the projection is cached per
  # parent type, so this happens once per (type, path) instead of copying the
  # field struct again for every element during resolution.
  defp update_schema_node(%{name: "__" <> _} = field, parent_type) do
    %{field | parent_type: parent_type}
  end

  defp update_schema_node(
         %{schema_node: %{identifier: identifier}} = field,
         %{fields: concrete_fields} = parent_type
       ) do
    %{field | schema_node: :maps.get(identifier, concrete_fields), parent_type: parent_type}
  end

  defp normalize_condition(%{schema_node: condition}, schema) do
    normalize_condition(condition, schema)
  end

  defp normalize_condition(condition, schema) do
    case Type.unwrap(condition) do
      %{} = condition -> condition
      value -> Absinthe.Schema.lookup_type(schema, value)
    end
  end

  defp passes_type_condition?(%Type.Object{name: name}, %Type.Object{name: name}) do
    true
  end

  defp passes_type_condition?(%Type.Interface{} = condition, %Type.Object{} = type) do
    Type.Interface.member?(condition, type)
  end

  defp passes_type_condition?(%Type.Union{} = condition, %Type.Object{} = type) do
    Type.Union.member?(condition, type)
  end

  defp passes_type_condition?(_, _) do
    false
  end
end
