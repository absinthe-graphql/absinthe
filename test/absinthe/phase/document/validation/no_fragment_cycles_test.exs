defmodule Absinthe.Phase.Document.Validation.NoFragmentCyclesTest do
  use Absinthe.Case, async: true

  alias Absinthe.{Phase, Pipeline}

  @phase Absinthe.Phase.Document.Validation.NoFragmentCycles

  describe ".run" do
    test "should return ok if a fragment does not cycle" do
      assert {:ok, _} =
               """
               fragment nameFragment on Dog {
                 name
               }
               fragment ageFragment on Dog {
                 age
               }
               """
               |> run
    end

    test "should sort fragments properly" do
      assert {:ok, %{fragments: fragments}} =
               """
               fragment nameFragment on Dog {
                 name
               }
               fragment ageFragment on Dog {
                 age
                 ...nameFragment
               }
               """
               |> run

      assert ["nameFragment", "ageFragment"] = fragments |> Enum.map(& &1.name)

      assert {:ok, %{fragments: fragments}} =
               """
               fragment ageFragment on Dog {
                 age
                 ...nameFragment
               }
               fragment nameFragment on Dog {
                 name
               }
               """
               |> run

      assert ["nameFragment", "ageFragment"] = fragments |> Enum.map(& &1.name)

      assert {:ok, %{fragments: fragments}} =
               """
               fragment FullType on __Type {
                 fields {
                   args {
                     ...InputValue
                   }
                 }
               }

               fragment InputValue on __InputValue {
                 type { name }
               }
               """
               |> run

      assert ["InputValue", "FullType"] = fragments |> Enum.map(& &1.name)
    end

    test "should return an error if the named fragment tries to use itself" do
      {:jump, blueprint, _} =
        """
        fragment nameFragment on Dog {
          name
          ...nameFragment
        }
        """
        |> run

      message = @phase.error_message("nameFragment", ["nameFragment"])

      assert Enum.find(blueprint.fragments, fn
               %{name: "nameFragment", errors: [%{message: ^message}]} ->
                 true

               _ ->
                 false
             end)
    end

    test "should add one error to the first fragment of a cycle" do
      {:jump, blueprint, _} =
        """
        {
          dog {
            ...foo
          }
        }

        fragment foo on Dog {
          name
          ...bar
        }

        fragment bar on Dog {
          barkVolume
          ...baz
        }

        fragment baz on Dog {
          age
          ...bar
          ...quux
        }

        fragment quux on Dog {
          asdf
          ...foo
        }

        """
        |> run

      foo_msg = @phase.error_message("foo", ~w(foo bar baz quux foo))

      assert [{"foo", [%{message: ^foo_msg}]}, {"bar", []}, {"baz", []}, {"quux", []}] =
               blueprint.fragments
               |> Enum.sort_by(& &1.source_location.line)
               |> Enum.map(&{&1.name, &1.errors})
    end

    test "should add one error for each cycle" do
      {:jump, blueprint, _} =
        """
        fragment a on Dog { ...b }
        fragment b on Dog { ...a ...c }
        fragment c on Dog { ...c ...d }
        fragment d on Dog { name }
        """
        |> run

      a_msg = @phase.error_message("a", ~w(a b a))
      c_msg = @phase.error_message("c", ~w(c))

      assert [{"a", [%{message: ^a_msg}]}, {"b", []}, {"c", [%{message: ^c_msg}]}, {"d", []}] =
               blueprint.fragments
               |> Enum.sort_by(& &1.source_location.line)
               |> Enum.map(&{&1.name, &1.errors})
    end

    test "should add one error for a fragment on a cycle that is defined twice" do
      {:jump, blueprint, _} =
        """
        fragment a on Dog { ...b }
        fragment b on Dog { ...a }
        fragment a on Dog { name }
        """
        |> run

      a_msg = @phase.error_message("a", ~w(a b a))

      assert [{"a", [%{message: ^a_msg}]}, {"b", []}, {"a", []}] =
               Enum.map(blueprint.fragments, &{&1.name, &1.errors})
    end
  end

  def run(input) do
    {:ok, blueprint, _phases} =
      input
      |> Pipeline.run([
        Phase.Parse,
        Phase.Blueprint
      ])

    Phase.Document.Validation.NoFragmentCycles.run(blueprint, validation_result_phase: :stub)
  end
end
