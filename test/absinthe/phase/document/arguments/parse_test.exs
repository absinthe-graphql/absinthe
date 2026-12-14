defmodule Absinthe.Phase.Document.Arguments.ParseTest do
  use Absinthe.Case, async: true

  alias Absinthe.{Blueprint, Phase, Pipeline}

  defmodule Schema do
    use Absinthe.Schema

    query do
      field :echo, :integer do
        arg :n, :integer
      end
    end
  end

  test "keeps variables with the same name apart by definition_location" do
    pre_pipeline =
      Schema
      |> Pipeline.for_document(jump_phases: false)
      |> Pipeline.before(Phase.Document.Arguments.Parse)

    {:ok, doc, _} = Pipeline.run("query Q { a: echo(n: 1) b: echo(n: 2) }", pre_pipeline)

    int_type = Absinthe.Schema.lookup_type(Schema, :integer)
    loc_a = %Blueprint.SourceLocation{line: 1, column: 1}
    loc_b = %Blueprint.SourceLocation{line: 2, column: 1}

    doc =
      Blueprint.prewalk(doc, fn
        %Blueprint.Input.Argument{name: "n", input_value: %{data: 1} = val} = arg ->
          %{
            arg
            | input_value: %{
                val
                | data: nil,
                  schema_node: int_type,
                  normalized: %Blueprint.Input.Coerced{
                    name: "v",
                    raw: 10,
                    definition_location: loc_a
                  }
              }
          }

        %Blueprint.Input.Argument{name: "n", input_value: %{data: 2} = val} = arg ->
          %{
            arg
            | input_value: %{
                val
                | data: nil,
                  schema_node: int_type,
                  normalized: %Blueprint.Input.Coerced{
                    name: "v",
                    raw: 20,
                    definition_location: loc_b
                  }
              }
          }

        %Blueprint.Input.Argument{name: "n"} = arg ->
          %{
            arg
            | input_value: %{
                arg.input_value
                | schema_node: int_type,
                  normalized: %Blueprint.Input.Coerced{
                    name: "v",
                    raw: if(arg.input_value.normalized.value == 1, do: 10, else: 20),
                    definition_location:
                      if(arg.input_value.normalized.value == 1, do: loc_a, else: loc_b)
                  }
              }
          }

        node ->
          node
      end)

    {:ok, result} = Phase.Document.Arguments.Parse.run(doc)
    [op] = result.operations
    [field_a, field_b] = op.selections
    [arg_a] = field_a.arguments
    [arg_b] = field_b.arguments

    assert arg_a.input_value.data == 10
    assert arg_b.input_value.data == 20
  end
end
