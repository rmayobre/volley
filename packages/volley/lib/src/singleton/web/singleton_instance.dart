import 'dart:async';

import 'package:volley_api/volley_api.dart';

import '../singleton.dart';

/// Shallow web implementation of [Singleton.instance].
///
/// There are no isolates on the web, so there is nothing to route across:
/// the [Singleton] instance is built once and kept in-process, and [reduce]
/// runs directly on the caller's thread.
final _instances = <Type, Singleton<dynamic, dynamic>>{};
final _channels = <Type, Channel<dynamic, dynamic>>{};

/// Ends the `messages` stream of every singleton channel, as on the VM.
/// Later messages sent on them are dropped.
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
    try {
      if (instance case final Disposable d) await d.dispose();
    } catch (e, st) {
      failure ??= (e, st);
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

  final instance = _instances.putIfAbsent(T, build) as T;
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
  final Singleton<I, O> _singleton;
  final _controller = StreamController<I>.broadcast();

  _WebSingletonChannel(this._singleton);

  @override
  Stream<I> get messages => _controller.stream;

  /// The tail of the queue of pending messages (serialized singletons only).
  Future<void> _queue = Future<void>.value();

  void close() => _controller.close();

  Future<void> _handle(O message) async {
    if (_controller.isClosed) return;
    try {
      final reply = await _singleton.reduce(message);
      if (!_controller.isClosed) _controller.add(reply);
    } catch (e, st) {
      if (!_controller.isClosed) _controller.addError(e, st);
    }
  }

  /// Runs [message] through the singleton, honouring serialization, and
  /// returns its own result.
  Future<I> request(O message) {
    if (_singleton is SerializedSingleton) {
      final result = _queue.then<I>((_) => _singleton.reduce(message));
      _queue = result.then<void>((_) {}, onError: (Object _) {});
      return result;
    }
    return Future<I>.microtask(() => _singleton.reduce(message));
  }

  @override
  void send(O message) {
    if (_singleton is SerializedSingleton) {
      _queue = _queue.then((_) => _handle(message));
    } else {
      scheduleMicrotask(() => _handle(message));
    }
  }
}
