defmodule Absinthe.Phase.ParseTest do
  use Absinthe.Case, async: true

  @moduletag :parser

  test "parses a simple query" do
    assert {:ok, _} = run("{ user(id: 2) { name } }")
  end

  test "fails gracefully" do
    assert {:error, _} = run("{ user(id: 2 { name } }")
  end

  test "parses a float with no fractional part right after another token" do
    assert {:ok, res} = run("{ a(f:1e5) }")

    path = [
      Access.key!(:definitions),
      Access.at(0),
      Access.key!(:selection_set),
      Access.key!(:selections),
      Access.at(0),
      Access.key!(:arguments),
      Access.at(0),
      Access.key!(:value)
    ]

    assert %Absinthe.Language.FloatValue{value: 100_000.0, loc: %{line: 1, column: 7}} =
             get_in(res, path)
  end

  @graphql """
  query {
    item(this-won't-lex)
  }
  """
  test "should wrap all lexer errors and return if not aborting to a phase" do
    assert {:error, bp} = Absinthe.Phase.Parse.run(@graphql, jump_phases: false)

    assert [
             %Absinthe.Phase.Error{
               extra: %{},
               locations: [%{column: 12, line: 2}],
               message: "Parsing failed at `-won't-lex`",
               phase: Absinthe.Phase.Parse
             }
           ] == bp.execution.validation_errors
  end

  @graphql "aa;bbbbbbbb—cc"
  test "should provide sample of parsing failure respecting unicode boundary" do
    assert {:error, bp} = Absinthe.Phase.Parse.run(@graphql, jump_phases: false)

    assert [
             %Absinthe.Phase.Error{
               extra: %{},
               locations: [%{column: 3, line: 1}],
               message: "Parsing failed at `;bbbbbbbb—`",
               phase: Absinthe.Phase.Parse
             }
           ] == bp.execution.validation_errors
  end

  @graphql "test bad string" <> <<223>> <> "error"
  test "coerces non-string binaries to strings" do
    assert {:error, bp} = Absinthe.Phase.Parse.run(@graphql)

    [parse_error] = bp.execution.validation_errors
    assert String.valid?(parse_error.message)

    assert %Absinthe.Phase.Error{
             extra: %{},
             locations: [%{column: 16, line: 1}],
             message: "Parsing failed at `<<223, 101, 114, 114, 111, 114>>`",
             phase: Absinthe.Phase.Parse
           } == parse_error
  end

  @graphql ";"
  test "should provide sample of parsing failure on very short query strings" do
    assert {:error, bp} = Absinthe.Phase.Parse.run(@graphql, jump_phases: false)

    assert [
             %Absinthe.Phase.Error{
               extra: %{},
               locations: [%{column: 1, line: 1}],
               message: "Parsing failed at `;`",
               phase: Absinthe.Phase.Parse
             }
           ] == bp.execution.validation_errors
  end

  @graphql """
  query {
    user {
      name
    }

  """
  test "handle parse error when column not available" do
    assert {:error, bp} = Absinthe.Phase.Parse.run(@graphql, jump_phases: false)

    otp = System.otp_release() |> Integer.parse() |> elem(0)

    if otp >= 24 do
      assert [
               %Absinthe.Phase.Error{
                 extra: %{},
                 locations: [%{column: 3, line: 4}],
                 message: "syntax error before: ",
                 phase: Absinthe.Phase.Parse
               }
             ] == bp.execution.validation_errors
    else
      assert [
               %Absinthe.Phase.Error{
                 extra: %{},
                 locations: [%{column: 0, line: 4}],
                 message: "syntax error before: ",
                 phase: Absinthe.Phase.Parse
               }
             ] == bp.execution.validation_errors
    end
  end

  @reserved ~w(query mutation subscription fragment on implements interface union scalar enum input extend)
  test "can parse queries with arguments and variables that are 'reserved words'" do
    @reserved
    |> Enum.each(fn name ->
      assert {:ok, _} =
               run("""
               mutation CreateThing($#{name}: Int!) {
                 createThing(#{name}: $#{name}) { clientThingId }
               }
               """)
    end)
  end

  @query """
  mutation {
    likeStory(storyID: 12345) {
      story {
        likeCount
      }
    }
  }
  subscription {
    viewer { likes }
  }
  """
  test "can parse mutations and subscriptions without names" do
    assert {:ok, _} = run(@query)
  end

  @query """
  mutation {
    createUser(name: "Владимир") {
      id
    }
  }
  """
  test "can parse UTF-8" do
    assert {:ok, _} = run(@query)
  end

  @query """
  query Something($enum: String!) {
    doSomething(directive: "thing") {
      id
    }
    doSomething(directive: "thing") @schema(object: $enum) {
      id
    }
  }
  """
  test "can parse identifiers in different contexts" do
    assert {:ok, _} = run(@query)
  end

  @query """
  query Something($on: String!) {
    on(on: "thing") {
      id
    }
    doSomething(on: "thing") @on(on: $on) {
      id
    }
  }
  """
  test "can parse 'on' in different contexts" do
    assert {:ok, _} = run(@query)
  end

  test "returns a located error for a float value out of range" do
    assert {:error, bp} = Absinthe.Phase.Parse.run("{ a(f: 1.0e999) }", jump_phases: false)

    assert [
             %Absinthe.Phase.Error{
               locations: [%{line: 1, column: 8}],
               message: "Float value is out of range",
               phase: Absinthe.Phase.Parse
             }
           ] = bp.execution.validation_errors

    for document <- [
          "{ a(f: -1e999) }",
          "{ a(f: 2e308) }",
          "query($v: Float = 1e999) { a(f: $v) }"
        ] do
      assert {:error, bp} = Absinthe.Phase.Parse.run(document, jump_phases: false)
      assert [%{message: "Float value is out of range"}] = bp.execution.validation_errors
    end

    assert {:ok, _} = run("{ a(f: 1.7976931348623157e308) }")
    assert {:ok, _} = run("{ a(f: 1e-999) }")
  end

  @query """
  query QueryWithNullLiterals($name: String = null) {
    fieldWithNullLiteral(name: $name, literalNull: null) @direct(arg: null)
  }
  """
  test "parses null value" do
    assert {:ok, _} = run(@query)
  end

  @query ~S"""
  mutation {
    item(data: "{\"foo\": \"bar\"}") {
      id
      data
    }
  }
  """
  test "can parse escaped strings as inputs" do
    assert {:ok, res} = run(@query)

    path = [
      Access.key!(:definitions),
      Access.at(0),
      Access.key!(:selection_set),
      Access.key!(:selections),
      Access.at(0),
      Access.key!(:arguments),
      Access.at(0),
      Access.key!(:value),
      Access.key!(:value)
    ]

    assert ~s({"foo": "bar"}) == get_in(res, path)
  end

  @query ~S"""
  mutation {
    item(data: "foo\nbar") {
      id
      data
    }
  }
  """
  test "can parse escaped characters in inputs" do
    assert {:ok, res} = run(@query)

    path = [
      Access.key!(:definitions),
      Access.at(0),
      Access.key!(:selection_set),
      Access.key!(:selections),
      Access.at(0),
      Access.key!(:arguments),
      Access.at(0),
      Access.key!(:value),
      Access.key!(:value)
    ]

    assert ~s(foo\nbar) == get_in(res, path)
  end

  @query ~S"""
  mutation {
    item(data: "\" \\ \/ \b \f \n \r \t \u00F3 \u00f3 \u04F9") {
      id
      data
    }
  }
  """
  test "can parse all types of characters escaped according to GraphQL spec as inputs" do
    assert {:ok, res} = run(@query)

    path = [
      Access.key!(:definitions),
      Access.at(0),
      Access.key!(:selection_set),
      Access.key!(:selections),
      Access.at(0),
      Access.key!(:arguments),
      Access.at(0),
      Access.key!(:value),
      Access.key!(:value)
    ]

    assert ~s(\" \\ \/ \b \f \n \r \t ó ó ӹ) == get_in(res, path)
  end

  @graphql ~S"""
  {
    item(data: "a\ud800b")
  }
  """
  test "returns a located error for an unpaired surrogate escape" do
    assert {:error, bp} = Absinthe.Phase.Parse.run(@graphql, jump_phases: false)

    assert [
             %Absinthe.Phase.Error{
               extra: %{},
               locations: [%{column: 16, line: 2}],
               message: "Invalid Unicode escape sequence",
               phase: Absinthe.Phase.Parse
             }
           ] == bp.execution.validation_errors
  end

  @query ~S"""
  mutation {
    item(data: "\ud83d\ude00 \uD83D\uDE00") {
      id
      data
    }
  }
  """
  test "combines surrogate pair escapes into supplementary code points" do
    assert {:ok, res} = run(@query)

    path = [
      Access.key!(:definitions),
      Access.at(0),
      Access.key!(:selection_set),
      Access.key!(:selections),
      Access.at(0),
      Access.key!(:arguments),
      Access.at(0),
      Access.key!(:value),
      Access.key!(:value)
    ]

    assert "😀 😀" == get_in(res, path)
  end

  test "returns a located error for an unknown directive location" do
    assert {:error, bp} =
             Absinthe.Phase.Parse.run("directive @d on FIELD | NOT_A_LOCATION",
               jump_phases: false
             )

    assert [
             %Absinthe.Phase.Error{
               locations: [%{line: 1, column: 25}],
               message: ~s(Unknown directive location "NOT_A_LOCATION"),
               phase: Absinthe.Phase.Parse
             }
           ] = bp.execution.validation_errors

    for name <- ["on", "ELIXIR"] do
      assert {:error, bp} =
               Absinthe.Phase.Parse.run("directive @d on #{name}", jump_phases: false)

      assert [%{message: message}] = bp.execution.validation_errors
      assert message == ~s(Unknown directive location "#{name}")
    end

    assert {:error, bp} =
             Absinthe.Phase.Parse.run("directive @d on\n  | FIELD\n  | BOGUS", jump_phases: false)

    assert [%{locations: [%{line: 3, column: 5}]}] = bp.execution.validation_errors

    assert {:ok, %{definitions: [%{locations: [:field, :query]}]}} =
             run("directive @d on | QUERY | FIELD")
  end

  test "can parse object and interface types that implement interfaces without fields" do
    assert {:ok, %{definitions: [%{definition: %{name: "T", interfaces: [%{name: "I"}]}}]}} =
             run("extend type T implements I")

    assert {:ok,
            %{
              definitions: [
                %{definition: %{interfaces: [%{name: "I"}], directives: [%{name: "d"}]}}
              ]
            }} = run("extend type T implements I @d")

    assert {:ok, %{definitions: [%{definition: %{name: "I", interfaces: [%{name: "J"}]}}]}} =
             run("extend interface I implements J")

    assert {:ok, %{definitions: [%{name: "T", interfaces: [%{name: "I"}]}]}} =
             run("type T implements I")

    assert {:ok, %{definitions: [%{name: "I", interfaces: [%{name: "J"}]}]}} =
             run("interface I implements J")
  end

  test "does not read the next definition as an interface after an implements list" do
    assert {:ok,
            %{
              definitions: [
                %{definition: %{name: "Query", interfaces: [%{name: "Node"}]}},
                %{definition: %{name: "Query", interfaces: [%{name: "Other"}]}}
              ]
            }} =
             run("""
             extend type Query implements Node

             extend type Query implements Other
             """)

    assert {:ok,
            %{
              definitions: [
                %{definition: %{name: "T", interfaces: [%{name: "I"}]}},
                %{name: "U", interfaces: [], fields: [%{name: "a"}]}
              ]
            }} =
             run("""
             extend type T implements I
             type U { a: Int }
             """)
  end

  def run(input) do
    with {:ok, %{input: input}} <- Absinthe.Phase.Parse.run(input) do
      {:ok, input}
    end
  end
end
