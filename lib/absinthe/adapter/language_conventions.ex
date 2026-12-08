defmodule Absinthe.Adapter.LanguageConventions do
  use Absinthe.Adapter
  alias Absinthe.Utils

  @moduledoc """
  This defines an adapter that supports GraphQL query documents in their
  conventional (in JS) camelcase notation, while allowing the schema to be
  defined using conventional (in Elixir) underscore (snakecase) notation, and
  transforming the names as needed for lookups, results, and error messages.

  For example, this document:

  ```graphql
  {
    myUser: createUser(userId: 2) {
      firstName
      lastName
    }
  }
  ```

  Would map to an internal schema that used the following names:

  * `create_user` instead of `createUser`
  * `user_id` instead of `userId`
  * `first_name` instead of `firstName`
  * `last_name` instead of `lastName`

  Likewise, the result of executing this (camelcase) query document against our
  (snakecase) schema would have its names transformed back into camelcase on the
  way out:

  ```
  %{
    data: %{
      "myUser" => %{
        "firstName" => "Joe",
        "lastName" => "Black"
      }
    }
  }
  ```

  Note variables are a client-facing concern (they may be provided as
  parameters), so variable names should match the convention of the query
  document (eg, camelCase).
  """

  @doc "Converts a camelCase to snake_case"
  @impl Absinthe.Adapter
  def to_internal_name(nil, _role) do
    nil
  end

  def to_internal_name("__" <> _ = camelized_name, role) do
    {prefix, rest} = Utils.split_double_underscores(camelized_name)
    prefix <> to_internal_name(rest, role)
  end

  def to_internal_name(camelized_name, _role) when is_binary(camelized_name) do
    camelized_name
    |> Utils.underscore()
  end

  @doc "Converts a snake_case name to camelCase"
  @impl Absinthe.Adapter
  def to_external_name(nil, _role) do
    nil
  end

  def to_external_name("__" <> _ = underscored_name, role) do
    {prefix, rest} = Utils.split_double_underscores(underscored_name)
    prefix <> to_external_name(rest, role)
  end

  def to_external_name(<<c::utf8, _::binary>> = name, _) when c in ?A..?Z do
    name |> Utils.camelize()
  end

  def to_external_name(underscored_name, _role) when is_binary(underscored_name) do
    underscored_name
    |> Utils.camelize(lower: true)
  end
end
