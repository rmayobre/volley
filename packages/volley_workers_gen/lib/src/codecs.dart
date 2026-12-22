import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/nullability_suffix.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:source_gen/source_gen.dart';

/// Matches classes annotated with `@encodable` from `volley_workers`.
const encodableChecker = TypeChecker.typeNamedLiterally(
  'Encodable',
  inPackage: 'volley_workers',
);

/// Matches `MapEncodableMessage` implementations from `volley_api`.
const mapEncodableChecker = TypeChecker.typeNamedLiterally(
  'MapEncodableMessage',
  inPackage: 'volley_api',
);

/// Matches `Message` implementations from `volley_api`.
const messageChecker = TypeChecker.typeNamedLiterally(
  'Message',
  inPackage: 'volley_api',
);

/// Thrown for types the generator cannot send to a worker.
final class UnsupportedWorkerType implements Exception {
  /// Why the type cannot be sent, suitable for a build error.
  final String message;

  /// Creates the exception with [message].
  UnsupportedWorkerType(this.message);
  @override
  String toString() => message;
}

/// Name prefix of the generated codec functions for [className]:
/// `$ClassName` (followed by `ToMap` / `FromMap`).
///
/// The functions are public so that other libraries can send the class too.
/// Those of a private class are private as well.
String generatedName(String className) =>
    className.startsWith('_') ? '_\$$className' : '\$$className';

/// Spells types the way generated code in [_library] must write them,
/// including the prefix of the import that brings each name into scope.
final class TypeNames {
  final LibraryElement _library;

  /// Creates the names for code that becomes a part of [_library].
  TypeNames(this._library);

  /// The source form of [type], such as `td.Uint8List?` or
  /// `List<models.Color>`.
  String of(DartType type) {
    if (type is! InterfaceType) return type.getDisplayString();
    final element = type.element;
    final arguments = type.typeArguments;
    return [
      _prefixOf(element),
      element.name!,
      if (arguments.isNotEmpty) '<${arguments.map(of).join(', ')}>',
      if (type.nullabilitySuffix == NullabilitySuffix.question) '?',
    ].join();
  }

  /// How to write the name of the codec functions of the `@encodable` class
  /// [element], without the `ToMap` / `FromMap` at the end.
  ///
  /// The functions may not be generated yet, so this works out from the
  /// imports whether they will be visible. Throws an [UnsupportedWorkerType]
  /// if they won't be.
  String codecOf(InterfaceElement element) {
    final name = generatedName(element.name!);
    if (element.library == _library) return name;
    final functions = ['${name}ToMap', '${name}FromMap'];
    String? prefix;
    for (final import in _library.firstFragment.libraryImports) {
      if (!_letsThrough(import.combinators, functions) ||
          !_exposes(import.importedLibrary, element, functions, {})) {
        continue;
      }
      final importPrefix = import.prefix?.element.name;
      if (importPrefix == null) return name;
      prefix ??= '$importPrefix.';
    }
    if (prefix != null) return '$prefix$name';
    throw UnsupportedWorkerType(
      '`${element.name}` cannot be sent from this library, because the '
      'functions generated for it are not imported. Import '
      '${element.library.uri} without `show` or `hide`, or add '
      '`${functions.join(', ')}` to `show`. The same goes for any `export` '
      'in between.',
    );
  }

  /// Whether importing [library] brings the codec [functions] of [element]
  /// into scope, directly or through exports. [visited] guards against
  /// libraries that export each other.
  bool _exposes(
    LibraryElement? library,
    InterfaceElement element,
    List<String> functions,
    Set<LibraryElement> visited,
  ) {
    if (library == null) return false;
    if (library == element.library) return true;
    if (!visited.add(library)) return false;
    return library.firstFragment.libraryExports.any(
      (export) =>
          _letsThrough(export.combinators, functions) &&
          _exposes(export.exportedLibrary, element, functions, visited),
    );
  }

