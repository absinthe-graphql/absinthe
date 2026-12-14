defmodule Absinthe.Execution.ArgumentsTest do
  use Absinthe.Case, async: true

  @schema Absinthe.Fixtures.ArgumentsSchema

  @graphql """
  query {
    contact
  }
  """
  test "when nullable, if omitted should still be passed as an argument map to the resolver" do
    assert_data(%{"contact" => nil}, run(@graphql, @schema))
  end

  @graphql """
  query {
    requiredThing
  }
  """
  test "when non-nullable and missing, returns an appropriate error" do
    assert_error_message(
      ~s(In argument "name": Expected type "InputName!", found null.),
      run(@graphql, @schema)
    )
  end

  describe "open ended scalar" do
    @graphql """
    query {
      entities(representations: [{__typename: "Product", id: "123"}])
    }
    """
    test "supports passing an object directly" do
      assert_data(
        %{"entities" => [%{"__typename" => "Product", "id" => "123"}]},
        run(@graphql, @schema)
      )
    end

    @graphql """
    query($representations: [Any!]!) {
      entities(representations: $representations)
    }
    """
    test "supports passing an object through variables" do
      assert_data(
        %{"entities" => [%{"__typename" => "Product", "id" => "123"}]},
        run(@graphql, @schema,
          variables: %{"representations" => [%{"__typename" => "Product", "id" => "123"}]}
        )
      )
    end

    @graphql """
    query {
      entities(representations: [{__typename: "Product", id: null}])
    }
    """
    test "supports passing an object with a nested value of null" do
      assert_data(
        %{"entities" => [%{"__typename" => "Product", "id" => nil}]},
        run(@graphql, @schema)
      )
    end

    @graphql """
    query {
      entities(representations: [{__typename: "Product", contact_type: PHONE}])
    }
    """
    test "supports passing an object with a nested value of ENUM" do
      assert_data(
        %{"entities" => [%{"__typename" => "Product", "contact_type" => "PHONE"}]},
        run(@graphql, @schema)
      )
    end

    @graphql """
    query {
      entity(representation: [1, "a", true, null])
    }
    """
    test "supports passing a list directly" do
      assert_data(%{"entity" => [1, "a", true, nil]}, run(@graphql, @schema))
    end

    @graphql """
    query($representation: Any) {
      entity(representation: $representation)
    }
    """
    test "supports passing a list through variables" do
      assert_data(
        %{"entity" => [1, ["a"], %{"b" => 1}]},
        run(@graphql, @schema, variables: %{"representation" => [1, ["a"], %{"b" => 1}]})
      )
    end

    @graphql """
    query($id: String, $tags: [String]) {
      entities(representations: [{__typename: "Product", id: $id, tags: $tags}, [$id, $tags]])
    }
    """
    test "supports variables inside an object or a list passed directly" do
      assert_data(
        %{
          "entities" => [
            %{"__typename" => "Product", "id" => "123", "tags" => ["a", "b"]},
            ["123", ["a", "b"]]
          ]
        },
        run(@graphql, @schema, variables: %{"id" => "123", "tags" => ["a", "b"]})
      )
    end

    @graphql """
    query($representation: Any) {
      entity(representation: $representation)
    }
    """
    test "supports passing a map with keys other than strings through variables" do
      assert_data(
        %{"entity" => %{:a => [1], {:b, 2} => 3, [:c] => 4}},
        run(@graphql, @schema,
          variables: %{"representation" => %{:a => [1], {:b, 2} => 3, [:c] => 4}}
        )
      )
    end

    @graphql """
    query {
      entities(representations: [[1, 2]])
    }
    """
    test "supports passing a list as an item of a list" do
      assert_data(%{"entities" => [[1, 2]]}, run(@graphql, @schema))
    end

    @graphql """
    query($input: EntityInput!) {
      entityValue(input: $input)
    }
    """
    test "supports passing a list in an input object field through variables" do
      assert_data(
        %{"entityValue" => [true, false]},
        run(@graphql, @schema,
          variables: %{"input" => %{"name" => "a", "value" => [true, false]}}
        )
      )
    end

    @graphql """
    query {
      nonIntegers(values: [1])
    }
    """
    test "still validates each item of a list of open ended scalars" do
      assert_error_message(
        ~s(Argument "values" has invalid value [1].\nIn element #1: Expected type "AnyButInteger", found 1.),
        run(@graphql, @schema)
      )
    end
  end

  describe "errors" do
    @graphql """
    query FindUser {
    user(contact: {email: "bubba@joe.com", contactType: 1})
    }
    """
    test "should adapt internal field names on error" do
      assert_error_message_lines(
        [
          ~s(Argument "contact" has invalid value {email: "bubba@joe.com", contactType: 1}.),
          ~s(In field "contactType": Expected type "ContactType", found 1.)
        ],
        run(@graphql, @schema)
      )
    end
  end
end
