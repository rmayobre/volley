# volley_workers

Web Worker backed actors and coroutines for [volley](../volley), built on the
`volley_api` interfaces. On the VM the same code runs on isolates through
`volley`. Use it with [`volley_workers_gen`](../volley_workers_gen), which
generates the plumbing from annotated functions.

## Install

```
dart pub add volley_workers dev:volley_workers_gen dev:build_runner
```

## Usage

```dart
import 'package:volley_workers/volley_workers.dart';

part 'workers.gen.dart';

@encodable
final class Ping implements Message {
  final String text;
  const Ping(this.text);
}

@encodable
final class Pong implements Message {
  final String text;
  const Pong(this.text);
}

@actor
Future<Pong> echo(Ping ping) async => Pong(ping.text.toUpperCase());

@coroutine
Future<int> sum(List<int> values) async => values.fold<int>(0, (a, b) => a + b);
```

`dart run build_runner build` generates `workers.gen.dart` with
`spawnEcho()` (returns an `Actor<Pong, Ping>`), `launchSum(values)` (returns a
`Coroutine<int>`), and `echoWorkerMain()` / `sumWorkerMain()`.

## Web workers

Each worker needs its own entrypoint that calls the generated `*WorkerMain`:

```dart
// echo_worker.dart
import 'workers.dart';
void main() => echoWorkerMain();
```

Compile it and pass its URL as `workerScript` (default `echo.worker.js`):

```
dart compile js -o echo.worker.js echo_worker.dart
```

Actor messages and coroutine arguments/results cross the worker boundary as
JS-safe values. `@encodable` classes get generated codecs; coroutines
accept primitives, lists, maps, typed data, enums, `DateTime`, `Duration`,
`BigInt`, `RegExp` and message classes.

## Singletons

Annotate a `Singleton` subclass with `@singleton` to share it with workers. On
the web the instance lives on the page and workers reach it by message
passing; on the VM every isolate shares one instance.

```dart
@singleton
final class Counter extends SerializedSingleton<Total, Add> { ... }

@actor
Future<Total> accumulate(Add add) => requestCounter(add);
```

## Errors

- **Actor:** if the function throws, the actor closes and `Actor.closed`
  completes with the error.
- **Coroutine:** if the function throws, `result` fails with the error.
- **Singleton:** if `reduce` throws, the future from `request<Name>` fails and
  the singleton keeps running.

Errors that cross a web worker boundary arrive as a `StateError` holding the
original error's text, without its type or stack trace. Don't rely on catching
a specific exception type if the code also runs on the web; return failures you
need to tell apart as part of the message.

A missing worker script makes `spawn<Name>()` or `result` fail with a
`StateError`. Sending an actor a message that can't cross the boundary throws an
`UnsendableMessageException`. For a coroutine, `launch<Name>()` throws it or
`result` fails with it.

## WebAssembly

The page can be compiled to JavaScript or to WebAssembly
(`flutter build web --wasm`). Worker scripts are always compiled with
`dart compile js`.

In a WebAssembly page, numbers in `num`, `Object` or `dynamic` fields arrive as
`double`. Declare `int` or `double` to get the type you sent.

## Examples and tests

See `example/` and `test/`. The browser tests load compiled worker scripts and
must be run from this directory:

```
tool/build_test_workers.sh
dart test -p chrome test/web
```

See the [architecture overview](../../docs/architecture.md).
