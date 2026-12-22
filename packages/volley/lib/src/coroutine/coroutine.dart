import 'dart:async';

import 'package:volley_api/volley_api.dart';

import '../init/bootstrapper.dart';
import 'coroutine_impl.dart';
import 'coroutine_message.dart';
import 'coroutine_result.dart';

export 'coroutine_message.dart' show Computation;

/// Runs [compute] concurrently and returns a handle to its outcome.
///
/// On native platforms the work runs in its own short-lived isolate (managed
/// by a shared executor), so [compute] must be a top-level or static function,
/// or a closure that captures only sendable values, and its result must be
/// sendable. On the web it runs on the main thread.
///
/// `Bootstrapper.initialize()` must have completed before the first call.
///
/// [Coroutine.result] completes with the return value, or with the error
/// [compute] threw. Disposing a running coroutine cancels it and fails
/// `result` with a `CoroutineDisposedException`. Coroutines may start further
/// coroutines.
///
/// ```dart
/// final c = coroutine(() => heavyWork());
/// print(await c.result);
/// ```
Coroutine<R> coroutine<R>(Computation<R> compute) {
  final channel = Bootstrapper.coroutineChannel;
  final job = CoroutineTask(compute);
  final impl = CoroutineImpl<R>(channel, job.id);

  StreamSubscription<CoroutineResult>? subscription;
  subscription = channel.messages.listen((message) {
    if (message.id != job.id) return;
    subscription?.cancel();
    if (message.isCancelled) return;
    if (message.isFailed) {
      impl.completeError(
        message.error!,
        message.stackTrace == null
            ? null
            : StackTrace.fromString(message.stackTrace!),
      );
    } else {
      impl.complete(message.value as R);
    }
  });

  // Cancel the subscription once the result settles (normal completion or
  // CoroutineDisposedException), so we don't leave a dangling listener.
  // `whenComplete` returns a new future that re-emits the error, so mark it
  // as handled; callers observe the error through `impl.result` itself.
  impl.result.whenComplete(() => subscription?.cancel()).ignore();

  channel.send(job);
  return impl;
}
