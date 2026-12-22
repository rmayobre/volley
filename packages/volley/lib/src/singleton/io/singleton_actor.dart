import 'dart:isolate';

import 'package:meta/meta.dart';
import 'package:volley_api/volley_api.dart';

import '../../actor/io/actor.dart' show spawnActor;
import '../singleton.dart';
import '../singleton_zone.dart';
import 'singleton_operation.dart';
import 'singleton_results.dart';

final _singletons = <Type, ZonedSingleton>{};

/// The tail of each [SerializedSingleton]'s queue of pending messages.
final _queues = <Type, Future<void>>{};

/// Runs [task] after every earlier task for [type] has finished.
///
/// [task] must not throw (a [ZonedSingleton] never does), so the
/// queue can never get stuck on a failure.
Future<T> _enqueue<T>(Type type, Future<T> Function() task) {
  final previous = _queues[type] ?? Future<void>.value();
  final result = previous.then((_) => task());
  _queues[type] = result.then<void>((_) {}, onError: (_) {});
  return result;
}

/// Converts what a singleton did into the message sent to the caller.
SingletonResult _toResult(
  Outcome outcome,
  SingletonResult Function(Object? value) onSuccess,
) => switch (outcome) {
  (value: _, error: final error?, :final stackTrace) => SingletonFailure(
    error,
    stackTrace.toString(),
  ),
  (:final value, error: _, stackTrace: _) => onSuccess(value),
};

/// Runs inside the shared singleton actor's isolate.
///
/// Build and reduce failures are reported to the caller as a
/// [SingletonFailure]. Errors that nobody caught go to
/// [Singleton.onUncaughtError]; those that are still unhandled after that are
/// passed to [onUncaughtError] in the isolate that calls this, and don't stop
/// the host.
@internal
Future<Actor<SingletonResult, SingletonOperation>> spawnSingletonActor(
  void Function(Object error) onUncaughtError,
) {
  return spawnActor<SingletonResult, SingletonOperation>(
    _handle,
    isHost: true,
    onUncaughtError: onUncaughtError,
  );
}

Future<SingletonResult> _handle(SingletonOperation message) async {
  switch (message) {
    case SingletonInit<Singleton<Message, Message>>():
      SingletonResult result;
      try {
        _singletons.putIfAbsent(
          message.singletonType,
          () => ZonedSingleton(message.build),
        );
        result = SingletonConstructed();
      } catch (e, st) {
        result = SingletonFailure(e, st.toString());
      }
      return _reply(message.replyTo, result);
    case SingletonShutdown():
      SingletonResult result = SingletonStopped();
      for (final singleton in _singletons.values.toList()) {
        final outcome = await singleton.dispose();
        // Keep going, so one bad dispose doesn't leak the others, and report
        // the first failure to the caller.
        if (result is! SingletonFailure) {
          result = _toResult(outcome, (_) => SingletonStopped());
        }
      }
      _singletons.clear();
      _queues.clear();
      return _reply(message.replyTo, result);
    case SingletonMessage():
      final singleton = _singletons[message.singletonType];
      if (singleton == null) {
        return _reply(
          message.replyTo,
          SingletonFailure(
            StateError('Singleton ${message.singletonType} is not registered'),
            StackTrace.current.toString(),
          ),
        );
      }
      Future<Outcome> reduce() => singleton.reduce(message.message);
      final outcome =
          await (singleton.isSerialized
              ? _enqueue(message.singletonType, reduce)
              : reduce());
      return _reply(
        message.replyTo,
        _toResult(outcome, (value) => SingletonResponse(value as Message)),
      );
  }
}

/// Sends [result] to [replyTo] and returns what was actually sent.
///
/// If [result] can't cross the isolate boundary, a [SingletonFailure]
/// describing that is sent instead.
SingletonResult _reply(SendPort? replyTo, SingletonResult result) {
  if (replyTo == null) return result;
  try {
    replyTo.send(result);
    return result;
  } on ArgumentError catch (e) {
    final SingletonResult fallback = switch (result) {
      SingletonFailure() => result.asRemoteError(),
      SingletonResponse(:final response) => SingletonFailure(
        UnsendableMessageException(response.runtimeType, e),
        StackTrace.current.toString(),
      ),
      _ => SingletonFailure(e, StackTrace.current.toString()),
    };
    try {
      replyTo.send(fallback);
    } on ArgumentError {
      replyTo.send(
        fallback is SingletonFailure ? fallback.asRemoteError() : fallback,
      );
    }
    return fallback;
  }
}
