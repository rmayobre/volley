import 'dart:async';
import 'dart:isolate';

import 'package:volley_api/volley_api.dart' show Disposable;

import '../init/io/bootstrapper.dart';
import '../singleton/singleton.dart';
import '../singleton/io/singleton_host.dart';
import 'coroutine_message.dart';
import 'coroutine_result.dart';

/// The singleton that runs coroutine jobs, each in its own sub-isolate.
///
/// Concurrent on purpose: a running job may start nested coroutines, which
/// come back to this same singleton and must not wait for the outer job.
final class CoroutineExecutor
    extends ConcurrentSingleton<CoroutineResult, CoroutineMessage>
    implements Disposable {
  /// Jobs that have been accepted and haven't finished, by id.
  final _jobs = <String, _Job>{};

  /// Cancelled jobs whose isolate hasn't exited yet. It may have started a
  /// nested job just before it was killed; that one must not run either.
  final _dying = <String>{};

  /// Receives the id of each job in [_dying] once its isolate has exited.
  late final _exits = RawReceivePort((Object? id) => _dying.remove(id));

  /// Kills every running job (used by `Bootstrapper.shutdown()`).
  @override
  void dispose() {
    _jobs.keys.toList().forEach(_cancel);
    _exits.close();
  }

  /// Cancels the job [id], if it is still unfinished, and every job it started.
  void _cancel(String id) {
    final job = _jobs.remove(id);
    if (job == null) return;
    job.isCancelled = true;
    _dying.add(id);
    if (job.isolate case final isolate?) _kill(id, isolate);
    // Makes the pending `resultPort.first` throw a StateError, which lets the
    // task's reduce() return a cancelled result.
    job.resultPort.close();
    _cancelChildren(id);
  }

  /// Cancels the jobs that the job [id] started.
  void _cancelChildren(String id) {
    final children = [
      for (final MapEntry(:key, :value) in _jobs.entries)
        if (value.parentId == id) key,
    ];
    children.forEach(_cancel);
  }

  void _kill(String id, Isolate isolate) {
    isolate.addOnExitListener(_exits.sendPort, response: id);
    isolate.kill(priority: Isolate.immediate);
  }

  /// Starts a job ([CoroutineTask]) or cancels one ([CoroutineDisposal]).
  ///
  /// A disposal that arrives while the task's isolate is still spawning marks
  /// the job, so the isolate is killed as soon as it exists.
  @override
  Future<CoroutineResult<dynamic>> reduce(CoroutineMessage message) async {
    switch (message) {
      case CoroutineDisposal():
        _cancel(message.id);
        return CoroutineResult.cancelled(message.id);

      case CoroutineTask(:final id, :final parentId):
        if (_dying.contains(parentId)) return CoroutineResult.cancelled(id);

        final job = _jobs[id] = _Job(parentId);
        try {
          final isolate = await Isolate.spawn(
            _runInSubIsolate,
            _SubIsolateArgs(
              id,
              message.compute,
              job.resultPort.sendPort,
              singletonHost!,
            ),
            // An error nobody caught arrives as a two-element list, and the
            // exit of the isolate as null. Without these, a job whose isolate
            // dies would never finish.
            onError: job.resultPort.sendPort,
            onExit: job.resultPort.sendPort,
          );
          if (job.isCancelled) {
            _kill(id, isolate);
            return CoroutineResult.cancelled(id);
          }
          job.isolate = isolate;

          final Object? raw = await job.resultPort.first;
          isolate.kill();
          switch (raw) {
            case _Success(:final value):
              return CoroutineResult(id, value);
            case _ComputationError(:final error, :final stackTrace):
              return CoroutineResult.failed(id, error, stackTrace);
            case [final String error, final String? stackTrace]:
              _cancelChildren(id);
              final stackText = stackTrace ?? '';
              return CoroutineResult.failed(
                id,
                RemoteError(error, stackText),
                stackText,
              );
            default:
              _cancelChildren(id);
              return CoroutineResult.failed(
                id,
                StateError('The coroutine isolate exited without a result.'),
                '',
              );
          }
        } on StateError {
          if (!job.isCancelled) rethrow;
          return CoroutineResult.cancelled(id);
        } finally {
          job.resultPort.close();
          _jobs.remove(id);
        }
    }
  }
}

/// An unfinished coroutine.
final class _Job {
  final String? parentId;
  final resultPort = ReceivePort();

  /// `null` while the isolate is still being spawned.
  Isolate? isolate;
  bool isCancelled = false;

  _Job(this.parentId);
}

/// Entry point executed inside each per-job sub-isolate.
@pragma('vm:entry-point')
void _runInSubIsolate(_SubIsolateArgs args) async {
  // Bootstrap the sub-isolate so that nested coroutine() calls work.
  singletonHost = args.host;
  currentJobId = args.jobId;
  // The executor lives in the host, so nobody is left to receive the result.
  watchSingletonHost(args.host, Isolate.exit);
  await Bootstrapper.initialize();
  try {
    args.resultPort.send(_Success(await args.compute()));
  } catch (e, st) {
    final stackText = st.toString();
    try {
      args.resultPort.send(_ComputationError(e, stackText));
    } on ArgumentError {
      // The error object itself can't cross the isolate boundary (e.g. it
      // holds a closure); fall back to a text description of it.
      args.resultPort.send(
        _ComputationError(RemoteError(e.toString(), stackText), stackText),
      );
    }
  }
}

final class _SubIsolateArgs {
  final String jobId;
  final FutureOr<dynamic> Function() compute;
  final SendPort resultPort;
  final SingletonHost host;

  const _SubIsolateArgs(this.jobId, this.compute, this.resultPort, this.host);
}

/// Wraps a result, so that a `null` or list result can't be mistaken for the
/// exit of the isolate or an uncaught error.
final class _Success {
  final Object? value;

  const _Success(this.value);
}

final class _ComputationError {
  final Object error;
  final String stackTrace;

  const _ComputationError(this.error, this.stackTrace);
}
