import 'dart:async';

import 'package:volley_api/volley_api.dart';

/// Work handed to `coroutine()`; may be synchronous or asynchronous.
typedef Computation<R> = FutureOr<R> Function();

/// A request sent to the coroutine executor.
sealed class CoroutineMessage implements Message {
  const CoroutineMessage();
}

/// Asks the executor to run [compute]; its [id] identifies the job.
final class CoroutineTask<R> extends CoroutineMessage with DistinctMessage {
  final Computation<R> compute;

  /// The job that started this one, if it was started inside a coroutine.
  /// Cancelling that job cancels this one too.
  final String? parentId;

  CoroutineTask(this.compute, {this.parentId});
}

/// The id of the job this isolate was spawned to run, or `null` in any other
/// isolate and on the web.
String? currentJobId;

/// Asks the executor to cancel the job with the given [id].
final class CoroutineDisposal extends CoroutineMessage
    implements DistinctMessage {
  @override
  final String id;
  const CoroutineDisposal(this.id);
}
