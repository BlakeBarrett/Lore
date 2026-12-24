import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lore/artifact.dart';
import 'package:lore/lore_console.dart';
import 'package:lore/md5_utils.dart';
import 'package:lore/remark.dart';
import 'package:lore/repo/server_rest_repo.dart';

class FakeFileBackend implements LoreCliFileBackend {
  final artifacts = <String, Artifact?>{};
  final remarksByMd5 = <String, List<Remark>>{};
  final posted = <Map<String, Object?>>[];
  final deletedRemarkIds = <String>[];
  Object? postFailure;
  Object? deleteFailure;
  String? artifactRequestedFor;
  String? remarksRequestedFor;

  @override
  Future<Artifact?> loadArtifact(final String md5sum) async {
    artifactRequestedFor = md5sum;
    return artifacts[md5sum];
  }

  @override
  Future<List<Remark>> loadRemarks({required final String md5sum}) async {
    remarksRequestedFor = md5sum;
    return remarksByMd5[md5sum] ?? const [];
  }

  @override
  Future<void> postRemark({
    required final String md5sum,
    required final String text,
    final String? name,
  }) async {
    if (postFailure != null) throw postFailure!;
    posted.add({'md5': md5sum, 'text': text, 'name': name});
  }

  @override
  Future<void> deleteRemark({required final String id}) async {
    if (deleteFailure != null) throw deleteFailure!;
    deletedRemarkIds.add(id);
  }
}

