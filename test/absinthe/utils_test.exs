defmodule Absinthe.UtilsTest do
  use Absinthe.Case, async: true

  alias Absinthe.Utils

  @snake "foo_bar"
  @preunderscored_snake "__foo_bar"

  describe "camelize with :lower" do
    test "handles normal snake-cased values" do
      assert "fooBar" == Utils.camelize(@snake, lower: true)
    end

    test "handles snake-cased values starting with double underscores" do
      assert "__fooBar" == Utils.camelize(@preunderscored_snake, lower: true)
    end
  end

  describe "camelize without :lower" do
    test "handles normal snake-cased values" do
      assert "FooBar" == Utils.camelize(@snake)
    end

    test "handles snake-cased values starting with double underscores" do
      assert "__FooBar" == Utils.camelize(@preunderscored_snake)
    end
  end

  describe "underscore and camelize" do
    test "give the same results as the Macro functions they replace" do
      names =
        ~w(foo fooBar FooBar FOOBar fooBAR foo_bar Foo_Bar foo1Bar foo.bar foo.Bar foo. .foo
           FOO a A aB Ab ABc aBC __fooBar fooBar_ foo__Bar foo_1 foo/bar foo/_bar _ __)

      bytes = ~c"aAzZ09._/ " ++ [195, 169]
      :rand.seed(:exsss, {1, 2, 3})

      random =
        for _ <- 1..5_000 do
          for _ <- 1..:rand.uniform(10)//1, into: "", do: <<Enum.random(bytes)>>
        end

      for name <- ["" | names] ++ random do
        assert Utils.underscore(name) == Macro.underscore(name), inspect(name)

        rest = String.trim_leading(name, "_")
        leading = String.duplicate("_", String.length(name) - String.length(rest))
        assert Utils.camelize(name) == leading <> Macro.camelize(rest), inspect(name)
      end
    end
  end

  defmodule Schema do
    use Absinthe.Schema.Notation

    object :blah do
      field :foo, :string
    end

    object :bar do
      field :blah, :string
    end
  end

  test "prewalking and postwalking result in the same number" do
    blueprint = Schema.__absinthe_blueprint__()

    count = fn node, acc ->
      send(self(), :tick)
      {node, acc + 1}
    end

    {_, prewalk_count} = Absinthe.Blueprint.prewalk(blueprint, 0, count)
    prewalk_exec_count = count_ticks()

    {_, postwalk_count} = Absinthe.Blueprint.postwalk(blueprint, 0, count)
    postwalk_exec_count = count_ticks()

    assert prewalk_count == prewalk_exec_count
    assert postwalk_count == postwalk_exec_count
    assert prewalk_count == postwalk_count
  end

  defp count_ticks(count \\ 0) do
    receive do
      :tick -> count_ticks(count + 1)
    after
      0 ->
        count
    end
  end
end
