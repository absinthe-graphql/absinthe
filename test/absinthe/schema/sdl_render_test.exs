defmodule Absinthe.Schema.SdlRenderTest do
  use ExUnit.Case, async: true

  defmodule SdlTestSchema do
    use Absinthe.Schema

    alias Absinthe.Blueprint.Schema

    @sdl """
    "Schema description"
    schema {
      query: Query
    }

    directive @foo(name: String!) repeatable on OBJECT | SCALAR

    interface Animal {
      legCount: Int!
    }

    \"""
    A submitted post
    Multiline description
    \"""
    type Post {
      old: String @deprecated(reason: \"""
        It's old
        Really old
      \""")

      sweet: SweetScalar

      "Something"
      title: String!
    }

    input ComplexInput {
      foo: String
    }

    scalar SweetScalar

    type Query {
      echo(
        category: Category!

        "The number of times"
        times: Int = 10
      ): [Category!]!
      posts: Post
      search(limit: Int, sort: SorterInput!): [SearchResult]
      defaultBooleanArg(boolean: Boolean = false): String
      defaultInputArg(input: ComplexInput = {foo: "bar"}): String
      defaultListArg(things: [String] = ["ThisThing"]): [String]
      defaultEnumArg(category: Category = NEWS): Category
      defaultNullStringArg(name: String = null): String
      animal: Animal
    }

    type Dog implements Pet & Animal {
      legCount: Int!
      name: String!
    }

    "Simple description"
    enum Category {
      "Just the facts"
      NEWS

      \"""
      What some rando thinks

      Take with a grain of salt
      \"""
      OPINION

      CLASSIFIED
    }

    interface Pet implements Animal {
      name: String!
      legCount: Int!
    }

    "One or the other"
    union SearchResult = Post | User

    "Sort this thing"
    input SorterInput {
      "By this field"
      field: String!
    }

    type User {
      name: String!
    }
    """
    import_sdl @sdl
    def sdl, do: @sdl

    def hydrate(%Schema.InterfaceTypeDefinition{identifier: :animal}, _) do
      {:resolve_type, &__MODULE__.resolve_type/1}
    end

    def hydrate(%{identifier: :pet}, _) do
      {:resolve_type, &__MODULE__.resolve_type/1}
    end

    def hydrate(_node, _ancestors), do: []

    def resolve_type(_), do: false
  end

  test "Render SDL from blueprint defined with SDL" do
    assert Absinthe.Schema.to_sdl(SdlTestSchema) ==
             SdlTestSchema.sdl()
  end

  describe "Render SDL" do
    test "for a type" do
      assert_rendered("""
      type Person implements Entity {
        name: String!
        baz: Int
      }
      """)
    end

    test "for an interface" do
      assert_rendered("""
      interface Entity implements Node {
        name: String!
      }
      """)
    end

    test "for an input" do
      assert_rendered("""
      "Description for Profile"
      input Profile {
        "Description for name"
        name: String!
      }
      """)
    end

    test "for a union with types" do
      assert_rendered("""
      union Foo = Bar | Baz
      """)
    end

    test "for a union without types" do
      assert_rendered("""
      union Foo
      """)
    end

    test "for a scalar" do
      assert_rendered("""
      scalar MyGreatScalar
      """)
    end

    test "for a directive" do
      assert_rendered("""
      directive @foo(name: String!) on OBJECT | SCALAR
      """)
    end

    test "for a schema declaration" do
      assert_rendered("""
      schema {
        query: Query
      }
      """)
    end

    test "for a type with directive input object" do
      assert_rendered("""
      type TypeWithDirective {
        some: String @additionalInfo(input: {enabled: true})
      }
      """)
    end

    test "for a string containing slashes" do
      assert_rendered("""
      schema @link(url: "https://specs.apollo.dev/federation/v2.0") {
        query: Query
      }
      """)
    end

    test "for a block string description containing triple quotes" do
      assert_rendered("""
      type T {
        \"\"\"
        a \\\"\"\" b
        c
        \"\"\"
        n: Int
      }
      """)
    end
  end

  defp assert_rendered(sdl) do
    rendered_sdl =
      with {:ok, %{input: doc}} <- Absinthe.Phase.Parse.run(sdl),
           %Absinthe.Language.Document{definitions: [node]} <- doc,
           blueprint = Absinthe.Blueprint.Draft.convert(node, doc) do
        Inspect.inspect(blueprint, %Inspect.Opts{pretty: true})
      end

    assert sdl == rendered_sdl
  end

  defmodule SchemaPrototypeTest do
    use Absinthe.Schema.Prototype

    input_object :info do
      field :enabled, :boolean
    end

    directive :additional_info do
      arg :input, :info
      on [:field_definition]
    end
  end

  defmodule MacroTestSchema do
    use Absinthe.Schema
    @prototype_schema SchemaPrototypeTest

    query do
      description "Escaped\t\"descrição/description\""

      field :echo, :string do
        arg :times, :integer, default_value: 10, description: "The number of times"
        arg :time_interval, :integer
      end

      field :search, :search_result

      field :documented_field, :string do
        directive :additional_info, input: %{enabled: true}
      end
    end

    directive :foo do
      arg :baz, :string
      on :field
    end

    directive :my_custom do
      on :input_object
    end

    enum :order_status do
      value :delivered
      value :processing
      value :picking
    end

    enum :status, values: [:one, :two, :three]

    object :order do
      field :id, :id
      field :name, :string
      field :status, :order_status
      field :other_status, :status
      import_fields :imported_fields
    end

    object :category do
      field :name, :string
    end

    object :imported_fields do
      field :imported, non_null(:boolean)
    end

    union :search_result do
      types [:order, :category]
    end
  end

  test "Render SDL from blueprint defined with macros" do
    assert Absinthe.Schema.to_sdl(MacroTestSchema) ==
             """
             schema {
               query: RootQueryType
             }

             directive @myCustom on INPUT_OBJECT

             directive @foo(baz: String) on FIELD

             directive @additionalInfo(input: Info) on FIELD_DEFINITION

             \"Escaped\\t\\\"descrição/description\\\"\"
             type RootQueryType {
               echo(
                 \"The number of times\"
                 times: Int = 10

                 timeInterval: Int
               ): String
               search: SearchResult
               documentedField: String @additionalInfo(input: {enabled: true})
             }

             enum OrderStatus {
               DELIVERED
               PROCESSING
               PICKING
             }

             enum Status {
               ONE
               TWO
               THREE
             }

             type Order {
               imported: Boolean!
               id: ID
               name: String
               status: OrderStatus
               otherStatus: Status
             }

             type Category {
               name: String
             }

             union SearchResult = Order | Category

             input Info {
               enabled: Boolean
             }
             """
  end

  defmodule PrototypeTypes do
    use Absinthe.Schema.Notation

    enum :level do
      value :low
      value :high
    end
  end

  defmodule PrototypeWithDirectives do
    use Absinthe.Schema.Prototype

    import_types PrototypeTypes

    input_object :scope do
      field :level, :level
    end

    extend input_object(:scope) do
      field :team, :string
    end

    directive :semantic_non_null do
      arg :levels, list_of(:integer), default_value: [0]
      on [:field_definition]
    end

    directive :access do
      arg :scope, :scope
      on [:field_definition]
    end

    directive :unused do
      on [:object]
    end

    def hydrate(%Absinthe.Blueprint.Schema.InputObjectTypeDefinition{identifier: :scope}, _),
      do: {:description, "Who can see the field"}

    def hydrate(_node, _ancestors), do: []
  end

  defmodule PrototypeDirectivesSchema do
    use Absinthe.Schema
    @prototype_schema PrototypeWithDirectives

    query do
      field :order, :string do
        directive :semantic_non_null
      end

      field :report, :string do
        directive :access
      end
    end
  end

  test "Render SDL with the prototype's directives and the types their arguments use" do
    assert Absinthe.Schema.to_sdl(PrototypeDirectivesSchema) ==
             """
             schema {
               query: RootQueryType
             }

             directive @unused on OBJECT

             directive @access(scope: Scope) on FIELD_DEFINITION

             directive @semanticNonNull(levels: [Int] = [0]) on FIELD_DEFINITION

             type RootQueryType {
               order: String @semanticNonNull
               report: String @access
             }

             "Who can see the field"
             input Scope {
               level: Level
               team: String
             }

             enum Level {
               LOW
               HIGH
             }
             """
  end

  defmodule SchemaDefiningPrototypeType do
    use Absinthe.Schema
    @prototype_schema PrototypeWithDirectives

    import_types PrototypeTypes

    query do
      field :order, :string do
        directive :semantic_non_null
      end

      field :report, :string do
        directive :access
      end
    end
  end

  test "Render SDL with a prototype's type the schema also defines but does not use" do
    assert Absinthe.Schema.to_sdl(SchemaDefiningPrototypeType) ==
             Absinthe.Schema.to_sdl(PrototypeDirectivesSchema)
  end

  defmodule SchemaNamingLikePrototype do
    use Absinthe.Schema
    @prototype_schema PrototypeWithDirectives

    directive :marker, name: "unused" do
      on [:field_definition]
    end

    enum :rank, name: "Level" do
      value :gold
      value :silver
    end

    query do
      field :rank, :rank do
        directive :access
      end
    end
  end

  test "Render SDL with the schema's own definitions when prototype ones have the same name" do
    assert Absinthe.Schema.to_sdl(SchemaNamingLikePrototype) ==
             """
             schema {
               query: RootQueryType
             }

             directive @unused on FIELD_DEFINITION

             directive @access(scope: Scope) on FIELD_DEFINITION

             directive @semanticNonNull(levels: [Int] = [0]) on FIELD_DEFINITION

             enum Level {
               GOLD
               SILVER
             }

             type RootQueryType {
               rank: Level @access
             }

             "Who can see the field"
             input Scope {
               level: Level
               team: String
             }
             """
  end

  defmodule SchemaDeclaringPrototypeDirective do
    use Absinthe.Schema
    @prototype_schema PrototypeWithDirectives

    directive :semantic_non_null do
      arg :levels, list_of(:integer)
      on [:field_definition]
    end

    query do
      field :order, :string do
        directive :semantic_non_null
      end
    end
  end

  test "Render SDL with the schema's own version of a directive its prototype also defines" do
    assert Absinthe.Schema.to_sdl(SchemaDeclaringPrototypeDirective) ==
             """
             schema {
               query: RootQueryType
             }

             directive @semanticNonNull(levels: [Int]) on FIELD_DEFINITION

             directive @unused on OBJECT

             directive @access(scope: Scope) on FIELD_DEFINITION

             type RootQueryType {
               order: String @semanticNonNull
             }

             "Who can see the field"
             input Scope {
               level: Level
               team: String
             }

             enum Level {
               LOW
               HIGH
             }
             """
  end

  defmodule SdlPrototype do
    use Absinthe.Schema.Prototype

    import_sdl """
    directive @access(scope: Scope) on FIELD_DEFINITION

    input Scope {
      level: Level
    }

    enum Level {
      LOW
      HIGH
    }
    """
  end

  defmodule SdlPrototypeSchema do
    use Absinthe.Schema
    @prototype_schema SdlPrototype

    query do
      field :report, :string do
        directive :access
      end
    end
  end

  test "Render SDL with the directives of a prototype defined with SDL" do
    assert Absinthe.Schema.to_sdl(SdlPrototypeSchema) ==
             """
             schema {
               query: RootQueryType
             }

             directive @access(scope: Scope) on FIELD_DEFINITION

             type RootQueryType {
               report: String @access
             }

             input Scope {
               level: Level
             }

             enum Level {
               LOW
               HIGH
             }
             """
  end

  test "Render a schema blueprint without its prototype's definitions, as absinthe_federation expects" do
    pipeline =
      PrototypeDirectivesSchema
      |> Absinthe.Pipeline.for_schema(prototype_schema: PrototypeWithDirectives)
      |> Absinthe.Pipeline.upto({Absinthe.Phase.Schema.Validation.Result, pass: :final})

    {:ok, blueprint, _} =
      Absinthe.Pipeline.run(PrototypeDirectivesSchema.__absinthe_blueprint__(), pipeline)

    sdl = inspect(blueprint, pretty: true)

    assert sdl =~ "report: String @access"
    refute sdl =~ "directive @access"
  end

  defmodule DirectiveArgumentOrderSchema do
    use Absinthe.Schema

    directive :tagged do
      arg :zulu, :string
      arg :alpha, :integer
      on [:field]
    end

    query do
      field :order, :string
    end
  end

  test "Render SDL with directive arguments in the order they are declared" do
    assert Absinthe.Schema.to_sdl(DirectiveArgumentOrderSchema) =~
             "directive @tagged(zulu: String, alpha: Int) on FIELD"
  end

  defmodule MacroDefaultValueTestSchema do
    use Absinthe.Schema

    query do
      field :search, :string do
        arg :enabled, :boolean, default_value: true
        arg :term, :string, default_value: "all"
        arg :size, :size, default_value: "LG"
      end

      field :filtered, :string do
        arg :sorts, list_of(:sort), default_value: [:asc]
        arg :filter, :filter, default_value: %{max_results: 5, size: "SM"}
      end
    end

    enum :size do
      value :small, as: "SM"
      value :large, as: "LG"
    end

    enum :sort do
      value :asc
      value :desc
    end

    input_object :filter do
      field :max_results, non_null(:integer), default_value: 10
      field :size, :size
    end
  end

  test "Render SDL with default values defined with macros" do
    assert Absinthe.Schema.to_sdl(MacroDefaultValueTestSchema) ==
             """
             schema {
               query: RootQueryType
             }

             type RootQueryType {
               search(enabled: Boolean = true, term: String = "all", size: Size = LARGE): String
               filtered(sorts: [Sort] = [ASC], filter: Filter = {maxResults: 5, size: SMALL}): String
             }

             enum Size {
               SMALL
               LARGE
             }

             enum Sort {
               ASC
               DESC
             }

             input Filter {
               maxResults: Int! = 10
               size: Size
             }
             """
  end

  defmodule TestModifier do
    def pipeline(pipeline, opts) do
      send(self(), type: :module, opts: opts)
      pipeline
    end
  end

  defmodule ModifiedTestSchema do
    use Absinthe.Schema

    def custom_pipeline(pipeline, opts) do
      send(self(), type: :function, opts: opts)
      pipeline
    end

    @pipeline_modifier TestModifier
    @pipeline_modifier {__MODULE__, :custom_pipeline}

    @sdl """
    type Query {
      echo: String
    }
    """
    import_sdl @sdl
  end

  test "Render SDL takes opts" do
    Absinthe.Schema.to_sdl(ModifiedTestSchema, sdl_render: true)
    assert_received type: :function, opts: [sdl_render: true]
    assert_received type: :module, opts: [sdl_render: true]
  end
end