  /// Whether every one of [names] passes the `show` and `hide` [combinators].
  bool _letsThrough(
    List<NamespaceCombinator> combinators,
    List<String> names,
  ) => combinators.every(
    (combinator) => switch (combinator) {
      ShowElementCombinator(:final shownNames) => names.every(
        shownNames.contains,
      ),
      HideElementCombinator(:final hiddenNames) =>
        !names.any(hiddenNames.contains),
    },
  );

  /// `prefix.` if [element] is only visible through a prefixed import,
  /// otherwise the empty string.
  String _prefixOf(InterfaceElement element) {
    if (element.library == _library) return '';
    String? prefix;
    for (final import in _library.firstFragment.libraryImports) {
      final name = import.prefix?.element.name;
      if (name == null) {
        if (import.namespace.get2(element.name!) == element) return '';
      } else if (import.namespace.get2('$name.${element.name}') == element) {
        prefix ??= '$name.';
      }
    }
    return prefix ?? '';
  }
}

/// Builds the Dart expressions that convert values of [type] to and from the
/// JS-safe form (null, bool, num, String, List, Map, typed data) that web
/// workers can transfer.
final class Codec {
  final TypeNames _names;
  var _depth = 0;

  /// Creates a codec that writes type names as [_names] spells them.
  Codec(this._names);

  /// Expression that converts [expr] (a value of [type]) to its wire form.
  String encode(DartType type, String expr) {
    if (type.nullabilitySuffix == NullabilitySuffix.question) {
      final v = _next();
      final inner = _encodeNonNull(type, v);
      return '((${_names.of(type)} $v) => '
          '$v == null ? null : $inner)($expr)';
    }
    return _encodeNonNull(type, expr);
  }

  /// Expression that converts [expr] (an `Object?` wire value) to [type].
  String decode(DartType type, String expr) {
    if (type.nullabilitySuffix == NullabilitySuffix.question) {
      final v = _next();
      final inner = _decodeNonNull(type, v);
      return '((Object? $v) => $v == null ? null : $inner)($expr)';
    }
    return _decodeNonNull(type, expr);
  }

  /// A fresh variable name, so nested lambdas in one expression do not shadow
  /// each other.
  String _next() => 'v${_depth++}';

  /// Typed data (`Uint8List` and friends) is transferred as-is.
  bool _isTypedData(InterfaceType type) =>
      type.element.library.uri.toString() == 'dart:typed_data';

  /// Whether [type] is the class [name] from `dart:core`, and not another
  /// class that happens to have the same name.
  bool _isCore(InterfaceType type, String name) =>
      type.element.name == name && type.element.library.isDartCore;

  /// [encode] for a non-nullable [type]; throws [UnsupportedWorkerType] for
  /// types with no wire form.
  String _encodeNonNull(DartType type, String expr) {
    if (type is VoidType) return 'null';
    if (type is DynamicType || type.isDartCoreObject) return expr;
    if (type.isDartCoreNull) return 'null';
    if (type is! InterfaceType) {
      throw UnsupportedWorkerType('`$type` cannot be sent to a worker.');
    }
    if (type.isDartCoreInt) return 'encodeInt($expr)';
    if (type.isDartCoreDouble ||
        type.isDartCoreNum ||
        type.isDartCoreString ||
        type.isDartCoreBool ||
        _isTypedData(type)) {
      return expr;
    }
    if (_isCore(type, 'BigInt')) return 'bigIntToMap($expr)';
    if (_isCore(type, 'RegExp')) return 'regExpToMap($expr)';
    if (_isCore(type, 'DateTime')) return 'dateTimeToMap($expr)';
    if (_isCore(type, 'Duration')) return 'encodeInt($expr.inMicroseconds)';
    final element = type.element;
    if (element is EnumElement) return '$expr.name';
    if (type.isDartCoreList || type.isDartCoreSet || type.isDartCoreIterable) {
      final v = _next();
      final item = _encodeAt(type.typeArguments.first, v);
      return '$expr.map(($v) => $item).toList()';
    }
    if (type.isDartCoreMap) {
      final key = type.typeArguments.first;
      if (!key.isDartCoreString) {
        throw UnsupportedWorkerType(
          '`$type`: only maps with String keys can be sent to a worker.',
        );
      }
      final v = _next();
      final value = _encodeAt(type.typeArguments.last, v);
      return '$expr.map((k, $v) => MapEntry(k, $value))';
    }
    if (element is ClassElement) {
      if (encodableChecker.hasAnnotationOf(element)) {
        return '${_names.codecOf(element)}ToMap($expr)';
      }
      if (mapEncodableChecker.isAssignableFrom(element)) return '$expr.toMap()';
    }
    throw UnsupportedWorkerType(
      '`$type` cannot be sent to a worker. Annotate it with @encodable or '
      'implement MapEncodableMessage with a fromMap factory.',
    );
  }

