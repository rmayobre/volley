@TestOn('vm')
library;

import 'dart:async';
import 'dart:isolate';

import 'package:test/test.dart';
import 'package:volley/volley.dart';

// Built outside the tests so the closures capture only the SendPort.

/// Sends a tick every 20 ms for as long as it runs.
Coroutine<void> _ticker(SendPort ticks) => coroutine(() async {
  while (true) {
    ticks.send('tick');
    await Future.delayed(const Duration(milliseconds: 20));
  }
});

/// A coroutine that waits for a ticker [depth] levels further down.
Coroutine<void> _nested(SendPort ticks, int depth) =>
    depth == 0
        ? _ticker(ticks)
        : coroutine(() => _nested(ticks, depth - 1).result);

/// Starts a ticker without waiting for it.
Coroutine<int> _detached(SendPort ticks) => coroutine(() {
  _ticker(ticks);
  return 1;
});

/// Starts a ticker, then dies of an error nobody catches.
Coroutine<int> _dies(SendPort ticks) => coroutine(() {
  _ticker(ticks);
  Timer(const Duration(milliseconds: 300), () => throw StateError('stray'));
  return Completer<int>().future;
});

void main() {
  late ReceivePort port;
  late Stream<dynamic> ticks;

  setUp(() async {
    await Bootstrapper.initialize();
    port = ReceivePort();
    ticks = port.asBroadcastStream();
    // Listen from the start, or the port keeps ticks for the first listener.
    ticks.listen((_) {});
  });
  tearDown(() async {
    await Bootstrapper.shutdown();
    port.close();
  });

  /// Lets ticks already in flight arrive, then counts new ones.
  Future<int> ticksFromNow() async {
    await Future.delayed(const Duration(milliseconds: 200));
    var count = 0;
    final subscription = ticks.listen((_) => count++);
    await Future.delayed(const Duration(milliseconds: 300));
    await subscription.cancel();
    return count;
  }

  for (final depth in [1, 2]) {
    test('disposing a coroutine stops one $depth level(s) below it', () async {
      final started = ticks.first;
      final outer = _nested(port.sendPort, depth);
      outer.result.ignore();
      await started.timeout(const Duration(seconds: 20));

      outer.dispose();
      expect(await ticksFromNow(), 0);
    });
  }

  test(
    'disposing while nested work is starting leaves nothing behind',
    () async {
      for (var i = 0; i < 20; i++) {
        final outer = _nested(port.sendPort, 1);
        outer.result.ignore();
        await Future.delayed(Duration(milliseconds: i * 3));
        outer.dispose();
      }
      expect(await ticksFromNow(), 0);
    },
  );

  test('disposing a coroutine leaves unrelated ones running', () async {
    final other = _ticker(port.sendPort);
    other.result.ignore();
    await ticks.first;
    final outer = coroutine(() => Completer<void>().future);
    outer.result.ignore();
    outer.dispose();
    expect(await ticksFromNow(), greaterThan(0));
  });

  test('a coroutine whose isolate dies stops its nested ones', () async {
    final started = ticks.first;
    final result = _dies(port.sendPort).result;
    await expectLater(
      result.timeout(const Duration(seconds: 10)),
      throwsA(isA<RemoteError>()),
    );
    await started.timeout(const Duration(seconds: 10));
    expect(await ticksFromNow(), 0);
  });

  test('a coroutine that finishes leaves its nested ones running', () async {
    expect(await _detached(port.sendPort).result, 1);
    expect(await ticksFromNow(), greaterThan(0));
  });
}
