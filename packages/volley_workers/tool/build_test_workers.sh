#!/bin/sh
# Compiles the web worker scripts that test/web/workers_web_test.dart loads.
# Run it before `dart test`, and again after changing the workers in example/.
set -e
cd "$(dirname "$0")/.."
dart compile js -O1 -o test/web/echo.worker.js example/web_worker.dart
dart compile js -O1 -o test/web/sum.worker.js example/sum_worker.dart
dart compile js -O1 -o test/web/accumulate.worker.js example/accumulate_worker.dart
dart compile js -O1 -o test/web/bump.worker.js example/bump_worker.dart
dart compile js -O1 -o test/web/echoValues.worker.js test/web/fixtures/echo_values_worker.dart
dart compile js -O1 -o test/web/replyBadly.worker.js test/web/fixtures/reply_badly_worker.dart
dart compile js -O1 -o test/web/half.worker.js test/web/fixtures/half_worker.dart
