import 'dart:async';

import 'disposable.dart';

/// A group of [Disposable]s that is disposed together.
///
/// [dispose] runs all members concurrently and completes when every disposal
/// has finished. If some fail, synchronously or not, the first error propagates
/// once the others are done.
final class Disposables implements Disposable {
  final Iterable<Disposable> _disposables;

  Disposables(this._disposables);

  @override
  Future<void> dispose() async {
    // Future.sync, so a member that throws synchronously doesn't stop the rest.
    await Future.wait([for (final d in _disposables) Future.sync(d.dispose)]);
  }
}
