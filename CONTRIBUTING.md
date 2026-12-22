# Contributing

## Setup

You need the Dart SDK and, for the browser tests, Chrome. The packages form a
pub workspace, so one command at the repository root resolves all of them:

```sh
dart pub get
```

## Before opening a pull request

```sh
dart format packages
dart analyze packages
packages/volley_workers/tool/build_test_workers.sh   # compiles the test workers
for dir in packages/*/; do (cd "$dir" && dart test); done
```

Pull requests into `main` run the analyzer and every package's tests on the VM
and in Chrome. Without Chrome, use `dart test -p vm`.

If you change the generator's output or `packages/volley_workers/example`,
update the checked-in `example/workers.gen.dart` to match. That package can't
run the builder on itself, because the generator already depends on it.

## Where things go

- Interfaces and platform-neutral code: `volley_api`. It must not import
  `dart:io`, `dart:isolate` or `dart:js_interop`.
- Platform-specific code: the `stub/`, `io/` and `web/` folders behind a
  conditional export. Change all three together and keep their behavior the
  same where the platform allows it.
- Tests: `test/common/` runs on both platforms, `test/vm/` needs isolates or
  `dart:io`, and `test/web/` needs a browser. Prefer `test/common/`.

Add user-visible changes to the changelog of each package they affect. See
[docs/architecture.md](docs/architecture.md) for how the worker packages fit
together and [docs/publishing.md](docs/publishing.md) for releases.
