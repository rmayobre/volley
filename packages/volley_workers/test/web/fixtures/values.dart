// A message holding every kind of value a worker can receive, and an actor and
// a coroutine that send it back unchanged. `values.gen.dart` is generator
// output; update it when the generator changes.
import 'package:volley_workers/volley_workers.dart';

part 'values.gen.dart';

enum Color { red, green }

@encodable
final class Values implements Message {
  final int integer;
  final double fraction;
  final double wholeDouble;
  final int? nothing;
  final Color color;
  final BigInt big;
  final Duration duration;
  final List<DateTime?> dates;
  final Map<String, List<int>> nested;
  final Set<double> doubles;
  const Values({
    required this.integer,
    required this.fraction,
    required this.wholeDouble,
    required this.nothing,
    required this.color,
    required this.big,
    required this.duration,
    required this.dates,
    required this.nested,
    required this.doubles,
  });
}

/// A message the page can't decode.
final class BadReply implements MapEncodableMessage {
  const BadReply();

  factory BadReply.fromMap(Map<String, Object?> map) =>
      throw FormatException('unreadable reply');

  @override
  Map<String, Object?> toMap() => const {};
}

@actor
Values echoValues(Values values) => values;

@actor
BadReply replyBadly(Values values) => const BadReply();

@coroutine
double half(int value, double divisor) => value / divisor;
