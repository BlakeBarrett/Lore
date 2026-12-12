import 'package:lore/artifact.dart';
import 'package:lore/remark.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Artifact', () {
    test('name returns last segment for a path with separators', () {
      final artifact = Artifact(path: 'some/dir/file.txt', md5sum: 'abc');
      expect(artifact.name, 'file.txt');
    });

    test('name returns the whole value when there are no separators', () {
      final artifact = Artifact(path: 'file.txt', md5sum: 'abc');
      expect(artifact.name, 'file.txt');
    });

    test('name is empty for an empty path', () {
      final artifact = Artifact(path: '', md5sum: 'abc');
      expect(artifact.name, '');
    });

    test('ctor carries sha256 when known', () {
      final artifact = Artifact(
        path: 'file.txt',
        md5sum: 'd41d8cd98f00b204e9800998ecf8427e',
        sha256:
            'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
      );
      expect(artifact.sha256,
          'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855');
    });

    test('sha256 is null when not provided (pre-migration rows)', () {
      final artifact = Artifact(
          path: 'file.txt', md5sum: 'd41d8cd98f00b204e9800998ecf8427e');
      expect(artifact.sha256, isNull);
    });

    test('== is true for artifacts with the same md5sum', () {
      final a = Artifact(path: 'x/file.txt', md5sum: 'abc');
      final b = Artifact(path: 'y/file.txt', md5sum: 'abc');
      expect(a, equals(b));
    });

    test(
        'hashCode agrees with == for equal artifacts with different paths '
        '(contract regression: == compares md5sum only)', () {
      final a = Artifact(path: 'x/file.txt', md5sum: 'abc');
      final b = Artifact(path: 'y/file.txt', md5sum: 'abc');
      // Regression: == said equal while hashCode mixed in path, breaking
      // Set/Map lookups and List.contains semantics.
      expect(a.hashCode, b.hashCode);
      expect({a}.contains(b), isTrue);
      // Favorites behavior depends on this: a favorite loaded from the
      // server (name-only path) must match the locally dropped file.
      final favorites = <Artifact>[Artifact(path: 'file.txt', md5sum: 'abc')];
      expect(favorites.contains(Artifact(path: '/a/b/file.txt', md5sum: 'abc')),
          isTrue);
    });

    test(
        'hashCode does not throw and is stable for real MD5 values '
        '(regression: old int.parse(radix: 32) threw FormatException)', () {
      final a = Artifact(
          path: 'test/path.txt', md5sum: 'd41d8cd98f00b204e9800998ecf8427e');
      final b = Artifact(
          path: 'test/path.txt', md5sum: 'd41d8cd98f00b204e9800998ecf8427e');
      // The old implementation called int.parse(md5sum.substring(0, 32),
      // radix: 32), which throws FormatException on hex chars like 'd41d8...'.
      expect(() => a.hashCode, returnsNormally);
      expect(a.hashCode, b.hashCode);
    });

    test('fromURI strips a trailing slash and hashes the value', () {
      final artifact = Artifact.fromURI(Uri.parse('https://example.com/'));
      expect(artifact.path, 'https://example.com');
      expect(artifact.md5sum.length, 32);
    });
  });

  group('Remark', () {
    test('id is the Firestore document id (a string)', () {
      final remark =
          Remark('hello', 'u-1', DateTime(2026, 1, 2), 'auto-id-abc123');
      expect(remark.text, 'hello');
      expect(remark.author, 'u-1');
      expect(remark.id, 'auto-id-abc123');
    });

    test('== and hashCode key on (id ?? timestamp, text)', () {
      final ts = DateTime(2026, 1, 1);
      final a = Remark('hi', 'u', ts, 'doc-1');
      final b = Remark('hi', 'other', ts, 'doc-1');
      expect(a, equals(b));
      expect(a.hashCode, b.hashCode);

      final c = Remark('different', 'u', ts, 'doc-1');
      expect(a, isNot(equals(c)));
    });

    test('== falls back to timestamp when ids are absent', () {
      final ts = DateTime(2026, 1, 1);
      final a = Remark.simple(text: 'hi', timestamp: ts);
      final b = Remark.simple(text: 'hi', timestamp: ts);
      expect(a, equals(b));
      expect(a.hashCode, b.hashCode);
    });

    test('the positional ctor defaults id to null (no sentinel)', () {
      final ts = DateTime(2026, 1, 1);
      final positional = Remark('hi', 'u', ts); // id defaults to null
      final nullable = Remark.simple(text: 'hi', author: 'u', timestamp: ts);
      expect(positional.id, isNull);
      expect(nullable.id, isNull);
      expect(positional, equals(nullable));
      expect(positional.hashCode, nullable.hashCode);
      expect({positional}.contains(nullable), isTrue);
    });

    test('a real id ignores the timestamp, an absent id does not', () {
      final ts1 = DateTime(2026, 1, 1);
      final ts2 = DateTime(2026, 2, 2);
      // Same real id, different timestamps: equal (id wins).
      final a = Remark('hi', 'u', ts1, 'doc-5');
      final b = Remark('hi', 'other', ts2, 'doc-5');
      expect(a, equals(b));
      expect(a.hashCode, b.hashCode);
      // No id: different timestamps must NOT be equal.
      final c = Remark.simple(text: 'hi', timestamp: ts1);
      final d = Remark.simple(text: 'hi', timestamp: ts2);
      expect(c, isNot(equals(d)));
    });
  });
}
