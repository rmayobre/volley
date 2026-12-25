import 'dart:async';
import 'dart:isolate';

import 'package:volley_api/volley_api.dart';

import '../singleton.dart';
import '../singleton_host_stopped_exception.dart';
import 'singleton_host.dart';
import 'singleton_operation.dart';
import 'singleton_results.dart';

final _channels = <Type, Channel<dynamic, dynamic>>{};

/// Channels being opened, so that simultaneous first calls share one.
///
/// The callers may be in different error zones, where a shared future that
/// fails would never complete, so these always succeed and say what went wrong.
final _opening = <Type, Future<(Object, StackTrace)?>>{};

/// Sends [operation] to the singleton host. [content] is the part that came
/// from the caller, named in the error if it can't cross isolates.
void _sendToHost(SingletonOperation operation, Object content) {
  try {
    singletonHost?.sendPort.send(operation);
  } on ArgumentError catch (e) {
    throw UnsendableMessageException(content.runtimeType, e);
  }
}

/// Sends the operation built by [create] and waits for its reply on a port
/// private to this call. Throws if the host reports a failure or stops.
Future<Object?> _ask(
  SingletonOperation Function(SendPort replyTo) create,
  Object content,
) async {
  if (singletonHost == null || isSingletonHostStopped) {
    throw const SingletonHostStoppedException();
  }
  final replyPort = ReceivePort();
  final Object? reply;
  try {
    _sendToHost(create(replyPort.sendPort), content);
    reply = await untilHostStops(replyPort.first);
  } finally {
    replyPort.close();
  }
  if (reply is SingletonFailure) {
    Error.throwWithStackTrace(
      reply.error,
      StackTrace.fromString(reply.stackTrace),
    );
  }
  return reply;
}

/// Closes every cached singleton channel in this isolate, so their reply ports
/// stop keeping the isolate alive, and forgets them.
void closeSingletonChannels() {
  for (final channel in _channels.values) {
    (channel as _SingletonChannel).close();
  }
  _channels.clear();
}

Future<Channel<I, O>> singletonInstance<
  I extends Message,
  O extends Message,
  T extends Singleton<I, O>
>(T Function() build) async {
  final cached = _channels[T];
  if (cached != null) return cached as Channel<I, O>;

  // A failed build isn't cached: a later call may retry it.
  final failure =
      await (_opening[T] ??= _open<I, O, T>(build).whenComplete(() {
        _opening.remove(T);
      }));
  if (failure case (final error, final stackTrace)) {
    Error.throwWithStackTrace(error, stackTrace);
  }
  final channel = _channels[T];
  // Closed again between opening and now.
  if (channel == null) throw const SingletonHostStoppedException();
  return channel as Channel<I, O>;
}

/// Caches a channel for [T], or returns why that failed.
Future<(Object, StackTrace)?> _open<
  I extends Message,
  O extends Message,
  T extends Singleton<I, O>
>(T Function() build) async {
  try {
    await _ask(
      (replyTo) => SingletonInit<T>(T, build, replyTo: replyTo),
      build,
    );
  } catch (error, stackTrace) {
    return (error, stackTrace);
  }
  _channels[T] = _SingletonChannel<T, I, O>();
  return null;
}

/// One-shot request/response to the singleton host: the reply arrives on a
/// port private to this call.
Future<I> singletonRequest<
  I extends Message,
  O extends Message,
  T extends Singleton<I, O>
>(O message) async {
  final reply = await _ask(
    (replyTo) => SingletonMessage<O>(T, message, replyTo: replyTo),
    message,
  );
  return (reply as SingletonResponse).response as I;
}

final class _SingletonChannel<
  T extends Singleton<I, O>,
  I extends Message,
  O extends Message
>
    implements Channel<I, O> {
  final _replyPort = ReceivePort();
  final _controller = StreamController<I>.broadcast();

  _SingletonChannel() {
    _replyPort.listen((msg) {
      switch (msg) {
        case SingletonResponse():
          _controller.add(msg.response as I);
        case SingletonFailure():
          _controller.addError(
            msg.error,
            StackTrace.fromString(msg.stackTrace),
          );
      }
    });
  }

  void close() {
    _replyPort.close();
    _controller.close();
  }

  @override
  Stream<I> get messages => _controller.stream;

  @override
  void send(O message) {
    _sendToHost(
      SingletonMessage<O>(T, message, replyTo: _replyPort.sendPort),
      message,
    );
  }
}
