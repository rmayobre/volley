// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format width=80

part of 'values.dart';

// **************************************************************************
// WorkersGenerator
// **************************************************************************

// ignore_for_file: unused_element, unnecessary_cast, prefer_null_aware_operators

Map<String, Object?> _$volleyAsMap(Object? value) =>
    Map<String, Object?>.from(value as Map);

/// Encodes [value] so it can be sent to a web worker.
Map<String, Object?> $ValuesToMap(Values value) => {
  'integer': encodeInt(value.integer),
  'fraction': value.fraction,
  'wholeDouble': value.wholeDouble,
  'nothing': ((int? v0) => v0 == null ? null : encodeInt(v0))(value.nothing),
  'color': value.color.name,
  'big': bigIntToMap(value.big),
  'duration': encodeInt(value.duration.inMicroseconds),
  'dates':
      value.dates
          .map(
            (v2) =>
                ((DateTime? v3) => v3 == null ? null : dateTimeToMap(v3))(v2),
          )
          .toList(),
  'nested': value.nested.map(
    (k, v6) => MapEntry(k, v6.map((v7) => encodeInt(v7)).toList()),
  ),
  'doubles': value.doubles.map((v10) => v10).toList(),
};

/// Rebuilds a `Values` from the output of [$ValuesToMap].
Values $ValuesFromMap(Map<String, Object?> map) => Values(
  integer: decodeInt(map['integer']),
  fraction: decodeDouble(map['fraction']),
  wholeDouble: decodeDouble(map['wholeDouble']),
  nothing: ((Object? v1) => v1 == null ? null : decodeInt(v1))(map['nothing']),
  color: Color.values.byName(map['color'] as String),
  big: bigIntFromMap(map['big']),
  duration: Duration(microseconds: decodeInt(map['duration'])),
  dates:
      (map['dates'] as List)
          .map(
            (v4) => ((Object? v5) =>
                v5 == null ? null : dateTimeFromMap(_$volleyAsMap(v5)))(v4),
          )
          .toList(),
  nested: (map['nested'] as Map).map(
    (k, v8) => MapEntry<String, List<int>>(
      k as String,
      (v8 as List).map((v9) => decodeInt(v9)).toList(),
    ),
  ),
  doubles: (map['doubles'] as List).map((v11) => decodeDouble(v11)).toSet(),
);

/// Starts `echoValues` as an actor: an isolate on the VM, a web worker on the web
/// (compiled from an entrypoint that calls `echoValuesWorkerMain`).
///
/// Send `Values` on the channel; receive `Values`.
Future<Actor<Values, Values>> spawnEchoValues({
  String workerScript = 'echoValues.worker.js',
}) {
  return spawnActorWorker<Values, Values>(
    reducer: echoValues,
    workerScript: workerScript,
    encodeInput: (Values message) => $ValuesToMap(message),
    decodeOutput:
        (Map<String, Object?> map) => $ValuesFromMap(_$volleyAsMap(map)),
  );
}

/// Web worker entrypoint for `echoValues`. Call it from the `main` of the worker
/// you compile with `dart compile js`.
void echoValuesWorkerMain() => runActorWorker<Values, Values>(
  reducer: echoValues,
  decodeInput: (Map<String, Object?> map) => $ValuesFromMap(_$volleyAsMap(map)),
  encodeOutput: (Values message) => $ValuesToMap(message),
);

/// Starts `replyBadly` as an actor: an isolate on the VM, a web worker on the web
/// (compiled from an entrypoint that calls `replyBadlyWorkerMain`).
///
/// Send `Values` on the channel; receive `BadReply`.
Future<Actor<BadReply, Values>> spawnReplyBadly({
  String workerScript = 'replyBadly.worker.js',
}) {
  return spawnActorWorker<BadReply, Values>(
    reducer: replyBadly,
    workerScript: workerScript,
    encodeInput: (Values message) => $ValuesToMap(message),
    decodeOutput:
        (Map<String, Object?> map) => BadReply.fromMap(_$volleyAsMap(map)),
  );
}

/// Web worker entrypoint for `replyBadly`. Call it from the `main` of the worker
/// you compile with `dart compile js`.
void replyBadlyWorkerMain() => runActorWorker<BadReply, Values>(
  reducer: replyBadly,
  decodeInput: (Map<String, Object?> map) => $ValuesFromMap(_$volleyAsMap(map)),
  encodeOutput: (BadReply message) => message.toMap(),
);

/// Runs `half` as a coroutine: in an isolate on the VM, in a web worker on
/// the web (compiled from an entrypoint that calls `halfWorkerMain`).
Coroutine<double> launchHalf(
  int arg0,
  double arg1, {
  String workerScript = 'half.worker.js',
}) {
  return launchCoroutineWorker<double>(
    compute: () => half(arg0, arg1),
    workerScript: workerScript,
    args: [encodeInt(arg0), arg1],
    decodeResult: (Object? value) => decodeDouble(value),
  );
}

/// Web worker entrypoint for `half`. Call it from the `main` of the worker
/// you compile with `dart compile js`.
void halfWorkerMain() => runCoroutineWorker<double>(
  run: (List<Object?> args) => half(decodeInt(args[0]), decodeDouble(args[1])),
  encodeResult: (double value) => value,
);
