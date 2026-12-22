import 'dart:async';

/// How long a web worker may take to load its script and report that it is
/// ready. Defaults to 30 seconds.
///
/// After that, `spawn<Name>()` or the coroutine's `result` fails with a
/// [TimeoutException] and the worker is terminated. The usual cause is a script
/// that never calls its `<name>WorkerMain()`. Raise it for large scripts on slow
/// connections; it applies to workers started afterwards. Unused on the VM.
Duration workerStartupTimeout = const Duration(seconds: 30);
