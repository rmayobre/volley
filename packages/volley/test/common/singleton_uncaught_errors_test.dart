import 'dart:async';

import 'package:test/test.dart';
import 'package:volley/volley.dart';

enum Do { read, failInTimer, dropFailedFuture, throwInReduce, callOther }

final class Cmd implements Message {
  final Do action;
  const Cmd(this.action);
}

/// The stray errors a singleton was told about.
final class Seen implements Message {
  final List<String> errors;
  const Seen(this.errors);
}

void _misbehave(Do action) {
  switch (action) {
    case Do.failInTimer:
      Timer.run(() => throw StateError('timer'));
    case Do.dropFailedFuture:
      unawaited(Future<void>.error(StateError('future')));
    case Do.throwInReduce:
      throw StateError('reduce');
    case Do.read || Do.callOther:
  }
}

base class Watchful extends SerializedSingleton<Seen, Cmd> {
  final _errors = <String>[];

  @override
  Future<Seen> reduce(Cmd event) async {
    if (event.action == Do.callOther) {
      return Singleton.request<Seen, Cmd, Other>(
        Other.new,
        const Cmd(Do.throwInReduce),
      );
    }
    _misbehave(event.action);
    return Seen([..._errors]);
  }

  @override
  void onUncaughtError(Object error, StackTrace stackTrace) =>
      _errors.add((error as StateError).message);
}

final class Other extends Watchful {}

final class BadCallback extends Plain {
  @override
  void onUncaughtError(Object error, StackTrace stackTrace) =>
      throw StateError('callback');
}

/// Leaves stray errors to the default handling.
base class Plain extends SerializedSingleton<Seen, Cmd> {
  @override
  Seen reduce(Cmd event) {
    _misbehave(event.action);
    return const Seen([]);
  }
}

/// Throws from a timer that its constructor started.
final class BadStart extends Watchful {
  BadStart() {
    Timer.run(() => throw StateError('constructor'));
  }
}

void main() {
  const limit = Duration(seconds: 10);
  tearDown(() => Bootstrapper.shutdown());

  Future<Seen> watchful(Do action) => Singleton.request<Seen, Cmd, Watchful>(
    Watchful.new,
    Cmd(action),
  ).timeout(limit);

  Future<Seen> other(Do action) => Singleton.request<Seen, Cmd, Other>(
    Other.new,
    Cmd(action),
  ).timeout(limit);

  Future<void> settle() => Future.delayed(const Duration(milliseconds: 100));

  test('onUncaughtError gets the stray errors of its own singleton', () async {
    await other(Do.read);
    await watchful(Do.failInTimer);
    await watchful(Do.dropFailedFuture);
    await settle();
    expect(
      (await watchful(Do.read)).errors,
      unorderedEquals(['timer', 'future']),
    );
    expect((await other(Do.read)).errors, isEmpty);
  });

  test('an error thrown by reduce goes to the caller only', () async {
    await expectLater(watchful(Do.throwInReduce), throwsStateError);
    await settle();
    expect((await watchful(Do.read)).errors, isEmpty);
  });

  test('a singleton gets the error of another one it calls', () async {
    await expectLater(watchful(Do.callOther), throwsStateError);
    await settle();
    expect((await watchful(Do.read)).errors, isEmpty);
  });

  test('covers what the constructor starts', () async {
    Future<Seen> read() => Singleton.request<Seen, Cmd, BadStart>(
      BadStart.new,
      const Cmd(Do.read),
    );
    await read();
    await settle();
    expect((await read()).errors, ['constructor']);
  });

  /// Runs [body] and returns the errors nobody caught.
  Future<List<String>> uncaught(Future<void> Function() body) async {
    final errors = <String>[];
    final done = Completer<void>();
    runZonedGuarded(() async {
      await body();
      await settle();
      done.complete();
    }, (error, _) => errors.add('$error'));
    await done.future.timeout(limit);
    return errors;
  }

  test('without an override the error is uncaught for the app', () async {
    final errors = await uncaught(
      () => Singleton.request<Seen, Cmd, Plain>(
        Plain.new,
        const Cmd(Do.failInTimer),
      ),
    );
    expect(errors, [contains('timer')]);
    expect(await coroutine(() => 1).result.timeout(limit), 1);
  });

  test('an error thrown by an override is uncaught for the app', () async {
    final errors = await uncaught(
      () => Singleton.request<Seen, Cmd, BadCallback>(
        BadCallback.new,
        const Cmd(Do.failInTimer),
      ),
    );
    expect(errors, [contains('callback')]);
  });

  test('two callers in different zones both see a failed build', () async {
    Future<Object> build() => Singleton.instance<Seen, Cmd, Plain>(
      () => throw StateError('build'),
    ).then<Object>((c) => c, onError: (Object e) => e);

    final guarded = Completer<Object>();
    final first = build();
    runZonedGuarded(
      () => build().then(guarded.complete),
      (error, _) => guarded.completeError(error),
    );
    expect(await first.timeout(limit), isStateError);
    expect(await guarded.future.timeout(limit), isStateError);
  });
}
