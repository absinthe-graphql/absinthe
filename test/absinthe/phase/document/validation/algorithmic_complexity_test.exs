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
  use Absinthe.Case, async: true

  alias Absinthe.{Phase, Pipeline}

  @n 1_000
  @max_ratio 3

  defp assert_linear(build_document, phases, description) do
    pipeline = Pipeline.for_document(Absinthe.Fixtures.PetsSchema, jump_phases: false)
    small = build_document.(@n)
    large = build_document.(2 * @n)

    quadratic =
      for phase <- phases,
          ratio = reductions(pipeline, phase, large) / reductions(pipeline, phase, small),
          ratio >= @max_ratio,
          do: "#{inspect(phase)} did #{Float.round(ratio, 1)}x the work"

    assert quadratic == [],
           "Validating #{description}: doubling n from #{@n} to #{2 * @n} should " <>
             "roughly double the work of each phase (quadratic behaviour detected):\n" <>
             Enum.join(quadratic, "\n")
  end

  defp reductions(pipeline, phase, document) do
    {:ok, blueprint, _} = Pipeline.run(document, Pipeline.before(pipeline, phase))

    # Garbage collection is charged as reductions too, and how much of it a run
    # triggers varies, so keep the cheapest of a few runs.
    Enum.min(
      for _ <- 1..3 do
        {:reductions, before} = Process.info(self(), :reductions)
        Pipeline.run(blueprint, [phase])
        {:reductions, after_run} = Process.info(self(), :reductions)
        after_run - before
      end
    )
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
end
