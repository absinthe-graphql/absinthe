defmodule Absinthe.Fixtures.InvalidInterfaceFieldTypesSdl do
  use Absinthe.Schema

  import_sdl """
    type Query {
      foo: String
    }

    interface Pet {
      food: PetFood
    }

    interface PetFood {
      brand: String
    }

    type DogFood implements PetFood {
      brand: String
    }

    type CatFood {
      brand: String
    }

    union FishFood = DogFood

    type Dog implements Pet {
      food: DogFood
    }

    type Cat implements Pet {
      food: CatFood
    }

    type Fish implements Pet {
      food: FishFood
    }
  """

  def hydrate(%Absinthe.Blueprint.Schema.InterfaceTypeDefinition{}, _) do
    [{:resolve_type, &__MODULE__.resolve_type/2}]
  end

  def hydrate(%Absinthe.Blueprint.Schema.UnionTypeDefinition{}, _) do
    [{:resolve_type, &__MODULE__.resolve_type/2}]
  end

  def hydrate(_, _), do: []

  def resolve_type(_, _), do: nil
end
