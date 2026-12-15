defmodule Absinthe.Phase.Document.Validation.AlgorithmicComplexityTest do
  # Regression tests for GHSA-qp6v-cp4h-xg9f and CSV-TK. Each phase below used
  # to compare every name, variable, operation or fragment in a document against
  # every other one, or to walk a fragment again for every operation spreading
  # it, so validation time grew with the square of the document size. It should
  # now grow in proportion to the size of the document.
  #
  # The phases a variable's value goes through used to walk the value again at
  # each use of the variable, and to list the errors of a nested value at each
  # level of it, so their time grew with the size of the value times the number
  # of uses, or with the square of its depth. It should now grow in proportion
  # to the size of the value and the document.
  #
  # Each phase is run on a document of size n and on one of size 2n, counting
  # the reductions (units of work the VM charges to the process) it takes.
  # Doubling the input should roughly double the work of a linear phase and
  # quadruple that of a quadratic one. Reductions are counted per process, so
  # unlike wall time they don't depend on how fast the machine is or what else
  # is running. None of these phases spawn processes, so all of their work is
  # charged to the test process.
  #
  # Some work, such as comparing two large terms, is not charged as reductions.
  # A phase whose quadratic cost lay there is timed instead (`measure: :time`):
  # the ratio of two timings on the same machine still doesn't depend on its
  # speed, but it does vary with what else is running, so a timed phase is run
  # on n and 4n, where linear (4x) and quadratic (16x) are further apart. The
  # module is not async so that no other tests run while a phase is timed.
  use Absinthe.Case, async: false

  alias Absinthe.{Phase, Pipeline}

  @n 1_000
  @max_ratio 3
  @max_idle_wait_ms 5_000

  defmodule VariablesSchema do
    use Absinthe.Schema

    query do
      field :ints, :integer do
        arg :ints, list_of(:integer)
      end

      field :node, :integer do
        arg :node, :node
      end

      field :lists, :integer do
        arg :lists, list_of(list_of(:integer))
      end

      field :picks, :integer do
        arg :picks, list_of(:pick)
      end
    end

    input_object :node do
      field :child, :node
      field :value, :integer
    end

    input_object :pick do
      directive :one_of
      field :a, :integer
      field :b, :integer
    end
  end

  # `build_input` gives a document, or a document and the variables to run it with.
  defp assert_linear(build_input, phases, description, opts \\ []) do
    n = Keyword.get(opts, :n, @n)
    measure = Keyword.get(opts, :measure, :reductions)
    schema = Keyword.get(opts, :schema, Absinthe.Fixtures.PetsSchema)
    {factor, max_ratio} = scale(measure)
    small = input(build_input.(n), schema)
    large = input(build_input.(factor * n), schema)

    quadratic =
      for phase <- phases,
          {small_cost, large_cost} = costs(measure, phase, small, large),
          ratio = large_cost / small_cost,
          ratio >= max_ratio,
          do: "#{inspect(phase)} did #{Float.round(ratio, 1)}x the work"

    assert quadratic == [],
           "Validating #{description}: multiplying n by #{factor}, from #{n} to #{factor * n}, " <>
             "should roughly multiply the work of each phase by #{factor} " <>
             "(quadratic behaviour detected):\n" <>
             Enum.join(quadratic, "\n")
  end

  # How much larger the large document is, and the ratio of the costs at which a
  # phase counts as quadratic.
  defp scale(:reductions), do: {2, @max_ratio}
  defp scale(:time), do: {4, 8}

  defp input({document, variables}, schema) do
    {document, Pipeline.for_document(schema, jump_phases: false, variables: variables)}
  end

  defp input(document, schema), do: input({document, %{}}, schema)

  # The phases from the one that reads the variables' values up to `last`, as the
  # pipeline under test has them.
  defp variable_phases(last) do
    VariablesSchema
    |> Pipeline.for_document()
    |> Pipeline.from(Phase.Document.Variables)
    |> Pipeline.upto(last)
    |> Enum.map(fn
      {phase, _options} -> phase
      phase -> phase
    end)
  end

  defp costs(measure, phase, small, large) do
    [{small, small_options}, {large, large_options}] =
      for {document, pipeline} <- [small, large] do
        {:ok, blueprint, _} = Pipeline.run(document, Pipeline.before(pipeline, phase))

        # Run the phase with the options the pipeline gives it, which some phases need.
        {_, options} = Enum.find(List.flatten(pipeline), {phase, []}, &match?({^phase, _}, &1))
        {blueprint, options}
      end

    # Garbage collection is charged as reductions too, and how much of it a run
    # triggers varies, so keep the cheapest of a few runs. A timing also varies
    # with what else the machine is doing, so it gets many more of them, taking
    # turns between the two documents so that a slow spell slows both.
    runs = if measure == :time, do: 15, else: 3
    deadline = System.monotonic_time(:millisecond) + @max_idle_wait_ms

    {small_costs, large_costs} =
      Enum.unzip(
        for _ <- 1..runs do
          {run_cost(measure, phase, small, small_options, deadline),
           run_cost(measure, phase, large, large_options, deadline)}
        end
      )

    {Enum.min(small_costs), Enum.min(large_costs)}
  end

  defp run_cost(:reductions, phase, blueprint, options, _deadline) do
    {:reductions, before} = Process.info(self(), :reductions)
    phase.run(blueprint, options)
    {:reductions, after_run} = Process.info(self(), :reductions)
    after_run - before
  end

  # Each garbage collection scans the whole stack, which a deeply nested document
  # makes deep, so on some OTP versions the time spent collecting grows faster
  # than the document. Time the phase in a process whose heaps are large enough
  # that it never collects, so only the phase's own work is timed. The blueprint's
  # names are sub-binaries of the document, which count towards the binary heap.
  defp run_cost(:time, phase, blueprint, options, deadline) do
    await_idle(deadline)
    heap = 4 * :erts_debug.flat_size(blueprint)

    {pid, ref} =
      :erlang.spawn_opt(
        fn -> exit({:elapsed, elem(:timer.tc(phase, :run, [blueprint, options]), 0)}) end,
        [:monitor, min_heap_size: heap, min_bin_vheap_size: heap]
      )

    receive do
      {:DOWN, ^ref, :process, ^pid, {:elapsed, elapsed_us}} -> elapsed_us
      {:DOWN, ^ref, :process, ^pid, reason} -> exit(reason)
    end
  end

  # Tests that redefine modules leave old code for the VM to purge, and purging
  # makes it check every process, the timing process and its large heap included.
  # Wait until nothing but this process is running, up to the deadline.
  defp await_idle(deadline) do
    if :erlang.statistics(:total_active_tasks_all) > 1 and
         System.monotonic_time(:millisecond) < deadline do
      Process.sleep(1)
      await_idle(deadline)
    end
  end

  test "one operation with many variable definitions" do
    assert_linear(
      fn n -> "query Q(#{Enum.map_join(1..n, ", ", &"$v#{&1}: String")}) { dog { name } }" end,
      [
        Phase.Document.Validation.UniqueVariableNames,
        Phase.Document.Validation.NoUnusedVariables
      ],
      "n variable definitions"
    )
  end

  test "many uses of the same undefined variable" do
    assert_linear(
      fn n -> "query Q { #{Enum.map_join(1..n, " ", &"f#{&1}: dog(name: $x) { name }")} }" end,
      [Phase.Document.Validation.NoUndefinedVariables],
      "n uses of an undefined variable"
    )
  end

  test "many operations, each using an undefined variable" do
    assert_linear(
      fn n -> Enum.map_join(1..n, " ", &"query Q#{&1} { dog(name: $x#{&1}) { name } }") end,
      [Phase.Document.Validation.NoUndefinedVariables],
      "n operations with undefined variables"
    )
  end

  test "many named operations" do
    assert_linear(
      fn n -> Enum.map_join(1..n, " ", &"query Q#{&1} { dog { name } }") end,
      [Phase.Document.Validation.UniqueOperationNames],
      "n named operations"
    )
  end

  test "many arguments on one field" do
    assert_linear(
      fn n -> "{ dog(#{Enum.map_join(1..n, ", ", &"a#{&1}: 1")}) { name } }" end,
      [Phase.Document.Validation.UniqueArgumentNames],
      "n arguments"
    )
  end

  test "many fields in one input object" do
    assert_linear(
      fn n -> "{ dog(name: {#{Enum.map_join(1..n, ", ", &"f#{&1}: 1")}}) { name } }" end,
      [Phase.Document.Validation.UniqueInputFieldNames],
      "n input object fields"
    )
  end

  test "a fragment using a variable many times, among many operations" do
    assert_linear(
      fn n ->
        ops = Enum.map_join(1..n, " ", &"query Q#{&1} { dog { name } }")
        fields = Enum.map_join(1..n, " ", &"f#{&1}: name(surname: $x)")
        "query Q0($x: Boolean) { dog { ...F } } #{ops} fragment F on Dog { #{fields} }"
      end,
      [Phase.Document.Validation.NoUndefinedVariables],
      "a fragment with n variable uses, among n operations"
    )
  end

  test "many operations spreading one large fragment" do
    assert_linear(
      fn n ->
        ops = Enum.map_join(1..n, " ", &"query Q#{&1} { dog { ...F } }")
        fields = Enum.map_join(1..n, " ", &"f#{&1}: name")
        "#{ops} fragment F on Dog { #{fields} }"
      end,
      [
        Phase.Document.Uses,
        Phase.Document.Validation.NoUndefinedVariables,
        Phase.Document.Arguments.VariableTypesMatch,
        Phase.Document.Validation.OverlappingFieldsCanBeMerged
      ],
      "n operations spreading an n-field fragment"
    )
  end

  test "many distinct fragments" do
    assert_linear(
      fn n ->
        spreads = Enum.map_join(1..n, " ", &"...F#{&1}")
        fragments = Enum.map_join(1..n, " ", &"fragment F#{&1} on Dog { name }")
        "query Q { dog { #{spreads} } } #{fragments}"
      end,
      [
        Phase.Document.Uses,
        Phase.Document.Validation.KnownFragmentNames,
        Phase.Document.Validation.UniqueFragmentNames,
        Phase.Document.Validation.NoUnusedFragments,
        Phase.Document.Arguments.VariableTypesMatch,
        Phase.Document.Validation.FieldsOnCorrectType,
        Phase.Document.Validation.OverlappingFieldsCanBeMerged
      ],
      "n distinct fragments"
    )
  end

  test "many fields under the same response key" do
    assert_linear(
      fn n -> "{ #{String.duplicate("dog { name } ", n)} }" end,
      [Phase.Document.Validation.OverlappingFieldsCanBeMerged],
      "n fields with the same response key"
    )
  end

  test "many operations selecting a field a fragment selects many times" do
    assert_linear(
      fn n ->
        ops = Enum.map_join(1..n, " ", &"query Q#{&1} { dog { name ...F } }")
        "#{ops} fragment F on Dog { #{String.duplicate("name ", n)} }"
      end,
      [Phase.Document.Validation.OverlappingFieldsCanBeMerged],
      "n operations sharing a response key with an n-field fragment"
    )
  end

  test "many operations merging a field with a large field of a fragment" do
    assert_linear(
      fn n ->
        ops = Enum.map_join(1..n, " ", &"query Q#{&1} { dog { name } ...F }")
        fields = Enum.map_join(1..n, " ", &"f#{&1}: name")
        "#{ops} fragment F on RootQueryType { dog { #{fields} } }"
      end,
      [Phase.Document.Validation.OverlappingFieldsCanBeMerged],
      "n operations merging a field with an n-field fragment field"
    )
  end

  test "many operations merging a field with the fields of two large fragments" do
    assert_linear(
      fn n ->
        ops = Enum.map_join(1..n, " ", &"query Q#{&1} { dog { name } ...F ...G }")
        f = Enum.map_join(1..n, " ", &"f#{&1}: name")
        g = Enum.map_join(1..n, " ", &"g#{&1}: name")

        "#{ops} fragment F on RootQueryType { dog { #{f} } } fragment G on RootQueryType { dog { #{g} } }"
      end,
      [Phase.Document.Validation.OverlappingFieldsCanBeMerged],
      "n operations merging a field with two n-field fragment fields"
    )
  end

  test "many operations merging fields that spread different large fragments" do
    assert_linear(
      fn n ->
        ops = Enum.map_join(1..n, " ", &"query Q#{&1} { dog { ...F } dog { name ...G } }")
        f = Enum.map_join(1..n, " ", &"f#{&1}: name")
        g = Enum.map_join(1..n, " ", &"g#{&1}: name")
        "#{ops} fragment F on Dog { #{f} } fragment G on Dog { #{g} }"
      end,
      [Phase.Document.Validation.OverlappingFieldsCanBeMerged],
      "n operations merging two fields spreading different n-field fragments"
    )
  end

  test "many operations merging a field a fragment selects many times" do
    assert_linear(
      fn n ->
        ops = Enum.map_join(1..n, " ", &"query Q#{&1} { dog { name } ...F }")
        "#{ops} fragment F on RootQueryType { #{String.duplicate("dog { name } ", n)} }"
      end,
      [Phase.Document.Validation.OverlappingFieldsCanBeMerged],
      "n operations merging a field an n-times repeated fragment field"
    )
  end

  test "a deeply nested list value" do
    assert_linear(
      fn n ->
        value = String.duplicate("[", n) <> String.duplicate("]", n)
        "{ complicatedArgs { stringListArgField(stringListArg: #{value}) } }"
      end,
      [Phase.Document.Validation.Result],
      "a list value nested n deep"
    )
  end

  test "a long chain of fragment spreads" do
    assert_linear(
      fn n ->
        chain = Enum.map_join(1..n, " ", &"fragment F#{&1} on Dog { ...F#{&1 + 1} }")
        "{ dog { ...F1 } } #{chain} fragment F#{n + 1} on Dog { name }"
      end,
      [Phase.Document.Validation.NoFragmentCycles],
      "a chain of n fragment spreads"
    )
  end

  test "one fragment spread many times" do
    assert_linear(
      fn n ->
        spreads = String.duplicate("...G ", n)
        "{ dog { ...F } } fragment F on Dog { #{spreads} } fragment G on Dog { name }"
      end,
      [Phase.Document.Validation.NoFragmentCycles],
      "n spreads of one fragment",
      n: 4_000
    )
  end

  test "many fragments in a cycle through one fragment" do
    assert_linear(
      fn n ->
        hub = Enum.map_join(1..n, " ", &"...L#{&1}")
        leaves = Enum.map_join(1..n, " ", &"fragment L#{&1} on Dog { ...H }")
        "{ dog { ...H } } fragment H on Dog { #{hub} } #{leaves}"
      end,
      [Phase.Document.Validation.NoFragmentCycles],
      "n fragments in a cycle through one fragment"
    )
  end

  test "one directive repeated many times" do
    assert_linear(
      fn n -> "{ dog { name #{String.duplicate("@skip(if: false) ", n)} } }" end,
      [Phase.Document.Validation.RepeatableDirectives],
      "n repeats of one directive"
    )
  end

  test "deeply nested selections of an unknown field" do
    assert_linear(
      fn n -> "{ dog { #{String.duplicate("x { ", n)}x#{String.duplicate(" }", n)} } }" end,
      [Phase.Schema],
      "selections nested n deep",
      n: 8_000,
      measure: :time
    )
  end

  test "one very long unknown field name" do
    assert_linear(
      fn n -> "{ dog { #{String.duplicate("x", n)} } }" end,
      [Phase.Document.Validation.FieldsOnCorrectType],
      "an unknown field name of n characters",
      n: 64_000
    )
  end

  test "a variable's value used many times" do
    assert_linear(
      fn n ->
        uses = Enum.map_join(1..n, " ", &"f#{&1}: ints(ints: $v)")
        {"query Q($v: [Int]) { #{uses} }", %{"v" => Enum.to_list(1..n)}}
      end,
      variable_phases(Phase.Document.Arguments.Data),
      "a list of n integers in a variable used n times",
      schema: VariablesSchema,
      n: 100
    )
  end

  test "a variable's default value used many times" do
    assert_linear(
      fn n ->
        uses = Enum.map_join(1..n, " ", &"f#{&1}: ints(ints: $v)")
        "query Q($v: [Int] = [#{Enum.join(1..n, ", ")}]) { #{uses} }"
      end,
      variable_phases(Phase.Document.Arguments.Data),
      "a default value of n integers used n times",
      schema: VariablesSchema,
      n: 100
    )
  end

  test "an invalid default value used many times as a list item" do
    assert_linear(
      fn n ->
        uses = Enum.map_join(1..n, " ", &"f#{&1}: lists(lists: [$v])")
        "query Q($v: [Int] = [#{Enum.join(1..n, ", ")}, x]) { #{uses} }"
      end,
      # The phase that shows the value of an invalid list item
      [Phase.Document.Validation.ArgumentsOfCorrectType],
      "an invalid default value of n integers used n times as a list item",
      schema: VariablesSchema,
      n: 1_000
    )
  end

  test "a variable value with many @oneOf errors used many times" do
    assert_linear(
      fn n ->
        uses = Enum.map_join(1..n, " ", &"f#{&1}: picks(picks: $v)")
        picks = List.duplicate(%{"a" => 1, "b" => 2}, n)
        {"query Q($v: [Pick]) { #{uses} }", %{"v" => picks}}
      end,
      variable_phases(Phase.Document.Validation.Result),
      "n input objects given two fields of a @oneOf type in a variable used n times",
      schema: VariablesSchema,
      n: 100
    )
  end

  test "a deeply nested invalid variable value" do
    assert_linear(
      fn n ->
        value = Enum.reduce(1..n, %{"value" => "x"}, fn _, child -> %{"child" => child} end)
        {"query Q($v: Node) { node(node: $v) }", %{"v" => value}}
      end,
      variable_phases(Phase.Document.Validation.Result),
      "a variable value nested n deep",
      schema: VariablesSchema,
      n: 300
    )
  end

  test "a deeply nested invalid literal value" do
    build = fn n ->
      value =
        String.duplicate("{child: ", n) <> ~s({value: "x"}) <> String.duplicate("}", n)

      "{ node(node: #{value}) }"
    end

    assert_linear(
      build,
      [Phase.Document.Validation.ArgumentsOfCorrectType],
      "a literal value nested n deep",
      schema: VariablesSchema,
      n: 300
    )

    {:ok, %{errors: [%{message: msg}]}} = Absinthe.run(build.(500), VariablesSchema)
    assert length(String.split(msg, "\n")) == 21
    assert byte_size(msg) < 6_000
  end
end
