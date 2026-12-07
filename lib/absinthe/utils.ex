defmodule Absinthe.Utils do
  @doc """
  Camelize a word, respecting underscore prefixes.

  ## Examples

  With an uppercase first letter:

  ```
  iex> camelize("foo_bar")
  "FooBar"
  iex> camelize("foo")
  "Foo"
  iex> camelize("__foo_bar")
  "__FooBar"
  iex> camelize("__foo")
  "__Foo"
  iex> camelize("_foo")
  "_Foo"
  ```

  With a lowercase first letter:
  ```
  iex> camelize("foo_bar", lower: true)
  "fooBar"
  iex> camelize("foo", lower: true)
  "foo"
  iex> camelize("__foo_bar", lower: true)
  "__fooBar"
  iex> camelize("__foo", lower: true)
  "__foo"
  iex> camelize("_foo", lower: true)
  "_foo"

  ```
  """
  @spec camelize(binary, Keyword.t()) :: binary
  def camelize(word, opts \\ [])

  def camelize("_" <> _ = word, opts) do
    rest = String.trim_leading(word, "_")
    binary_part(word, 0, byte_size(word) - byte_size(rest)) <> camelize(rest, opts)
  end

  def camelize(word, opts) do
    case opts |> Enum.into(%{}) do
      %{lower: true} ->
        {first, rest} = String.split_at(macro_camelize(word), 1)
        String.downcase(first) <> rest

      _ ->
        macro_camelize(word)
    end
  end

  # `Macro.underscore/1`, built by appending so it is linear in the length of the
  # word. `Macro.underscore/1` prepends to the result of its own recursive call,
  # which copies the rest of the result at every character, and the adapters run
  # it on names that come from a document.
  @doc false
  @spec underscore(binary) :: binary
  def underscore(<<h, t::binary>>), do: do_underscore(t, h, <<to_lower_char(h)>>)
  def underscore(""), do: ""

  defguardp upper?(char) when char >= ?A and char <= ?Z
  defguardp digit?(char) when char >= ?0 and char <= ?9

  defp do_underscore(<<h, t, rest::binary>>, _prev, acc)
       when upper?(h) and not upper?(t) and not digit?(t) and t != ?. and t != ?_ do
    do_underscore(rest, t, <<acc::binary, ?_, to_lower_char(h), t>>)
  end

  defp do_underscore(<<h, t::binary>>, prev, acc)
       when upper?(h) and not upper?(prev) and prev != ?_ do
    do_underscore(t, h, <<acc::binary, ?_, to_lower_char(h)>>)
  end

  defp do_underscore(<<?., h, t::binary>>, _prev, acc) do
    do_underscore(t, h, <<acc::binary, ?/, to_lower_char(h)>>)
  end

  defp do_underscore(<<?.>>, _prev, acc), do: <<acc::binary, ?/>>

  defp do_underscore(<<h, t::binary>>, _prev, acc) do
    do_underscore(t, h, <<acc::binary, to_lower_char(h)>>)
  end

  defp do_underscore(<<>>, _prev, acc), do: acc

  defp to_lower_char(char) when upper?(char), do: char + 32
  defp to_lower_char(char), do: char

  # `Macro.camelize/1`, built by appending so it is linear in the length of the word.
  defp macro_camelize(word), do: camelize_start(word, "")

  defp camelize_start(<<?_, t::binary>>, acc), do: camelize_start(t, acc)

  defp camelize_start(<<h, t::binary>>, acc),
    do: do_camelize(t, <<acc::binary, to_upper_char(h)>>)

  defp camelize_start(<<>>, acc), do: acc

  # Drops one of two underscores without building `<<?_, t::binary>>`, which would copy `t`.
  defp do_camelize(<<?_, t::binary>>, acc) when binary_part(t, 0, 1) == "_",
    do: do_camelize(t, acc)

  defp do_camelize(<<?_, h, t::binary>>, acc) when h >= ?a and h <= ?z,
    do: do_camelize(t, <<acc::binary, to_upper_char(h)>>)

  defp do_camelize(<<?_, h, t::binary>>, acc) when digit?(h),
    do: do_camelize(t, <<acc::binary, h>>)

  defp do_camelize(<<?_>>, acc), do: acc
  defp do_camelize(<<?/, t::binary>>, acc), do: camelize_start(t, <<acc::binary, ?.>>)
  defp do_camelize(<<h, t::binary>>, acc), do: do_camelize(t, <<acc::binary, h>>)
  defp do_camelize(<<>>, acc), do: acc

  defp to_upper_char(char) when char >= ?a and char <= ?z, do: char - 32
  defp to_upper_char(char), do: char

  # Splits the leading `"__"` pairs off a name in one pass.
  @doc false
  @spec split_double_underscores(binary) :: {binary, binary}
  def split_double_underscores(name) do
    rest = trim_double_underscores(name)
    {binary_part(name, 0, byte_size(name) - byte_size(rest)), rest}
  end

  defp trim_double_underscores("__" <> rest), do: trim_double_underscores(rest)
  defp trim_double_underscores(rest), do: rest

  @doc false
  @spec escapable?(any()) :: boolean()
  def escapable?(value) do
    # if this doesn't blow up, the value can be escaped
    _ = Macro.escape(value)
    true
  rescue
    _ ->
      false
  end

  @doc false
  def placement_docs(placements, name) do
    placement = Enum.find(placements, &match?({^name, _}, &1))
    placement_docs([placement])
  end

  def placement_docs([{_, placement} | _]) do
    placement
    |> do_placement_docs
  end

  defp do_placement_docs(toplevel: true) do
    """
    Top level in module.
    """
  end

  defp do_placement_docs(toplevel: false) do
    """
    Allowed under any block. Not allowed to be top level
    """
  end

  defp do_placement_docs(toplevel: true, extend: true) do
    """
    Top level in module or in an `extend` block.
    """
  end

  defp do_placement_docs(under: under) when is_list(under) do
    under =
      under
      |> Enum.sort_by(& &1)
      |> Enum.map(&"`#{&1}`")
      |> Enum.join(" ")

    """
    Allowed under: #{under}
    """
  end

  defp do_placement_docs(under: under) do
    do_placement_docs(under: [under])
  end

  @doc false
  def describe_builtin_module(module) do
    title =
      module
      |> Module.split()
      |> List.last()

    types =
      module.__absinthe_types__()
      |> Map.keys()
      |> Enum.sort_by(& &1)
      |> Enum.map(fn identifier ->
        type = module.__absinthe_type__(identifier)

        """
        ## #{type.name}
        Identifier: `#{inspect(identifier)}`

        #{type.description}
        """
      end)

    directives =
      module.__absinthe_directives__()
      |> Map.keys()
      |> Enum.sort_by(& &1)
      |> Enum.map(fn identifier ->
        directive = module.__absinthe_directive__(identifier)

        """
        ## #{directive.name}
        Identifier: `#{inspect(identifier)}`

        #{directive.description}
        """
      end)

    """
    # #{title}

    #{types ++ directives}
    """
  end
end
