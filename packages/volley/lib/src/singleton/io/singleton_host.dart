import 'dart:async';
import 'dart:isolate';

import 'package:meta/meta.dart';

import '../singleton_host_stopped_exception.dart';

/// How an isolate reaches the shared singleton host, and notices its end.
@internal
final class SingletonHost {
  /// Receives the operations for the host.
  final SendPort sendPort;

  /// The control port of the host's isolate.
  final SendPort controlPort;

  const SingletonHost(this.sendPort, this.controlPort);
}

/// The host this isolate uses, or `null` if there is none (yet).
@internal
SingletonHost? singletonHost;

/// Whether [singletonHost] is known to have stopped.
@internal
bool isSingletonHostStopped = false;

/// Calls [onStopped] when [host] stops, for isolates that didn't start it.
@internal
void watchSingletonHost(SingletonHost host, void Function() onStopped) {
  late final RawReceivePort port;
  port = RawReceivePort((Object? _) {
    port.close();
    onStopped();
  });
  // Watching the host is no reason to keep this isolate running.
  port.keepIsolateAlive = false;
  Isolate(host.controlPort).addOnExitListener(port.sendPort);
}

/// Fails each call that is waiting in [untilHostStops].
final _waiting = <Completer<Never>>{};

/// Waits for [future], which depends on a reply from the host, but fails with a
/// [SingletonHostStoppedException] as soon as the host stops.
@internal
Future<T> untilHostStops<T>(Future<T> future) async {
  final stopped = Completer<Never>();
  _waiting.add(stopped);
  try {
    return await Future.any([future, stopped.future]);
  } finally {
    _waiting.remove(stopped);
  }
}

/// Fails every call that is waiting for the host.
@internal
void failWaitingCalls() {
  for (final call in _waiting.toList()) {
    if (!call.isCompleted) {
      call.completeError(
        const SingletonHostStoppedException(),
        StackTrace.current,
      );
    }
  }
}
