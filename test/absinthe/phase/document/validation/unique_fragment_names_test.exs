defmodule Absinthe.Phase.Document.Validation.UniqueFragmentNamesTest do
  @phase Absinthe.Phase.Document.Validation.UniqueFragmentNames

  use Absinthe.ValidationPhaseCase,
    phase: @phase,
    async: true

  alias Absinthe.Blueprint

  defp duplicate_fragment(name, line) do
    bad_value(
      Blueprint.Document.Fragment.Named,
      @phase.error_message(name),
      line,
      name: name
    )
  end

  describe "Validate: Unique fragment names" do
    test "no fragments" do
      assert_passes_validation(
        """
        {
          dog { name }
        }
        """,
        []
      )
    end

    test "one fragment" do
      assert_passes_validation(
        """
        {
          dog { ...dogFields }
        }
        fragment dogFields on Dog {
          name
        }
        """,
        []
      )
    end

    test "multiple unique fragments" do
      assert_passes_validation(
        """
        fragment fragA on Dog {
          name
        }
        fragment fragB on Dog {
          nickname
        }
        """,
        []
      )
    end

    test "duplicate fragment names" do
      assert_fails_validation(
        """
        fragment fragA on Dog {
          name
        }
        fragment fragA on Dog {
          nickname
        }
        """,
        [],
        [
          duplicate_fragment("fragA", 1),
          duplicate_fragment("fragA", 4)
        ]
      )
    end

    test "many duplicate fragment names" do
      assert_fails_validation(
        """
        fragment fragA on Dog {
          name
        }
        fragment fragA on Dog {
          nickname
        }
        fragment fragA on Dog {
          barkVolume
        }
        """,
        [],
        [
          duplicate_fragment("fragA", 1),
          duplicate_fragment("fragA", 4),
          duplicate_fragment("fragA", 7)
        ]
      )
    end

    test "duplicate and unique fragments mixed" do
      assert_fails_validation(
        """
        fragment fragA on Dog {
          name
        }
        fragment fragB on Dog {
          nickname
        }
        fragment fragA on Dog {
          barkVolume
        }
        """,
        [],
        [
          duplicate_fragment("fragA", 1),
          duplicate_fragment("fragA", 7)
        ]
      )
    end
  end
end
