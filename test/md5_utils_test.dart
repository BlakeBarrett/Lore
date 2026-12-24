import 'dart:io';

import 'package:lore/md5_utils.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('MD5 Utils', () {
    test('calculateMD5', () async {
      // Create a temporary file and write some data to it
      final file = File('${Directory.systemTemp.path}/test.txt');
      await file.writeAsString('Hello, world!');

      final byteStream = file.openRead();
      // Calculate the MD5 hash of the file
      final hash = await calculateMD5(byteStream);

      // Verify the hash
      expect(hash, '6cd3556deb0da54bca060b4c39479839');

      // Clean up
      await file.delete();
    });

    test('calculateMD5 propagates stream read errors', () async {
      // Regression: the old catch returned '' — callers happily persisted an
      // artifact keyed by the empty string instead of surfacing the failure.
      final failing = Stream<List<int>>.error(StateError('disk on fire'));
      await expectLater(
        calculateMD5(failing),
        throwsA(isA<StateError>()),
      );
    });

    test('calculateMD5 propagates errors from unreadable files', () async {
      final missing = File('${Directory.systemTemp.path}/lore-no-such-file');
      await expectLater(
        calculateMD5(missing.openRead()),
        throwsA(isA<FileSystemException>()),
      );
    });

    test('md5SumFor', () {
      // Calculate the MD5 hash of a string
      final hash = md5SumFor('Hello, world!');

      // Verify the hash
      expect(hash, '6cd3556deb0da54bca060b4c39479839');
    });
  });
}
