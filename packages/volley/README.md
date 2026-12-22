# volley

Standard implementation of the volley concurrency framework: `actor()`,
`coroutine()`, and `Singleton`, backed by real `dart:isolate`s on native
platforms and in-process (main thread) implementations on the web. Real Web
Workers are not part of this package.

Re-exports everything from [`volley_api`](../volley_api), so importing
`package:volley/volley.dart` is enough for both the interfaces and the
implementation.

## Setup and shutdown

Call `Bootstrapper.initialize()` once, before using `coroutine()` or
`Singleton.instance()` (`actor()` calls it for you). It is safe to call more
than once.

```dart
import 'package:volley/volley.dart';

void main() async {
  await Bootstrapper.initialize();
  // ... actor()/coroutine()/Singleton.instance() are safe to use from here.

  await Bootstrapper.shutdown(); // lets the program exit on its own
}
```

On native platforms the shared singleton host runs in its own isolate, which
keeps the process alive after `main` returns. `Bootstrapper.shutdown()` stops
it: it fails unfinished coroutines with a `CoroutineDisposedException` and
waiting singleton calls with a `SingletonHostStoppedException`, calls
`dispose()` on every singleton that implements `Disposable`, and stops the
host. Dispose your actors yourself first. After `shutdown()` you may call
`initialize()` again; singletons then start from scratch. Only the isolate that
called `initialize()` first (normally the main one) can shut down. Actors that
are still running can't use singletons or coroutines anymore; create new ones.

If the host dies by itself, for example because a singleton calls
`Isolate.exit()`, the same exception is thrown and the next `initialize()` or
singleton call in the main isolate starts a new host.

## The three primitives

### `actor<I, O>(reducer)`

A dedicated isolate running one `FutureOr<I> Function(O)` reducer for its
whole lifetime, talking back over `Actor.channel`. Type parameters follow
`Channel`'s convention from the caller's side: `I` is what you *receive*
(the reducer's output) and `O` is what you *send* (the reducer's input).
Messages are handled one at a time, in order, on both VM and web, so
responses arrive in the order the messages were sent even for asynchronous
reducers. If the reducer throws, the actor closes itself and `Actor.closed` completes
with the error (`null` after a normal `dispose()`).

```dart
import 'package:volley/volley.dart';

final class Text implements Message {
  final String value;
  const Text(this.value);
}

Text shout(Text message) => Text(message.value.toUpperCase());

void main() async {
  final a = await actor<Text, Text>(shout);
  final reply = a.channel.messages.first;
  a.channel.send(const Text('hello'));
  print((await reply).value); // prints: HELLO

  await a.dispose();
  await Bootstrapper.shutdown(); // lets the program exit
}
```

Both types must implement `Message`, so wrap plain values such as a `String` in
a message class.

**`reducer` must be a top-level or static function** — a closure capturing
mutable state can't be transferred across the isolate boundary.

### `coroutine<R>(compute)`

A single, one-shot computation. The request goes to a shared coroutine
executor (a singleton in the shared host isolate, set up once) which runs each
job in its own short-lived isolate, so jobs run in parallel and can be
cancelled by disposing the `Coroutine`. On the web the computation runs on the
main thread:

```dart
final sum = await coroutine(() => _sumRange(0, 500000)).result;
```

If the computation throws, `result` completes with that error (its type and
stack trace are preserved when the error can cross isolates; otherwise a
`RemoteError` describing it).

On native platforms an error that nobody catches, such as one thrown in a timer
or by a future you didn't await, ends the job's isolate. `result` then fails
with a `RemoteError`, and the coroutines that job started are cancelled.

Fire several off concurrently with `Future.wait` before awaiting any one of
them — see
[`example/concurrent_coroutines.dart`](example/concurrent_coroutines.dart).

### `SerializedSingleton<I, O>` / `ConcurrentSingleton<I, O>`

A stateful reducer (`FutureOr<I> reduce(O event)`: `I` is what callers
receive, `O` is what they send) with exactly one live instance per subtype, shared across
every isolate (native) or the single main thread (web) that resolves it:

```dart
sealed class CounterEvent implements Message {}
final class Increment implements CounterEvent { const Increment(); }
final class CounterState implements Message {
  final int count;
  const CounterState(this.count);
}

final class Counter extends SerializedSingleton<CounterState, CounterEvent> {
  int _count = 0;

  @override
  CounterState reduce(CounterEvent event) {
    switch (event) {
      case Increment(): _count++;
    }
    return CounterState(_count);
  }
}

final channel = await Singleton.instance<CounterState, CounterEvent, Counter>(Counter.new);
channel.send(const Increment());
```

If a singleton's `reduce` throws, the singleton (and everything else) keeps
running and the error is delivered as an **error event on the channel's
`messages` stream**, with its original stack trace. As with any stream error,
it is uncaught (and ends a Dart program) unless a listener handles it, so pass
an `onError`:

```dart
channel.messages.listen(print, onError: (Object e, StackTrace s) => log(e));
```

Replies aren't tied to the message that caused them: every listener on a
channel sees every reply and error for that singleton. If it fails to build, `Singleton.instance` throws.

When you need the reply to one specific message (for example, several callers
share a singleton), use `Singleton.request` instead. It sends one message and
returns the reply to that call, in order for a `SerializedSingleton`:

