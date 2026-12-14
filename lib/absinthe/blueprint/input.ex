defmodule Absinthe.Blueprint.Input do
  @moduledoc false

  alias Absinthe.Blueprint
  alias __MODULE__

  import Kernel, except: [inspect: 1]

  @printable_limit %Inspect.Opts{}.printable_limit

  # Printing an integer in decimal takes time quadratic in its number of digits
  # on OTP 28 and earlier, and a document can hold an integer literal as long as
  # the document itself. An integer this far beyond the range of any built-in
  # scalar is shown as a placeholder instead, which a comparison decides cheaply.
  @max_inspected_digits 100
  @max_inspected_integer 10 ** @max_inspected_digits

  @type leaf ::
          Input.Integer.t()
          | Input.Float.t()
          | Input.Enum.t()
          | Input.String.t()
          | Input.Variable.t()
          | Input.Boolean.t()
          | Input.Null.t()

  @type collection ::
          Blueprint.Input.List.t()
          | Input.Object.t()

  @type t :: leaf | collection | Input.Coerced.t() | Input.Value.t() | Input.Argument.t()

  @parse_types [
    Input.Boolean,
    Input.Enum,
    Input.Field,
    Input.Float,
    Input.Integer,
    Input.List,
    Input.Object,
    Input.String,
    Input.Null
  ]

  @spec parse(any) :: nil | t | Input.Field.t()
  def parse(%struct{} = value) when struct in @parse_types do
    value
  end

  def parse(value) when is_integer(value) do
    %Input.Integer{value: value}
  end

  def parse(value) when is_float(value) do
    %Input.Float{value: value}
  end

  def parse(value) when is_nil(value) do
    %Input.Null{}
  end

  # Note: The value may actually be an Enum value and may
  # need to be manually converted, based on the schema.
  def parse(value) when is_binary(value) do
    %Input.String{value: value}
  end

  def parse(value) when is_boolean(value) do
    %Input.Boolean{value: value}
  end

  def parse(value) when is_list(value) do
    %Input.List{
      items:
        Enum.map(value, fn item ->
          %Input.RawValue{content: parse(item)}
        end)
    }
  end

  def parse(value) when is_map(value) do
    %Input.Object{
      fields:
        Enum.map(value, fn {name, field_value} ->
          %Input.Field{
            name: name,
            input_value: %Input.RawValue{content: parse(field_value)}
          }
        end)
    }
  end

  @simple_inspect_types [
    Input.Boolean,
    Input.Float,
    Input.Integer,
    Input.String
  ]

  # Printing an integer in decimal takes time quadratic in its number of digits
  # on OTP 28 and earlier, and a document can hold an integer literal as long as
  # the document itself. An integer this far beyond the range of any built-in
  # scalar is shown as a placeholder instead, which a comparison decides cheaply.
  @max_inspected_digits 100
  @max_inspected_integer 10 ** @max_inspected_digits

  @spec inspect(t) :: String.t()
  def inspect(%Input.Integer{value: value}) when abs(value) >= @max_inspected_integer do
    "<integer of more than #{@max_inspected_digits} digits>"
  end

  def inspect(%str{} = node) when str in @simple_inspect_types do
    Kernel.inspect(node.value)
  end

  def inspect(%Input.Enum{} = node) do
    node.value
  end

  def inspect(%Input.List{} = node) do
    contents =
      node.items
      |> Enum.map(&inspect/1)
      |> Enum.join(", ")

    "[#{contents}]"
  end

  def inspect(%Input.Object{} = node) do
    contents =
      node.fields
      |> Enum.filter(&present_field?/1)
      |> Enum.map(&inspect/1)
      |> Enum.join(", ")

    "{#{contents}}"
  end

  def inspect(%Input.Field{} = node) do
    node.name <> ": " <> inspect(node.input_value)
  end

  def inspect(%Input.Value{raw: raw}) do
    inspect(raw)
  end

  def inspect(%Input.RawValue{content: content}) do
    inspect(content)
  end

  def inspect(%Input.Variable{} = node) do
    "$" <> node.name
  end

  def inspect(%Input.Coerced{shown: shown}), do: shown

  def inspect(%Input.Null{}) do
    "null"
  end

  def inspect(nil) do
    "null"
  end

  def inspect(other) do
    Kernel.inspect(other)
  end

  @doc false
  @spec inspect(term, pos_integer) :: String.t()
  def inspect(node, limit) when is_integer(limit) and limit > 0 do
    {iodata, budget} = inspect_bounded(node, limit, limit)
    shown = IO.iodata_to_binary(iodata)
    if budget < 0, do: head(shown, limit) <> "...", else: shown
  end

  @doc false
  @spec truncate(String.t(), pos_integer) :: String.t()
  def truncate(string, limit) when is_binary(string) and is_integer(limit) and limit > 0 do
    prefix = head(string, limit + 1)

    if prefix |> String.codepoints() |> length() > limit do
      head(prefix, limit) <> "..."
    else
      prefix
    end
  end

  @doc false
  @spec head(String.t(), non_neg_integer) :: String.t()
  def head(string, count) when is_binary(string) and is_integer(count) and count >= 0 do
    string |> Stream.unfold(&String.next_codepoint/1) |> Enum.take(count) |> IO.iodata_to_binary()
  end

  defp inspect_bounded(_node, budget, _limit) when budget < 0, do: {[], budget}

  defp inspect_bounded(%Input.Integer{value: value}, budget, _limit)
       when abs(value) >= @max_inspected_integer do
    emit("<integer of more than #{@max_inspected_digits} digits>", budget)
  end

  defp inspect_bounded(%Input.String{value: value}, budget, limit) when is_binary(value) do
    if String.printable?(value, @printable_limit) do
      emit(Kernel.inspect(head(value, limit + 1)), budget)
    else
      emit(Kernel.inspect(value), budget)
    end
  end

  defp inspect_bounded(%str{} = node, budget, _limit) when str in @simple_inspect_types do
    emit(Kernel.inspect(node.value), budget)
  end

  defp inspect_bounded(%Input.Enum{value: value}, budget, limit) do
    emit(head(value, limit + 1), budget)
  end

  defp inspect_bounded(%Input.List{items: items}, budget, limit) do
    inspect_many("[", items, "]", &inspect_bounded(&1, &2, limit), budget)
  end

  defp inspect_bounded(%Input.Object{fields: fields}, budget, limit) do
    inspect_object(fields, budget, limit)
  end

  defp inspect_bounded(%Input.Field{} = node, budget, limit) do
    {key_io, budget} = emit([head(node.name, limit + 1), ": "], budget)
    {val_io, budget} = inspect_bounded(node.input_value, budget, limit)
    {[key_io, val_io], budget}
  end

  defp inspect_bounded(%Input.Value{raw: raw}, budget, limit) do
    inspect_bounded(raw, budget, limit)
  end

  defp inspect_bounded(%Input.RawValue{content: content}, budget, limit) do
    inspect_bounded(content, budget, limit)
  end

  defp inspect_bounded(%Input.Variable{name: name}, budget, limit) do
    emit(["$", head(name, limit + 1)], budget)
  end

  defp inspect_bounded(%Input.Coerced{shown: shown}, budget, _limit) do
    emit(shown || "", budget)
  end

  defp inspect_bounded(%Input.Null{}, budget, _limit), do: emit("null", budget)
  defp inspect_bounded(nil, budget, _limit), do: emit("null", budget)
  defp inspect_bounded(other, budget, _limit), do: emit(Kernel.inspect(other), budget)

  defp inspect_many(open, items, close, fun, budget) do
    {iodata, budget} = emit(open, budget)

    {iodata, budget, _} =
      Enum.reduce_while(items, {iodata, budget, ""}, fn item, {iodata, budget, separator} ->
        {separator, budget} = emit(separator, budget)
        {rendered, budget} = fun.(item, budget)
        iodata = [iodata, separator, rendered]
        if budget < 0, do: {:halt, {iodata, budget, ""}}, else: {:cont, {iodata, budget, ", "}}
      end)

    {close, budget} = emit(close, budget)
    {[iodata, close], budget}
  end

  defp inspect_object(fields, budget, limit) do
    {iodata, budget} = emit("{", budget)

    {iodata, budget, _} =
      Enum.reduce_while(fields, {iodata, budget, ""}, fn field, {iodata, budget, separator} ->
        if present_field?(field) do
          {separator, budget} = emit(separator, budget)
          {rendered, budget} = inspect_bounded(field, budget, limit)
          iodata = [iodata, separator, rendered]
          if budget < 0, do: {:halt, {iodata, budget, ""}}, else: {:cont, {iodata, budget, ", "}}
        else
          {:cont, {iodata, budget, separator}}
        end
      end)

    {close, budget} = emit("}", budget)
    {[iodata, close], budget}
  end

  defp present_field?(%{input_value: input}) do
    case input do
      %Input.RawValue{content: content} -> content
      %Input.Value{raw: nil} -> false
      %Input.Value{raw: %{content: content}} -> content
    end
  end

  defp emit(_iodata, budget) when budget < 0, do: {[], budget}

  defp emit(iodata, budget) do
    {iodata, budget - (iodata |> IO.iodata_to_binary() |> String.codepoints() |> length())}
  end
end
