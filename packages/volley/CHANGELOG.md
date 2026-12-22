## Unreleased

- `Singleton.onUncaughtError`: override it to handle errors that nothing
  catches, such as one thrown in a timer. By default they are reported as
  uncaught to the main isolate. They used to stop the singleton host, which left
  every later singleton call and coroutine hanging.
- Each singleton runs in its own error zone. Awaiting a future that was created
  outside the singleton never completes if that future fails.
- Calls that wait for a singleton fail with a `SingletonHostStoppedException`
  when `Bootstrapper.shutdown()` runs or the singleton host dies. They used to
  hang and keep the program running. After the host died, `initialize()` starts
  a new one.
- A coroutine started inside an actor fails when `Bootstrapper.shutdown()`
  cancels it. It used to hang.
- Disposing a coroutine also cancels the coroutines it started that are still
  running (native platforms).
- A coroutine fails when its isolate dies before returning a result: with a
  `RemoteError` after an error nobody caught, such as one thrown in a timer, or
  with a `StateError` after `Isolate.exit()`. Coroutines it started are
  cancelled. It used to hang (native platforms).
- `Bootstrapper.shutdown()` disposes every singleton even if one throws, and
  finishes shutting down. It then throws the first such error, which native
  platforms used to hide.
- `actor()`, `coroutine()`, `Singleton.instance`, `Singleton.request` and
  singleton channels throw an `UnsendableMessageException` for content that
  can't cross isolates, instead of an `ArgumentError`.
- Programs can exit after such a failure, or after simultaneous first calls to
  `Singleton.instance`; both left a port open. Simultaneous calls now return the
  same channel.
- Web: replies an actor sends before anyone listens to `messages` are kept for
  the first listener, as on native platforms. They used to be dropped.
- Web: `Bootstrapper.shutdown()` ends the `messages` stream of singleton
  channels, as on native platforms.

## 0.1.0

- `Singleton.request<I, O, T>(build, message)`: sends one message to a
  singleton and returns the reply to that call. Unlike the channel from
  `Singleton.instance`, concurrent callers cannot receive each other's replies.
- `actor<I, O>(reducer)`: an isolate-backed actor on native platforms, a
  main-thread actor on the web. Messages are handled one at a time, in order.
  A reducer that throws closes the actor: `Actor.closed` completes with the
  error (a `RemoteError` on native). `actor()` throws instead of hanging if its
  isolate dies while starting.
- `coroutine<R>(compute)`: one-shot work on a shared executor isolate. A
  computation that throws fails `result` with the original error and stack
  trace (a `RemoteError` if the error can't cross isolates). Disposing a
  coroutine kills its work.
- `Singleton<I, O>` is sealed; extend `SerializedSingleton` (one message at a
  time, replies in send order) or `ConcurrentSingleton` (calls may overlap).
  Failures in `reduce` or in building a singleton are reported as error events
  on the channel stream (or as a thrown error from `Singleton.instance`) and no
  longer take down the shared singleton host.
- Type parameters follow `Channel`'s convention: `I` is what the caller
  receives and `O` is what it sends, for `Actor`, `Singleton` and
  `Singleton.instance`.
- `Bootstrapper.initialize()` is idempotent and concurrency-safe;
  `actor()` and `Singleton.instance()` call it for you.
  `Bootstrapper.shutdown()` stops the singleton host, kills unfinished
  coroutines and disposes `Disposable` singletons so a program can exit.
- Tests run on the VM and in Chrome (`test/common`, `test/vm`, `test/web`).

## 0.0.1

- Initial version: isolate-based actors, coroutines and singletons.
