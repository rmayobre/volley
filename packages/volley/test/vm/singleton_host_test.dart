@TestOn('vm')
library;

import 'dart:async';
import 'dart:isolate';

import 'package:test/test.dart';
import 'package:volley/volley.dart';

enum Do { count, wait, stopHost }

final class Cmd implements Message {
  final Do action;
  const Cmd(this.action);
}

final class Reply implements Message {
  final String text;
  const Reply(this.text);
}

final class Host extends ConcurrentSingleton<Reply, Cmd> {
  int _calls = 0;

  @override
  FutureOr<Reply> reduce(Cmd event) => switch (event.action) {
    Do.count => Reply('${++_calls}'),
    Do.wait => Completer<Reply>().future,
    Do.stopHost => Isolate.exit(),
  };
}

Future<Reply> _call(Do action) =>
    Singleton.request<Reply, Cmd, Host>(Host.new, Cmd(action));

/// Runs in an actor: calls the singleton, and replies with the type of error.
Future<Reply> _forward(Cmd cmd) async {
  try {
    return await _call(cmd.action);
  } catch (error) {
    return Reply('${error.runtimeType}');
  }
}

/// Runs in an actor: replies with how a coroutine that never finishes ended.
Future<Reply> _startCoroutine(Cmd cmd) async {
  try {
    await coroutine(() => Completer<int>().future).result;
    return const Reply('finished');
  } catch (error) {
    return Reply('${error.runtimeType}');
  }
}

void main() {
  const limit = Duration(seconds: 10);
  final stopped = throwsA(isA<SingletonHostStoppedException>());

  setUp(() => Bootstrapper.initialize());
  tearDown(() => Bootstrapper.shutdown());

  for (final (name, reducer, error) in [
    ('request', _forward, 'SingletonHostStoppedException'),
    ('coroutine', _startCoroutine, 'CoroutineDisposedException'),
  ]) {
    test('shutdown fails a $name made by an actor', () async {
      final a = await actor<Reply, Cmd>(reducer);
      addTearDown(a.dispose);
      final reply = a.channel.messages.first;
      a.channel.send(const Cmd(Do.wait));
      await Future<void>.delayed(const Duration(milliseconds: 500));

      await Bootstrapper.shutdown();
      expect((await reply.timeout(limit)).text, error);

      // The actor survives, but keeps failing.
      final next = a.channel.messages.first;
      a.channel.send(const Cmd(Do.count));
      expect((await next.timeout(limit)).text, 'SingletonHostStoppedException');
    });
  }

  test('when the host dies, everything that waits for it fails', () async {
    final channel = await Singleton.instance<Reply, Cmd, Host>(Host.new);
    final waiting = [
      expectLater(_call(Do.wait).timeout(limit), stopped),
      expectLater(
        coroutine(() => Completer<int>().future).result.timeout(limit),
        stopped,
      ),
      expectLater(channel.messages, emitsDone),
    ];
    await expectLater(_call(Do.stopHost).timeout(limit), stopped);
    await Future.wait(waiting);
    // Doesn't hang either, although nothing restarted the host yet.
    await expectLater(coroutine(() => 1).result.timeout(limit), stopped);
  });

  test('initialize() starts a new host after the old one died', () async {
    expect((await _call(Do.count)).text, '1');
    expect((await _call(Do.count)).text, '2');
    await expectLater(_call(Do.stopHost).timeout(limit), stopped);

    await Bootstrapper.initialize();
    expect(await coroutine(() => 1).result.timeout(limit), 1);
    expect((await _call(Do.count)).text, '1', reason: 'starts from scratch');
  });
}
