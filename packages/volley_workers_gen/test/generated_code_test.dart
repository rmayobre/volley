// Resolving the SDK for the first test can take a while on a slow machine.
@Timeout(Duration(minutes: 2))
library;

import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/diagnostic/diagnostic.dart';
import 'package:build/build.dart';
import 'package:build_test/build_test.dart';
import 'package:test/test.dart';
import 'package:volley_workers_gen/volley_workers_gen.dart';

const _library = 'volley_workers_gen|lib/sample.dart';
const _part = 'volley_workers_gen|lib/sample.gen.dart';

/// Runs the builder on [body] (plus [others], by asset id), then compiles the
/// library together with its generated part and returns the errors.
Future<({String generated, List<String> errors})> _compile(
  String body, {
  String imports = '',
  Map<String, String> others = const {},
}) async {
  final source =
      "import 'package:volley_workers/volley_workers.dart';\n"
      '$imports\n'
      "part 'sample.gen.dart';\n"
      '$body';
  final readerWriter = TestReaderWriter(rootPackage: 'volley_workers_gen');
  await readerWriter.testing.loadIsolateSources();
  // Every library that declares a part gets one, not only the one under test.
  final parts = <String, String>{};
  await testBuilder(
    workersBuilder(BuilderOptions.empty),
    {_library: source, ...others},
    readerWriter: readerWriter,
    outputs: {
      for (final MapEntry(key: id, value: content)
          in {_library: source, ...others}.entries)
        if (content.contains('\npart '))
          id.replaceFirst('.dart', '.gen.dart'): decodedMatches(
            predicate<String>((output) {
              parts[id.replaceFirst('.dart', '.gen.dart')] = output;
              return true;
            }),
          ),
    },
  );

  final errors = await resolveSources(
    {_library: source, ...others, ...parts},
    (resolver) async {
      final library = await resolver.libraryFor(AssetId.parse(_library));
      final resolved = await library.session.getResolvedLibraryByElement(
        library,
      );
      return [
        for (final unit in (resolved as ResolvedLibraryResult).units)
          for (final d in unit.diagnostics)
            if (d.severity == Severity.error) d.message,
      ];
    },
    rootPackage: 'volley_workers_gen',
    readAllSourcesFromFilesystem: true,
  );
  return (generated: parts[_part]!, errors: errors);
}

/// Runs the builder on [body] and returns everything it logs.
Future<String> _buildLogs(
  String body,
  String imports,
  Map<String, String> others,
) async {
  final readerWriter = TestReaderWriter(rootPackage: 'volley_workers_gen');
  await readerWriter.testing.loadIsolateSources();
  final logs = <String>[];
  await testBuilder(
    workersBuilder(BuilderOptions.empty),
    {
      _library:
          "import 'package:volley_workers/volley_workers.dart';\n"
          '$imports\n'
          "part 'sample.gen.dart';\n"
          '$body',
      ...others,
    },
    generateFor: {_library},
    readerWriter: readerWriter,
    onLog: (record) => logs.add(record.message),
  );
  return logs.join('\n');
}