  /// Encodes a collection element or map value held in variable [v].
  String _encodeAt(DartType type, String v) => encode(type, v);

  /// [decode] for a non-nullable [type]; the inverse of [_encodeNonNull].
  String _decodeNonNull(DartType type, String expr) {
    if (type is VoidType) return 'null';
    if (type is DynamicType) return expr;
    if (type.isDartCoreObject) return '$expr as Object';
    if (type.isDartCoreNull) return 'null';
    if (type is! InterfaceType) {
      throw UnsupportedWorkerType('`$type` cannot be sent to a worker.');
    }
    final display = _names.of(type);
    if (type.isDartCoreInt) return 'decodeInt($expr)';
    if (type.isDartCoreDouble) return 'decodeDouble($expr)';
    if (type.isDartCoreNum ||
        type.isDartCoreString ||
        type.isDartCoreBool ||
        _isTypedData(type)) {
      return '($expr as $display)';
    }
    if (_isCore(type, 'BigInt')) return 'bigIntFromMap($expr)';
    if (_isCore(type, 'RegExp')) {
      return 'regExpFromMap(_\$volleyAsMap($expr))';
    }
    if (_isCore(type, 'DateTime')) {
      return 'dateTimeFromMap(_\$volleyAsMap($expr))';
    }
    if (_isCore(type, 'Duration')) {
      return 'Duration(microseconds: decodeInt($expr))';
    }
    final element = type.element;
    if (element is EnumElement) {
      return '$display.values.byName($expr as String)';
    }
    if (type.isDartCoreList || type.isDartCoreSet || type.isDartCoreIterable) {
      final v = _next();
      final item = decode(type.typeArguments.first, v);
      final suffix = type.isDartCoreSet ? '.toSet()' : '.toList()';
      return '($expr as List).map(($v) => $item)$suffix';
    }
    if (type.isDartCoreMap) {
      final v = _next();
      final value = decode(type.typeArguments.last, v);
      final valueType = _names.of(type.typeArguments.last);
      return '($expr as Map).map((k, $v) => MapEntry<String, $valueType>(k as String, $value))';
    }
    if (element is ClassElement) {
      if (encodableChecker.hasAnnotationOf(element)) {
        return '${_names.codecOf(element)}FromMap(_\$volleyAsMap($expr))';
      }
      if (mapEncodableChecker.isAssignableFrom(element)) {
        final hasFromMap =
            element.constructors.any((c) => c.name == 'fromMap') ||
            element.methods.any((m) => m.isStatic && m.name == 'fromMap');
        if (hasFromMap) return '$display.fromMap(_\$volleyAsMap($expr))';
      }
    }
    throw UnsupportedWorkerType(
      '`$type` cannot be sent to a worker. Annotate it with @encodable or '
      'implement MapEncodableMessage with a fromMap factory.',
    );
  }
}
