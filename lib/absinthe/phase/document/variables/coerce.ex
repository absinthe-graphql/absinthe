defmodule Absinthe.Phase.Document.Variables.Coerce do
  @moduledoc false

  # Coerces a variable's value against a type in one walk.
  #
  # The result is what the argument phases (`Arguments.CoerceLists`,
  # `Arguments.Parse`, `MissingLiterals`, `Arguments.FlagInvalid`,
  # `Arguments.Data`, `Validation.ArgumentsOfCorrectType` and
  # `Validation.OneOfDirective`) make of the same value written in the document
  # at a position of that type: its data or its invalid flag, the lines that
  # `ArgumentsOfCorrectType` lists for it, and the input objects with `@oneOf`
  # that it gives other than one non-null field. `Arguments.Parse` coerces a
  # variable's value once for each type it is used at, and every use at that type
  # takes the result, so the value is walked once instead of once for each use in
  # each phase.
  #
  # The value is a decoded variable (a JSON-like term) or the default value of
  # the variable (a `Blueprint.Input` literal from the document).
  #
  # A message lists the first 20 lines about the errors of a value, and the first
  # 20 about fields that no type covers, and each value shown in a line is cut at
  # 200 characters, so the errors of a value cost no more than walking it,
  # however deep it is and however often the variable is used.

  alias Absinthe.{Blueprint, Type}
  alias Absinthe.Blueprint.Input
  alias Absinthe.Phase.Document.MissingLiterals
  alias Absinthe.Phase.Document.Validation.ArgumentsOfCorrectType
  alias Absinthe.Utils.Suggestion

  @max_lines 20
  @max_shown 200
  @printable_limit %Inspect.Opts{}.printable_limit
  @max_inspected_digits 100
  @max_inspected_integer 10 ** @max_inspected_digits

  @leaves [Input.Boolean, Input.Enum, Input.Float, Input.Integer, Input.String]

  @typedoc "The invalid flag of the value's node, with the reason its scalar gave, if any."
  @type flag :: atom | {atom, String.t()}

  @typedoc "An input object with `@oneOf` given other than one non-null field."
  @type one_of :: {type_name :: String.t(), nil | Blueprint.SourceLocation.t()}

  @typedoc """
  A valid value can have lines too: `ArgumentsOfCorrectType` lists the fields
  of an object given for an open-ended scalar as unknown when it lists the errors
  of a list or an object around it. As that is seldom, they are left as functions
  that build them.
  """
  @type result ::
          {:ok, data :: term, lines :: [(-> String.t())], [one_of]}
          | {:error, flag, lines :: [String.t()], [one_of]}

  @type tagged_line :: String.t() | {:untyped, String.t()}

  @type tagged_result ::
          {:ok, data :: term, lines :: [(-> String.t())], [one_of]}
          | {:error, flag, lines :: [tagged_line], [one_of]}

  @type options :: %{schema: Absinthe.Schema.t(), adapter: Absinthe.Adapter.t(), context: map}

  @spec coerce(term, nil | Type.t(), options) :: result
  def coerce(value, type, options) do
    case coerce_tagged(value, type, options) do
      {:ok, data, lines, one_of} ->
        {:ok, data, lines, one_of}

      {:error, flag, lines, one_of} ->
        untagged =
          Enum.map(lines, fn
            {:untyped, line} -> line
            line -> line
          end)

        {:error, flag, untagged, one_of}
    end
  end

  @doc false
  @spec coerce_tagged(term, nil | Type.t(), options) :: tagged_result
  def coerce_tagged(value, type, options)

  # A value inside a value given for an open-ended scalar, where no type covers it
  def coerce_tagged(value, nil, _options) do
    {lines, _state} = untyped_lines(view(value), %{count: 0, untyped: 0, one_of: []})
    {:ok, untyped_data(value), untyped_funs(lines), []}
  end

  def coerce_tagged(value, type, options) do
    {result, state} = at(value, type, type, %{count: 0, untyped: 0, one_of: []}, options)
    # `Document.Result` drops repeats of an error, and the objects of a decoded
    # value share one location, so one error is kept for each type and location
    one_of = state.one_of |> Enum.reverse() |> Enum.uniq()

    case result do
      {:ok, data, lines} ->
        {:ok, data, untyped_funs(lines), one_of}

      {:error, flag, lines} ->
        tagged =
          lines
          |> first_lines()
          |> Enum.map(fn
            {:untyped, fun} -> {:untyped, fun.()}
            fun -> fun.()
          end)

        {:error, flag, tagged, one_of}
    end
  end

  @doc """
  The schema node of the value's own node at an `Input.Value` of type `type`
  once the argument phases ran, which `ArgumentsOfCorrectType` names as the
  type expected of a list item.
  """
  @spec node_type(term, Type.t()) :: nil | Type.t()
  def node_type(value, type) do
    case kind(value) do
      :null ->
        type

      :list ->
        case Type.unwrap_non_null(type) do
          %Type.Scalar{open_ended: true} = scalar -> scalar
          %{of_type: item_type} -> item_type
          _ -> nil
        end

      kind ->
        if wrapped?(type), do: type, else: own_type(kind, type)
    end
  end

  @doc """
  The value as `Blueprint.Input.inspect/1` shows its node at an `Input.Value`
  of type `type` once the argument phases ran, cut at 200 characters.
  """
  @spec show(term, Type.t()) :: String.t()
  def show(value, type) do
    shown(fn budget ->
      case view(value) do
        :null ->
          emit("null", budget)

        {:list, _} = view ->
          show_view(view, budget)

        view ->
          if wrapped?(type) do
            {open, budget} = emit("[", budget)
            {node, budget} = show_node(view, type, budget)
            {close, budget} = emit("]", budget)
            {[open, node, close], budget}
          else
            show_node(view, type, budget)
          end
      end
    end)
  end

  # Coercion

  # The value at an `Input.Value` of type `type`. `typed_as` is the schema node
  # `Phase.Schema` gives the value's own node, which is `type` but for a single
  # value `CoerceLists` wraps in a list.
  defp at(value, type, typed_as, state, options) do
    case view(value) do
      :null -> {null_at(value, type, typed_as, options), state}
      view -> non_null_at(view, value, Type.unwrap_non_null(type), typed_as, state, options)
    end
  end

  defp null_at(_value, %Type.NonNull{}, _typed_as, _options), do: {:error, :non_null, []}

  defp null_at(value, %Type.Scalar{} = scalar, typed_as, options) do
    parse(scalar, %{null_node(value) | schema_node: typed_as}, options)
  end

  # An enum, a list or an input object takes null as nil
  defp null_at(_value, _type, _typed_as, _options), do: {:ok, nil, []}

  defp non_null_at({:list, items}, _value, %Type.List{of_type: item_type}, _, state, options) do
    list_at(items, item_type, state, options)
  end

  # `CoerceLists` wraps a single value in a list
  defp non_null_at(view, value, %Type.List{}, typed_as, state, options) do
    item_type = Type.unwrap(typed_as)
    before = state.count

    case non_null_at(view, value, item_type, typed_as, state, options) do
      {{:ok, data, lines}, state} ->
        {{:ok, [data], lines}, state}

      {{:error, flag, lines}, state} ->
        {line, state} =
          line_at(before, state, fn ->
            shown = shown(&show_node(view, typed_as, &1))
            item_line(0, own_type(elem(view, 0), typed_as), shown, flag)
          end)

        {{:error, :bad_list, [line, lines]}, state}
    end
  end

  # The scalar's parse function gets the value's node as the argument phases
  # leave it, but the data is built from the node's children, as `Arguments.Data` does.
  defp non_null_at(
         {kind, children} = view,
         value,
         %Type.Scalar{open_ended: true} = scalar,
         typed_as,
         state,
         options
       )
       when kind in [:list, :object] do
    root_type = if kind == :list, do: scalar, else: typed_as
    {lines, state} = untyped_lines(view, state)

    case parse(scalar, %{input_node(value) | schema_node: root_type}, options) do
      {:ok, _, []} -> {{:ok, untyped_data(kind, children), lines}, state}
      {:error, flag, []} -> {{:error, flag, lines}, state}
    end
  end

  defp non_null_at({:leaf, leaf}, _value, %Type.Scalar{} = scalar, typed_as, state, options)
       when not is_struct(leaf, Input.Enum) do
    {parse(scalar, %{leaf | schema_node: typed_as}, options), state}
  end

  defp non_null_at({:leaf, leaf}, _value, %Type.Enum{} = enum, typed_as, state, _options) do
    {enum_at(enum_leaf(leaf, typed_as), enum), state}
  end

  defp non_null_at({:object, fields}, value, %Type.InputObject{} = type, _, state, options) do
    input_object_at(fields, value, type, state, options)
  end

  # An object where a scalar or an enum is expected, each of whose fields is unknown
  defp non_null_at({:object, []}, _value, _type, _typed_as, state, _options) do
    {{:error, :bad_parse, []}, state}
  end

  defp non_null_at({:object, _} = view, _value, %struct{}, _typed_as, state, _options)
       when struct in [Type.Scalar, Type.Enum] do
    {lines, state} = untyped_lines(view, state)
    {{:error, :bad_object, lines}, state}
  end

  # A list where a single value is expected, whose items no type covers
  defp non_null_at({:list, _} = view, _value, _type, _typed_as, state, _options) do
    {lines, state} = untyped_lines(view, state)
    {{:error, :extra, lines}, state}
  end

  # A scalar or an enum where an input object is expected, or an enum where a scalar is
  defp non_null_at({:leaf, _}, _value, _type, _typed_as, state, _options) do
    {{:error, :bad_parse, []}, state}
  end

  defp list_at(items, item_type, state, options) do
    {{result, lines}, state, _index} =
      Enum.reduce(items, {{{:ok, []}, []}, state, 0}, fn item, {{result, lines}, state, index} ->
        before = state.count
        {item_result, state} = at(item, item_type, item_type, state, options)

        {result, item_lines, state} =
          case item_result do
            {:ok, data, item_lines} ->
              {add_data(result, data), item_lines, state}

            {:error, flag, item_lines} ->
              {line, state} =
                case node_type(item, item_type) do
                  nil ->
                    {[], state}

                  shown_type ->
                    line_at(before, state, fn ->
                      item_line(index, shown_type, show(item, item_type), flag)
                    end)
                end

              {:error, [line, item_lines], state}
          end

        {{result, [item_lines | lines]}, state, index + 1}
      end)

    lines = Enum.reverse(lines)

    case result do
      {:ok, data} -> {{:ok, Enum.reverse(data), lines}, state}
      :error -> {{:error, :bad_list, lines}, state}
    end
  end

  defp input_object_at(fields, value, type, state, options) do
    schema_fields = Map.values(type.fields)

    fields =
      Enum.map(fields, fn {name, value} ->
        {name, value, schema_field(schema_fields, name, options)}
      end)

    present = for {_, _, %{identifier: id}} <- fields, do: id

    # `MissingLiterals` puts these ahead of the given fields
    filled =
      type.fields
      |> Map.drop(present)
      |> Map.values()
      |> Enum.reduce([], fn field, filled ->
        case MissingLiterals.fill(field) do
          :skip -> filled
          fill -> [{fill, field} | filled]
        end
      end)

    state = check_one_of(type, value, filled, fields, state)

    {{result, lines}, state} =
      Enum.reduce(filled ++ fields, {{{:ok, %{}}, []}, state}, fn field,
                                                                  {{result, lines}, state} ->
        {result, field_lines, state} = field_at(field, result, schema_fields, state, options)
        {{result, [field_lines | lines]}, state}
      end)

    lines = Enum.reverse(lines)

    case result do
      {:ok, data} -> {{:ok, data, lines}, state}
      :error -> {{:error, :bad_object, lines}, state}
    end
  end

  defp field_at({:default, field}, result, _schema_fields, state, _options) do
    {put_data(result, field.identifier, field.default_value), [], state}
  end

  defp field_at({:missing, field}, _result, _schema_fields, state, options) do
    {line, state} =
      line(state, fn ->
        name = options.adapter.to_external_name(field.name, :field)
        ArgumentsOfCorrectType.value_error_message(name, type_name(field, options), "null")
      end)

    {:error, line, state}
  end

  defp field_at({name, _value, nil}, _result, schema_fields, state, _options) do
    {line, state} =
      line(state, fn ->
        suggestions = schema_fields |> Enum.map(& &1.name) |> Suggestion.sort_list(name)
        ArgumentsOfCorrectType.unknown_field_error_message(given_name(name), suggestions)
      end)

    {:error, line, state}
  end

  defp field_at({name, value, field}, result, _schema_fields, state, options) do
    field_type = Type.expand(field.type, options.schema)
    before = state.count

    case at(value, field_type, field_type, state, options) do
      {{:ok, data, lines}, state} ->
        {put_field(result, field.identifier, data, value), lines, state}

      {{:error, flag, lines}, state} ->
        {line, state} =
          line_at(before, state, fn ->
            shown = shown(&show_raw(value, &1))
            ArgumentsOfCorrectType.value_error_message(name, type_name(field, options), shown)
          end)

        # The reason a scalar gave follows the line, as a scalar has no lines of its own
        {reason, state} =
          case flag do
            {_, reason} -> line_at(before + 1, state, fn -> reason end)
            _ -> {[], state}
          end

        {:error, [line, reason, lines], state}
    end
  end

  defp check_one_of(type, value, filled, fields, state) do
    with true <- Keyword.has_key?(type.__private__, :one_of),
         non_null = Enum.count(fields, fn {_, value, _} -> kind(value) != :null end),
         true <- length(filled) + non_null != 1 do
      %{state | one_of: [{type.name, source_location(value)} | state.one_of]}
    else
      false -> state
    end
  end

  defp schema_field(_schema_fields, "__" <> _, _options), do: nil

  defp schema_field(schema_fields, name, options) do
    internal_name = options.adapter.to_internal_name(name, :field)
    Enum.find(schema_fields, &match?(%{name: ^internal_name}, &1))
  end

  defp type_name(field, options), do: Type.name(field.type, options.schema)

  defp enum_at(leaf, enum) do
    case Type.Enum.parse(enum, leaf) do
      {:ok, %{value: value}} -> {:ok, value, []}
      :error -> {:error, :bad_parse, []}
    end
  end

  # `CoerceEnums` read a string given for an enum as the enum value of that name
  defp enum_leaf(%Input.String{} = leaf, typed_as) do
    case Type.unwrap(typed_as) do
      %Type.Enum{} -> Map.put(leaf, :__struct__, Input.Enum)
      _ -> leaf
    end
  end

  defp enum_leaf(leaf, _typed_as), do: leaf

  defp parse(scalar, node, options) do
    case Type.Scalar.parse(scalar, node, options.context) do
      {:ok, value} -> {:ok, value, []}
      :error -> {:error, :bad_parse, []}
      {:error, reason} -> {:error, {:bad_parse, reason}, []}
    end
  end

  # The data `Arguments.Data` builds for nodes no schema type covers
  defp untyped_data(:list, items), do: Enum.map(items, &untyped_data/1)

  defp untyped_data(:object, fields),
    do: Map.new(fields, fn {name, value} -> {name, untyped_data(value)} end)

  defp untyped_data(value) do
    case view(value) do
      :null -> nil
      {:leaf, leaf} -> leaf.value
      {kind, children} -> untyped_data(kind, children)
    end
  end

  # `FlagInvalid` flags each node no schema type covers as extra, so
  # `ArgumentsOfCorrectType` lists the fields of such an object as unknown, and
  # looks for such objects in the items of such a list. These lines are counted
  # apart from the others, so that they can't push the lines about errors out of
  # a message.
  defp untyped_lines(_view, %{untyped: untyped} = state) when untyped >= @max_lines,
    do: {[], state}

  defp untyped_lines({:object, fields}, state) do
    Enum.reduce_while(fields, {[], state}, fn
      _field, {_lines, %{untyped: untyped}} = acc when untyped >= @max_lines ->
        {:halt, acc}

      {name, _}, {lines, state} ->
        line = fn -> ArgumentsOfCorrectType.unknown_field_error_message(given_name(name)) end
        {:cont, {[lines, {:untyped, line}], %{state | untyped: state.untyped + 1}}}
    end)
  end

  defp untyped_lines({:leaf, _}, state), do: {[], state}

  defp untyped_lines({:list, items}, state) do
    Enum.reduce_while(items, {[], state}, fn
      _item, {_lines, %{untyped: untyped}} = acc when untyped >= @max_lines ->
        {:halt, acc}

      item, {lines, state} ->
        case view(item) do
          {kind, _} = view when kind in [:list, :object] ->
            {item_lines, state} = untyped_lines(view, state)
            {:cont, {[lines, item_lines], state}}

          _ ->
            {:cont, {lines, state}}
        end
    end)
  end

  # Results

  defp add_data({:ok, data}, item), do: {:ok, [item | data]}
  defp add_data(:error, _item), do: :error

  defp put_data({:ok, data}, key, value), do: {:ok, Map.put(data, key, value)}
  defp put_data(:error, _key, _value), do: :error

  # `Arguments.Data` leaves out a field whose data is nil, unless null was given
  defp put_field(result, key, nil, value) do
    if view(value) == :null, do: put_data(result, key, nil), else: result
  end

  defp put_field(result, key, data, _value), do: put_data(result, key, data)

  defp item_line(index, type, shown, flag) do
    ArgumentsOfCorrectType.value_error_message(index, Type.name(type), shown, reason(flag))
  end

  defp reason({_, reason}), do: reason
  defp reason(_flag), do: nil

  # Lines are built only for the ones a message lists. They are nested lists of
  # functions, in the order a message lists them, but the walk adds the line
  # about a value after the lines of its parts. So a line is kept when fewer
  # lines than a message lists were found before the value: that leaves out
  # only lines past the first ones of the message, and `first_lines/1` drops
  # the rest.
  defp line(state, fun), do: line_at(state.count, state, fun)

  defp line_at(position, state, fun) when position < @max_lines do
    {[fun], %{state | count: state.count + 1}}
  end

  defp line_at(_position, state, _fun), do: {[], state}

  defp untyped_funs(lines) do
    for {:untyped, fun} <- first_lines(lines), do: fun
  end

  defp first_lines(lines) do
    {lines, _count} =
      lines
      |> List.flatten()
      |> Enum.flat_map_reduce(0, fn
        {:untyped, _} = untyped, count -> {[untyped], count}
        fun, count when count < @max_lines -> {[fun], count + 1}
        _fun, count -> {[], count}
      end)

    lines
  end

  # Values

  # A decoded variable is read as `Blueprint.Input.parse/1` reads it
  defp kind(nil), do: :null
  defp kind(%Input.Null{}), do: :null
  defp kind(%Input.List{}), do: :list
  defp kind(%Input.Object{}), do: :object
  defp kind(%struct{}) when struct in @leaves, do: :leaf
  defp kind(list) when is_list(list), do: :list
  defp kind(%{}), do: :object
  defp kind(_value), do: :leaf

  defp view(nil), do: :null
  defp view(%Input.Null{}), do: :null
  defp view(%Input.List{items: items}), do: {:list, Enum.map(items, & &1.content)}

  defp view(%Input.Object{fields: fields}) do
    {:object, Enum.map(fields, &{&1.name, &1.input_value.content})}
  end

  defp view(%struct{} = leaf) when struct in @leaves, do: {:leaf, leaf}
  defp view(list) when is_list(list), do: {:list, list}
  defp view(%{} = map), do: {:object, Enum.to_list(map)}
  defp view(value), do: {:leaf, Input.parse(value)}

  defp null_node(%Input.Null{} = node), do: node
  defp null_node(nil), do: %Input.Null{}

  defp source_location(%{source_location: location}), do: location
  defp source_location(_value), do: nil

  @doc """
  The value's node as `Arguments.Normalize` leaves it inside a variable's value.
  """
  @spec input_node(term) :: Input.t()
  def input_node(value) do
    value
    |> Input.parse()
    |> Blueprint.prewalk(fn
      %Input.RawValue{} = raw -> %Input.Value{normalized: raw.content, raw: raw}
      node -> node
    end)
  end

  # `CoerceLists` wraps a single value where a list is expected
  defp wrapped?(type), do: match?(%Type.List{}, Type.unwrap_non_null(type))

  # `MissingLiterals` unwraps the schema node of an object
  defp own_type(:object, typed_as), do: Type.unwrap(typed_as)
  defp own_type(_kind, typed_as), do: typed_as

  # Showing values

  defp show_node({:leaf, leaf}, typed_as, budget),
    do: show_leaf(enum_leaf(leaf, typed_as), budget)

  defp show_node(view, _typed_as, budget), do: show_view(view, budget)

  defp show_raw(_value, budget) when budget < 0, do: {[], budget}
  defp show_raw(value, budget), do: show_view(view(value), budget)

  defp show_view(:null, budget), do: emit("null", budget)
  defp show_view({:leaf, leaf}, budget), do: show_leaf(leaf, budget)
  defp show_view({:list, items}, budget), do: show_all("[", items, "]", &show_raw/2, budget)
  defp show_view({:object, fields}, budget), do: show_all("{", fields, "}", &show_field/2, budget)

  defp show_field({name, value}, budget) do
    {iodata, budget} = emit([name |> name_text() |> Input.head(@max_shown + 1), ": "], budget)
    {value, budget} = show_raw(value, budget)
    {[iodata, value], budget}
  end

  defp show_all(open, items, close, fun, budget) do
    {iodata, budget} = emit(open, budget)

    {iodata, budget, _} =
      Enum.reduce_while(items, {iodata, budget, ""}, fn item, {iodata, budget, separator} ->
        {separator, budget} = emit(separator, budget)
        {item, budget} = fun.(item, budget)
        iodata = [iodata, separator, item]
        if budget < 0, do: {:halt, {iodata, budget, ""}}, else: {:cont, {iodata, budget, ", "}}
      end)

    {close, budget} = emit(close, budget)
    {[iodata, close], budget}
  end

  defp show_leaf(%Input.Integer{value: value}, budget)
       when abs(value) >= @max_inspected_integer do
    emit("<integer of more than #{@max_inspected_digits} digits>", budget)
  end

  defp show_leaf(%Input.Enum{value: value}, budget),
    do: emit(Input.head(value, @max_shown + 1), budget)

  # Inspect no more of a long string than can be shown, but tell a string from
  # other binaries by as much of it as `inspect/1` reads for that
  defp show_leaf(%{value: value}, budget) when is_binary(value) do
    if String.printable?(value, @printable_limit) do
      emit(inspect(Input.head(value, @max_shown + 1)), budget)
    else
      emit(inspect(value), budget)
    end
  end

  defp show_leaf(%{value: value}, budget), do: emit(inspect(value), budget)

  defp emit(_iodata, budget) when budget < 0, do: {[], budget}

  defp emit(iodata, budget) do
    {iodata, budget - (iodata |> IO.iodata_to_binary() |> String.codepoints() |> length())}
  end

  # A name given in the value is cut as a value is
  defp given_name(name) do
    shown(&emit(name |> name_text() |> Input.head(@max_shown + 1), &1))
  end

  # A name as a message interpolates it, or inspected where that could fail
  defp name_text(name) when is_binary(name), do: name
  defp name_text(name) when is_atom(name) or is_number(name), do: to_string(name)
  defp name_text(name), do: inspect(name)

  defp shown(fun) do
    {iodata, budget} = fun.(@max_shown)
    shown = IO.iodata_to_binary(iodata)
    if budget < 0, do: Input.head(shown, @max_shown) <> "...", else: shown
  end
end
