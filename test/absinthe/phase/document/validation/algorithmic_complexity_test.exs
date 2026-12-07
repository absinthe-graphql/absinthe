defmodule Absinthe.Phase.Document.Validation.AlgorithmicComplexityTest do
  # Regression tests for GHSA-qp6v-cp4h-xg9f and CSV-TK. Each phase below used
  # to compare every name, variable, operation or fragment in a document against
  # every other one, or to walk a fragment again for every operation spreading
  # it, so validation time grew with the square of the document size. It should
  # now grow in proportion to the size of the document.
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
  # on n and 4n, where linear (4x) and quadratic (16x) are further apart.
  use Absinthe.Case, async: true

  alias Absinthe.{Phase, Pipeline}

  @n 1_000
  @max_ratio 3

  defp assert_linear(build_document, phases, description, opts \\ []) do
    n = Keyword.get(opts, :n, @n)
    measure = Keyword.get(opts, :measure, :reductions)
    {factor, max_ratio} = scale(measure)
    pipeline = Pipeline.for_document(Absinthe.Fixtures.PetsSchema, jump_phases: false)
    small = build_document.(n)
    large = build_document.(factor * n)

    quadratic =
      for phase <- phases,
          ratio = cost(measure, pipeline, phase, large) / cost(measure, pipeline, phase, small),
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

  defp cost(measure, pipeline, phase, document) do
    {:ok, blueprint, _} = Pipeline.run(document, Pipeline.before(pipeline, phase))
    # Run the phase with the options the pipeline gives it, which some phases need.
    {_, options} = Enum.find(List.flatten(pipeline), {phase, []}, &match?({^phase, _}, &1))

    # Garbage collection is charged as reductions too, and how much of it a run
    # triggers varies, so keep the cheapest of a few runs. A timing also varies
    # with what else is running, so it gets more of them.
    runs = if measure == :time, do: 5, else: 3
    Enum.min(for _ <- 1..runs, do: run_cost(measure, fn -> phase.run(blueprint, options) end))
  end

  defp run_cost(:reductions, fun) do
    {:reductions, before} = Process.info(self(), :reductions)
    fun.()
    {:reductions, after_run} = Process.info(self(), :reductions)
    after_run - before
  end

  defp run_cost(:time, fun) do
    :erlang.garbage_collect()
    {elapsed_us, _} = :timer.tc(fun)
    elapsed_us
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
        Phase.Document.Arguments.VariableTypesMatch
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
        Phase.Document.Validation.FieldsOnCorrectType
      ],
      "n distinct fragments"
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
end
