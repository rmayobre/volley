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
/// `_$ClassName` (followed by `ToMap` / `FromMap`).
String generatedName(String className) => '_\$$className';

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
    final name = type.element.name;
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
        return '${generatedName(name!)}ToMap($expr)';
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
    final name = type.element.name;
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
        return '${generatedName(name!)}FromMap(_\$volleyAsMap($expr))';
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
