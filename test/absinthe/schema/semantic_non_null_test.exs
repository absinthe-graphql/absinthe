defmodule Absinthe.Schema.SemanticNonNullTest do
  use ExUnit.Case, async: true

  defmodule MacroSchema do
    use Absinthe.Schema

    query do
      field :email, :string do
        directive :semantic_non_null
      end

      field :tags, list_of(:string) do
        directive :semantic_non_null, levels: [0, 1]
      end

      field :nickname, :string
    end
  end

  defmodule SdlSchema do
    use Absinthe.Schema

    import_sdl """
    type Query {
      email: String @semanticNonNull
      tags: [String] @semanticNonNull(levels: [1])
    }
    """
  end

  defmodule CustomPrototype do
    use Absinthe.Schema.Prototype

    directive :feature do
      on [:field_definition]
    end
  end

  defmodule CustomPrototypeSchema do
    use Absinthe.Schema

    @prototype_schema CustomPrototype

    query do
      field :email, :string do
        directive :semantic_non_null
      end
    end
  end

  defmodule PrototypeWithOwnDirective do
    use Absinthe.Schema.Prototype

    directive :semantic_non_null do
      arg :levels, list_of(:integer), default_value: [0]
      on [:field_definition]
    end
  end

  defmodule PrototypeWithOwnDirectiveSchema do
    use Absinthe.Schema

    @prototype_schema PrototypeWithOwnDirective

    query do
      field :email, :string do
        directive :semantic_non_null
      end
    end
  end

  defmodule PrototypeOverridingPipeline do
    use Absinthe.Schema.Prototype

    def pipeline(pipeline) do
      pipeline
      |> Absinthe.Pipeline.without(Absinthe.Phase.Schema.Validation.QueryTypeMustBeObject)
      |> Absinthe.Pipeline.without(Absinthe.Phase.Schema.ImportPrototypeDirectives)
      |> Absinthe.Pipeline.without(Absinthe.Phase.Schema.DirectiveImports)
    end
  end

  defmodule PrototypeOverridingPipelineSchema do
    use Absinthe.Schema

    @prototype_schema PrototypeOverridingPipeline

    query do
      field :email, :string do
        directive :semantic_non_null
      end
    end
  end

  defmodule SchemaDeclaringDirective do
    use Absinthe.Schema

    directive :semantic_non_null do
      arg :levels, list_of(:integer), default_value: [0]
      on [:field_definition]
    end

    query do
      field :email, :string do
        directive :semantic_non_null
      end
    end
  end

  defmodule SchemaWithoutDirective do
    use Absinthe.Schema

    query do
      field :email, :string
    end
  end

  @definition """
  "Indicates that a position is semantically non-null: it is only null if there is a matching error in the `errors` array."
  directive @semanticNonNull(
    "The list levels that are semantically non-null. 0 is the field itself, 1 is the items of a list, and so on."
    levels: [Int!]! = [0]
  ) on FIELD_DEFINITION
  """

  @directives_query """
  {
    __schema {
      directives {
        name
        locations
        isRepeatable
        args {
          name
          defaultValue
          type { kind ofType { kind ofType { kind ofType { name } } } }
        }
      }
    }
  }
  """

  test "a macro schema applying the directive renders its definition and usages in SDL" do
    assert Absinthe.Schema.to_sdl(MacroSchema) == """
           schema {
             query: RootQueryType
           }

           #{@definition}
           type RootQueryType {
             email: String @semanticNonNull
             tags: [String] @semanticNonNull(levels: [0, 1])
             nickname: String
           }
           """
  end

  test "an SDL schema applying the directive renders its definition and usages in SDL" do
    assert Absinthe.Schema.to_sdl(SdlSchema) == """
           schema {
             query: Query
           }

           #{@definition}
           type Query {
             email: String @semanticNonNull
             tags: [String] @semanticNonNull(levels: [1])
           }
           """
  end

  test "a schema with a custom prototype can apply the directive" do
    assert Absinthe.Schema.to_sdl(CustomPrototypeSchema) == """
           schema {
             query: RootQueryType
           }

           #{@definition}
           type RootQueryType {
             email: String @semanticNonNull
           }
           """
  end

  test "a prototype that overrides pipeline/1 without calling super still provides the directive" do
    assert Absinthe.Schema.to_sdl(PrototypeOverridingPipelineSchema) == """
           schema {
             query: RootQueryType
           }

           #{@definition}
           type RootQueryType {
             email: String @semanticNonNull
           }
           """
  end

  test "a prototype that defines its own directive keeps it instead of the built-in" do
    assert {:ok, %{data: %{"__schema" => %{"directives" => directives}}}} =
             Absinthe.run(@directives_query, PrototypeWithOwnDirectiveSchema)

    assert [%{"args" => [%{"type" => %{"kind" => "LIST"}}]}] =
             Enum.filter(directives, &(&1["name"] == "semanticNonNull"))

    refute Absinthe.Schema.to_sdl(PrototypeWithOwnDirectiveSchema) =~ "directive @semanticNonNull"
  end

  test "a schema that declares the directive itself renders only its own definition" do
    assert Absinthe.Schema.to_sdl(SchemaDeclaringDirective) == """
           schema {
             query: RootQueryType
           }

           directive @semanticNonNull(levels: [Int] = [0]) on FIELD_DEFINITION

           type RootQueryType {
             email: String @semanticNonNull
           }
           """

    assert {:ok, %{data: %{"__schema" => %{"directives" => directives}}}} =
             Absinthe.run(@directives_query, SchemaDeclaringDirective)

    assert [%{"args" => [%{"type" => %{"kind" => "LIST"}}]}] =
             Enum.filter(directives, &(&1["name"] == "semanticNonNull"))
  end

  test "a schema that does not apply the directive leaves it out of SDL" do
    refute Absinthe.Schema.to_sdl(SchemaWithoutDirective) =~ "semanticNonNull"
  end

  test "a schema applying the directive exposes it through introspection" do
    assert {:ok, %{data: %{"__schema" => %{"directives" => directives}}}} =
             Absinthe.run(@directives_query, MacroSchema)

    assert %{
             "locations" => ["FIELD_DEFINITION"],
             "isRepeatable" => false,
             "args" => [
               %{
                 "name" => "levels",
                 "defaultValue" => "[0]",
                 "type" => %{
                   "kind" => "NON_NULL",
                   "ofType" => %{
                     "kind" => "LIST",
                     "ofType" => %{"kind" => "NON_NULL", "ofType" => %{"name" => "Int"}}
                   }
                 }
               }
             ]
           } = Enum.find(directives, &(&1["name"] == "semanticNonNull"))
  end

  test "a schema that does not apply the directive leaves it out of introspection" do
    assert {:ok, %{data: %{"__schema" => %{"directives" => directives}}}} =
             Absinthe.run(@directives_query, SchemaWithoutDirective)

    refute Enum.any?(directives, &(&1["name"] == "semanticNonNull"))
  end
end