void main() {
  const md5 = '4fa74482cf4a3c95ed11e18696a628ac';

  late FakeFileBackend backend;
  late List<int> exitCodes;
  late Directory captureDir;
  late File outFile;
  late File errFile;
  late IOSink outSink;
  late IOSink errSink;

  // chmod 000 is not enforced for root; skip the exit-3 test there instead of
  // letting it pass vacuously.
  final runningAsRoot = Platform.environment['USER'] == 'root';

  setUp(() async {
    backend = FakeFileBackend();
    exitCodes = <int>[];
    // The console's output seams are IOSink; capture real sinks into temp
    // files so the tests exercise the production seam types.
    captureDir = await Directory.systemTemp.createTemp('lore-cli-cap-');
    outFile = File('${captureDir.path}/stdout.txt');
    errFile = File('${captureDir.path}/stderr.txt');
    outSink = outFile.openWrite();
    errSink = errFile.openWrite();
    LoreConsole.fileBackend = backend;
    LoreConsole.stdout = outSink;
    LoreConsole.stderr = errSink;
    LoreConsole.exit = exitCodes.add;
  });

  tearDown(() async {
    await outSink.close();
    await errSink.close();
    LoreConsole.fileBackend = null;
    LoreConsole.stdout = stdout;
    LoreConsole.stderr = stderr;
    LoreConsole.exit = (final int code) => exit(code);
    await captureDir.delete(recursive: true);
  });

  Future<String> outText() async {
    await outSink.flush();
    return outFile.readAsString();
  }

  Future<String> errText() async {
    await errSink.flush();
    return errFile.readAsString();
  }

  Future<void> run(final List<String> args) => LoreConsole(args).done;

  test('isLoreFileForm routes legacy commands away from the positional form',
      () {
    expect(isLoreFileForm(const []), isFalse);
    expect(isLoreFileForm(const ['help']), isFalse);
    expect(isLoreFileForm(const ['get', md5]), isFalse);
    expect(isLoreFileForm(const ['ADD-REMARK', md5, 'x']), isFalse);
    expect(isLoreFileForm(const ['--help']), isFalse);
    expect(isLoreFileForm(const [md5]), isTrue);
    expect(isLoreFileForm(const ['CHANGELOG.md', '--remark', 'x']), isTrue);
    expect(isLoreFileForm(const ['--remark', 'x', md5]), isTrue);
  });

  test('MD5 lookup is anonymous and prints artifact + remarks', () async {
    backend.artifacts[md5] =
        Artifact(path: 'Music/Viva La Vida.mp3', md5sum: md5);
    backend.remarksByMd5[md5] = [
      Remark.simple(
        text: 'First!',
        author: 'agent:hermes',
        timestamp: DateTime.utc(2026, 12, 16),
        id: 'abc',
      ),
    ];
    await run([md5]);
    expect(exitCodes, [0]);
    expect(backend.artifactRequestedFor, md5);
    expect(backend.remarksRequestedFor, md5);
    expect(backend.posted, isEmpty);
    expect(await outText(), contains('Music/Viva La Vida.mp3'));
    expect(await outText(), contains('First!'));
    expect(await outText(), contains('agent:hermes'));
  });

  test('uppercase MD5 is lowercased before lookup', () async {
    await run([md5.toUpperCase()]);
    expect(exitCodes, [0]);
    expect(backend.artifactRequestedFor, md5);
    expect(backend.remarksRequestedFor, md5);
  });

  test('unknown hash prints the no-record state and exits 0', () async {
    await run([md5]);
    expect(exitCodes, [0]);
    expect(await outText(), contains('No artifact record'));
    expect(await outText(), contains('No remarks yet'));
  });

  test('existing file is hashed with streaming MD5; path never leaves the CLI',
      () async {
    final dir = await Directory.systemTemp.createTemp('lore-cli-test');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/CHANGELOG.md');
    await file.writeAsString('Hello, world!');
    final expected = await calculateMD5(file.openRead());
    expect(expected, '6cd3556deb0da54bca060b4c39479839');

    await run([file.path]);
    expect(exitCodes, [0]);
    expect(backend.artifactRequestedFor, expected);
    expect(backend.remarksRequestedFor, expected);
    expect(await outText(), contains(expected));
    expect(backend.posted, isEmpty);
  });

  test('existing file can be posted to with --remark', () async {
    final dir = await Directory.systemTemp.createTemp('lore-cli-test');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/CHANGELOG.md');
    await file.writeAsString('Hello, world!');
    final expected = await calculateMD5(file.openRead());

    await run([
      file.path,
      '--remark',
      'This is the changelog file for this repo.',
    ]);
    expect(exitCodes, [0]);
    expect(backend.posted, [
      {
        'md5': expected,
        'text': 'This is the changelog file for this repo.',
        'name': null,
      },
    ]);
  });

  test('missing non-hex path is a usage error (exit 1)', () async {
    await run(['definitely-not-a-real-file-xyz.md']);
    expect(exitCodes, [1]);
    expect(await errText(), contains('not an existing file'));
  });

  test('a directory is not a readable file: usage error (exit 1)', () async {
    final dir = await Directory.systemTemp.createTemp('lore-cli-test');
    addTearDown(() => dir.delete(recursive: true));
    // A directory is an existing path but not a regular file: usage error,
    // regardless of platform-specific File.exists() semantics.
    await run([dir.path]);
    expect(exitCodes, [1]);
    expect(await errText(), contains('not an existing file'));
  });

  test('an existing but unreadable file exits 3', () async {
    final dir = await Directory.systemTemp.createTemp('lore-cli-test');
    final file = File('${dir.path}/secret.txt');
    await file.writeAsString('secret');
    expect(Process.runSync('chmod', ['000', file.path]).exitCode, 0);
    addTearDown(() async {
      Process.runSync('chmod', ['600', file.path]);
      await dir.delete(recursive: true);
    });
    try {
      // Probe first: root can read mode-000 files, where there is nothing
      // to verify.
      await file.openRead().drain<void>();
      return;
    } on FileSystemException {
      // Expected: permission denied.
    }
    await run([file.path]);
    expect(exitCodes, [3]);
    expect(await errText(), contains('cannot read'));
  }, skip: runningAsRoot ? 'chmod 000 is not enforced for root' : false);

  test('missing positional is a usage error', () async {
    await run(['--remark', 'hello']);
    expect(exitCodes, [1]);
    expect(await errText(), contains('missing file or MD5'));
  });

  test('option without a value is a usage error', () async {
    await run([md5, '--remark']);
    expect(exitCodes, [1]);
    expect(await errText(), contains('missing value for --remark'));
  });

  test('unknown option is a usage error', () async {
    await run([md5, '--frobnicate']);
    expect(exitCodes, [1]);
    expect(await errText(), contains('unknown option'));
  });

  test('extra positional is a usage error', () async {
    await run([md5, 'other']);
    expect(exitCodes, [1]);
    expect(await errText(), contains('unexpected extra argument'));
  });

  test('--remark with empty text is rejected', () async {
    await run([md5, '--remark', '']);
    expect(exitCodes, [1]);
    expect(backend.posted, isEmpty);
  });

  test('--name without --remark is rejected', () async {
    await run([md5, '--name', 'Foo']);
    expect(exitCodes, [1]);
    expect(backend.posted, isEmpty);
  });

  test('--remark posts through the backend with no name by default', () async {
    await run([md5, '--remark', 'hello']);
    expect(exitCodes, [0]);
    expect(backend.posted, [
      {'md5': md5, 'text': 'hello', 'name': null},
    ]);
  });

  test('--name is strictly opt-in and travels only with the remark', () async {
    await run([md5, '--remark', 'hello', '--name', 'My Changelog']);
    expect(exitCodes, [0]);
    expect(backend.posted.single['name'], 'My Changelog');
    expect(backend.posted.single['md5'], md5);
  });

  test('missing write credential exits 2 with authentication guidance',
      () async {
    backend.postFailure = const CliCredentialsMissingException();
    await run([md5, '--remark', 'hello']);
    expect(exitCodes, [2]);
    final err = await errText();
    expect(err, contains('LORE_AGENT_TOKEN'));
    expect(err, contains('lore login'));
    expect(backend.posted, isEmpty);
  });

  test('401 exits 4 and says to re-run lore login', () async {
    backend.postFailure = ServerRestLoreException(401, 'invalid token');
    await run([md5, '--remark', 'hello']);
    expect(exitCodes, [4]);
    final err = await errText();
    expect(err, contains('lore login'));
    expect(err, contains('401'));
  });

  test('403 exits 4', () async {
    backend.postFailure = ServerRestLoreException(403, 'forbidden');
    await run([md5, '--remark', 'hello']);
    expect(exitCodes, [4]);
  });

  test('429 exits 6', () async {
    backend.postFailure = ServerRestLoreException(429, 'rate limited');
    await run([md5, '--remark', 'hello']);
    expect(exitCodes, [6]);
    expect(await errText(), contains('rate limited'));
  });

  test('500 exits 5', () async {
    backend.postFailure = ServerRestLoreException(500, 'boom');
    await run([md5, '--remark', 'hello']);
    expect(exitCodes, [5]);
  });

  test('generic transport error exits 5', () async {
    backend.postFailure = Exception('down');
    await run([md5, '--remark', 'hello']);
    expect(exitCodes, [5]);
  });

  group('serverOriginFromEnvironment (HTTPS guard)', () {
    test('default is the HTTPS production origin', () {
      expect(serverOriginFromEnvironment({}), 'https://loreapp.xyz');
    });

    test('https accepted', () {
      expect(serverOriginFromEnvironment(
              {'LORE_SERVER_URL': 'https://loreapp.xyz'}),
          'https://loreapp.xyz');
    });

    test('http localhost accepted', () {
      expect(serverOriginFromEnvironment(
              {'LORE_SERVER_URL': 'http://localhost:8080'}),
          'http://localhost:8080');
    });

    test('http 127.0.0.1 accepted', () {
      expect(serverOriginFromEnvironment(
              {'LORE_SERVER_URL': 'http://127.0.0.1:8080'}),
          'http://127.0.0.1:8080');
    });

    test('http [::1] accepted', () {
      expect(serverOriginFromEnvironment(
              {'LORE_SERVER_URL': 'http://[::1]:8080'}),
          'http://[::1]:8080');
    });

    test('http external host refused', () {
      expect(serverOriginFromEnvironment(
              {'LORE_SERVER_URL': 'http://evil.example.com'}),
          isNull);
    });

    test('non-http scheme refused', () {
      expect(serverOriginFromEnvironment({'LORE_SERVER_URL': 'ftp://x'}),
          isNull);
    });

    test('trailing slash stripped', () {
      expect(serverOriginFromEnvironment(
              {'LORE_SERVER_URL': 'https://x.com/'}),
          'https://x.com');
    });

    test('double trailing slash is a path component, refused', () {
      expect(serverOriginFromEnvironment(
              {'LORE_SERVER_URL': 'https://x.com//'}),
          isNull);
    });

    test('https with a path component refused (origin only)', () {
      expect(
          serverOriginFromEnvironment(
              {'LORE_SERVER_URL': 'https://loreapp.xyz/api'}),
          isNull);
    });

    test('http localhost with a path component refused', () {
      expect(
          serverOriginFromEnvironment(
              {'LORE_SERVER_URL': 'http://localhost:8080/v1'}),
          isNull);
    });

    test('bare trailing slash on localhost is an origin, accepted', () {
      expect(serverOriginFromEnvironment(
              {'LORE_SERVER_URL': 'http://localhost:8080/'}),
          'http://localhost:8080');
    });
  });

  group('delete-remark', () {
    test('missing id exits 1 with usage', () async {
      await run(['delete-remark']);
      expect(exitCodes, [1]);
      expect(await outText(), contains('Missing remark id'));
    });

    test('invalid id exits 1', () async {
      await run(['delete-remark', 'bad id!']);
      expect(exitCodes, [1]);
      expect(await errText(), contains('1-64 URL-safe'));
    });

    test('success exits 0 and records the id', () async {
      await run(['delete-remark', 'r1']);
      expect(exitCodes, [0]);
      expect(backend.deletedRemarkIds, ['r1']);
      expect(await outText(), contains('Remark r1 deleted.'));
    });

    test('missing credential exits 2 with guidance', () async {
      backend.deleteFailure = const CliCredentialsMissingException();
      await run(['delete-remark', 'r1']);
      expect(exitCodes, [2]);
      final err = await errText();
      expect(err, contains('LORE_AGENT_TOKEN'));
      expect(err, contains('lore login'));
    });

    test('401 exits 4 mentioning lore login', () async {
      backend.deleteFailure = ServerRestLoreException(401, 'invalid token');
      await run(['delete-remark', 'r1']);
      expect(exitCodes, [4]);
      expect(await errText(), contains('lore login'));
    });

    test('403 exits 4', () async {
      backend.deleteFailure = ServerRestLoreException(403, 'not your remark');
      await run(['delete-remark', 'r1']);
      expect(exitCodes, [4]);
    });

    test('429 exits 6', () async {
      backend.deleteFailure = ServerRestLoreException(429, 'rate limited');
      await run(['delete-remark', 'r1']);
      expect(exitCodes, [6]);
    });

    test('500 exits 5', () async {
      backend.deleteFailure = ServerRestLoreException(500, 'boom');
      await run(['delete-remark', 'r1']);
      expect(exitCodes, [5]);
    });

    test('generic error exits 5', () async {
      backend.deleteFailure = Exception('down');
      await run(['delete-remark', 'r1']);
      expect(exitCodes, [5]);
    });
  });

  test('help documents the positional form and mint-only name semantics',
      () async {
    await run(['help']);
    expect(exitCodes, [0]);
    final text = await outText();
    expect(text, contains('lore <file|md5> [--remark TEXT] [--name NAME]'));
    expect(text, contains('never sent'));
    expect(text, contains('first writer wins'));
    // Legacy commands remain documented.
    expect(text, contains('add-remark'));
    expect(text, contains('list-favorites'));
  });

  test('--help flag prints usage and exits 0', () async {
    await run(['--help']);
    expect(exitCodes, [0]);
    expect(await outText(), contains('Usage:'));
  });
}
