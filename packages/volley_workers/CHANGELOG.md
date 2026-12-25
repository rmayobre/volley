# Changelog

## Unreleased

- Exports `SingletonHostStoppedException`.
- Web: the page can be compiled to WebAssembly (`flutter build web --wasm`).
- Web: a reply that can't be decoded closes the actor with the error, instead of
  being lost.
- Web: a worker script that loads but never becomes ready fails with a
  `TimeoutException` instead of hanging. `workerStartupTimeout` sets the limit
  (30 seconds by default).
- Web: replies an actor sends before anyone listens to `messages` are kept for
  the first listener, as on the VM. They used to be dropped.

## 0.1.0

- Annotations `@actor`, `@coroutine`, `@encodable` and `@singleton`, read by
  `volley_workers_gen`.
- Runtime for the generated code: on the VM it runs on `volley` isolates; on the
  web it runs in Web Workers (`package:web`) with a small message protocol.
- Web actors handle one message at a time, in order; disposing terminates the
  worker. Web coroutines fail `result` with `CoroutineDisposedException` when
  disposed.
- Page-owned singletons: workers reach `@singleton` classes through
  `request<Name>`, so every context shares one instance. `registerSingleton`
  exposes a singleton to workers.
