import 'dart:async';

import 'package:meta/meta.dart';
import 'package:volley_api/volley_api.dart';

/// An in-process [Channel] for the web.
///
/// Messages passed to [send] are handed to [onSend]; whatever the owner passes
/// to [emit] is delivered on [messages].
///
/// Like an isolate's receive port, messages emitted before anyone listens are
/// kept and delivered to the first listener. After that [messages] behaves as
/// an ordinary broadcast stream.
@internal
final class WebStreamChannel<I extends Message, O extends Message>
    implements Channel<I, O>, Disposable {
  final void Function(O message) _onSend;
  final _inbound = StreamController<I>();
  bool _closed = false;

  /// Creates a channel that passes everything sent on it to [onSend].
  WebStreamChannel({required void Function(O message) onSend})
    : _onSend = onSend;

  @override
  late final Stream<I> messages = _inbound.stream.asBroadcastStream();

  /// Delivers [message] to listeners of [messages]. Ignored once closed.
  void emit(I message) {
    if (!_closed) _inbound.add(message);
  }

  /// Sending to a closed channel drops the message, like sending to a dead
  /// isolate.
  @override
  void send(O message) {
    if (!_closed) _onSend(message);
  }

  @override
  Future<void> dispose() async {
    if (_closed) return;
    _closed = true;
    // Not awaited: without a listener, close() never completes.
    unawaited(_inbound.close());
  }
}
