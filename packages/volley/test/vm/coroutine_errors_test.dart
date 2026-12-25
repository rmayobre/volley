@TestOn('vm')
library;

import 'dart:async';
import 'dart:isolate';

import 'package:test/test.dart';
import 'package:volley/volley.dart';

int _throwsState() => throw StateError('compute failed');

int _throwsUnsendable() {
  // A ReceivePort cannot be sent across isolates.
  throw _Unsendable(ReceivePort());
}

final class _Unsendable implements Exception {
  final ReceivePort port;
  _Unsendable(this.port);

  @override
  String toString() => '_Unsendable(port)';
}

Future<int> _throwsInTimer() {
  Timer.run(() => throw StateError('stray'));
  return Completer<int>().future;
}

Future<int> _dropsFailedFuture() {
  unawaited(Future<void>.error(StateError('stray')));
  return Completer<int>().future;
}

int _exits() => Isolate.exit();

void main() {
  setUpAll(() => Bootstrapper.initialize());

  group('coroutine failure across isolates', () {
    test('carries a stack trace from the computation', () async {
      try {
        await coroutine(
          _throwsState,
        ).result.timeout(const Duration(seconds: 3));
        fail('expected an error');
      } catch (e, st) {
        expect(e, isA<StateError>());
        expect(st.toString(), contains('_throwsState'));
      }
    });

    test('falls back to RemoteError when the error is not sendable', () async {
      await expectLater(
        coroutine(_throwsUnsendable).result.timeout(const Duration(seconds: 3)),
        throwsA(
          isA<RemoteError>().having(
            (e) => e.toString(),
            'description',
            contains('_Unsendable'),
          ),
        ),
      );
    });

    for (final (name, compute) in [
      ('a timer', _throwsInTimer),
      ('a future nobody awaits', _dropsFailedFuture),
    ]) {
      test('fails when $name throws', () async {
        await expectLater(
          coroutine(compute).result.timeout(const Duration(seconds: 3)),
          throwsA(
            isA<RemoteError>().having(
              (e) => e.toString(),
              'description',
              contains('stray'),
            ),
          ),
        );
        expect(await coroutine(() => 1).result, 1);
      });
    }

    test('fails when the isolate exits without a result', () async {
      await expectLater(
        coroutine(_exits).result.timeout(const Duration(seconds: 3)),
        throwsStateError,
      );
    });

    test('null and list results are not mistaken for a failure', () async {
      expect(await coroutine<int?>(() => null).result, isNull);
      expect(await coroutine(() => ['a', 'b']).result, ['a', 'b']);
      expect(await coroutine(() => <String?>['a', null]).result, ['a', null]);
    });
  });
}
