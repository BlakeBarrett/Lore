import 'dart:io' as io show IOSink, exit, stdout;

import 'package:lore/artifact.dart';
import 'package:lore/md5_utils.dart';
import 'package:lore/repo/lore_repo.dart';
import 'package:lore/remark.dart';
import 'package:regexpattern/regexpattern.dart';

typedef LoreExit = void Function(int code);

/// Command-line front-end for Lore.
///
/// Deliberately free of `package:flutter` imports: `tool/build_console.dart`
/// AOT-compiles this into a standalone `bin/lore`, and the Dart VM cannot
/// embed Flutter. Entry points assign the seam before constructing the
/// console:
///
/// * `lib/console_main.dart` (standalone CLI) binds the pure-Dart
///   `RestLoreRepo` (Firestore/Identity-Toolkit REST — the Firebase SDK
///   plugins have no Linux implementation and no standalone-VM path),
/// * `lib/main.dart` (desktop app with args) binds `FirebaseLoreRepo`,
/// * tests assign a mock/`FakeLoreRepo` directly.
///
/// Other seams: [LoreConsole.stdout] (output, defaults to real stdout) and
/// [LoreConsole.exit] (process exit, defaults to `exit`).
class LoreConsole {
  LoreConsole([this.args = const []]) {
    done = _handleArgs();
  }

  final List<String> args;

  /// Completes once the command has been handled (useful in tests, since the
  /// constructor cannot be awaited).
  late final Future<void> done;

  /// Injectable seams; set [api] before constructing [LoreConsole] in tests.
  static late LoreRepo api;
  static io.IOSink stdout = io.stdout;
  static LoreExit exit = (final int code) => io.exit(code);

  Future<void> _handleArgs() async {
    if (args.isEmpty) {
      _printUsage();
      exit(0);
      return;
    }

    final String command = args[0].toLowerCase();

    // Single exit point: command handlers RETURN their exit code instead of
    // calling exit() themselves. (An inner exit() followed by a fall-through
    // to a trailing exit(0) used to mask failures whenever exit was stubbed
    // out — real io.exit never returns, so behavior there is unchanged.)
    int exitCode;
    try {
      switch (command) {
        case 'help':
          _printUsage();
          exitCode = 0;

        case 'get':
          if (args.length < 2) {
            stdout.writeln('Error: Missing artifact identifier');
            _printCommandUsage('get');
            exitCode = 1;
          } else {
            exitCode = await _getArtifact(args[1]);
          }

        case 'add-remark':
          if (args.length < 3) {
            stdout.writeln('Error: Missing md5sum or remark text');
            _printCommandUsage('add-remark');
            exitCode = 1;
          } else {
            exitCode = await _addRemark(args[1], args.sublist(2).join(' '));
          }

        case 'login':
          if (args.length < 2) {
            stdout.writeln('Error: Missing JWT token');
            _printCommandUsage('login');
            exitCode = 1;
          } else {
            exitCode = await _login(args[1]);
          }

        case 'list-favorites':
          exitCode = await _listFavorites();

        default:
          stdout.writeln('Unknown command: $command');
          _printUsage();
          exitCode = 1;
      }
    } catch (e) {
      stdout.writeln('Error executing command: $e');
      exitCode = 1;
    }

    exit(exitCode);
  }

  Future<int> _getArtifact(final String identifier) async {
    stdout.writeln('Fetching artifact: $identifier');

    Artifact artifact;
    if (identifier.isMD5()) {
      artifact = await api.loadArtifact(identifier) ??
          Artifact(path: '', md5sum: identifier);
    } else {
      final md5sum = md5SumFor(identifier);
      stdout.writeln('Calculated MD5: $md5sum');
      artifact =
          await api.loadArtifact(md5sum) ?? Artifact(path: '', md5sum: md5sum);
    }

    stdout.writeln('Artifact: ${artifact.path} (${artifact.md5sum})');

    // artifact.remarks is never populated by loadArtifact — the remarks
    // must be fetched explicitly or `lore get` silently prints nothing.
    final List<Remark> remarks = await api.loadRemarks(md5sum: artifact.md5sum);
    if (remarks.isNotEmpty) {
      stdout.writeln('\nRemarks:');
      for (final remark in remarks) {
        stdout.writeln('- ${remark.text} (by: ${remark.author})');
      }
    } else {
      stdout.writeln('\nNo remarks found.');
    }
    return 0;
  }

  Future<int> _addRemark(final String md5sum, final String remarkText) async {
    if (api.userId == null) {
      stdout.writeln('Error: You must be logged in to add remarks.');
      return 1;
    }

    stdout.writeln('Adding remark to artifact $md5sum: "$remarkText"');

    try {
      await api.saveRemark(
          remark: remarkText, md5sum: md5sum, userId: api.userId);
      stdout.writeln('Remark added successfully!');
      return 0;
    } catch (e) {
      stdout.writeln('Failed to add remark: $e');
      return 1;
    }
  }

  Future<int> _login(final String jwt) async {
    stdout.writeln('Attempting to log in with provided JWT...');

    try {
      final String? email = await api.loginWithJwt(jwt);
      stdout.writeln('Login successful!');
      stdout.writeln('User: ${email ?? "Unknown"}');
      return 0;
    } catch (e) {
      stdout.writeln('Login failed: $e');
      return 1;
    }
  }

  Future<int> _listFavorites() async {
    if (api.userId == null) {
      stdout.writeln('Error: You must be logged in to list favorites.');
      return 1;
    }

    stdout.writeln('Fetching your favorite artifacts...');

    try {
      final favorites = await api.loadFavoritesArtifacts(userId: api.userId);

      if (favorites.isEmpty) {
        stdout.writeln('You have no favorite artifacts.');
        return 0;
      }

      stdout.writeln('\nYour favorites:');
      for (final artifact in favorites) {
        stdout.writeln('- ${artifact.path} (${artifact.md5sum})');
      }
      return 0;
    } catch (e) {
      stdout.writeln('Failed to fetch favorites: $e');
      return 1;
    }
  }

  void _printUsage() {
    stdout.writeln(
        'Lore - Every hash has a story. Permanent remarks on any file, URL or token.');
    stdout.writeln('\nUsage:');
    stdout.writeln('  lore <command> [arguments]\n');
    stdout.writeln('Available commands:');
    stdout.writeln('  help                   Show this help message');
    stdout.writeln('  get <md5|text>         Get artifact by MD5 hash or text');
    stdout.writeln('  add-remark <md5> <text>  Add a remark to an artifact');
    stdout.writeln('  login <jwt>            Login with a JWT token');
    stdout.writeln('  list-favorites         List your favorite artifacts');
  }

  void _printCommandUsage(final String command) {
    switch (command) {
      case 'get':
        stdout.writeln('Usage: lore get <md5|text>');
        stdout.writeln(
            '  Retrieves an artifact and its remarks by MD5 hash or text content.');

      case 'add-remark':
        stdout.writeln('Usage: lore add-remark <md5> <text>');
        stdout.writeln(
            '  Adds a new remark to the artifact with the specified MD5 hash.');

      case 'login':
        stdout.writeln('Usage: lore login <jwt>');
        stdout.writeln('  Authenticates using a Firebase auth token.');
    }
  }
}
