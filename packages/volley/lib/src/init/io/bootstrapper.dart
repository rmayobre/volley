import 'dart:async';
import 'dart:isolate';

import 'package:volley_api/volley_api.dart';

import '../../actor/io/isolate_actor.dart';
import '../../channel/io/isolate_channel.dart';
import '../../coroutine/coroutine_executor.dart';
import '../../coroutine/coroutine_impl.dart';
import '../../coroutine/coroutine_message.dart' show CoroutineMessage;
import '../../coroutine/coroutine_result.dart';
import '../../singleton/io/singleton_actor.dart';
import '../../singleton/io/singleton_host.dart';
import '../../singleton/io/singleton_instance.dart';
import '../../singleton/io/singleton_operation.dart';
import '../../singleton/io/singleton_results.dart';
import '../../singleton/singleton_host_stopped_exception.dart';

/// Starts and stops the infrastructure that actors, singletons and
/// coroutines share: the singleton host isolate and the coroutine executor.
///
/// `actor()`, `Singleton.instance` and `Singleton.request` call [initialize]
/// for you. `coroutine()` returns its handle synchronously and cannot, so await
/// [initialize] once before the first `coroutine()`. Call [shutdown] before the
/// program ends, otherwise the host isolate keeps the process alive.
final class Bootstrapper {
  /// The channel used by `coroutine()` to reach the coroutine executor.
  static late Channel<CoroutineResult, CoroutineMessage> coroutineChannel;

  // A caller that's spawning a new isolate and wants it to share the
  // existing singleton actor (rather than spawn its own) should set
  // singletonHost directly before calling this — see
  // actor/io/isolate_actor_entrypoint.dart and
  // coroutine/coroutine_executor.dart for the two places that do.
  //
  // Holds why initialization failed, rather than failing itself, because its
  // callers may be in different error zones.
  static Future<(Object, StackTrace)?>? _initialization;

  /// The shared singleton host, if this isolate is the one that spawned it.
  static Actor<SingletonResult, SingletonOperation>? _host;

  /// Initializes this isolate. Safe to call any number of times, including
  /// concurrently: every call shares the same initialization.
  ///
  /// If the singleton host has died, this starts a new one, and singletons start
  /// from scratch. An actor can't do that; it gets a
  /// [SingletonHostStoppedException].
  static Future<void> initialize() async {
    if (isSingletonHostStopped) throw const SingletonHostStoppedException();
    if (await (_initialization ??= _initialize()) case (
      final error,
      final stackTrace,
    )) {
      Error.throwWithStackTrace(error, stackTrace);
    }
  }

  static Future<(Object, StackTrace)?> _initialize() async {
    try {
      await _connect();
      return null;
    } catch (error, stackTrace) {
      // Allow a retry rather than caching the failure.
      _initialization = null;
      return (error, stackTrace);
    }
  }

  static Future<void> _connect() async {
    if (singletonHost case final host?) {
      if (_host == null) watchSingletonHost(host, _onHostLost);
    } else {
      final zone = Zone.current;
      final host =
          await spawnSingletonActor(
                (error) => zone.handleUncaughtError(
                  error,
                  error is RemoteError ? error.stackTrace : StackTrace.empty,
                ),
              )
              as IsolateActor<SingletonResult, SingletonOperation>;
      _host = host;
      singletonHost = SingletonHost(
        (host.channel as IsolateChannel).sendPort,
        host.isolate.controlPort,
      );
      host.closed.then((_) {
        if (identical(_host, host)) _onHostLost();
      });
    }
    // Not Singleton.instance: that waits for this very initialization.
    coroutineChannel = await singletonInstance<
      CoroutineResult,
      CoroutineMessage,
      CoroutineExecutor
    >(CoroutineExecutor.new);
  }

  /// The host stopped without [shutdown] in this isolate.
  static void _onHostLost() {
    if (_host == null) {
      isSingletonHostStopped = true;
    } else {
      _forgetHost();
    }
    failWaitingCalls();
    closeSingletonChannels();
  }

  /// Lets [initialize] start a new host.
  static void _forgetHost() {
    _host = null;
    singletonHost = null;
    _initialization = null;
  }

  /// Stops everything [initialize] started so the program can exit.
  ///
  /// Without this, the shared singleton host keeps the process alive after
  /// `main` returns. Shutting down:
  ///
  /// * disposes every coroutine that hasn't finished (their `result` fails
  ///   with a `CoroutineDisposedException`) and kills their isolates,
  /// * fails every call that is waiting for a singleton with a
  ///   [SingletonHostStoppedException],
  /// * calls `dispose()` on every singleton that is [Disposable],
  /// * stops the singleton host and closes the singleton channels.
  ///
  /// Actors are not touched: dispose them yourself.
  ///
  /// If a singleton's `dispose()` throws, the others are still disposed and the
  /// shutdown still finishes; then the first such error is thrown.
  ///
  /// Afterwards [initialize] may be called again; singletons then start from
  /// scratch in a new host. Only the isolate that called [initialize] first
  /// (normally the main isolate) owns the host and may shut it down.
  static Future<void> shutdown() async {
    final pending = _initialization;
    if (pending == null) return;
    final host = _host;
    if (host == null) {
      throw StateError(
        'Bootstrapper.shutdown() can only be called from the isolate that '
        'initialized the singleton host (normally the main isolate).',
      );
    }
    await pending; // a failed initialization is still shut down below

    // The disposals travel to the host before the shutdown request does (same
    // port, in order), so the executor has already handled them.
    CoroutineImpl.disposeAll();
    failWaitingCalls();

    final replyPort = ReceivePort();
    singletonHost?.sendPort.send(
      SingletonShutdown(replyTo: replyPort.sendPort),
    );
    final reply = await replyPort.first.timeout(
      const Duration(seconds: 5),
      onTimeout: () => null,
    );
    replyPort.close();

    _forgetHost();
    failWaitingCalls(); // calls made while the singletons were disposed
    closeSingletonChannels();
    host.dispose();

    if (reply is SingletonFailure) {
      Error.throwWithStackTrace(
        reply.error,
        StackTrace.fromString(reply.stackTrace),
      );
    }
  }
}
