// Run as a subprocess by shutdown_test.dart: every call here fails or races,
// and none of them may leave a port open that keeps the process alive.
import 'dart:isolate';

import 'package:volley/volley.dart';

final class Box implements Message {
  final Object? value;
  const Box([this.value]);
}

final class Echo extends SerializedSingleton<Box, Box> {
  @override
  Box reduce(Box event) => event;
}

Future<void> _expectUnsendable(
  String name,
  Future<Object?> Function() f,
) async {
  try {
    await f();
    print('$name did not fail');
  } on UnsendableMessageException {
    print('$name failed');
  }
}

void main() async {
  final port = ReceivePort(); // can't be sent to another isolate

  final channels = await Future.wait([
    for (var i = 0; i < 3; i++) Singleton.instance<Box, Box, Echo>(Echo.new),
  ]);
  print('same channel: ${channels.every((c) => identical(c, channels[0]))}');

  await _expectUnsendable(
    'actor',
    () => actor<Box, Box>((m) => Box(port.hashCode)),
  );
  await _expectUnsendable(
    'request',
    () => Singleton.request<Box, Box, Echo>(Echo.new, Box(port)),
  );
  await _expectUnsendable(
    'coroutine',
    () async => coroutine(() => port.hashCode).result,
  );
  await _expectUnsendable('send', () async => channels[0].send(Box(port)));

  port.close();
  await Bootstrapper.shutdown();
  print('shut down');
}
