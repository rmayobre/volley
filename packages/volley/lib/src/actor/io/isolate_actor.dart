import 'dart:async';
import 'dart:isolate';

import 'package:meta/meta.dart';
import 'package:volley_api/volley_api.dart';

/// Converts what an isolate's `onError` port delivers (`[description,
/// stackTrace]`) into a [RemoteError].
@internal
Object isolateError(Object? message) =>
    message is List && message.length == 2
        ? RemoteError(message[0].toString(), message[1].toString())
        : message ?? StateError('actor isolate failed');

/// An [Actor] backed by a dedicated [Isolate].
///
/// Obtain an instance via the `actor` function.
///
/// If the isolate dies from an uncaught exception, the actor closes itself and
/// [closed] completes with a [RemoteError] describing the failure. Disposing
/// kills the isolate immediately, dropping any queued messages.
@internal
final class IsolateActor<I extends Message, O extends Message>
    implements Actor<I, O> {
  @override
  final Channel<I, O> channel;
  final ReceivePort responsePort;
  final Isolate isolate;
  final ReceivePort _errorPort;
  final ReceivePort _exitPort;
  final _closed = Completer<Object?>();

  /// Receives errors that don't end the isolate. `null` if they all do.
  final void Function(Object error)? _onUncaughtError;
  Object? _error;

  /// [errors] and [exits] are broadcast views of [errorPort] and [exitPort],
  /// so the same ports can be watched during startup and afterwards.
  IsolateActor({
    required this.channel,
    required this.responsePort,
    required this.isolate,
    required ReceivePort errorPort,
    required ReceivePort exitPort,
    required Stream<dynamic> errors,
    required Stream<dynamic> exits,
    void Function(Object error)? onUncaughtError,
  }) : _errorPort = errorPort,
       _exitPort = exitPort,
       _onUncaughtError = onUncaughtError {
    errors.listen((message) {
      final error = isolateError(message);
      if (_onUncaughtError case final report?) {
        report(error);
      } else {
        _error ??= error;
      }
    });
    exits.listen((_) => _close());
  }

  @override
  Future<Object?> get closed => _closed.future;

  void _close() {
    if (_closed.isCompleted) return;
    _errorPort.close();
    _exitPort.close();
    responsePort.close();
    _closed.complete(_error);
  }

  @override
  void dispose() {
    if (_closed.isCompleted) return;
    isolate.kill(priority: Isolate.immediate);
    _close();
  }
}
