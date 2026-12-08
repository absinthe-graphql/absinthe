defmodule Absinthe.Resolution.ProjectorTest do
  use Absinthe.Case, async: true

  defmodule Schema do
    use Absinthe.Schema

    object :node do
      field :id, :integer
      field :child, :node, resolve: fn %{id: id}, _, _ -> {:ok, %{id: id + 1}} end
    end

    query do
      field :root, :node, resolve: fn _, _ -> {:ok, %{id: 1}} end
    end
  end

  describe "a fragment spread more than once in a selection set" do
    test "gives the same result as one spread" do
      fragments = """
      fragment A on Node { id child { ...B } }
      fragment B on Node { id renamed: child { id } }
      """

      run = &Absinthe.run(&1 <> fragments, Schema)

      assert {:ok, %{data: %{"root" => %{"id" => 1, "child" => %{"id" => 2}}}}} =
               once = run.("{ root { ...A } }")

      assert run.("{ root { ...A ...A } }") == once

      assert run.("{ root { ...A child { ...B } } }") ==
               run.("{ root { ...A child { ...B ...B } } }")

      assert run.("{ root { ...B ...A ...B } }") == run.("{ root { ...B ...A } }")
    end

    # Each fragment spreads the next twice, so expanding every spread takes
    # time exponential in the number of fragments.
    test "is collected once" do
      n = 24

      levels =
        Enum.map_join(0..(n - 1), " ", &"fragment F#{&1} on Node { ...F#{&1 + 1} ...F#{&1 + 1} }")

      document = "{ root { ...F0 } } #{levels} fragment F#{n} on Node { __typename id }"

      {elapsed_us, result} = :timer.tc(fn -> Absinthe.run(document, Schema) end)

      assert {:ok, %{data: %{"root" => %{"__typename" => "Node", "id" => 1}}}} = result
      assert div(elapsed_us, 1_000) < 2_000, "took #{div(elapsed_us, 1_000)}ms"
    end
  end
end
