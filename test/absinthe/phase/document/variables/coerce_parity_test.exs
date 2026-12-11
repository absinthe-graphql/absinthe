defmodule Absinthe.Phase.Document.Variables.CoerceParityTest do
  use Absinthe.Case, async: true

  defmodule Schema do
    use Absinthe.Schema

    scalar :pos_int do
      parse fn
        %Absinthe.Blueprint.Input.Integer{value: v} when v > 0 -> {:ok, v}
        %Absinthe.Blueprint.Input.Integer{} -> {:error, "must be positive"}
        %Absinthe.Blueprint.Input.Null{} -> {:ok, nil}
        _ -> :error
      end

      serialize & &1
    end

    scalar :json, open_ended: true do
      parse fn
        %Absinthe.Blueprint.Input.Object{fields: fields} = obj ->
          if Enum.any?(fields, &(&1.name == "__reject")),
            do: :error,
            else: {:ok, decode_json(obj)}

        %Absinthe.Blueprint.Input.Null{} ->
          {:ok, nil}

        node ->
          {:ok, decode_json(node)}
      end

      serialize & &1
    end

    enum :color do
      value :red, as: :r
      value :green, as: :g
      value :blue, as: :b
    end

    input_object :box do
      field :nullable, :integer
      field :req, non_null(:integer)
      field :def_field, :color, default_value: :r
      field :meta, :json
      field :pos, :pos_int
    end

    input_object :node do
      field :value, :integer
      field :next, :node
    end

    input_object :pick do
      directive :one_of
      field :a, :integer
      field :b, :string
      field :nested, :box
    end

    query do
      field :take_int, :string do
        arg :v, :integer
        resolve &echo/2
      end

      field :take_float, :string do
        arg :v, :float
        resolve &echo/2
      end

      field :take_color, :string do
        arg :v, :color
        resolve &echo/2
      end

      field :take_pos, :string do
        arg :v, :pos_int
        resolve &echo/2
      end

      field :take_json, :string do
        arg :v, :json
        resolve &echo/2
      end

      field :take_box, :string do
        arg :v, :box
        resolve &echo/2
      end

      field :take_node, :string do
        arg :v, :node
        resolve &echo/2
      end

      field :take_pick, :string do
        arg :v, :pick
        resolve &echo/2
      end

      field :take_ints, :string do
        arg :v, list_of(non_null(:integer))
        resolve &echo/2
      end

      field :take_colors, :string do
        arg :v, list_of(:color)
        resolve &echo/2
      end

      field :take_nested_ints, :string do
        arg :v, list_of(list_of(:integer))
        resolve &echo/2
      end

      field :take_boxes, :string do
        arg :v, list_of(:box)
        resolve &echo/2
      end
    end

    defp decode_json(%Absinthe.Blueprint.Input.Object{fields: fields}) do
      Map.new(fields, fn %{name: name, input_value: val} -> {name, decode_json(val)} end)
    end

    defp decode_json(%Absinthe.Blueprint.Input.List{items: items}) do
      Enum.map(items, &decode_json/1)
    end

    defp decode_json(%Absinthe.Blueprint.Input.Value{normalized: norm}), do: decode_json(norm)

    defp decode_json(%Absinthe.Blueprint.Input.RawValue{content: content}),
      do: decode_json(content)

    defp decode_json(%Absinthe.Blueprint.Input.Null{}), do: nil
    defp decode_json(%{value: value}), do: value
    defp decode_json(other), do: other

    defp echo(args, _) do
      {:ok, Kernel.inspect(args, charlists: :as_lists, limit: :infinity)}
    end
  end

  @targets [
    {"takeInt", "Int", :int},
    {"takeFloat", "Float", :float},
    {"takeColor", "Color", :color},
    {"takePos", "PosInt", :pos_int},
    {"takeJson", "Json", :json},
    {"takeBox", "Box", :box},
    {"takeNode", "Node", :node},
    {"takePick", "Pick", :pick},
    {"takeInts", "[Int!]", {:list, :non_null_int}},
    {"takeColors", "[Color]", {:list, :color}},
    {"takeNestedInts", "[[Int]]", {:list, {:list, :int}}},
    {"takeBoxes", "[Box]", {:list, :box}}
  ]

  test "curated edge cases give matching data and error shape as literals, variables and defaults" do
    cases = [
      {"takeInt", "Int", :null},
      {"takeInt", "Int", {:int, 42}},
      {"takeInt", "Int", {:str, "bad"}},
      {"takeFloat", "Float", {:int, 3}},
      {"takeFloat", "Float", {:float, 1.5}},
      {"takeFloat", "Float", {:bool, true}},
      {"takeColor", "Color", {:enum, "RED"}},
      {"takeColor", "Color", {:enum, "GREEN"}},
      {"takeColor", "Color", :null},
      {"takeColor", "Color", {:enum, "NOPE"}},
      {"takePos", "PosInt", {:int, 5}},
      {"takePos", "PosInt", {:int, -3}},
      {"takePos", "PosInt", {:str, "oops"}},
      {"takeJson", "Json", {:obj, [{"a", {:int, 1}}, {"b", {:list, [{:int, 2}, :null]}}]}},
      {"takeJson", "Json", {:list, [{:str, "x"}, {:bool, false}]}},
      {"takeJson", "Json", {:obj, [{"__reject", {:int, 1}}]}},
      {"takeBox", "Box", {:obj, [{"req", {:int, 1}}]}},
      {"takeBox", "Box", {:obj, [{"req", {:int, 1}}, {"defField", :null}, {"nullable", :null}]}},
      {"takeBox", "Box",
       {:obj, [{"req", {:int, 1}}, {"defField", {:enum, "BLUE"}}, {"pos", {:int, 7}}]}},
      {"takeBox", "Box", {:obj, [{"nullable", {:int, 1}}]}},
      {"takeBox", "Box", {:obj, [{"req", :null}, {"pos", {:int, -1}}, {"extra", {:int, 2}}]}},
      {"takeNode", "Node",
       {:obj, [{"value", {:int, 1}}, {"next", {:obj, [{"value", {:int, 2}}]}}]}},
      {"takeNode", "Node",
       {:obj, [{"value", {:int, 1}}, {"next", {:obj, [{"value", {:str, "bad"}}]}}]}},
      {"takePick", "Pick", {:obj, [{"a", {:int, 1}}]}},
      {"takePick", "Pick", {:obj, [{"b", {:str, "hi"}}]}},
      {"takePick", "Pick", {:obj, [{"a", {:int, 1}}, {"b", :null}]}},
      {"takePick", "Pick", {:obj, [{"a", {:int, 1}}, {"b", {:str, "both"}}]}},
      {"takePick", "Pick", {:obj, []}},
      {"takePick", "Pick", {:obj, [{"nested", {:obj, [{"req", {:str, "bad"}}]}}]}},
      {"takeInts", "[Int!]", {:int, 7}},
      {"takeInts", "[Int!]", {:list, [{:int, 1}, :null, {:str, "bad"}]}},
      {"takeColors", "[Color]", {:enum, "BLUE"}},
      {"takeColors", "[Color]", {:list, [{:enum, "RED"}, :null, {:enum, "BLUE"}]}},
      {"takeNestedInts", "[[Int]]", {:int, 9}},
      {"takeNestedInts", "[[Int]]", {:list, [{:list, [{:int, 1}, {:str, "x"}]}, :null]}},
      {"takeBoxes", "[Box]", {:obj, [{"req", {:int, 2}}]}}
    ]

    for {field, gql_type, value} <- cases do
      assert_parity(field, gql_type, value, check_default: true)
    end
  end

  test "seeded random inputs give matching data and error shape as literals and variables" do
    rng = :rand.seed_s(:exsss, {42, 7, 13})

    {cases, _rng} =
      Enum.flat_map_reduce(@targets, rng, fn {field, gql_type, kind}, rng ->
        Enum.map_reduce(1..30, rng, fn _, rng ->
          {value, rng} = gen_value(kind, 3, rng)
          {{field, gql_type, value}, rng}
        end)
      end)

    for {field, gql_type, value} <- cases do
      assert_parity(field, gql_type, value, check_default: false)
    end
  end

  defp assert_parity(field, gql_type, value, opts) do
    lit_doc = "query { #{field}(v: #{to_literal(value)}) }"
    var_doc = "query($v: #{gql_type}) { #{field}(v: $v) }"

    {:ok, lit_res} = Absinthe.run(lit_doc, Schema)
    {:ok, var_res} = Absinthe.run(var_doc, Schema, variables: %{"v" => to_variable(value)})

    assert_same_result(lit_res, var_res, field, gql_type, value, "variable")

    if Keyword.get(opts, :check_default, false) do
      def_doc = "query($v: #{gql_type} = #{to_literal(value)}) { #{field}(v: $v) }"
      {:ok, def_res} = Absinthe.run(def_doc, Schema)
      assert_same_result(lit_res, def_res, field, gql_type, value, "default")
    end
  end

  defp assert_same_result(%{data: _} = lit_res, var_res, field, gql_type, value, mode)
       when not is_map_key(lit_res, :errors) do
    assert var_res == lit_res,
           "#{mode} mismatch for #{field} (#{gql_type}) with #{inspect(value)}:
