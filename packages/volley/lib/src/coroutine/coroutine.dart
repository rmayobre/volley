import 'dart:async';

import 'package:volley_api/volley_api.dart';

import '../init/bootstrapper.dart';
import '../singleton/singleton_host_stopped_exception.dart';
import 'coroutine_impl.dart';
import 'coroutine_message.dart';
import 'coroutine_result.dart';

export 'coroutine_message.dart' show Computation;

/// Runs [compute] concurrently and returns a handle to its outcome.
///
/// On native platforms the work runs in its own short-lived isolate (managed
/// by a shared executor), so [compute] must be a top-level or static function,
/// or a closure that captures only sendable values, and its result must be
/// sendable; otherwise this throws an `UnsendableMessageException`. On the web
/// it runs on the main thread.
///
/// `Bootstrapper.initialize()` must have completed before the first call.
///
/// [Coroutine.result] completes with the return value, or with the error
/// [compute] threw. Disposing a running coroutine cancels it and fails
/// `result` with a `CoroutineDisposedException`. If the singleton host stops,
/// `result` fails with a [SingletonHostStoppedException]. Coroutines may start further
/// coroutines; on native platforms, disposing one also cancels those it started
/// that are still running.
///
/// ```dart
/// final c = coroutine(() => heavyWork());
/// print(await c.result);
/// ```
Coroutine<R> coroutine<R>(Computation<R> compute) {
  final channel = Bootstrapper.coroutineChannel;
  final job = CoroutineTask(compute, parentId: currentJobId);
  final impl = CoroutineImpl<R>(channel, job.id);

  StreamSubscription<CoroutineResult>? subscription;
  subscription = channel.messages.listen((message) {
    if (message.id != job.id) return;
    subscription?.cancel();
    if (message.isCancelled) {
      // Already settled if it was disposed here; otherwise the executor
      // cancelled it, because the host is shutting down.
      impl.completeError(const CoroutineDisposedException());
    } else if (message.isFailed) {
      impl.completeError(
        message.error!,
        message.stackTrace == null
            ? null
            : StackTrace.fromString(message.stackTrace!),
      );
    } else {
      impl.complete(message.value as R);
    }
    // The channel closes when the host, which runs the executor, stops.
  }, onDone: () => impl.completeError(const SingletonHostStoppedException()));

  // Cancel the subscription once the result settles (normal completion or
  // CoroutineDisposedException), so we don't leave a dangling listener.
  // `whenComplete` returns a new future that re-emits the error, so mark it
  // as handled; callers observe the error through `impl.result` itself.
  impl.result.whenComplete(() => subscription?.cancel()).ignore();

  try {
    channel.send(job);
  } catch (error, stackTrace) {
    // The job never started: settle the handle so nothing keeps tracking it.
    impl.completeError(error, stackTrace);
    rethrow;
  }
  return impl;
}
