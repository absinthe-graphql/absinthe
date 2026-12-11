# Changelog

## [1.14.2](https://github.com/absinthe-graphql/absinthe/compare/v1.14.1...v1.14.2) (2026-12-11)


### Bug Fixes

* coerce each variable value once per type it is used at, and bound validation error messages (GHSA-qxc5-q82w-4wjr) ([8ee983d](https://github.com/absinthe-graphql/absinthe/commit/8ee983d858b2014407d2b30c050c7d5370f4683d))
* update decimal to 3.2.1 to address CVE-2026-137152 ([#1518](https://github.com/absinthe-graphql/absinthe/issues/1518)) ([75a4462](https://github.com/absinthe-graphql/absinthe/commit/75a4462f74020c5cd019b0231895ef49054a14d7))

## [1.14.1](https://github.com/absinthe-graphql/absinthe/compare/v1.14.0...v1.14.1) (2026-12-08)


### Bug Fixes

* don't print integers of more than 100 digits in error messages (GHSA-73qf-4m22-hppm) ([c02dd60](https://github.com/absinthe-graphql/absinthe/commit/c02dd609075afd56691373ad83a26350cb17d68a))

## [1.14.0](https://github.com/absinthe-graphql/absinthe/compare/v1.13.0...v1.14.0) (2026-12-07)


### Features

* include a prototype's custom directive definitions in SDL ([#1501](https://github.com/absinthe-graphql/absinthe/issues/1501)) ([ee1f2af](https://github.com/absinthe-graphql/absinthe/commit/ee1f2af0046180e3d0fb67ecd85803dabea3b3ec))


### Bug Fixes

* accept list values for open ended scalars ([#1482](https://github.com/absinthe-graphql/absinthe/issues/1482)) ([24399ca](https://github.com/absinthe-graphql/absinthe/commit/24399cadec807208939b44b4be2b1e2e98a16957))
* add compile-time dependency for modules imported with {} ([#1500](https://github.com/absinthe-graphql/absinthe/issues/1500)) ([0de969a](https://github.com/absinthe-graphql/absinthe/commit/0de969a8ed6054d79c39aff83f34e494d0a5593b))
* collect each fragment once per selection set when projecting ([GHSA-6f54-495q-cg72](https://github.com/absinthe-graphql/absinthe/security/advisories/GHSA-6f54-495q-cg72)) ([40d96dd](https://github.com/absinthe-graphql/absinthe/commit/40d96dd3afa09b380000fc92cb9a152200271d4d)). Where a document puts different fields under one response key, which the spec's OverlappingFieldsCanBeMerged rule refuses but Absinthe accepts, a different one of them can now be the one resolved.
* load a module before checking it for inlinable functions ([#1504](https://github.com/absinthe-graphql/absinthe/issues/1504)) ([0c88aba](https://github.com/absinthe-graphql/absinthe/commit/0c88abaffe7ed0d392383cf034d84b31d82d48f9))
* locate a float with no fractional part at its source text ([#1494](https://github.com/absinthe-graphql/absinthe/issues/1494)) ([18db897](https://github.com/absinthe-graphql/absinthe/commit/18db897b7d518b037654cf67679e920ddd935093))
* make NoFragmentCycles linear in the size of the document ([GHSA-jrh3-jm8g-w698](https://github.com/absinthe-graphql/absinthe/security/advisories/GHSA-jrh3-jm8g-w698)) ([40d96dd](https://github.com/absinthe-graphql/absinthe/commit/40d96dd3afa09b380000fc92cb9a152200271d4d)). A cycle of fragments now gives one error, at the first of its fragments in the document, instead of one for each fragment on it, and errors from different fragments can come in another order.
* make Phase.Schema linear in the nesting depth of selections ([GHSA-42hg-ch3c-689m](https://github.com/absinthe-graphql/absinthe/security/advisories/GHSA-42hg-ch3c-689m)) ([40d96dd](https://github.com/absinthe-graphql/absinthe/commit/40d96dd3afa09b380000fc92cb9a152200271d4d))
* make RepeatableDirectives linear in the number of directives ([GHSA-w8f8-qh97-4q77](https://github.com/absinthe-graphql/absinthe/security/advisories/GHSA-w8f8-qh97-4q77)) ([40d96dd](https://github.com/absinthe-graphql/absinthe/commit/40d96dd3afa09b380000fc92cb9a152200271d4d))
* make the cost of a long name linear in its length ([GHSA-4p7w-7mqv-vjp7](https://github.com/absinthe-graphql/absinthe/security/advisories/GHSA-4p7w-7mqv-vjp7)) ([40d96dd](https://github.com/absinthe-graphql/absinthe/commit/40d96dd3afa09b380000fc92cb9a152200271d4d))
* make Validation.Result linear in the nesting depth of input values ([GHSA-3574-xh5j-gmv3](https://github.com/absinthe-graphql/absinthe/security/advisories/GHSA-3574-xh5j-gmv3)) ([40d96dd](https://github.com/absinthe-graphql/absinthe/commit/40d96dd3afa09b380000fc92cb9a152200271d4d)). Where a variable sits inside a list value, its errors can now come in a different order.
* reject a schema extension as not executable instead of raising ([#1497](https://github.com/absinthe-graphql/absinthe/issues/1497)) ([e8dc9d8](https://github.com/absinthe-graphql/absinthe/commit/e8dc9d867bfb69c6a2e6ff216f01fd35dcd4dbd9))
* render default values of macro-defined schemas in SDL ([#1474](https://github.com/absinthe-graphql/absinthe/issues/1474)) ([1420ffd](https://github.com/absinthe-graphql/absinthe/commit/1420ffdb3a3427c8341eac3a1e0e4eb7050ecda1))
* return a located error for a float value out of range ([#1495](https://github.com/absinthe-graphql/absinthe/issues/1495)) ([bc93eb4](https://github.com/absinthe-graphql/absinthe/commit/bc93eb40c3452ac2e0224e261401003c7f80c36a))
* return a located error for an unknown directive location ([#1496](https://github.com/absinthe-graphql/absinthe/issues/1496)) ([f4b9f9b](https://github.com/absinthe-graphql/absinthe/commit/f4b9f9bbdfafac7d14c4098b460cff9ec8307759))
* stop infinite loop validating SDL interface field types ([#1484](https://github.com/absinthe-graphql/absinthe/issues/1484)) ([e8ce155](https://github.com/absinthe-graphql/absinthe/commit/e8ce155bc2c2b748da1715f8c561b478dd7201a6))
* validate enum default values for enums defined with the values shorthand ([#1473](https://github.com/absinthe-graphql/absinthe/issues/1473)) ([a89d23d](https://github.com/absinthe-graphql/absinthe/commit/a89d23d3e31bbe171a60cd810588d59bb210fa35))

## [1.13.0](https://github.com/absinthe-graphql/absinthe/compare/v1.12.0...v1.13.0) (2026-12-03)


### Features

* Emit operation :exception telemetry event when a pipeline phase… ([#1443](https://github.com/absinthe-graphql/absinthe/issues/1443)) ([786ed7e](https://github.com/absinthe-graphql/absinthe/commit/786ed7ea120138f89ec9decc2b8b80febbd00bfd))


### Bug Fixes

* handle Unicode surrogate escapes in string values ([#1460](https://github.com/absinthe-graphql/absinthe/issues/1460)) ([74af95b](https://github.com/absinthe-graphql/absinthe/commit/74af95b7fd74f507ab005fce677cb7e46f77ee86))
* keep subscriptions on different topics apart when they share a context_id ([#1472](https://github.com/absinthe-graphql/absinthe/issues/1472)) ([dd09906](https://github.com/absinthe-graphql/absinthe/commit/dd09906fa564af0b7b6b3cbc4f8d9144d524dc8d))
* make document validation linear in the size of the document ([GHSA-qp6v-cp4h-xg9f](https://github.com/absinthe-graphql/absinthe/security/advisories/GHSA-qp6v-cp4h-xg9f)) ([c139a6f](https://github.com/absinthe-graphql/absinthe/commit/c139a6ff77271aad665492c98841989729f25d07)). Undefined-variable errors are now reported only against the operations that contain the variable.
* reject integers with no finite float representation ([#1457](https://github.com/absinthe-graphql/absinthe/issues/1457)) ([68486bc](https://github.com/absinthe-graphql/absinthe/commit/68486bc958ddac2d9a63525fab7855ae6670d840))
* render map scalar default values as GraphQL literals in introspection ([#1471](https://github.com/absinthe-graphql/absinthe/issues/1471)) ([220106a](https://github.com/absinthe-graphql/absinthe/commit/220106a711203e276e542675f1892c4a650f8593)), closes [#1415](https://github.com/absinthe-graphql/absinthe/issues/1415)
* stop escaping forward slashes when rendering string values ([#1475](https://github.com/absinthe-graphql/absinthe/issues/1475)) ([e8b9773](https://github.com/absinthe-graphql/absinthe/commit/e8b9773f23698c86715ec18a5de10a64a9d0d1d1))
* Update decimal dep to address CVE and update CI to use centralized workflows and docs ([#1477](https://github.com/absinthe-graphql/absinthe/issues/1477)) ([d58c058](https://github.com/absinthe-graphql/absinthe/commit/d58c058eed66f798ad8c55cdea64ae2c33f27058))
* widen Absinthe.Pipeline.run/2 error spec to the reason phases actually return ([#1468](https://github.com/absinthe-graphql/absinthe/issues/1468)) ([f766bee](https://github.com/absinthe-graphql/absinthe/commit/f766beee4061a3eb724a73ed62857e8d9d37b3dc)), closes [#1467](https://github.com/absinthe-graphql/absinthe/issues/1467)

## [1.12.0](https://github.com/absinthe-graphql/absinthe/compare/v1.11.0...v1.12.0) (2026-09-02)


### Features

* Expose oneOf via schema introspection ([#1438](https://github.com/absinthe-graphql/absinthe/issues/1438)) ([112f051](https://github.com/absinthe-graphql/absinthe/commit/112f05162ad5a70cccab614cbb30052eead2e82d))


### Bug Fixes

* allow nulls in nullable enum list defaults ([#1436](https://github.com/absinthe-graphql/absinthe/issues/1436)) ([d4c66fa](https://github.com/absinthe-graphql/absinthe/commit/d4c66faa9e642e4ad2b9b32ff12c0ef9b2a504ff))
* **compilation:** mark `middleware`, `resolve`, `resolve_type` macro ast as runtime ([#1454](https://github.com/absinthe-graphql/absinthe/issues/1454)) ([86b5158](https://github.com/absinthe-graphql/absinthe/commit/86b515832dab9100d6e704f4ea3770c869414034))
* ex_doc configuration, image path ([#1456](https://github.com/absinthe-graphql/absinthe/issues/1456)) ([3a4ebb0](https://github.com/absinthe-graphql/absinthe/commit/3a4ebb0ca87a03e96ab22e1609969aff5bf65d1e))
* Fix oneOf validation failure when used in list ([#1439](https://github.com/absinthe-graphql/absinthe/issues/1439)) ([b902386](https://github.com/absinthe-graphql/absinthe/commit/b9023869a56a822983d90880bfc21092a1a68bbf))
* wrap long input objects and lists onto multiple lines ([#1455](https://github.com/absinthe-graphql/absinthe/issues/1455)) ([20dacc6](https://github.com/absinthe-graphql/absinthe/commit/20dacc6ca8c0027461f1e1e44595f7c019cfc544))


### Performance Improvements

* Avoid rewalking the tree for suspended fields ([#1450](https://github.com/absinthe-graphql/absinthe/issues/1450)) ([de0e411](https://github.com/absinthe-graphql/absinthe/commit/de0e411f3ca4f31ad8cf5e31921c735aa3b0f986))

## [1.12.0](https://github.com/absinthe-graphql/absinthe/compare/v1.11.0...v1.12.0) (Pending)

### Features

- Significantly Improved performance when using suspended fields (Dataloader,
  Batching)
- Significantly Improved memory usage when returnign lists of scalars


## [1.11.0](https://github.com/absinthe-graphql/absinthe/compare/v1.10.0...v1.11.0) (2026-06-04)


### Features

* add description support for operations and fragments
  ([#1404](https://github.com/absinthe-graphql/absinthe/issues/1404))
  ([c029a61](https://github.com/absinthe-graphql/absinthe/commit/c029a611640a764b687f6e3b5ce647880eff99fd))
* PartitionSupervisor for subscription tasks
  ([#1416](https://github.com/absinthe-graphql/absinthe/issues/1416))
  ([18665af](https://github.com/absinthe-graphql/absinthe/commit/18665af918a1f135171feec4f6b0d494ac105339))


### Bug Fixes

* elixir 1.20 redundant clause warnings
  ([#1441](https://github.com/absinthe-graphql/absinthe/issues/1441))
  ([0fd4781](https://github.com/absinthe-graphql/absinthe/commit/0fd478115b0450cca00a3881ec756524e5c15bdc))
* Handle missing registry in Subscription.unsubscribe/2 during shutdown
  ([#1411](https://github.com/absinthe-graphql/absinthe/issues/1411))
  ([8f9816a](https://github.com/absinthe-graphql/absinthe/commit/8f9816a62de93462536e0479f91c35eb57d3dfc1))
* Prevent non-executable definitions in document pipeline
  ([f968ddf](https://github.com/absinthe-graphql/absinthe/commit/f968ddf286d464a7d90aa66696c146b2d3ee0a1c))

## [1.10.2](https://github.com/absinthe-graphql/absinthe/compare/v1.10.1...v1.10.2) (2026-05-08)

* Patch for CVE

## [1.10.1](https://github.com/absinthe-graphql/absinthe/compare/v1.9.0...v1.10.1) (2026-04-03)

* Support Decimal 3.0


### Features

* Add :registry_partition_strategy option to Absinthe.Subscription
  ([#1395](https://github.com/absinthe-graphql/absinthe/issues/1395))
  ([f6ddcc5](https://github.com/absinthe-graphql/absinthe/commit/f6ddcc5ac9be0bfa7c9c0387102be4e014fa039e))


### Bug Fixes

* camelize directive names in SDL render
  ([#1419](https://github.com/absinthe-graphql/absinthe/issues/1419))
  ([1e85ed2](https://github.com/absinthe-graphql/absinthe/commit/1e85ed27b053aff2deb0aac3b247ef0e1144e9ff))
* only null values should also trigger error
  ([#1394](https://github.com/absinthe-graphql/absinthe/issues/1394))
  ([a035261](https://github.com/absinthe-graphql/absinthe/commit/a035261bd0172d84c1d8ac72f74d72e64aaa4769))

## [1.9.0](https://github.com/absinthe-graphql/absinthe/compare/v1.8.0...v1.9.0) (2025-11-21)


### Features

* add GQL sigil to format and lint static GraphQL docs
  ([#1391](https://github.com/absinthe-graphql/absinthe/issues/1391))
  ([3aef283](https://github.com/absinthe-graphql/absinthe/commit/3aef283cb4defafba5d7755f164292ef450f8f71))

## [1.8.0](https://github.com/absinthe-graphql/absinthe/compare/v1.7.11...v1.8.0) (2025-11-05)


### Features

* **spec:** Add support for `[@one](https://github.com/one)Of` directive
  ([#1386](https://github.com/absinthe-graphql/absinthe/issues/1386))
  ([01e8e4b](https://github.com/absinthe-graphql/absinthe/commit/01e8e4b67dd8c380094cb6cf66d2a7f6da661a68))


### Bug Fixes

* **typespec:** Absinthe.Phase.Subscription.SubscribeSelf.run/2
  ([#1384](https://github.com/absinthe-graphql/absinthe/issues/1384))
  ([4230cc4](https://github.com/absinthe-graphql/absinthe/commit/4230cc4a33ec8dc00ae5f8650cb012e652780738))

## [1.7.11](https://github.com/absinthe-graphql/absinthe/compare/v1.7.10...v1.7.11) (2025-10-29)


### Bug Fixes

* SDL rendering for directives with input objects
  ([#1375](https://github.com/absinthe-graphql/absinthe/issues/1375))
  ([02b955c](https://github.com/absinthe-graphql/absinthe/commit/02b955c49e74a25e09aa00d7029d7bdce57e7b81))

## v1.7.10
- Bug Fix:
  [Set include_deprecated default value to true for backwards compatibility](https://github.com/absinthe-graphql/absinthe/pull/1333)
- Bug Fix:
  [Rename to TokenLimitEnforcementTest to fix warning](https://github.com/absinthe-graphql/absinthe/pull/1362)
- Bug Fix:
  [Replace regex with pattern as string to support OTP 28](https://github.com/absinthe-graphql/absinthe/pull/1360)
- Bug Fix:
  [Use Code.ensure_compiled! at compile time](https://github.com/absinthe-graphql/absinthe/pull/1361)

## v1.7.9
- Feature:
  [Allow config/2 to send errors in spec compliant format](https://github.com/absinthe-graphql/absinthe/pull/1341)
- Feature:
  [Add async option to Absinthe.Subscription](https://github.com/absinthe-graphql/absinthe/pull/1329)
- Bug Fix:
  [Avoid table scans on registry](https://github.com/absinthe-graphql/absinthe/pull/1330)
- Bug Fix:
  [Unregsiter duplicate (listening to the same topic) subscriptions individually](https://github.com/absinthe-graphql/absinthe/pull/1336)
- POTENTIALLY BREAKING Feature:
  [Add telemetry event on batch timeout](https://github.com/absinthe-graphql/absinthe/pull/1347).
  If you want to keep the behavior from 1.7.8, define a telemetry handler and
  attach it. For example:

```elixir
defmodule MyApp.Telemetry do
  require Logger

  def log_absinthe([:absinthe, :middleware, :batch, :timeout], _, metadata, _) do
    Logger.error("Failed to get batching result in #{metadata.timeout}ms for\nfn: #{inspect(metadata.fn)}")
  end
end

# attach

:telemetry.attach("absinthe-batch-timeout", [:absinthe, :middleware, :batch, :timeout], &MyApp.Telemetry.log_absinthe/4, nil)
```

## 1.7.8

- Bugfix: Fixes an issue where schemas would not find their types, or not be
  found at all.

## 1.7.7
- POTENTIALLY BREAKING Bug Fix:
  [Validate variable usage in nested input arguments](https://github.com/absinthe-graphql/absinthe/pull/1290).This
  could break incoming documents previously considered valid. Skip the
  Absinthe.Phase.Document.Arguments.VariableTypesMatch phase to avoid this
  check. See Absinthe.Pipeline on adjusting the document pipeline.
- #1321 resolves telemetry issues
- Various minor dependency versioning tweaks
- Handle Elixir 1.17 warnings

## 1.7.6

- Bugfix:
  [Handle non_null(list_of(:thing)) with null list elements properly](https://github.com/absinthe-graphql/absinthe/pull/1259)
- Bugfix:
  [More non null result handling improvements](https://github.com/absinthe-graphql/absinthe/pull/1275)

## 1.7.5

- Feature: Support Dataloader 2.0

## 1.7.4

- Bug Fix:
  [Bugfix: multiple pushes per client for subscriptions that have a context_id](https://github.com/absinthe-graphql/absinthe/pull/1249)

## 1.7.3

- Bug Fix:
  [OTP 26 and Elixir 1.15 tweaks](https://github.com/absinthe-graphql/absinthe/pull/1253)
- Bug Fix:
  [OTP 25 tweaks](https://github.com/absinthe-graphql/absinthe/pull/1253)
- Bug Fix:
  [Place extra error attributes in error extensions field](https://github.com/absinthe-graphql/absinthe/pull/1215)

## 1.7.2

- Bug Fix:
  [Validate type references for invalid wrapped types](https://github.com/absinthe-graphql/absinthe/pull/1195)
- Feature:
  [Add `specifiedBy` type system directive](https://github.com/absinthe-graphql/absinthe/pull/1193)
- Bug Fix:
  [Object type extensions may be empty](https://github.com/absinthe-graphql/absinthe/pull/1228)
- Bug Fix:
  [Validate input object not being an Enum](https://github.com/absinthe-graphql/absinthe/pull/1231)
- Bug Fix:
  [Deduplicate directives when building schema](https://github.com/absinthe-graphql/absinthe/pull/1242)

## 1.7.1
- Breaking Bugfix:
  [Validate repeatable directives on schemas](https://github.com/absinthe-graphql/absinthe/pull/1179)
- Breaking Bugfix:
  [Add "Objects must define fields" schema validation](https://github.com/absinthe-graphql/absinthe/pull/1167)
- Bug Fix:
  [Validate field identifier uniqueness](https://github.com/absinthe-graphql/absinthe/pull/1200)
- Bug Fix:
  [Validate type references for invalid wrapped types](https://github.com/absinthe-graphql/absinthe/pull/1195)
- Bug Fix: Adds **optional fix** for non compliant built-in scalar Int type.
  `use Absinthe.Schema, use_spec_compliant_int_scalar: true` in your schema to
  use the fixed Int type. It is also advisable to upgrade for custom types if
  you are leveraging the use of integers outside the GraphQl standard.
  [#1131](https://github.com/absinthe-graphql/absinthe/pull/1131).
- Feature:
  [Support custom opts in schema pipeline modifiers](https://github.com/absinthe-graphql/absinthe/pull/1214)
- Feature:
  [Support error tuples when scalar parsing fails](https://github.com/absinthe-graphql/absinthe/pull/1187)
- Feature:
  [Convert SDL Language.\* structs to SDL notation](https://github.com/absinthe-graphql/absinthe/pull/1160)
- Feature:
  [Support passing the resolution struct to dataloader helper callbacks](https://github.com/absinthe-graphql/absinthe/pull/1211)
- Feature:
  [Add support for type extensions](https://github.com/absinthe-graphql/absinthe/pull/1157)
- Bug Fix:
  [Add type system directives to introspection results](https://github.com/absinthe-graphql/absinthe/pull/1189)
- Bug Fix:
  [Add `__private__` field to EnumValueDefinition](https://github.com/absinthe-graphql/absinthe/pull/1148)
- Bug Fix:
  [Fix bug in Schema.**absinthe_types**(:all) for Persistent Term](https://github.com/absinthe-graphql/absinthe/pull/1161)
- Bug Fix:
  [Fix default enum value check for SDL schema's](https://github.com/absinthe-graphql/absinthe/pull/1188)
- Feature:
  [Add `import_directives` macro](https://github.com/absinthe-graphql/absinthe/pull/1158)
- Feature:
  [Support type extensions on schema declarations](https://github.com/absinthe-graphql/absinthe/pull/1176)
- Bug Fix:
  [Root objects are marked as referenced correctly](https://github.com/absinthe-graphql/absinthe/pull/1186)
- Bug Fix:
  [Prevent DDOS attacks with long queries](https://github.com/absinthe-graphql/absinthe/pull/1220)
- Feature:
  [pipeline_modifier option to Absinthe.run/3](https://github.com/absinthe-graphql/absinthe/pull/1221)
- Bug Fix:
  [Add end_time_mono to telemetry :stop events](https://github.com/absinthe-graphql/absinthe/pull/1174)

## 1.7.0

- POTENTIALLY BREAKING Bug Fix:
  [Validate variable usage in according to spec](https://github.com/absinthe-graphql/absinthe/pull/1141).
  This could break incoming documents previously considered valid. Skip the
  `Absinthe.Phase.Document.Arguments.VariableTypesMatch` phase to avoid this
  check. See `Absinthe.Pipeline` on adjusting the document pipeline.

- Feature:
  [Add GraphQL document formatter](https://github.com/absinthe-graphql/absinthe/pull/1114)
- Bug Fix:
  [Fix Phase.Schema.Validation.InputOutputTypesCorrectlyPlaced not applied to SDL schema's](https://github.com/absinthe-graphql/absinthe/pull/1142/files)
- Bug Fix:
  [Use inspect/1 to safely encode bad binary samples](https://github.com/absinthe-graphql/absinthe/pull/1121)
- Bug Fix:
  [key :is_type_of not found on Interface ](https://github.com/absinthe-graphql/absinthe/issues/1077)
- Bug Fix:
  [Validate object/interfaces implement all transitive interfaces](https://github.com/absinthe-graphql/absinthe/pull/1127)
- Bug Fix:
  [Fix check unknown types to also cover wrapped types](https://github.com/absinthe-graphql/absinthe/pull/1138)
  This could break incoming documents previously considered valid. Skip the
  `Absinthe.Phase.Validation.KnownTypeNames` phase to avoid this check. See
  `Absinthe.Pipeline` on adjusting the document pipeline.
- Bug Fix:
  [Validate field names are unique to an object, interface or an input object](https://github.com/absinthe-graphql/absinthe/pull/1135)

## 1.6.7 (Retired)

Originally included the items from 1.7.0, but the spec validation fix was
considered too impactful for a patch release.

## 1.6.6

- Feature:
  [Update telemetry dependency to stable ~> 1.0](https://github.com/absinthe-graphql/absinthe/pull/1097)
- Feature:
  [Use makeup_graphql to get GraphQL syntax highlighting in docs](https://github.com/absinthe-graphql/absinthe/pull/1099)
- Bug Fix:
  [Fix exception when field name contains all invalid characters](https://github.com/absinthe-graphql/absinthe/pull/1096)

## 1.6.5

- Bug Fix:
  [Fix interface compilation behavior difference between SDL & DSL](https://github.com/absinthe-graphql/absinthe/pull/1091)
- Bug Fix:
  [Allow SDL syntax to contain union without member types](https://github.com/absinthe-graphql/absinthe/pull/1085)
- Bug Fix:
  [Account for prototype schema when rendering SDL via mix task](https://github.com/absinthe-graphql/absinthe/pull/1086)
- Feature: Always inline functions when using persistent_term backend.
- Feature:
  [Support optional open ended scalars](https://github.com/absinthe-graphql/absinthe/pull/1069)

## 1.6.4

- Feature:
  [Compress registry tables by default](https://github.com/absinthe-graphql/absinthe/pull/1058)
- Bug Fix:
  [Fix compilation deadlocks on type imports](https://github.com/absinthe-graphql/absinthe/pull/1056)
- Bug Fix:
  [Raise a better error when string serialization fails](https://github.com/absinthe-graphql/absinthe/pull/1062)

## 1.6.3

- Bug Fix:
  [Fix unicode bug when encoding parse error](https://github.com/absinthe-graphql/absinthe/pull/1044)

## 1.6.2

- Bug Fix:
  [Fix regression in SDL rendering for enum values](https://github.com/absinthe-graphql/absinthe/pull/1041)

## 1.6.1

- Feature:
  [Improved serialization failure messages](https://github.com/absinthe-graphql/absinthe/pull/1033)
- Bug Fix:
  [Render null default values in SDL](https://github.com/absinthe-graphql/absinthe/pull/1032)
- Bug Fix:
  [Reduce memory usage of Schema.Manager](https://github.com/absinthe-graphql/absinthe/pull/1037)

## 1.6.0

- Feature:
  [Interfaces can now implement Interfaces](https://github.com/absinthe-graphql/absinthe/pull/1012),
  matching the latest spec
- Feature: Support for the
  [`repeatable` directive](https://github.com/absinthe-graphql/absinthe/pull/999)
- Feature: Enable
  [rendering](https://github.com/absinthe-graphql/absinthe/pull/1010) of Type
  System Directives in SDL based schemas.
- Feature: Correctly match
  [Introspection type specs](https://github.com/absinthe-graphql/absinthe/pull/1017)
- Bug Fix: Restore dynamic
  [description support](https://github.com/absinthe-graphql/absinthe/pull/1005)
  (Note: the `description`s are evaluated once --- at compile time)
- Bug Fix: Restore dynamic
  [default_value support](https://github.com/absinthe-graphql/absinthe/pull/1026)
  (Note: the `default_value`s evaluated once --- at compile time)
- Bug Fix: Restore dynamic
  [Enum value support](https://github.com/absinthe-graphql/absinthe/pull/1023)
  (Note: the `value` is evaluated once --- at compile time)
- Bug Fix:
  [Interface nullability](https://github.com/absinthe-graphql/absinthe/pull/1009)
  corrections
- Bug Fix: Fix
  [field listing for Inputs](https://github.com/absinthe-graphql/absinthe/pull/1015)
  that import fields
- Bug Fix: Properly
  [trim all descriptions](https://github.com/absinthe-graphql/absinthe/pull/1014)
  no matter the mechanism used to specify them
- Bug Fix: Fix incorrect specification of
  [`__TypeKind`](https://github.com/absinthe-graphql/absinthe/pull/1019)
- Bug Fix: Better match
  [introspection schema specification](https://github.com/absinthe-graphql/absinthe/pull/1029)
- Bug Fix: Add missing value to
  [`__DirectiveLocation`](https://github.com/absinthe-graphql/absinthe/pull/1020)
- Bug Fix: Fix
  [compilation problems with `import_types`](https://github.com/absinthe-graphql/absinthe/pull/1022)
- Bug Fix: Reduce
  [memory consumption of Subscriptions](https://github.com/absinthe-graphql/absinthe/pull/1006)

## 1.5.5

- Bug Fix: Fix for `nil` in
  [`ArgumentsOfCorrectType` suggestions](https://github.com/absinthe-graphql/absinthe/pull/1000)

## 1.5.4

- Feature: Ensure
  [stable ordering in introspection results](https://github.com/absinthe-graphql/absinthe/pull/997).
- Bug Fix: Fix
  [rendering of interfaces in SDL](https://github.com/absinthe-graphql/absinthe/pull/979)
- Bug Fix: Properly
  [escape single line descriptions in SDL](https://github.com/absinthe-graphql/absinthe/pull/968)
- Bug Fix: Fix
  [`:meta` on fields](https://github.com/absinthe-graphql/absinthe/pull/973)
- Bug Fix: Validate that
  [DirectivesMustBeValid](https://github.com/absinthe-graphql/absinthe/pull/954)
- Bug Fix: Handle
  [default value rendering with partial field set](https://github.com/absinthe-graphql/absinthe/pull/998)

## 1.5.3

- Bug Fix: Handle null propagation with `non_null(list_of(non_null(type)))`
  properly
- Bug Fix: Fix
  [double escaping issue](https://github.com/absinthe-graphql/absinthe/pull/962)
  with string literal arguments.

## 1.5.2

- Bug Fix: Fix issue with persistent term backend.

## 1.5.1

- Bug Fix: Enable hydrating resolve_type on unions. #938
- Bug Fix: #922

## v1.5.0 (Rc)

- Breaking Bug Fix: Variable types must align exactly with the argument type.
  Previously Absinthe allowed variables of different types to be used by
  accident as long as the data parsed.
- Feature (Experimental): `:persistent_term` based schema backend
- Breaking Change: `telemetry` event keys
  [changed](https://github.com/absinthe-graphql/absinthe/pull/901) since the
  beta release.

## v1.5.0 (Beta)

- Feature: SDL directives, other improvements
- Feature: Output rendered SDL for a schema
- Feature: Substantially lower subscription memory usage.
- Documentation: Testing guide, numerous fixes and updates
- Breaking Change: Scalar outputs are now type checked and will raise exceptions
  if the result tries to send the wrong data type in the result.
- Breaking Change: `telemetry` event names
  [changed](https://github.com/absinthe-graphql/absinthe/pull/782) from the
  `alpha` to match an emerging naming convention for tracing.
- Breaking Change: Added phase to check validity of field names according to
  GraphQL spec. Might break existing schema's. Remove the
  `Absinthe.Phase.Schema.Validation.NamesMustBeValid` from the schema pipeline
  if you want to ignore this.
- Breaking Change: To match the GraphQL spec, we
  [no longer](https://github.com/absinthe-graphql/absinthe/pull/816) add a
  non-null error when a resolver on a non-null field explicitly returns its own
  error.
- Breaking Change: Removed `Absinthe.Traversal` module

## v1.5.0 (Alpha)

Alpha 0 note: 1.5.0 alpha is safe to use on existing schemas. However, there are
no schema validations at the moment, so when writing new ones you may get
undefined behaviour if you write an invalid schema.

- COLUMN NUMBERS! The Absinthe Lexer has been rewritten using `nimble_parsec`
  and now Absinthe includes column information.
- Complete rewrite of schema internals. This fixes a number of long standing
  bugs, and provides a variety of new features
- Feature: SDL support
- Feature: Schema decorators
- Feature: Customizable subscription de-duplification. See:
  https://github.com/absinthe-graphql/absinthe/blob/main/guides/subscriptions.md#de-duplicating-updates
- Feature: Built-in `telemetry` instrumentation
  (https://github.com/beam-telemetry/telemetry)
- Breaking Change: `default_value: DateTime.utc_now()` will have its time set at
  compile time. IE: DON'T DO THIS. It only worked by accident before anyway, and
  now it no longer works, which is correct.
- Breaking change: added `node_name/0` callback to
  `Absinthe.Subscription.PubSub` behaviour. To retain old behaviour, implement
  this callback to return `Kernel.node/0`.

## v1.4

For changes pre-v1.5 see the
[v1.4](https://github.com/absinthe-graphql/absinthe/blob/v1.4/CHANGELOG.md)
branch.
