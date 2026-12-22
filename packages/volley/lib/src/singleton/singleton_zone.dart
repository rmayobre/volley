import 'dart:async';

import 'package:meta/meta.dart';
import 'package:volley_api/volley_api.dart';

import 'singleton.dart';

/// What calling a singleton led to: a value, or an error if [error] is set.
///
/// Used instead of a future that fails, because the code waiting for it is in
/// another error zone, where a failed future never completes.
@internal
typedef Outcome = ({Object? value, Object? error, StackTrace? stackTrace});

/// Key of the zone that surrounds all singletons.
final _surroundings = Object();

/// A [Singleton] with an error zone of its own.
///
/// Everything the singleton does runs in that zone, so an error nobody caught
/// can be passed to [Singleton.onUncaughtError] of the singleton it came from.
@internal
final class ZonedSingleton {
  /// `null` until it is built.
  Singleton<dynamic, dynamic>? _instance;
  late final Zone _zone;

  /// Builds the singleton with [build]. Throws what [build] throws.
  ZonedSingleton(Singleton<dynamic, dynamic> Function() build) {
    // A singleton can be built by another one; it must not inherit its zone.
    final outer = (Zone.current[_surroundings] ?? Zone.current) as Zone;
    _zone = outer.fork(
      specification: ZoneSpecification(
        handleUncaughtError:
            (_, _, _, error, stackTrace) =>
                _onUncaughtError(outer, error, stackTrace),
      ),
      zoneValues: {_surroundings: outer},
    );
    _instance = _zone.run(build);
  }

  /// Whether messages must be handled one at a time.
  bool get isSerialized => _instance is SerializedSingleton;

  /// Runs [Singleton.reduce] on [message]. Never fails.
  Future<Outcome> reduce(Object? message) =>
      _run(() => _instance!.reduce(message));

  /// Disposes the singleton if it is [Disposable]. Never fails.
  Future<Outcome> dispose() => _run(() async {
    if (_instance case final Disposable d) await d.dispose();
    return null;
  });

  Future<Outcome> _run(FutureOr<Object?> Function() body) =>
      _zone.run(() async {
        try {
          return (value: await body(), error: null, stackTrace: null);
        } catch (error, stackTrace) {
          return (value: null, error: error, stackTrace: stackTrace);
        }
      });

  /// The callback runs in [outer], so that its own errors are reported instead
  /// of being passed to it again.
  void _onUncaughtError(Zone outer, Object error, StackTrace stackTrace) {
    final instance = _instance;
    if (instance == null) return outer.handleUncaughtError(error, stackTrace);
    try {
      outer.run(() => instance.onUncaughtError(error, stackTrace));
    } catch (error, stackTrace) {
      outer.handleUncaughtError(error, stackTrace);
    }
  }
}