```dart
final state = await Singleton.request<CounterState, CounterEvent, Counter>(
  Counter.new,
  const Increment(),
);
print(state.count);
```

An error thrown by `reduce` completes the returned future with that error.

Errors that nothing catches, such as one thrown in a timer the singleton
started, have no caller to go to. Override `onUncaughtError` to clean up after
them. The singleton and all others keep running:

```dart
@override
void onUncaughtError(Object error, StackTrace stackTrace) {
  _timer?.cancel();
  _count = 0;
}
```

Without an override, the error is reported as uncaught to the main isolate (or
the page on the web), which ends a plain Dart program unless something handles
it there.

Every singleton runs in its own error zone for this. Create the futures it
awaits inside the singleton: one that was created elsewhere, such as in a global
variable, never completes for the singleton if it fails.

Pick the flavour that matches how `reduce` uses `await`:

| | `SerializedSingleton` | `ConcurrentSingleton` |
|---|---|---|
| Messages | one at a time, in send order | each starts immediately and may overlap |
| Replies | in send order | in completion order |
| `reduce` must be re-entrancy safe | no | yes (don't check, `await`, then act on the stale check) |
| Called back from inside its own `reduce` | **deadlocks** | fine |
| Use for | stateful logic that awaits | stateless or re-entrancy-safe work |

A `reduce` with no `await` can't overlap with itself, so both behave the
same for it. Different singletons never wait for each other. (`Singleton`
itself is sealed: extend one of the two flavours.)

Every subsequent call to `Singleton.instance<...>()` with the same type
returns the *same* cached channel and ignores the `build` factory — the
class only reads it on first access. Calling `Singleton.instance` from
inside another `actor()`'s isolate resolves to the same shared instance as
the main isolate, since `Bootstrapper` forwards the singleton actor's
`SendPort` into every isolate it spawns.

See [`example/actor_singleton.dart`](example/actor_singleton.dart) for a
worked end-to-end example proving state is shared between the main isolate
and a worker actor.

## The stub/io/web conditional-export pattern

`actor()` and `Bootstrapper` are each three files behind one switchboard —
`stub/` (throws `UnimplementedError`), `io/` (real isolates), `web/` (an
in-process implementation on the main thread) — selected at compile time with
a conditional export (`dart.library.io` / `dart.library.js_interop`).

## Platform differences

The API is the same everywhere, but the web has no isolates, so this package
runs everything there on the main thread:

| | Native (VM) | Web |
|---|---|---|
| Actors and coroutines | their own isolate, in parallel | the main thread; heavy work blocks the page |
| Singletons | a shared host isolate | the main thread |
| Messages | copied, so changes made after sending aren't seen | passed by reference |
| Reducers and computations | must be sendable to an isolate | any closure works |
| Disposing a running coroutine | kills the work | the work runs to its end and its result is dropped |
| Uncaught error in a coroutine, such as in a timer | fails the coroutine | an uncaught error of the page |
| Error that closed an actor (`Actor.closed`) | a `RemoteError` describing it | the original error object |
| Program exit | needs `Bootstrapper.shutdown()` | not applicable |

Write to the stricter native rules and the same code works on both. For real
parallelism in the browser, use [`volley_workers`](../volley_workers).

## Testing

`dart test` runs each test on the VM and in Chrome (`dart_test.yaml`). Tests
live in `test/common/` (both platforms), `test/vm/` (needs `dart:isolate` or
`dart:io`) and `test/web/` (browser only), selected with `@TestOn`. Use
`dart test -p vm` if no browser is installed.

## Best practices

- **`Bootstrapper.initialize()` is safe to repeat.** `actor()` and
  `Singleton.instance()` call it for you; `coroutine()` needs it to have run,
  so `await Bootstrapper.initialize()` once at startup. Spawned isolates
  bootstrap themselves.
- **Call `Bootstrapper.shutdown()` when you're done** so a native program can
  exit on its own (or call `exit`). Dispose your actors first.
- **Keep `actor()` reducers top-level or static** if the code runs on native
  platforms. If you need captured context, pass it as part of the message
  instead of closing over it. (On the web a closure works, since nothing is
  sent to another isolate, but code that must run on both shouldn't rely on
  it.)
- **Prefer `coroutine()` over `actor()` for one-shot work.** A coroutine
  needs no handshake, is cancelled by `dispose()` and cleans up its isolate
  when finished; an `actor()` is meant for long-lived state and must be
  disposed by you.
- **Dispose actors you spawn.** `Actor` implements `Disposable` — an
  undisposed `actor()` leaves its isolate running until you dispose it or the
  program exits. Watch `Actor.closed` to learn when, and why, an actor stopped.
- **Choose the right singleton flavour.** Use `SerializedSingleton` unless
  `reduce` is stateless, re-entrancy safe, or must be called back from inside
  itself. Singletons that implement `Disposable` are disposed by
  `Bootstrapper.shutdown()`.
- **Handle singleton errors.** Give every `channel.messages.listen` an
  `onError`.
- **Don't invent a fourth `stub/io/web` variant ad hoc.** Follow the
  existing pattern so platform selection stays consistent across the whole
  workspace.
