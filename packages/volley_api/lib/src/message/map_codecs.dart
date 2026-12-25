/// Helpers used by `@encodable`-generated codecs and hand-written
/// `MapEncodableMessage` implementations to encode types that `jsify()`/`dartify()`
/// don't carry across faithfully — [RegExp], [BigInt], [DateTime] and numbers —
/// into values built entirely out of types they do (`String`, `bool`, `num`).
library;

import 'unsendable_message_exception.dart';

const _isWeb = bool.fromEnvironment('dart.library.js_interop');

/// The largest integer a JavaScript number holds exactly: 2^53 - 1.
const _maxSafeInteger = 9007199254740991;

/// Encodes [value], including its flags, as a map of `String`/`bool` values.
Map<String, Object?> regExpToMap(RegExp value) => {
  'pattern': value.pattern,
  'multiLine': value.isMultiLine,
  'caseSensitive': value.isCaseSensitive,
  'unicode': value.isUnicode,
  'dotAll': value.isDotAll,
};

/// Rebuilds a [RegExp] from the output of [regExpToMap].
RegExp regExpFromMap(Map<String, Object?> map) => RegExp(
  map['pattern'] as String,
  multiLine: map['multiLine'] as bool? ?? false,
  caseSensitive: map['caseSensitive'] as bool? ?? true,
  unicode: map['unicode'] as bool? ?? false,
  dotAll: map['dotAll'] as bool? ?? false,
);

/// Encodes [value] as its decimal string.
String bigIntToMap(BigInt value) => value.toString();

/// Parses a [BigInt] from the output of [bigIntToMap].
BigInt bigIntFromMap(Object? value) => BigInt.parse(value as String);

/// Returns [value] unchanged, after checking that JavaScript can represent it.
///
/// Throws an [UnsendableMessageException] on the web if [value] is beyond
/// ±(2^53 - 1), because it would silently arrive as a different number. Use a
/// [BigInt] for such values. Isolates have no such limit, so nothing is checked
/// on native platforms.
int encodeInt(int value) {
  if (_isWeb && value.abs() > _maxSafeInteger) {
    throw UnsendableMessageException(
      int,
      RangeError.range(value, -_maxSafeInteger, _maxSafeInteger, 'value'),
    );
  }
  return value;
}

/// Reads an [int] that crossed a web worker boundary.
///
/// JavaScript has a single number type, so in a `dart2wasm` build every number
/// arrives as a [double].
int decodeInt(Object? value) => (value as num).toInt();

/// Reads a [double] that crossed a web worker boundary. The counterpart of
/// [decodeInt].
double decodeDouble(Object? value) => (value as num).toDouble();

/// Encodes [value] to the microsecond, including whether it is in UTC.
///
/// Milliseconds and microseconds are separate because a single count of
/// microseconds exceeds what a JavaScript number holds after the year 2255.
Map<String, Object?> dateTimeToMap(DateTime value) => {
  'ms': value.millisecondsSinceEpoch,
  'us': value.microsecond,
  'utc': value.isUtc,
};

/// Rebuilds a [DateTime] from the output of [dateTimeToMap].
DateTime dateTimeFromMap(Map<String, Object?> map) =>
    DateTime.fromMillisecondsSinceEpoch(
      decodeInt(map['ms']),
      isUtc: map['utc'] as bool,
    ).add(Duration(microseconds: decodeInt(map['us'])));
