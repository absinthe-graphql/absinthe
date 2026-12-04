defmodule Absinthe.Schema.Notation.ImportCompileDependencyTest do
  # Compiler tracers are a global option, so this can't run concurrently with
  # tests that compile code.
  use Absinthe.Case, async: false

  defmodule Tracer do
    @schemas [
      Absinthe.Schema.Notation.ImportCompileDependencyTest.TypesSchema,
      Absinthe.Schema.Notation.ImportCompileDependencyTest.QuotedTypesSchema,
      Absinthe.Schema.Notation.ImportCompileDependencyTest.DirectivesSchema,
      Absinthe.Schema.Notation.ImportCompileDependencyTest.TypeExtensionsSchema
    ]

    def trace({:alias_reference, _meta, module}, %{function: nil, module: schema})
        when schema in @schemas do
      send(self(), {:compile_dependency, schema, module})
      :ok
    end

    def trace(_event, _env), do: :ok
  end

  defmodule Types.One do
    use Absinthe.Schema.Notation

    object :one do
      field :one, :string
    end
  end

  defmodule Types.Two do
    use Absinthe.Schema.Notation

    object :two do
      field :two, :string
    end
  end

  defmodule TypesSchema.Nested.Three do
    use Absinthe.Schema.Notation

    object :three do
      field :three, :string
    end
  end

  defmodule TypesSchema.Four do
    use Absinthe.Schema.Notation

    object :four do
      field :four, :string
    end
  end

  defmodule Macros do
    alias Absinthe.Schema.Notation.ImportCompileDependencyTest.Types

    defmacro import_quoted_types do
      quote do
        import_types Types.{One, Two}
      end
    end
  end

  defmodule Directives.One do
    use Absinthe.Schema.Notation

    directive :one do
      on [:field]
    end
  end

  defmodule TypeExtensions.One do
    use Absinthe.Schema.Notation

    extend object(:one) do
      field :extra, :string
    end
  end

  setup do
    tracers = Code.get_compiler_option(:tracers)
    Code.put_compiler_option(:tracers, [Tracer | tracers])
    on_exit(fn -> Code.put_compiler_option(:tracers, tracers) end)
  end

  test "import_types with {} adds a compile-time dependency on each module" do
    Code.compile_string("""
    defmodule Absinthe.Schema.Notation.ImportCompileDependencyTest.TypesSchema do
      use Absinthe.Schema

      alias Absinthe.Schema.Notation.ImportCompileDependencyTest.Types

      import_types Types.{One, Two}
      import_types __MODULE__.Nested.{Three}
      import_types __MODULE__.{Four}

      query do
        field :one, :one
        field :two, :two
        field :three, :three
        field :four, :four
      end
    end
    """)

    schema = __MODULE__.TypesSchema
    assert_received {:compile_dependency, ^schema, __MODULE__.Types.One}
    assert_received {:compile_dependency, ^schema, __MODULE__.Types.Two}
    assert_received {:compile_dependency, ^schema, __MODULE__.TypesSchema.Nested.Three}
    assert_received {:compile_dependency, ^schema, __MODULE__.TypesSchema.Four}
  end

  test "import_types with {} from a macro resolves the alias where it was quoted" do
    Code.compile_string("""
    defmodule Absinthe.Schema.Notation.ImportCompileDependencyTest.QuotedTypesSchema do
      use Absinthe.Schema

      require Absinthe.Schema.Notation.ImportCompileDependencyTest.Macros
      Absinthe.Schema.Notation.ImportCompileDependencyTest.Macros.import_quoted_types()

      query do
        field :one, :one
        field :two, :two
      end
    end
    """)

    schema = __MODULE__.QuotedTypesSchema
    assert_received {:compile_dependency, ^schema, __MODULE__.Types.One}
    assert_received {:compile_dependency, ^schema, __MODULE__.Types.Two}
  end

  test "import_directives with {} adds a compile-time dependency on each module" do
    Code.compile_string("""
    defmodule Absinthe.Schema.Notation.ImportCompileDependencyTest.DirectivesSchema do
      use Absinthe.Schema

      import_directives Absinthe.Schema.Notation.ImportCompileDependencyTest.Directives.{One}

      query do
        field :foo, :string
      end
    end
    """)

    schema = __MODULE__.DirectivesSchema
    assert_received {:compile_dependency, ^schema, __MODULE__.Directives.One}
  end

  test "import_type_extensions with {} adds a compile-time dependency on each module" do
    Code.compile_string("""
    defmodule Absinthe.Schema.Notation.ImportCompileDependencyTest.TypeExtensionsSchema do
      use Absinthe.Schema

      import_type_extensions Absinthe.Schema.Notation.ImportCompileDependencyTest.TypeExtensions.{One}

      query do
        field :one, :one
      end

      object :one do
        field :foo, :string
      end
    end
    """)

    schema = __MODULE__.TypeExtensionsSchema
    assert_received {:compile_dependency, ^schema, __MODULE__.TypeExtensions.One}
  end
end
