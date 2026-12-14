defmodule Absinthe.FormatterTest do
  use Absinthe.Case, async: true

  @query """
  {
    version
  }
  """
  test "formats a document" do
    assert Absinthe.Formatter.format(@query) == "{\n  version\n}\n"
  end

  test "formats a blank description like an empty one" do
    formatted = Absinthe.Formatter.format(~S(type T { "   " a: Int b: Int }))

    assert formatted == "type T {\n  \"\"\n  a: Int\n  b: Int\n}\n"
    assert Absinthe.Formatter.format(formatted) == formatted
  end

  test "formats a blank enum value description like an empty one" do
    formatted = Absinthe.Formatter.format(~S(enum E { "   " A B }))

    assert formatted == "enum E {\n  \"\"\n  A\n  B\n}\n"
    assert Absinthe.Formatter.format(formatted) == formatted
  end
end
