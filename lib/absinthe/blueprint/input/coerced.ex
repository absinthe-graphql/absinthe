defmodule Absinthe.Blueprint.Input.Coerced do
  @moduledoc false

  # A value given for a variable, or the variable's default value. Each use of
  # the variable holds it as its normalized value, and `Arguments.Parse` puts on
  # it what `Phase.Document.Variables.Coerce` makes of the value at the type of
  # the use, so the phases after `Arguments.Parse` don't walk the value again at
  # each use.

  alias Absinthe.Phase.Document.Variables.Coerce

  @enforce_keys [:name, :raw]
  defstruct [
    :name,
    :raw,
    # The `VariableDefinition` that gave this value, so `Arguments.Parse` can
    # keep values from separate definitions apart in its cache.
    definition_location: nil,
    # Added by phases
    result: nil,
    shown: nil,
    flags: %{},
    schema_node: nil,
    errors: []
  ]

  @type t :: %__MODULE__{
          name: String.t(),
          # A decoded variable, or a literal from the document, other than null
          raw: term,
          definition_location: nil | Absinthe.Blueprint.SourceLocation.t(),
          result: nil | Coerce.tagged_result(),
          # The value as `Blueprint.Input.inspect/1` shows it
          shown: nil | String.t(),
          flags: Absinthe.Blueprint.flags_t(),
          # The type at the use
          schema_node: nil | Absinthe.Type.t(),
          errors: [Absinthe.Phase.Error.t()]
        }
end
