/// Fails calls that were waiting for a singleton, or for a coroutine, when the
/// shared singleton host stopped.
///
/// The host stops when `Bootstrapper.shutdown()` runs, or if its isolate dies.
/// After a shutdown or crash, the isolate that started the host may call
/// `Bootstrapper.initialize()` again to start a new one. Actors that were
/// created before keep failing with this exception, so create new ones.
final class SingletonHostStoppedException implements Exception {
  /// Creates the exception.
  const SingletonHostStoppedException();

  @override
  String toString() =>
      'SingletonHostStoppedException: the singleton host stopped before it '
      'could reply';
}
