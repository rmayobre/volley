import 'dart:async';

import 'package:volley_api/volley_api.dart';

import '../init/bootstrapper.dart';
import 'singleton_host_stopped_exception.dart';
import 'singleton_instance.dart' as impl;

/// A stateful reducer with exactly one live instance per subtype, shared
/// across every isolate (native) or the single main thread (web) that calls
/// [Singleton.instance] with the same type.
///
/// Extend one of the two concrete flavours, which differ in what happens when
/// a message arrives while an asynchronous [reduce] is still running:
///
/// * [SerializedSingleton] handles **one message at a time, in the order they
///   were sent**, and replies in that same order. Choose this for state that
///   is read, awaited on and then updated: you don't have to write
///   re-entrancy-safe code.
/// * [ConcurrentSingleton] starts [reduce] for every message as soon as it
///   arrives, so calls may **overlap at their `await`s** and replies may come
///   back in a different order. Choose this for stateless or
///   re-entrancy-safe work, and for any singleton that is called back from
///   inside its own [reduce] (see the deadlock note on [SerializedSingleton]).
///
/// ## Errors
///
/// If [reduce] throws (or the singleton fails to build), the singleton and
/// everything else keep running. The failure is reported to callers as an
/// **error event on the channel's `messages` stream**, with the original error
/// and stack trace, and a failed build makes [Singleton.instance] throw.
///
/// Like any stream error, it is *uncaught* (and ends a Dart program) unless
/// something handles it, so give each listener an `onError`:
///
/// ```dart
/// channel.messages.listen(
///   (state) => print(state),
///   onError: (Object error, StackTrace stack) => print('failed: $error'),
/// );
/// ```
///
/// Replies are not tied to the call that caused them: every listener on a
/// channel sees every reply and every error for that singleton, whichever
/// caller sent the message.
///
/// An error that [reduce] doesn't throw itself, for example one thrown in a
/// timer it started, goes to [onUncaughtError].
///
/// A [reduce] with no `await` in it can never overlap with itself, so for such
/// reducers both flavours behave identically.
///
/// ```dart
/// final class Counter extends SerializedSingleton<CounterState, CounterEvent> {
///   int _count = 0;
///
///   @override
///   CounterState reduce(CounterEvent event) {
///     switch (event) {
///       case Increment(): _count += event.amount;
///       case Decrement(): _count -= event.amount;
///       case Reset(): _count = 0;
///     }
///     return CounterState(_count);
///   }
/// }
/// ```
sealed class Singleton<I extends Message, O extends Message> {
  /// Subclasses are created by the `build` callback given to [instance].
  const Singleton();

  /// Handles one event sent by a caller ([O]) and produces the response ([I])
  /// delivered back to callers. Type parameters follow [Channel]'s convention:
  /// [I] is what callers receive and [O] is what callers send.
  FutureOr<I> reduce(O event);

  /// Called when this singleton causes an error that nothing catches: one
  /// thrown in a timer, a stream listener or a future that isn't awaited.
  ///
  /// Override it to clean up or reset state. It runs where the singleton lives,
  /// so it can use the singleton's fields. The singleton stays in use
  /// afterwards. Errors thrown by [reduce] don't come here; the caller gets
  /// those.
  ///
  /// By default the error is reported as uncaught to the isolate that started
  /// the singleton host, normally the main one, or to the page on the web. An
  /// override can do the same with
  /// `super.onUncaughtError(error, stackTrace)`. An error thrown by an
  /// override is reported that way too.
  ///
  /// Each singleton runs in its own error zone to make this possible. As with
  /// any error zone, awaiting a future that was created outside the singleton
  /// (such as one in a global variable) never completes if that future fails.
  /// The error is reported as uncaught where the future was created.
  ///
  /// ```dart
  /// final class Feed extends SerializedSingleton<Status, FeedCommand> {
  ///   Timer? _poll;
  ///
  ///   @override
  ///   void onUncaughtError(Object error, StackTrace stackTrace) {
  ///     _poll?.cancel();
  ///     _poll = null;
  ///   }
  ///   // ...
  /// }
  /// ```
  void onUncaughtError(Object error, StackTrace stackTrace) =>
      Zone.current.handleUncaughtError(error, stackTrace);

  /// Returns the shared [Channel] for the [Singleton] subtype [T], building
  /// it via [build] on first access. Subsequent calls with the same [T]
  /// return the cached channel and ignore [build].
  static Future<Channel<I, O>> instance<
    I extends Message,
    O extends Message,
    T extends Singleton<I, O>
  >(T Function() build) async {
    // Singletons live in the shared host that `initialize()` starts; without
    // it this would wait forever for a reply that can never come.
    await Bootstrapper.initialize();
    return impl.singletonInstance<I, O, T>(build);
  }

  /// Sends [message] to the singleton built by [build] and returns the reply
  /// to *this* call.
  ///
  /// Unlike [instance]'s channel, whose `messages` stream carries every reply
  /// to every listener, the reply here is matched to this request, so
  /// concurrent callers (for example several web workers) cannot receive each
  /// other's results. Errors thrown by [reduce] complete the returned future
  /// with that error. If the host stops first, for example because of
  /// `Bootstrapper.shutdown()`, it fails with a
  /// [SingletonHostStoppedException].
  static Future<I> request<
    I extends Message,
    O extends Message,
    T extends Singleton<I, O>
  >(T Function() build, O message) async {
    await Bootstrapper.initialize();
    await impl.singletonInstance<I, O, T>(build);
    return impl.singletonRequest<I, O, T>(message);
  }
}

/// A [Singleton] that handles **one message at a time, in order**.
///
/// While one [reduce] is running (including at its `await`s), later messages
/// wait their turn, and replies are delivered in the order the messages were
/// sent. Messages to *different* singletons never wait for each other.
///
/// ```dart
/// // Safe even though it checks, awaits and then updates:
/// final class Account extends SerializedSingleton<Balance, AccountCmd> {
///   int _balance = 100;
///
///   @override
///   Future<Balance> reduce(AccountCmd cmd) async {
///     if (cmd is Withdraw && _balance >= cmd.amount) {
///       await audit(cmd);
///       _balance -= cmd.amount; // no other message ran in between
///     }
///     return Balance(_balance);
///   }
/// }
/// ```
///
/// **Deadlock warning:** because a message waits for the previous one to
/// finish, a [reduce] that awaits something which sends a message back to the
/// *same* singleton (for example a `coroutine()` that calls
/// `Singleton.instance` for this type) will wait on itself forever. Use a
/// [ConcurrentSingleton] if that call-back pattern is needed.
abstract class SerializedSingleton<I extends Message, O extends Message>
    extends Singleton<I, O> {
  /// Creates a singleton that handles messages one at a time.
  const SerializedSingleton();
}

/// A [Singleton] that starts [reduce] for every message as soon as it arrives.
///
/// Calls may overlap at their `await`s, so [reduce] must be safe to re-enter:
/// don't check a condition, `await`, and then act on the stale check. Replies
/// are sent as each [reduce] completes, which may not be the order the
/// messages were sent.
///
/// ```dart
/// // Each message is independent, so overlapping is fine and faster:
/// final class Resizer extends ConcurrentSingleton<Image, ResizeRequest> {
///   @override
///   Future<Image> reduce(ResizeRequest request) => resize(request);
/// }
/// ```
abstract class ConcurrentSingleton<I extends Message, O extends Message>
    extends Singleton<I, O> {
  /// Creates a singleton that handles messages concurrently.
  const ConcurrentSingleton();
}
