@TestOn('browser')
library;

import 'dart:async';

import 'package:test/test.dart';
import 'package:volley_workers/volley_workers.dart';

import '../../example/workers.dart';

// Compile the worker scripts first: tool/build_test_workers.sh
void main() {
  test('generated actor runs in a web worker', () async {
    final a = await spawnEcho(workerScript: 'echo.worker.js');
    addTearDown(a.dispose);
    final reply = a.channel.messages.first;
    a.channel.send(Ping('hi', numbers: const [1, 2, 3], at: DateTime(2020)));
    final pong = await reply;
    expect(pong.text, 'HI');
    expect(pong.total, 6);
  });

  test('generated coroutine runs in a web worker', () async {
    final c = launchSum([1, 2, 3], 10, workerScript: 'sum.worker.js');
    expect(await c.result, 16);
    expect(c.isDone, isTrue);
  });

  test('workers and the page share one page-owned singleton', () async {
    final a = await spawnAccumulate(workerScript: 'accumulate.worker.js');
    addTearDown(a.dispose);
    final first = a.channel.messages.first;
    a.channel.send(const Add(5));
    expect((await first).value, 5);

    final c = launchBump(2, workerScript: 'bump.worker.js');
    expect(await c.result, 7);

    // The page sees the state the workers built up.
    expect((await requestCounter(const Add(1))).value, 8);

    final second = a.channel.messages.first;
    a.channel.send(const Add(10));
    expect((await second).value, 18);
  });

  group('a worker script that never becomes ready', () {
    // An empty script: it loads, but never calls a WorkerMain.
    const silent = 'data:text/javascript,';

    setUp(() {
      final limit = workerStartupTimeout;
      addTearDown(() => workerStartupTimeout = limit);
      workerStartupTimeout = const Duration(milliseconds: 200);
    });

    test('fails to spawn an actor', () async {
      await expectLater(
        spawnEcho(workerScript: silent),
        throwsA(isA<TimeoutException>()),
      );
    });

    test('fails the result of a coroutine', () async {
      await expectLater(
        launchSum([1], 0, workerScript: silent).result,
        throwsA(isA<TimeoutException>()),
      );
    });
  });

  test('replies sent before anyone listens are kept', () async {
    final a = await spawnEcho(workerScript: 'echo.worker.js');
    addTearDown(a.dispose);
    a.channel.send(const Ping('hi', numbers: [1]));
    await Future.delayed(const Duration(milliseconds: 300));
    final reply = a.channel.messages.first;
    expect((await reply.timeout(const Duration(seconds: 5))).text, 'HI');
  });

  test('dispose completes when nobody ever listened', () async {
    final a = await spawnEcho(workerScript: 'echo.worker.js');
    await Future.value(a.dispose()).timeout(const Duration(seconds: 5));
    expect(await a.closed, isNull);
  });
}
