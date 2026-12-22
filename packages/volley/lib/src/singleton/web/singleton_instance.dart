import 'dart:async';

import 'package:volley_api/volley_api.dart';

import '../singleton.dart';
import '../singleton_host_stopped_exception.dart';
import '../singleton_zone.dart';

/// Shallow web implementation of [Singleton.instance].
///
/// There are no isolates on the web, so there is nothing to route across:
/// the [Singleton] instance is built once and kept in-process, and [reduce]
/// runs directly on the caller's thread.
final _instances = <Type, ZonedSingleton>{};
final _channels = <Type, Channel<dynamic, dynamic>>{};

/// Ends the `messages` stream of every singleton channel, as on the VM.
/// Requests still waiting for a reply fail, and later messages are dropped.
void closeSingletonChannels() {
  for (final channel in _channels.values) {
    (channel as _WebSingletonChannel).close();
  }
  _channels.clear();
}

/// Disposes every [Disposable] singleton and forgets all instances, so the
/// next `Singleton.instance` builds them from scratch. If some fail, the first
/// error is thrown once all have been disposed.
Future<void> disposeSingletons() async {
  final instances = _instances.values.toList();
  _instances.clear();
  (Object, StackTrace)? failure;
  for (final instance in instances) {
    final outcome = await instance.dispose();
    if (outcome.error case final error?) {
      failure ??= (error, outcome.stackTrace!);
    }
  }
  if (failure case (final error, final stackTrace)) {
    Error.throwWithStackTrace(error, stackTrace);
  }
}

Future<Channel<I, O>> singletonInstance<
  I extends Message,
  O extends Message,
  T extends Singleton<I, O>
>(T Function() build) async {
  final cached = _channels[T];
  if (cached != null) return cached as Channel<I, O>;

  final instance = _instances.putIfAbsent(T, () => ZonedSingleton(build));
  final channel = _WebSingletonChannel<I, O>(instance);
  _channels[T] = channel;
  return channel;
}

Future<I> singletonRequest<
  I extends Message,
  O extends Message,
  T extends Singleton<I, O>
>(O message) {
  final channel = _channels[T] as _WebSingletonChannel<I, O>;
  return channel.request(message);
}

final class _WebSingletonChannel<I extends Message, O extends Message>
    implements Channel<I, O> {
  final ZonedSingleton _singleton;
  final _controller = StreamController<I>.broadcast();

  /// Requests that haven't been answered yet.
  final _requests = <Completer<I>>{};

  _WebSingletonChannel(this._singleton);

  @override
  Stream<I> get messages => _controller.stream;

  /// The tail of the queue of pending messages (serialized singletons only).
  Future<void> _queue = Future<void>.value();

  void close() {
    _controller.close();
    for (final request in _requests) {
      request.completeError(
        const SingletonHostStoppedException(),
        StackTrace.current,
      );
    }
    _requests.clear();
  }

  /// Runs [message] through the singleton, honouring serialization, and passes
  /// what it did to [onOutcome]. Does nothing once the channel is closed.
  void _handle(O message, void Function(Outcome outcome) onOutcome) {
    Future<void> run() async {
      if (_controller.isClosed) return;
      final outcome = await _singleton.reduce(message);
      if (!_controller.isClosed) onOutcome(outcome);
    }

    if (_singleton.isSerialized) {
      _queue = _queue.then((_) => run());
    } else {
      scheduleMicrotask(run);
    }
  }

  /// Sends [message] and returns its own result.
  Future<I> request(O message) {
    final request = Completer<I>();
    _requests.add(request);
    _handle(message, (outcome) {
      _requests.remove(request);
      if (outcome.error case final error?) {
        request.completeError(error, outcome.stackTrace);
      } else {
        request.complete(outcome.value as I);
      }
    });
    return request.future;
  }

  @override
  void send(O message) {
    _handle(message, (outcome) {
      if (outcome.error case final error?) {
        _controller.addError(error, outcome.stackTrace);
      } else {
        _controller.add(outcome.value as I);
      }
    });
  }
}
