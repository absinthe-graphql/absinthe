defmodule Absinthe.Adapter.Underscore do
  @moduledoc """
  Underscores external input and leaves external input alone. Unlike the
  `Absinthe.Adapter.Passthrough` this does not break introspection (because
  introspection relies on underscoring incoming introspection queries which we
  still do).
  """

  use Absinthe.Adapter

  def to_internal_name(nil, _role) do
    nil
  end

  def to_internal_name("__" <> _ = camelized_name, role) do
    {prefix, rest} = Absinthe.Utils.split_double_underscores(camelized_name)
    prefix <> to_internal_name(rest, role)
  end

  def to_internal_name(camelized_name, _role) do
    camelized_name
    |> Absinthe.Utils.underscore()
  end

  def to_external_name(name, _role) do
    name
  end
end
