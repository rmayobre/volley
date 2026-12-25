@TestOn('browser')
library;

import 'package:test/test.dart';
import 'package:volley_workers/volley_workers.dart';

import 'fixtures/values.dart';

// Compile the worker scripts first: tool/build_test_workers.sh

Values _values({int integer = 42}) => Values(
  integer: integer,
  fraction: 1.5,
  wholeDouble: 3,
  nothing: null,
  color: Color.green,
  big: BigInt.two.pow(80),
  duration: const Duration(days: 2, microseconds: 7),
  dates: [
    DateTime.utc(2026, 1, 2, 3, 4, 5, 6, 789),
    DateTime(2026, 7, 2, 3, 4, 5, 6, 789),
    DateTime.utc(1960, 1, 2, 3, 4, 5, 6, 789),
    null,
  ],
  nested: {
    'a': [1, 2],
    'b': [],
  },
  doubles: {1, 2.5},
);

void main() {
  test('every kind of value survives a trip to a worker and back', () async {
    final a = await spawnEchoValues();
    addTearDown(a.dispose);
    final sent = _values();
    final reply = a.channel.messages.first;
    a.channel.send(sent);
    final got = await reply.timeout(const Duration(seconds: 10));

    expect(got.integer, sent.integer);
    expect(got.fraction, sent.fraction);
    expect(got.wholeDouble, sent.wholeDouble);
    expect(got.nothing, isNull);
    expect(got.color, sent.color);
    expect(got.big, sent.big);
    expect(got.duration, sent.duration);
    expect(got.dates, sent.dates); // `==` also compares isUtc
    expect(got.nested, sent.nested);
    expect(got.doubles, sent.doubles);
  });

  test('coroutine arguments and results keep their types', () async {
    expect(await launchHalf(9, 2).result, 4.5);
    expect(await launchHalf(8, 2).result, 4.0);
  });

  test('an int JavaScript would round is rejected', () async {
    final a = await spawnEchoValues();
    addTearDown(a.dispose);
    const tooBig = 4503599627370496 * 4; // 2^54
    expect(
      () => a.channel.send(_values(integer: tooBig)),
      throwsA(isA<UnsendableMessageException>()),
    );
    expect(
      () => launchHalf(tooBig, 2),
      throwsA(isA<UnsendableMessageException>()),
    );
  });

  test('a reply that cannot be decoded closes the actor', () async {
    final a = await spawnReplyBadly();
    final done = expectLater(a.channel.messages, emitsDone);
    a.channel.send(_values());
    final error = await a.closed.timeout(const Duration(seconds: 10));
    expect(error, isA<FormatException>());
    await done;
  });
}
