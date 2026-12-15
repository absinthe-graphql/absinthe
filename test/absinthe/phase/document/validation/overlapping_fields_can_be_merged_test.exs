defmodule Absinthe.Phase.Document.Validation.OverlappingFieldsCanBeMergedTest do
  @phase Absinthe.Phase.Document.Validation.OverlappingFieldsCanBeMerged

  use Absinthe.ValidationPhaseCase,
    phase: @phase,
    async: true

  alias Absinthe.Blueprint

  defmodule BoxSchema do
    use Absinthe.Schema

    object :person do
      field :name, :string
      field :nickname, :string
    end

    object :dog_box do
      field :owner, :person
      is_type_of fn _ -> true end
    end

    object :cat_box do
      field :owner, :person
      is_type_of fn _ -> true end
    end

    union :box do
      types [:dog_box, :cat_box]
    end

    query do
      field :box, :box
    end
  end

  defp conflict(response_key, reason, line) do
    bad_value(
      Blueprint.Document.Field,
      @phase.error_message(response_key, reason),
      line
    )
  end

  describe "Validate: Overlapping fields can be merged" do
    test "unique fields" do
      assert_passes_validation(
        """
        fragment uniqueFields on Dog {
          name
          nickname
        }
        """,
        []
      )
    end

    test "identical fields" do
      assert_passes_validation(
        """
        fragment mergeIdenticalFields on Dog {
          name
          name
        }
        """,
        []
      )
    end

    test "identical fields with identical args" do
      assert_passes_validation(
        """
        fragment mergeIdenticalFieldsWithIdenticalArgs on Dog {
          doesKnowCommand(dogCommand: SIT)
          doesKnowCommand(dogCommand: SIT)
        }
        """,
        []
      )
    end

    test "identical fields with identical args in a different order" do
      assert_passes_validation(
        """
        fragment mergeIdenticalFieldsWithReorderedArgs on Dog {
          isAtLocation(x: 0, y: 1)
          isAtLocation(y: 1, x: 0)
        }
        """,
        []
      )
    end

    test "identical fields with identical variables" do
      assert_passes_validation(
        """
        query ($command: DogCommand) {
          dog {
            doesKnowCommand(dogCommand: $command)
            doesKnowCommand(dogCommand: $command)
          }
        }
        """,
        []
      )
    end

    test "different args with different aliases" do
      assert_passes_validation(
        """
        fragment differentArgsWithDifferentAliases on Dog {
          knowsSit: doesKnowCommand(dogCommand: SIT)
          knowsDown: doesKnowCommand(dogCommand: DOWN)
        }
        """,
        []
      )
    end

    test "different directives with different aliases" do
      assert_passes_validation(
        """
        fragment differentDirectivesWithDifferentAliases on Dog {
          nameIfTrue: name @include(if: true)
          nameIfFalse: name @include(if: false)
        }
        """,
        []
      )
    end

    test "different skip/include directives" do
      assert_passes_validation(
        """
        fragment differentDirectivesWithDifferentAliases on Dog {
          name @include(if: true)
          name @include(if: false)
        }
        """,
        []
      )
    end

    test "same aliases with different field targets" do
      assert_fails_validation(
        """
        fragment sameAliasesWithDifferentFieldTargets on Dog {
          fido: name
          fido: nickname
        }
        """,
        [],
        conflict("fido", ~s("name" and "nickname" are different fields), [2, 3])
      )
    end

    test "same aliases allowed on non-overlapping fields" do
      assert_passes_validation(
        """
        fragment sameAliasesWithDifferentFieldTargets on Pet {
          ... on Dog {
            name
          }
          ... on Cat {
            name: nickname
          }
        }
        """,
        []
      )
    end

    test "alias masking direct field access" do
      assert_fails_validation(
        """
        fragment aliasMaskingDirectFieldAccess on Dog {
          name: nickname
          name
        }
        """,
        [],
        conflict("name", ~s("nickname" and "name" are different fields), [2, 3])
      )
    end

    test "alias masking a field on an abstract parent" do
      assert_fails_validation(
        """
        fragment aliasMaskingFieldOnInterface on Pet {
          name
          ... on Dog {
            name: nickname
          }
        }
        """,
        [],
        conflict("name", ~s("name" and "nickname" are different fields), [2, 4])
      )
    end

    test "different args, second adds an argument" do
      assert_fails_validation(
        """
        fragment conflictingArgs on Dog {
          doesKnowCommand
          doesKnowCommand(dogCommand: HEEL)
        }
        """,
        [],
        conflict("doesKnowCommand", "they have differing arguments", [2, 3])
      )
    end

    test "different args, second missing an argument" do
      assert_fails_validation(
        """
        fragment conflictingArgs on Dog {
          doesKnowCommand(dogCommand: SIT)
          doesKnowCommand
        }
        """,
        [],
        conflict("doesKnowCommand", "they have differing arguments", [2, 3])
      )
    end

    test "conflicting arg values" do
      assert_fails_validation(
        """
        fragment conflictingArgs on Dog {
          doesKnowCommand(dogCommand: SIT)
          doesKnowCommand(dogCommand: HEEL)
        }
        """,
        [],
        conflict("doesKnowCommand", "they have differing arguments", [2, 3])
      )
    end

    test "conflicting arg names" do
      assert_fails_validation(
        """
        fragment conflictingArgs on Dog {
          isAtLocation(x: 0)
          isAtLocation(y: 0)
        }
        """,
        [],
        conflict("isAtLocation", "they have differing arguments", [2, 3])
      )
    end

    test "different variables" do
      assert_fails_validation(
        """
        query ($a: DogCommand, $b: DogCommand) {
          dog {
            doesKnowCommand(dogCommand: $a)
            doesKnowCommand(dogCommand: $b)
          }
        }
        """,
        [variables: %{"a" => "SIT", "b" => "SIT"}],
        conflict("doesKnowCommand", "they have differing arguments", [3, 4])
      )
    end

    test "variable and literal with the same value" do
      assert_fails_validation(
        """
        query ($a: DogCommand) {
          dog {
            doesKnowCommand(dogCommand: $a)
            doesKnowCommand(dogCommand: SIT)
          }
        }
        """,
        [variables: %{"a" => "SIT"}],
        conflict("doesKnowCommand", "they have differing arguments", [3, 4])
      )
    end

    test "allows different args where no conflict is possible" do
      assert_passes_validation(
        """
        fragment conflictingArgs on Pet {
          ... on Dog {
            name(surname: true)
          }
          ... on Cat {
            name
          }
        }
        """,
        []
      )
    end

    test "identical input object arguments with fields in a different order" do
      assert_passes_validation(
        """
        {
          complicatedArgs {
            complexArgField(complexArg: {requiredField: true, intField: 1})
            complexArgField(complexArg: {intField: 1, requiredField: true})
          }
        }
        """,
        []
      )
    end

    test "allows different subfields under fields on different object types" do
      assert_passes_validation_with_schema(
        BoxSchema,
        """
        {
          box {
            ... on DogBox {
              x: owner {
                y: name
              }
            }
            ... on CatBox {
              x: owner {
                y: nickname
              }
            }
          }
        }
        """,
        []
      )
    end

    test "reports conflict when fragments compared on different object types are merged" do
      assert_fails_validation_with_schema(
        BoxSchema,
        """
        {
          box {
            ... on DogBox {
              x: owner {
                ...A
              }
            }
            ... on CatBox {
              x: owner {
                ...B
              }
            }
          }
          other: box {
            ... on DogBox {
              x: owner {
                ...A
              }
              x: owner {
                ...B
              }
            }
          }
        }
        fragment A on Person {
          y: name
        }
        fragment B on Person {
          y: nickname
        }
        """,
        [],
        conflict(
          "x",
          ~s(subfields "y" conflict because "name" and "nickname" are different fields),
          [16, 19, 26, 29]
        )
      )
    end

    test "encounters conflict in fragments" do
      assert_fails_validation(
        """
        {
          dog {
            ...A
            ...B
          }
        }
        fragment A on Dog {
          x: name
        }
        fragment B on Dog {
          x: nickname
        }
        """,
        [],
        conflict("x", ~s("name" and "nickname" are different fields), [8, 11])
      )
    end

    test "encounters conflict in nested fragments" do
      assert_fails_validation(
        """
        {
          dog {
            x: name
            ...A
          }
        }
        fragment A on Dog {
          ...B
        }
        fragment B on Dog {
          x: nickname
        }
        """,
        [],
        conflict("x", ~s("name" and "nickname" are different fields), [3, 11])
      )
    end

    test "encounters conflict between fragments spreading the same fragment" do
      assert_fails_validation(
        """
        {
          dog {
            ...A
            ...B
          }
        }
        fragment A on Dog {
          x: name
          ...C
        }
        fragment B on Dog {
          x: nickname
          ...C
        }
        fragment C on Dog {
          barks
        }
        """,
        [],
        conflict("x", ~s("name" and "nickname" are different fields), [8, 12])
      )
    end

    test "encounters conflict between a fragment and the fragment it spreads" do
      assert_fails_validation(
        """
        {
          dog {
            ...A
            ...B
          }
        }
        fragment A on Dog {
          barks
          ...C
        }
        fragment B on Dog {
          x: name
          ...C
        }
        fragment C on Dog {
          x: nickname
        }
        """,
        [],
        conflict("x", ~s("name" and "nickname" are different fields), [12, 16])
      )
    end

    test "encounters deep conflict between fragments spreading the same fragment" do
      assert_fails_validation(
        """
        {
          ...A
          ...B
        }
        fragment A on RootQueryType {
          dog {
            x: name
          }
          ...C
        }
        fragment B on RootQueryType {
          dog {
            x: nickname
          }
          ...C
        }
        fragment C on RootQueryType {
          dog {
            barks
          }
        }
        """,
        [],
        conflict(
          "dog",
          ~s(subfields "x" conflict because "name" and "nickname" are different fields),
          [6, 7, 12, 13]
        )
      )
    end

    test "reports deep conflict" do
      assert_fails_validation(
        """
        {
          dog {
            x: name
          }
          dog {
            x: nickname
          }
        }
        """,
        [],
        conflict(
          "dog",
          ~s(subfields "x" conflict because "name" and "nickname" are different fields),
          [2, 3, 5, 6]
        )
      )
    end

    test "reports deep conflict with multiple issues" do
      assert_fails_validation(
        """
        {
          dog {
            x: name
            y: barkVolume
          }
          dog {
            x: nickname
            y: barks
          }
        }
        """,
        [],
        conflict(
          "dog",
          ~s(subfields "x" conflict because "name" and "nickname" are different fields) <>
            ~s( and subfields "y" conflict because "barkVolume" and "barks" are different fields),
          [2, 3, 4, 6, 7, 8]
        )
      )
    end

    test "reports very deep conflict" do
      assert_fails_validation(
        """
        {
          human {
            relatives {
              x: name
            }
          }
          human {
            relatives {
              x: iq
            }
          }
        }
        """,
        [],
        conflict(
          "human",
          ~s(subfields "relatives" conflict because subfields "x" conflict because "name" and "iq" are different fields),
          [2, 3, 4, 7, 8, 9]
        )
      )
    end

    test "reports deep conflict in fragments" do
      assert_fails_validation(
        """
        {
          dog {
            ...A
          }
          ...B
        }
        fragment A on Dog {
          x: name
        }
        fragment B on RootQueryType {
          dog {
            x: nickname
          }
        }
        """,
        [],
        conflict(
          "dog",
          ~s(subfields "x" conflict because "name" and "nickname" are different fields),
          [2, 8, 11, 12]
        )
      )
    end

    test "conflicting return types which potentially overlap" do
      assert_fails_validation(
        """
        {
          catOrDog {
            ... on Dog {
              x: barkVolume
            }
            ... on Cat {
              x: name
            }
          }
        }
        """,
        [],
        conflict("x", ~s(they return conflicting types "Int" and "String"), [4, 7])
      )
    end

    test "same return types on different object types" do
      assert_passes_validation(
        """
        {
          catOrDog {
            ... on Dog {
              x: name
            }
            ... on Cat {
              x: nickname
            }
          }
        }
        """,
        []
      )
    end

    test "leaf and composite fields on different object types" do
      assert_fails_validation(
        """
        {
          dogOrHuman {
            ... on Dog {
              x: name
            }
            ... on Human {
              x: relatives {
                name
              }
            }
          }
        }
        """,
        [],
        conflict("x", ~s(they return conflicting types "String" and "[Human]"), [4, 7])
      )
    end

    test "ignores unknown fields" do
      assert_passes_validation(
        """
        {
          dog {
            x: name
            x: unknownField
          }
        }
        """,
        []
      )
    end

    test "ignores unknown fragments" do
      assert_passes_validation(
        """
        {
          dog {
            name
            ...Unknown
          }
        }
        """,
        []
      )
    end

    test "does not loop on fragment cycles" do
      assert_passes_validation(
        """
        {
          human {
            ...F
          }
        }
        fragment F on Human {
          name
          relatives {
            ...F
          }
        }
        """,
        []
      )
    end
  end

  test "documents with conflicting fields are not executed" do
    query = """
    {
      human {
        relatives: name
        relatives {
          name
        }
      }
    }
    """

    assert {:ok, %{errors: [%{message: message}]}} =
             Absinthe.run(query, Absinthe.Fixtures.PetsSchema)

    assert message ==
             ~s(Fields "relatives" conflict because "name" and "relatives" are different fields. ) <>
               "Use different aliases on the fields to fetch both if this was intentional."
  end
end
