defmodule Absinthe.Resolution.ProjectorTest do
  use Absinthe.Case, async: true

  alias Absinthe.Blueprint.Document.{Field, Operation}
  alias Absinthe.Resolution.Projector

  defmodule Schema do
    use Absinthe.Schema

    object :node do
      field :id, :integer
      field :child, :node, resolve: fn %{id: id}, _, _ -> {:ok, %{id: id + 1}} end
    end

    query do
      field :root, :node, resolve: fn _, _ -> {:ok, %{id: 1}} end
      field :nodes, list_of(:node)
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

  test "incremental projection keys match full keys across list elements" do
    operation = %Operation{name: nil, type: :query}
    query_type = Absinthe.Schema.lookup_type(Schema, :query)
    node_type = Absinthe.Schema.lookup_type(Schema, :node)
    nodes = %Field{name: "nodes", alias: "rows", parent_type: query_type}
    child = %Field{name: "child", parent_type: node_type}
    expected_key = [:node, {:node, "child"}, {:query, "rows"}]

    nodes_path = Projector.prepend_cache_node(nodes, [])
    incremental_path = Projector.prepend_cache_node(child, nodes_path)

    assert Projector.cache_key_from_projection_path(incremental_path, :node) == expected_key
    assert Projector.cache_key([child, 0, nodes, operation], :node) == expected_key
    assert Projector.cache_key([child, 1, nodes, operation], :node) == expected_key
  end
end