void main() {
  test('the check reports code that does not compile', () async {
    final r = await _compile('@coroutine\nint one() => missing;');
    expect(r.errors, hasLength(1));
  });

  test('a field that implements MapEncodableMessage compiles', () async {
    final r = await _compile('''
final class Custom implements MapEncodableMessage {
  const Custom();
  factory Custom.fromMap(Map<String, Object?> map) => const Custom();
  @override
  Map<String, Object?> toMap() => const {};
}

@encodable
final class Holder implements Message {
  final Custom custom;
  const Holder(this.custom);
}
''');
    expect(r.errors, isEmpty);
    expect(r.generated, contains('Custom.fromMap('));
  });

  test('every kind of declaration compiles', () async {
    final r = await _compile('''
enum Color { red, green }

@encodable
final class Everything implements Message {
  final Color color;
  final DateTime when;
  final Duration? length;
  final BigInt big;
  final RegExp pattern;
  final Map<String, List<Color?>> nested;
  final Set<int> ids;
  const Everything(
    this.color,
    this.when,
    this.length,
    this.big,
    this.pattern, {
    required this.nested,
    required this.ids,
  });
}

@singleton
final class Keeper extends SerializedSingleton<Everything, Everything> {
  @override
  Everything reduce(Everything event) => event;
}

@actor
Future<Everything> echo(Everything e) => requestKeeper(e);

@coroutine
Future<List<Everything>?> list(Everything? e, int n) async => null;
''');
    expect(r.errors, isEmpty);
  });

  test('types from prefixed imports keep their prefix', () async {
    final r = await _compile(
      '''
@coroutine
Future<Map<String, m.Color>> paint(
  td.Uint8List bytes,
  List<m.Color?> colors,
) async => {};
''',
      imports:
          "import 'dart:typed_data' as td;\n"
          "import 'package:volley_workers_gen/models.dart' as m;",
      others: {
        'volley_workers_gen|lib/models.dart': 'enum Color { red, green }',
      },
    );
    expect(r.errors, isEmpty);
    expect(r.generated, contains('td.Uint8List arg0'));
    expect(r.generated, contains('m.Color.values.byName'));
  });

  test('a type visible both ways is written without the prefix', () async {
    final r = await _compile(
      '@coroutine\nint size(Uint8List bytes) => bytes.length;',
      imports:
          "import 'dart:typed_data' as td;\n"
          "import 'dart:typed_data';",
    );
    expect(r.errors, isEmpty);
    expect(r.generated, isNot(contains('td.')));
  });

  test('classes named like dart:core types use their own codecs', () async {
    final r = await _compile('''
@encodable
final class Duration implements Message {
  final String label;
  const Duration(this.label);
}

@coroutine
String describe(Duration d) => d.label;
''');
    expect(r.errors, isEmpty);
    expect(r.generated, contains(r'$DurationToMap(arg0)'));
  });

  group('an @encodable class from another library', () {
    const models = '''
import 'package:volley_workers/volley_workers.dart';
part 'models.gen.dart';

@encodable
final class Job implements Message {
  final int id;
  const Job(this.id);
}
''';
    const body = '''
@encodable
final class Batch implements Message {
  final List<Job> jobs;
  const Batch(this.jobs);
}

@actor
Job first(Batch batch) => batch.jobs.first;
''';
    const others = {'volley_workers_gen|lib/models.dart': models};

    for (final (name, imports) in [
      ('a plain import', "import 'models.dart';"),
      (
        'an import that shows the codecs',
        r"import 'models.dart' show Job, $JobToMap, $JobFromMap;",
      ),
      (
        'codecs from a second import',
        "import 'models.dart' show Job;\nimport 'models.dart' as m;",
      ),
    ]) {
      test('compiles with $name', () async {
        final r = await _compile(body, imports: imports, others: others);
        expect(r.errors, isEmpty);
      });
    }

    test('compiles with a prefixed import', () async {
      final r = await _compile(
        '@coroutine\nm.Job copy(m.Job job) => job;',
        imports: "import 'models.dart' as m;",
        others: others,
      );
      expect(r.errors, isEmpty);
      expect(r.generated, contains(r'm.$JobToMap(arg0)'));
    });

    test('compiles through an export', () async {
      final r = await _compile(
        body,
        imports: "import 'barrel.dart';",
        others: {
          ...others,
          'volley_workers_gen|lib/barrel.dart': "export 'models.dart';",
        },
      );
      expect(r.errors, isEmpty);
    });

    for (final (name, imports, barrel) in [
      ('show', "import 'models.dart' show Job;", ''),
      ('hide', r"import 'models.dart' hide $JobToMap;", ''),
      (
        'an export with show',
        "import 'barrel.dart';",
        "export 'models.dart' show Job;",
      ),
    ]) {
      test('fails the build when $name leaves the codecs out', () async {
        final logs = await _buildLogs(body, imports, {
          ...others,
          'volley_workers_gen|lib/barrel.dart': barrel,
        });
        expect(logs, contains(r'add `$JobToMap, $JobFromMap` to `show`'));
      });
    }
  });
}
