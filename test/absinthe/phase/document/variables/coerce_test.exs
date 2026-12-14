defmodule Absinthe.Phase.Document.Variables.CoerceTest do
  use Absinthe.Case, async: true

  alias Absinthe.Phase.Document.Variables.Coerce

  defmodule Schema do
    use Absinthe.Schema

    query do
      field :foo, :string do
        arg :id, :id
        arg :thing, :thing
      end
    end

    input_object :thing do
      field :meta, :json
      field :name, :string
    end

    scalar :json, open_ended: true do
      parse &{:ok, &1}
      serialize & &1
    end
  end

  @options %{schema: Schema, adapter: Absinthe.Adapter.LanguageConventions, context: %{}}

  test "refuses an object given for an ID without reading below its first level" do
    id = Absinthe.Schema.lookup_type(Schema, :id)
    shallow = nest(10)
    deep = nest(100_000)

    assert {:error, :bad_object, [~s(In field "a": Unknown field.)], []} =
             Coerce.coerce(deep, id, @options)

    assert reductions(fn -> Coerce.coerce(deep, id, @options) end) <
             2 * reductions(fn -> Coerce.coerce(shallow, id, @options) end)
  end

  test "lists an error after many fields that no type covers" do
    thing = Absinthe.Schema.lookup_type(Schema, :thing)
    meta = Map.new(1..25, &{"k#{&1}", &1})

    assert {:error, :bad_object, lines, []} =
             Coerce.coerce(%{"meta" => meta, "name" => 1}, thing, @options)

    assert length(lines) == 21
    assert List.last(lines) == ~s(In field "name": Expected type "String", found 1.)
  end

  test "cuts a long field name given in the value" do
    thing = Absinthe.Schema.lookup_type(Schema, :thing)
    name = String.duplicate("é", 300)

    assert {:error, :bad_object, [line], []} = Coerce.coerce(%{name => 1}, thing, @options)
    assert line == ~s(In field "#{String.duplicate("é", 200)}...": Unknown field.)
  end

  test "cuts a field name of one long grapheme" do
    thing = Absinthe.Schema.lookup_type(Schema, :thing)
    name = "e" <> String.duplicate("\u0301", 10_000)

    assert {:error, :bad_object, [line], []} = Coerce.coerce(%{name => 1}, thing, @options)
    assert line == ~s(In field "e#{String.duplicate("\u0301", 199)}...": Unknown field.)
  end

  test "shows a binary that is not a string as inspect/1 does" do
    string = Absinthe.Schema.lookup_type(Schema, :string)
    binary = String.duplicate("a", 300) <> <<255>>

    assert Coerce.show(binary, string) == String.slice(inspect(binary), 0, 200) <> "..."
  end

  test "shows keys other than strings" do
    boolean = Absinthe.Schema.lookup_type(Schema, :boolean)

    assert Coerce.show(%{"a" => %{{:t, 1} => 1, [:t] => 2}}, boolean) ==
             "{a: {{:t, 1}: 1, [:t]: 2}}"
  end

  test "cuts a shown value at 200 characters" do
    string = Absinthe.Schema.lookup_type(Schema, :string)
    short = String.duplicate("é", 150)
    long = String.duplicate("é", 300)

    assert Coerce.show(short, string) == inspect(short)
    assert Coerce.show(long, string) == String.slice(inspect(long), 0, 200) <> "..."
  end

  test "does not print integers of more than 100 digits" do
    int = Absinthe.Schema.lookup_type(Schema, :id)
    huge = String.duplicate("9", 101) |> String.to_integer()

    assert Coerce.show(huge, int) == "<integer of more than 100 digits>"
  end

  defp nest(depth), do: Enum.reduce(1..depth, "x", fn _, child -> %{"a" => child} end)

  defp reductions(fun) do
    fun.()
    {:reductions, before} = Process.info(self(), :reductions)
    fun.()
    {:reductions, after_run} = Process.info(self(), :reductions)
    after_run - before
  end
end
