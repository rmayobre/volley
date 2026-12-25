# volley_workers_gen

Code generator for [`volley_workers`](../volley_workers). For a source file
`foo.dart` it writes `foo.gen.dart` (declare it with `part 'foo.gen.dart';`),
containing for each annotated function:

| Annotation | Requirements | Generated |
| --- | --- | --- |
| `@actor` | top-level function taking one `Message`, returning a `Message` (or `Future` of one) | `spawn<Name>()`, `<name>WorkerMain()` |
| `@coroutine` | top-level function, required positional parameters of any worker-transferable type, any return type | `launch<Name>(...)`, `<name>WorkerMain()` |
| `@singleton` | concrete `SerializedSingleton`/`ConcurrentSingleton` subclass with a no-argument constructor and encodable message types | `register<Name>()`, `request<Name>(message)` |
| `@encodable` | concrete class with an unnamed constructor | `toMap` / `fromMap` codecs |

Add `volley_workers_gen` and `build_runner` as dev dependencies and run
`dart run build_runner build`.

## Supported types

Messages, coroutine parameters and results can use:

- `null`, `bool`, `int`, `double`, `num`, `String` and `dart:typed_data` types
- `BigInt`, `RegExp`, `DateTime`, `Duration` and enums
- `List`, `Set`, `Iterable` and `Map<String, V>` of supported types
- `@encodable` classes, and `MapEncodableMessage` classes with a `fromMap`
  constructor or static method
- nullable versions of all of these

`Object` and `dynamic` are accepted but only checked when a message is sent.
Any other type fails the build with an error that names it.

## Sharing messages between files

An `@encodable` class can be used by workers and messages in other files. Each
file that declares one needs its own `part` directive. Import the whole file, or
list the generated functions too:

```dart
import 'messages.dart';
// or
import 'messages.dart' show Job, $JobToMap, $JobFromMap;
```

The same applies to `export`.

## Limits

- On the web, sending an `int` beyond 2^53 throws an
  `UnsendableMessageException`, because JavaScript would round it. Use `BigInt`.
- `@encodable` copies constructor parameters only. Other fields are not sent.

See the [architecture overview](../../docs/architecture.md).
