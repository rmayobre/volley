# Changelog

## Unreleased

Run `build_runner` again and recompile your worker scripts after upgrading.

- `@encodable` classes can be used by workers and messages in other files. Their
  codecs are now public: `$NameToMap` and `$NameFromMap`.
- Numbers are decoded by their declared type, which makes the generated code
  work in pages compiled to WebAssembly.
- Classes that implement `MapEncodableMessage` are accepted. Before, only
  subclasses were.
- `DateTime` values keep their microseconds and whether they are UTC.
- On the web, sending an `int` beyond 2^53 throws an
  `UnsendableMessageException` instead of arriving rounded. Use `BigInt`.
- Types that are only visible through a prefixed import are written with their
  prefix. The generated code didn't compile before.
- Your own classes named `Duration`, `DateTime`, `BigInt` or `RegExp` are no
  longer mistaken for the ones from `dart:core`.

## 0.1.0

- Builder that writes `<file>.gen.dart` (a `part` file) for `@actor`,
  `@coroutine`, `@encodable` and `@singleton` declarations.
- Generates `spawn<Name>` / `launch<Name>`, web worker entrypoints
  (`<name>WorkerMain`), `toMap`/`fromMap` codecs and singleton
  `register<Name>` / `request<Name>`.
- Fails the build with a source-located error for unsupported shapes: wrong
  actor signatures, named or optional coroutine parameters, types a web worker
  cannot receive, and message constructor parameters without a matching field.
