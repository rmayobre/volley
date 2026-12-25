// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format width=80

part of 'workers.dart';

// **************************************************************************
// WorkersGenerator
// **************************************************************************

// ignore_for_file: unused_element, unnecessary_cast, prefer_null_aware_operators

Map<String, Object?> _$volleyAsMap(Object? value) =>
    Map<String, Object?>.from(value as Map);

/// Encodes [value] so it can be sent to a web worker.
Map<String, Object?> $PingToMap(Ping value) => {
  'text': value.text,
  'numbers': value.numbers.map((v0) => encodeInt(v0)).toList(),
  'at': ((DateTime? v2) => v2 == null ? null : dateTimeToMap(v2))(value.at),
};

/// Rebuilds a `Ping` from the output of [$PingToMap].
Ping $PingFromMap(Map<String, Object?> map) => Ping(
  (map['text'] as String),
  numbers: (map['numbers'] as List).map((v1) => decodeInt(v1)).toList(),
  at: ((Object? v3) => v3 == null ? null : dateTimeFromMap(_$volleyAsMap(v3)))(
    map['at'],
  ),
);

/// Encodes [value] so it can be sent to a web worker.
Map<String, Object?> $PongToMap(Pong value) => {
  'text': value.text,
  'total': encodeInt(value.total),
};

/// Rebuilds a `Pong` from the output of [$PongToMap].
Pong $PongFromMap(Map<String, Object?> map) =>
    Pong((map['text'] as String), decodeInt(map['total']));

/// Encodes [value] so it can be sent to a web worker.
Map<String, Object?> $AddToMap(Add value) => {
  'amount': encodeInt(value.amount),
};

/// Rebuilds a `Add` from the output of [$AddToMap].
Add $AddFromMap(Map<String, Object?> map) => Add(decodeInt(map['amount']));

/// Encodes [value] so it can be sent to a web worker.
Map<String, Object?> $TotalToMap(Total value) => {
  'value': encodeInt(value.value),
};

/// Rebuilds a `Total` from the output of [$TotalToMap].
Total $TotalFromMap(Map<String, Object?> map) => Total(decodeInt(map['value']));

/// Makes `Counter` reachable from web workers. Called for you by the spawn and
/// launch functions in this library; call it yourself on the page if a worker
/// from another library uses this singleton.
void registerCounter() => registerSingleton<Total, Add, Counter>(
  key: 'package:volley_workers_gen/sample.dart#Counter',
  build: Counter.new,
  decodeIn: (Object? wire) => $AddFromMap(_$volleyAsMap(wire)),
  encodeOut: (Total message) => $TotalToMap(message),
);

/// Sends [message] to `Counter` and returns its reply. Works on the page, in a
/// web worker (the page owns the instance) and on the VM.
Future<Total> requestCounter(Add message) {
  registerCounter();
  return callSingleton<Total, Add, Counter>(
    key: 'package:volley_workers_gen/sample.dart#Counter',
    message: message,
    build: Counter.new,
    encodeIn: (Add message) => $AddToMap(message),
    decodeOut: (Object? wire) => $TotalFromMap(_$volleyAsMap(wire)),
  );
}

/// Starts `echo` as an actor: an isolate on the VM, a web worker on the web
/// (compiled from an entrypoint that calls `echoWorkerMain`).
///
/// Send `Ping` on the channel; receive `Pong`.
Future<Actor<Pong, Ping>> spawnEcho({String workerScript = 'echo.worker.js'}) {
  registerCounter();
  return spawnActorWorker<Pong, Ping>(
    reducer: echo,
    workerScript: workerScript,
    encodeInput: (Ping message) => $PingToMap(message),
    decodeOutput:
        (Map<String, Object?> map) => $PongFromMap(_$volleyAsMap(map)),
  );
}

/// Web worker entrypoint for `echo`. Call it from the `main` of the worker
/// you compile with `dart compile js`.
void echoWorkerMain() => runActorWorker<Pong, Ping>(
  reducer: echo,
  decodeInput: (Map<String, Object?> map) => $PingFromMap(_$volleyAsMap(map)),
  encodeOutput: (Pong message) => $PongToMap(message),
);

/// Starts `accumulate` as an actor: an isolate on the VM, a web worker on the web
/// (compiled from an entrypoint that calls `accumulateWorkerMain`).
///
/// Send `Add` on the channel; receive `Total`.
Future<Actor<Total, Add>> spawnAccumulate({
  String workerScript = 'accumulate.worker.js',
}) {
  registerCounter();
  return spawnActorWorker<Total, Add>(
    reducer: accumulate,
    workerScript: workerScript,
    encodeInput: (Add message) => $AddToMap(message),
    decodeOutput:
        (Map<String, Object?> map) => $TotalFromMap(_$volleyAsMap(map)),
  );
}

/// Web worker entrypoint for `accumulate`. Call it from the `main` of the worker
/// you compile with `dart compile js`.
void accumulateWorkerMain() => runActorWorker<Total, Add>(
  reducer: accumulate,
  decodeInput: (Map<String, Object?> map) => $AddFromMap(_$volleyAsMap(map)),
  encodeOutput: (Total message) => $TotalToMap(message),
);

/// Runs `sum` as a coroutine: in an isolate on the VM, in a web worker on
/// the web (compiled from an entrypoint that calls `sumWorkerMain`).
Coroutine<int> launchSum(
  List<int> arg0,
  int arg1, {
  String workerScript = 'sum.worker.js',
}) {
  registerCounter();
  return launchCoroutineWorker<int>(
    compute: () => sum(arg0, arg1),
    workerScript: workerScript,
    args: [arg0.map((v0) => encodeInt(v0)).toList(), encodeInt(arg1)],
    decodeResult: (Object? value) => decodeInt(value),
  );
}

/// Web worker entrypoint for `sum`. Call it from the `main` of the worker
/// you compile with `dart compile js`.
void sumWorkerMain() => runCoroutineWorker<int>(
  run:
      (List<Object?> args) => sum(
        (args[0] as List).map((v1) => decodeInt(v1)).toList(),
        decodeInt(args[1]),
      ),
  encodeResult: (int value) => encodeInt(value),
);

/// Runs `bump` as a coroutine: in an isolate on the VM, in a web worker on
/// the web (compiled from an entrypoint that calls `bumpWorkerMain`).
Coroutine<int> launchBump(int arg0, {String workerScript = 'bump.worker.js'}) {
  registerCounter();
  return launchCoroutineWorker<int>(
    compute: () => bump(arg0),
    workerScript: workerScript,
    args: [encodeInt(arg0)],
    decodeResult: (Object? value) => decodeInt(value),
  );
}

/// Web worker entrypoint for `bump`. Call it from the `main` of the worker
/// you compile with `dart compile js`.
void bumpWorkerMain() => runCoroutineWorker<int>(
  run: (List<Object?> args) => bump(decodeInt(args[0])),
  encodeResult: (int value) => encodeInt(value),
);
