import 'package:lore_server/lore_server.dart';
import 'package:test/test.dart';

/// The hash-key abstraction (owner decision 2026-12-14): every surface
/// deals in [LoreHash]; algorithm knowledge lives in the parse layer.
void main() {
  const md5 = '0123456789abcdef0123456789abcdef';
  final sha = 'ab' * 32; // 64 hex

  group('LoreHash.tryParse', () {
    test('accepts both supported formats', () {
      final key = LoreHash.tryParse(md5);
      expect(key, isNotNull);
      expect(key!.format, HashFormat.md5);
      expect(key.isRecordKey, isTrue);

      final alias = LoreHash.tryParse(sha);
      expect(alias, isNotNull);
      expect(alias!.format, HashFormat.sha256);
      expect(alias.isRecordKey, isFalse);
    });

    test('normalizes case', () {
      expect(LoreHash.tryParse(md5.toUpperCase())!.value, md5);
      expect(LoreHash.tryParse(sha.toUpperCase())!.value, sha);
    });

    test('rejects wrong lengths, non-hex, and empty', () {
      expect(LoreHash.tryParse('a' * 31), isNull);
      expect(LoreHash.tryParse('a' * 33), isNull);
      expect(LoreHash.tryParse('a' * 63), isNull);
      expect(LoreHash.tryParse('a' * 65), isNull);
      expect(LoreHash.tryParse('g' * 32), isNull);
      expect(LoreHash.tryParse(''), isNull);
      expect(LoreHash.tryParse('not-a-hash'), isNull);
    });

    test('equality and toString carry the format', () {
      expect(LoreHash.tryParse(md5), LoreHash.tryParse(md5.toUpperCase()));
      expect(LoreHash.tryParse(md5)!.toString(), 'md5:$md5');
      expect(LoreHash.tryParse(sha)!.displayName, 'sha256');
    });
  });
}