lit=#{inspect(lit_res)}
#{mode}=#{inspect(var_res)}"
  end

  defp assert_same_result(%{errors: lit_errors}, var_res, field, gql_type, value, mode) do
    assert %{errors: var_errors} = var_res,
           "expected #{mode} errors for #{field} (#{gql_type}) with #{inspect(value)}, got: #{inspect(var_res)}"

    refute Map.has_key?(var_res, :data)

    lit_arg_errs =
      Enum.filter(
        lit_errors,
        &String.starts_with?(&1.message, ~s(Argument "v" has invalid value))
      )

    var_arg_errs =
      Enum.filter(
        var_errors,
        &String.starts_with?(&1.message, ~s(Argument "v" has invalid value))
      )

    assert length(lit_arg_errs) == length(var_arg_errs),
           "#{mode} arg error count mismatch for #{field} (#{gql_type}) #{inspect(value)}:
lit=#{inspect(lit_errors)}
#{mode}=#{inspect(var_errors)}"

    for {l, v} <- Enum.zip(lit_arg_errs, var_arg_errs) do
      assert length(String.split(l.message, "\n")) == length(String.split(v.message, "\n")),
             "#{mode} error line count mismatch for #{field} (#{gql_type}) #{inspect(value)}:
lit=#{l.message}
#{mode}=#{v.message}"
    end

    lit_one_of = Enum.filter(lit_errors, &String.contains?(&1.message, "@oneOf"))
    var_one_of = Enum.filter(var_errors, &String.contains?(&1.message, "@oneOf"))

    assert Enum.map(lit_one_of, & &1.message) == Enum.map(var_one_of, & &1.message),
           "#{mode} @oneOf mismatch for #{field} (#{gql_type}) #{inspect(value)}"
  end

  defp to_literal(:null), do: "null"
  defp to_literal({:int, n}), do: Integer.to_string(n)
  defp to_literal({:float, f}), do: Float.to_string(f)
  defp to_literal({:bool, b}), do: Atom.to_string(b)
  defp to_literal({:str, s}), do: inspect(s)
  defp to_literal({:enum, e}), do: e
  defp to_literal({:list, items}), do: "[" <> Enum.map_join(items, ", ", &to_literal/1) <> "]"

  defp to_literal({:obj, kvs}),
    do: "{" <> Enum.map_join(kvs, ", ", fn {k, v} -> "#{k}: #{to_literal(v)}" end) <> "}"

  defp to_variable(:null), do: nil
  defp to_variable({:int, n}), do: n
  defp to_variable({:float, f}), do: f
  defp to_variable({:bool, b}), do: b
  defp to_variable({:str, s}), do: s
  defp to_variable({:enum, e}), do: e
  defp to_variable({:list, items}), do: Enum.map(items, &to_variable/1)
  defp to_variable({:obj, kvs}), do: Map.new(kvs, fn {k, v} -> {k, to_variable(v)} end)

  defp gen_value(kind, depth, rng) when depth <= 0 do
    case kind do
      {:list, _} -> {:null, rng}
      :node -> {{:obj, [{"value", {:int, 1}}]}, rng}
      _ -> gen_leaf(kind, rng)
    end
  end

  defp gen_value(:int, _depth, rng),
    do:
      pick_one(
        [{:int, 0}, {:int, 7}, :null, {:str, "no"}, {:bool, false}, {:list, [{:int, 1}]}],
        rng
      )

  defp gen_value(:float, _depth, rng),
    do: pick_one([{:float, 2.5}, {:int, 4}, :null, {:str, "bad"}, {:bool, true}], rng)

  defp gen_value(:color, _depth, rng),
    do:
      pick_one(
        [{:enum, "RED"}, {:enum, "GREEN"}, {:enum, "BLUE"}, {:enum, "BAD"}, :null, {:int, 1}],
        rng
      )

  defp gen_value(:pos_int, _depth, rng),
    do: pick_one([{:int, 3}, {:int, 0}, {:int, -2}, :null, {:str, "bad"}], rng)

  defp gen_value(:non_null_int, _depth, rng),
    do: pick_one([{:int, 1}, {:int, 9}, :null, {:str, "x"}], rng)

  defp gen_value(:json, depth, rng) do
    {choice, rng} = :rand.uniform_s(5, rng)

    case choice do
      1 ->
        {{:int, 1}, rng}

      2 ->
        {{:str, "ok"}, rng}

      3 ->
        {len, rng} = :rand.uniform_s(3, rng)
        {items, rng} = Enum.map_reduce(1..len, rng, fn _, r -> gen_value(:json, depth - 1, r) end)
        {{:list, items}, rng}

      _ ->
        {pairs, rng} =
          Enum.map_reduce(["k1", "k2"], rng, fn k, r ->
            {v, r} = gen_value(:json, depth - 1, r)
            {{k, v}, r}
          end)

        {{:obj, pairs}, rng}
    end
  end

  defp gen_value(:box, depth, rng) do
    {roll, rng} = :rand.uniform_s(6, rng)

    case roll do
      1 ->
        {:null, rng}

      2 ->
        {{:int, 5}, rng}

      _ ->
        {include_req, rng} = :rand.uniform_s(4, rng)
        {req_v, rng} = gen_value(:non_null_int, depth - 1, rng)
        {def_v, rng} = gen_value(:color, depth - 1, rng)
        {pos_v, rng} = gen_value(:pos_int, depth - 1, rng)
        {meta_v, rng} = gen_value(:json, depth - 1, rng)

        fields =
          [{"defField", def_v}, {"pos", pos_v}, {"meta", meta_v}]
          |> then(fn fs -> if include_req > 1, do: [{"req", req_v} | fs], else: fs end)
          |> then(fn fs -> if roll == 6, do: [{"unknownField", {:int, 1}} | fs], else: fs end)

        {{:obj, fields}, rng}
    end
  end

  defp gen_value(:node, depth, rng) do
    {roll, rng} = :rand.uniform_s(5, rng)

    case roll do
      1 ->
        {:null, rng}

      2 ->
        {{:obj, [{"value", {:str, "bad"}}]}, rng}

      _ ->
        {val, rng} = gen_value(:int, depth - 1, rng)
        {next, rng} = gen_value(:node, depth - 1, rng)
        {{:obj, [{"value", val}, {"next", next}]}, rng}
    end
  end

  defp gen_value(:pick, depth, rng) do
    {roll, rng} = :rand.uniform_s(6, rng)

    case roll do
      1 ->
        {{:obj, []}, rng}

      2 ->
        {{:obj, [{"a", {:int, 1}}]}, rng}

      3 ->
        {{:obj, [{"b", {:str, "ok"}}]}, rng}

      4 ->
        {{:obj, [{"a", {:int, 1}}, {"b", :null}]}, rng}

      5 ->
        {{:obj, [{"a", {:int, 1}}, {"b", {:str, "two"}}]}, rng}

      6 ->
        {box, rng} = gen_value(:box, depth - 1, rng)
        {{:obj, [{"nested", box}]}, rng}
    end
  end

  defp gen_value({:list, inner}, depth, rng) do
    {roll, rng} = :rand.uniform_s(6, rng)

    case roll do
      1 ->
        {:null, rng}

      2 ->
        gen_value(inner, depth - 1, rng)

      _ ->
        {len, rng} = :rand.uniform_s(4, rng)
        {items, rng} = Enum.map_reduce(1..len, rng, fn _, r -> gen_value(inner, depth - 1, r) end)
        {{:list, items}, rng}
    end
  end

  defp gen_leaf(kind, rng) when kind in [:int, :float, :color, :pos_int, :non_null_int],
    do: gen_value(kind, 1, rng)

  defp gen_leaf(:json, rng), do: {{:int, 1}, rng}
  defp gen_leaf(_, rng), do: {:null, rng}

  defp pick_one(list, rng) do
    {idx, rng} = :rand.uniform_s(length(list), rng)
    {Enum.at(list, idx - 1), rng}
  end
end
