defmodule Absinthe.LexerTest do
  use Absinthe.Case, async: true

  @query """
  { foo }
  """
  test "basic document" do
    assert {:ok, [{:"{", {1, 1}}, {:name, {1, 3}, ~c"foo"}, {:"}", {1, 7}}]} =
             Absinthe.Lexer.tokenize(@query)
  end

  @query """
  { nullName }
  """
  test "document with a name that starts with a keyword" do
    assert {:ok, [{:"{", {1, 1}}, {:name, {1, 3}, ~c"nullName"}, {:"}", {1, 12}}]} =
             Absinthe.Lexer.tokenize(@query)
  end

  @query ~S"""
  {
    foo
  }
  """
  test "basic document, multiple lines" do
    assert {:ok, [{:"{", {1, 1}}, {:name, {2, 3}, ~c"foo"}, {:"}", {3, 1}}]} =
             Absinthe.Lexer.tokenize(@query)
  end

  @query ~S"""
  {
    { foo(bar: "\\\\FOO") }
  }
  """
  test "multiple escaped slashes" do
    assert Absinthe.Lexer.tokenize(@query) ==
             {:ok,
              [
                {:"{", {1, 1}},
                {:"{", {2, 3}},
                {:name, {2, 5}, ~c"foo"},
                {:"(", {2, 8}},
                {:name, {2, 9}, ~c"bar"},
                {:":", {2, 12}},
                {:string_value, {2, 14}, ~S("\\FOO") |> String.to_charlist()},
                {:")", {2, 23}},
                {:"}", {2, 25}},
                {:"}", {3, 1}}
              ]}
  end

  @query """
  {
    foo(bar: \"""
    stuff
    \""")
  }
  """
  test "basic document, multiple lines with block string" do
    assert {:ok,
            [
              {:"{", {1, 1}},
              {:name, {2, 3}, ~c"foo"},
              {:"(", {2, 6}},
              {:name, {2, 7}, ~c"bar"},
              {:":", {2, 10}},
              {:block_string_value, {2, 12}, ~c"\"\"\"\n  stuff\n  \"\"\""},
              {:")", {4, 6}},
              {:"}", {5, 1}}
            ]} = Absinthe.Lexer.tokenize(@query)
  end

  @query """
  # A comment with a 😕 emoji.
  \"""
  A block quote with a 👍 emoji.
  \"""
  {
    foo(bar: "A string with a 🎉 emoji.") anotherOnSameLine
  }
  """
  test "document with emojis" do
    assert {:ok,
            [
              {:block_string_value, {2, 1}, ~c"\"\"\"\nA block quote with a 👍 emoji.\n\"\"\""},
              {:"{", {5, 1}},
              {:name, {6, 3}, ~c"foo"},
              {:"(", {6, 6}},
              {:name, {6, 7}, ~c"bar"},
              {:":", {6, 10}},
              {:string_value, {6, 12}, ~c"\"A string with a 🎉 emoji.\""},
              {:")", {6, 38}},
              {:name, {6, 40}, ~c"anotherOnSameLine"},
              {:"}", {7, 1}}
            ]} == Absinthe.Lexer.tokenize(@query)
  end

  @query ~S"""
  { foo(bar: "\ud83d\ude00") }
  """
  test "document with a surrogate pair escape" do
    assert {:ok,
            [
              {:"{", {1, 1}},
              {:name, {1, 3}, ~c"foo"},
              {:"(", {1, 6}},
              {:name, {1, 7}, ~c"bar"},
              {:":", {1, 10}},
              {:string_value, {1, 12}, [?", "😀", ?"]},
              {:")", {1, 26}},
              {:"}", {1, 28}}
            ]} == Absinthe.Lexer.tokenize(@query)
  end

  @query ~S"""
  { foo(bar: "a\ud800b") }
  """
  test "document with an unpaired leading surrogate escape" do
    assert {:error, {:invalid_unicode_escape, {1, 14}}} == Absinthe.Lexer.tokenize(@query)
  end

  @query ~S"""
  { foo(bar: "a\udc00b") }
  """
  test "document with an unpaired trailing surrogate escape" do
    assert {:error, {:invalid_unicode_escape, {1, 14}}} == Absinthe.Lexer.tokenize(@query)
  end

  @query ~S"""
  { foo(bar: "\ud83d\u0041") }
  """
  test "document with a leading surrogate escape not followed by a trailing surrogate" do
    assert {:error, {:invalid_unicode_escape, {1, 13}}} == Absinthe.Lexer.tokenize(@query)
  end

  test "a float with no fractional part is located at its source text" do
    # The token's value gains a `.0`, but its column, and the next token's, come
    # from the source text.
    assert {:ok,
            [_, _, _, _, {:":", {1, 6}}, {:float_value, {1, 7}, ~c"1.0e5"}, {:")", {1, 10}}, _]} =
             Absinthe.Lexer.tokenize("{ a(f:1e5) }")

    assert {:ok, [{:float_value, {1, 1}, ~c"1.0e5"}]} = Absinthe.Lexer.tokenize("1e5")

    assert {:ok, [_, _, _, _, _, {:float_value, {1, 8}, ~c"-2.0E-3"}, {:")", {1, 13}}, _]} =
             Absinthe.Lexer.tokenize("{ a(f: -2E-3) }")

    assert {:ok, [_, _, _, _, _, {:float_value, {1, 8}, ~c"1.5e2"}, {:")", {1, 13}}, _]} =
             Absinthe.Lexer.tokenize("{ a(f: 1.5e2) }")
  end

  @tag timeout: 3_000
  test "long query doesn't take too long" do
    # This tests the performance of long queries. Before optimization work, this
    # test took 16 seconds. After optimization it took 0.08 seconds. Setting
    # a generous ExUnit timeout ensures there has not been a performance regression
    # while hopefully preventing testing fragility.
    many_directives = String.duplicate("@abc ", 10_000)
    {:ok, _} = Absinthe.Lexer.tokenize("{ __typename #{many_directives} }")
  end

  test "document with tokens exceeding limit" do
    query = too_long_query()

    assert {:error, :exceeded_token_limit} ==
             Absinthe.Lexer.tokenize(query, token_limit: 15_000)

    refute {:error, :exceeded_token_limit} ==
             Absinthe.Lexer.tokenize(query)
  end

  defp too_long_query do
    Enum.to_list(for n <- 1..10_000, do: "test#{n}")
    |> deep_query()
  end

  defp deep_query([]), do: ""

  defp deep_query([field | rest]) do
    "{ #{field} #{deep_query(rest)} }"
  end
end
