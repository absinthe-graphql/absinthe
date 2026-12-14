defmodule Elixir.Absinthe.Integration.Execution.InputTypes.Enum.VariableTest do
  use Absinthe.Case, async: true

  defmodule Schema do
    use Absinthe.Schema

    query do
      field :foo_enum, :foo do
        arg :input, :type
        resolve fn args, _ -> {:ok, %{bar: inspect(args[:input])}} end
      end

      field :foo_non_null_enum, :foo do
        arg :input, non_null(:type)
        resolve fn args, _ -> {:ok, %{bar: inspect(args.input)}} end
      end
    end

    object :foo do
      field :bar, :string
    end

    enum :type do
      value :baz
    end
  end

  describe "when using an Enum type input argument from a variable" do
    test "coerces the string variable into the enum value" do
      doc = """
      query EnumVar($input: Type) {
        fooEnum(input: $input) {
          bar
        }
      }
      """

      assert {:ok, %{data: %{"fooEnum" => %{"bar" => ":baz"}}}} ==
               Absinthe.run(doc, Schema, variables: %{"input" => "BAZ"})
    end

    test "allows nil for a nullable enum variable" do
      doc = """
      query EnumVar($input: Type) {
        fooEnum(input: $input) {
          bar
        }
      }
      """

      assert {:ok, %{data: %{"fooEnum" => %{"bar" => "nil"}}}} ==
               Absinthe.run(doc, Schema, variables: %{"input" => nil})
    end

    test "rejects an unknown string value for a nullable enum variable" do
      doc = """
      query EnumVar($input: Type) {
        fooEnum(input: $input) {
          bar
        }
      }
      """

      assert {:ok, %{errors: [%{message: message}]}} =
               Absinthe.run(doc, Schema, variables: %{"input" => "NOPE"})

      assert message == ~s(Argument "input" has invalid value $input.)
    end
  end

  describe "when using a non-null Enum type input argument from a variable" do
    test "coerces the string variable into the enum value" do
      doc = """
      query EnumVar($input: Type!) {
        fooNonNullEnum(input: $input) {
          bar
        }
      }
      """

      assert {:ok, %{data: %{"fooNonNullEnum" => %{"bar" => ":baz"}}}} ==
               Absinthe.run(doc, Schema, variables: %{"input" => "BAZ"})
    end

    test "rejects nil for a non-null enum variable" do
      doc = """
      query EnumVar($input: Type!) {
        fooNonNullEnum(input: $input) {
          bar
        }
      }
      """

      assert {:ok, %{errors: errors}} =
               Absinthe.run(doc, Schema, variables: %{"input" => nil})

      assert Enum.map(errors, & &1.message) == [
               ~s(Argument "input" has invalid value $input.),
               ~s(Variable "input": Expected non-null, found null.)
             ]
    end
  end

  describe "when mapping enum values with :as" do
    test "coerces string variable using ColorSchema" do
      doc = """
      query ColorVar($channel: Channel!) {
        info(channel: $channel) {
          name
          value
        }
      }
      """

      assert {:ok, %{data: %{"info" => %{"name" => "BLUE", "value" => 300}}}} ==
               Absinthe.run(doc, Absinthe.Fixtures.ColorSchema, variables: %{"channel" => "BLUE"})
    end
  end
end
