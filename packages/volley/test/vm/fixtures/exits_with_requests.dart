// Run as a subprocess by shutdown_test.dart: requests that never get a reply
// must fail during shutdown() and not keep the process alive.
import 'dart:async';
import 'dart:io';

import 'package:volley/volley.dart';

final class Msg implements Message {
  const Msg();
}

final class Stuck extends SerializedSingleton<Msg, Msg> {
  @override
  Future<Msg> reduce(Msg event) => Completer<Msg>().future;
}

/// Blocks the host for a while, so that it is still being built at shutdown.
final class SlowBuild extends SerializedSingleton<Msg, Msg> {
  SlowBuild() {
    sleep(const Duration(milliseconds: 500));
  }

  @override
  Msg reduce(Msg event) => event;
}

Future<void> _report(String name, Future<Object?> call) async {
  try {
    await call;
    print('$name finished');
  } on SingletonHostStoppedException {
    print('$name failed');
  }
}

void main() async {
  await Bootstrapper.initialize();
  final calls = [
    _report(
      'main request',
      Singleton.request<Msg, Msg, Stuck>(Stuck.new, const Msg()),
    ),
  ];
  await Future<void>.delayed(const Duration(milliseconds: 200));
  calls.add(
    _report('build', Singleton.instance<Msg, Msg, SlowBuild>(SlowBuild.new)),
  );
  await Future<void>.delayed(const Duration(milliseconds: 100));

  await Bootstrapper.shutdown();
  await Future.wait(calls);
  print('shut down');
}
