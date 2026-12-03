defmodule Absinthe.Phase.Document.Validation.AlgorithmicComplexityTest do
  # Regression tests for GHSA-qp6v-cp4h-xg9f. Each phase below used to compare
  # every name, variable or operation in a document against every other one, so
  # these documents took seconds to validate. They should now validate in time
  # proportional to the size of the document.
  use Absinthe.Case, async: false

  alias Absinthe.{Phase, Pipeline}

  @budget_ms 2_000

  defp assert_linear(document, phases, description) do
    pipeline = Pipeline.for_document(Absinthe.Fixtures.PetsSchema, jump_phases: false)

    slow =
      for phase <- phases,
          {:ok, blueprint, _} = Pipeline.run(document, Pipeline.before(pipeline, phase)),
          {elapsed_us, _} = :timer.tc(fn -> Pipeline.run(blueprint, [phase]) end),
          elapsed_ms = div(elapsed_us, 1_000),
          elapsed_ms >= @budget_ms,
          do: "#{inspect(phase)} took #{elapsed_ms}ms"

    assert slow == [],
           "Validating #{description} exceeded #{@budget_ms}ms per phase " <>
             "(quadratic behaviour detected):\n" <> Enum.join(slow, "\n")
  end

  test "one operation with many variable definitions" do
    n = 16_000
    defs = Enum.map_join(1..n, ", ", &"$v#{&1}: String")

    assert_linear(
      "query Q(#{defs}) { dog { name } }",
      [
        Phase.Document.Validation.UniqueVariableNames,
        Phase.Document.Validation.NoUnusedVariables
      ],
      "#{n} variable definitions"
    )
  end

  test "many uses of the same undefined variable" do
    n = 8_000
    fields = Enum.map_join(1..n, " ", &"f#{&1}: dog(name: $x) { name }")

    assert_linear(
      "query Q { #{fields} }",
      [Phase.Document.Validation.NoUndefinedVariables],
      "#{n} uses of an undefined variable"
    )
  end

  test "many operations, each using an undefined variable" do
    n = 16_000
    ops = Enum.map_join(1..n, " ", &"query Q#{&1} { dog(name: $x#{&1}) { name } }")

    assert_linear(
      ops,
      [Phase.Document.Validation.NoUndefinedVariables],
      "#{n} operations with undefined variables"
    )
  end

  test "many named operations" do
    n = 16_000
    ops = Enum.map_join(1..n, " ", &"query Q#{&1} { dog { name } }")

    assert_linear(
      ops,
      [Phase.Document.Validation.UniqueOperationNames],
      "#{n} named operations"
    )
  end

  test "many arguments on one field" do
    n = 16_000
    args = Enum.map_join(1..n, ", ", &"a#{&1}: 1")

    assert_linear(
      "{ dog(#{args}) { name } }",
      [Phase.Document.Validation.UniqueArgumentNames],
      "#{n} arguments"
    )
  end

  test "many fields in one input object" do
    n = 16_000
    fields = Enum.map_join(1..n, ", ", &"f#{&1}: 1")

    assert_linear(
      "{ dog(name: {#{fields}}) { name } }",
      [Phase.Document.Validation.UniqueInputFieldNames],
      "#{n} input object fields"
    )
  end

  test "many operations spreading one large fragment" do
    n = 8_000
    fields = Enum.map_join(1..n, " ", &"f#{&1}: name")
    ops = Enum.map_join(1..n, " ", &"query Q#{&1} { dog { ...F } }")

    assert_linear(
      "#{ops} fragment F on Dog { #{fields} }",
      [
        Phase.Document.Uses,
        Phase.Document.Validation.KnownFragmentNames,
        Phase.Document.Validation.NoUndefinedVariables,
        Phase.Document.Validation.NoUnusedFragments,
        Phase.Document.Arguments.VariableTypesMatch,
        Phase.Document.Validation.FieldsOnCorrectType
      ],
      "#{n} operations spreading a #{n}-field fragment"
    )
  end
end
