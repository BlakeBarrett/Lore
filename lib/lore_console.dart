import 'dart:io' as io
    show
        File,
        FileSystemEntity,
        FileSystemEntityType,
        FileSystemException,
        IOSink,
        Platform,
        exit,
        stderr,
        stdout;

import 'package:lore/artifact.dart';
import 'package:lore/md5_utils.dart';
import 'package:lore/repo/lore_repo.dart';
import 'package:lore/repo/server_rest_repo.dart';
import 'package:lore/remark.dart';
import 'package:regexpattern/regexpattern.dart';

typedef LoreExit = void Function(int code);

/// Legacy sub-commands of [LoreConsole]. Anything else is parsed as the
/// positional `lore FILE|MD5 [--remark TEXT] [--name NAME]` form.
const Set<String> loreLegacyCommands = {
  'help',
  'get',
  'add-remark',
  'delete-remark',
  'login',
  'list-favorites',
};

/// Whether [args] select the positional file/MD5 form rather than a legacy
/// sub-command. Shared by [LoreConsole] and `lib/console_main.dart`, which
/// must bind a different backend for each form.
bool isLoreFileForm(final List<String> args) {
  if (args.isEmpty) return false;
  final first = args.first.toLowerCase();
  if (loreLegacyCommands.contains(first)) return false;
  if (first == '--help' || first == '-h') return false;
  return true;
}

/// Resolves the server origin for the positional form: `LORE_SERVER_URL` or
/// the HTTPS production default. Returns `null` when the HTTPS guard refuses
/// the URL (non-HTTPS is only allowed for localhost/127.0.0.1/::1); the
/// caller maps a refusal to exit 2. A trailing slash is stripped so that
/// `$origin$path` stays well formed. `[environment]` defaults to
/// `Platform.environment` and is a seam for tests.
String? serverOriginFromEnvironment([final Map<String, String>? environment]) {
  final env = environment ?? io.Platform.environment;
  final raw = env['LORE_SERVER_URL'] ?? 'https://loreapp.xyz';
  final uri = Uri.tryParse(raw);
  if (uri == null || uri.host.isEmpty) return null;
  // An ORIGIN is scheme://host[:port] only — a path/query/fragment would be
  // appended to every /v1 route and double the prefix.
  if ((uri.path.isNotEmpty && uri.path != '/') ||
      uri.query.isNotEmpty ||
      uri.fragment.isNotEmpty) {
    return null;
  }
  final scheme = uri.scheme.toLowerCase();
  if (scheme == 'https') return _stripTrailingSlashes(raw);
  final host = uri.host.toLowerCase();
  if (scheme == 'http' &&
      (host == 'localhost' || host == '127.0.0.1' || host == '::1')) {
    return _stripTrailingSlashes(raw);
  }
  return null;
}

String _stripTrailingSlashes(final String url) {
  var end = url.length;
  while (end > 0 && url.codeUnitAt(end - 1) == 0x2F) {
    end--;
  }
  return url.substring(0, end);
}

/// Backend port for the positional `lore FILE|MD5 [--remark TEXT]
/// [--name NAME]` form.
///
/// Deliberately narrower than [LoreRepo]: the positional form talks to the
/// public Lore server REST API (anonymous reads; authenticated writes), not
/// to Firestore directly. [postRemark] carries the strictly opt-in `name`
/// that [LoreRepo.saveRemark] has no place for — it is only ever sent when
/// the hash is first registered (first writer wins).
abstract class LoreCliFileBackend {
  Future<Artifact?> loadArtifact(final String md5sum);

  Future<List<Remark>> loadRemarks({required final String md5sum});

  Future<void> postRemark({
    required final String md5sum,
    required final String text,
    final String? name,
  });

  /// Deletes the remark with [id]. Author-only deletion is enforced
  /// server-side (the verified identity must own the remark); shared by the
  /// positional form's entry point and `lore delete-remark`.
  Future<void> deleteRemark({required final String id});
}

/// Command-line front-end for Lore.
///
/// Deliberately free of `package:flutter` imports: `tool/build_console.dart`
/// AOT-compiles this into a standalone `bin/lore`, and the Dart VM cannot
/// embed Flutter. Entry points assign the seams before constructing the
/// console:
///
/// * `lib/console_main.dart` (standalone CLI) binds the pure-Dart
///   `RestLoreRepo` (Firestore/Identity-Toolkit REST — the Firebase SDK
///   plugins have no Linux implementation and no standalone-VM path) for
///   legacy commands, and `ServerRestLoreRepo` as [fileBackend] for the
///   positional file/MD5 form,
/// * `lib/main.dart` (desktop app with args) binds `FirebaseLoreRepo`,
/// * tests assign a mock/`FakeLoreRepo`/`LoreCliFileBackend` directly.
///
/// Other seams: [LoreConsole.stdout]/[LoreConsole.stderr] (output, default to
/// the real streams) and [LoreConsole.exit] (process exit, defaults to
/// `exit`).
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

  /// Backend for the positional file/MD5 form. Null on entry points that do
  /// not serve that form (the command then exits 2 with a config error).
  static LoreCliFileBackend? fileBackend;

  static io.IOSink stdout = io.stdout;
  static io.IOSink stderr = io.stderr;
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

        case 'delete-remark':
          if (args.length < 2) {
            stdout.writeln('Error: Missing remark id');
            _printCommandUsage('delete-remark');
            exitCode = 1;
          } else {
            exitCode = await _deleteRemark(args[1]);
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
          if (command == '--help' || command == '-h') {
            _printUsage();
            exitCode = 0;
          } else {
            exitCode = await _handleFileArgs();
          }
      }
    } catch (e) {
      stderr.writeln('Error executing command: $e');
      exitCode = 1;
    }

    exit(exitCode);
  }

  /// Positional form: `lore FILE|MD5 [--remark TEXT] [--name NAME]`.
  ///
  /// Precedence (approved plan v3): an existing path is hashed as a file;
  /// otherwise a 32-hex argument (lowercased first) is an MD5; anything else
  /// is a usage error (exit 1) — which also keeps typo'd legacy commands
  /// honest. An existing path that cannot be read exits 3. Lookup is always
  /// anonymous; errors go to [stderr], results to [stdout].
  Future<int> _handleFileArgs() async {
    String? positional;
    String? remark;
    String? name;
    for (var i = 0; i < args.length; i++) {
      final arg = args[i];
      if (arg == '--remark' || arg == '--name') {
        if (i + 1 >= args.length) {
          stderr.writeln('lore: missing value for $arg');
          return 1;
        }
        final value = args[++i];
        if (arg == '--remark') {
          remark = value;
        } else {
          name = value;
        }
      } else if (arg.startsWith('-')) {
        stderr.writeln('lore: unknown option: $arg');
        return 1;
      } else if (positional != null) {
        stderr.writeln('lore: unexpected extra argument: $arg');
        return 1;
      } else {
        positional = arg;
      }
    }

    final target = positional;
    if (target == null) {
      stderr.writeln('lore: missing file or MD5 argument');
      _printFileUsage();
      return 1;
    }
    if (remark != null && remark.isEmpty) {
      stderr.writeln('lore: --remark text must not be empty');
      return 1;
    }
    if (name != null && name.isEmpty) {
      stderr.writeln('lore: --name must not be empty');
      return 1;
    }
    if (name != null && remark == null) {
      stderr.writeln('lore: --name is only used together with --remark');
      return 1;
    }

    final String md5sum;
    final lower = target.toLowerCase();
    // Stat first: only a regular file is hashed. A directory or other
    // non-file path is a usage error, never a hash input and never exit 3.
    final type = await io.FileSystemEntity.type(target);
    if (type == io.FileSystemEntityType.file) {
      try {
        // Streaming, chunk-by-chunk: file bytes never leave this process.
        md5sum = await calculateMD5(io.File(target).openRead());
      } on io.FileSystemException catch (e) {
        stderr.writeln('lore: cannot read $target: ${e.message}');
        return 3;
      }
    } else if (type == io.FileSystemEntityType.notFound && lower.isMD5()) {
      md5sum = lower;
    } else {
      stderr.writeln(
          'lore: $target is not an existing file and not a 32-hex MD5');
      _printFileUsage();
      return 1;
    }

    final backend = fileBackend;
    if (backend == null) {
      stderr.writeln('lore: no file backend configured for this entry point');
      return 2;
    }

    if (remark == null) {
      return _lookupArtifact(backend, md5sum);
    }
    try {
      await backend.postRemark(md5sum: md5sum, text: remark, name: name);
      stdout.writeln('Remark posted to $md5sum');
      if (name != null) {
        stdout.writeln('Display name "$name" is used only if this hash is '
            'registered for the first time; later names are ignored.');
      }
      return 0;
    } on CliCredentialsMissingException {
      stderr.writeln('lore: --remark requires authentication; no write '
          'credential is available.');
      stderr.writeln(
          '    Issue an agent token in the Lore app (LORE_AGENT_TOKEN), or '
          'sign in first: `lore login <jwt>`.');
      return 2;
    } on ServerRestLoreException catch (e) {
      if (e.statusCode == 401 || e.statusCode == 403) {
        final kind = e.statusCode == 401 ? 'authentication' : 'authorization';
        stderr.writeln('lore: $kind failed (${e.statusCode}): ${e.message}');
        if (e.statusCode == 401) {
          stderr.writeln(
              '    Re-run `lore login <jwt>` to refresh your session, or set '
              'LORE_AGENT_TOKEN.');
        }
        return 4;
      }
      if (e.statusCode == 429) {
        stderr.writeln('lore: rate limited by the server; retry later.');
        return 6;
      }
      stderr.writeln('lore: failed to post remark: ${e.message}');
      return 5;
    } catch (e) {
      stderr.writeln('lore: failed to post remark: $e');
      return 5;
    }
  }

  /// Anonymous lookup for the positional form: artifact (when registered) +
  /// remarks, newest first as served by the server.
  Future<int> _lookupArtifact(
      final LoreCliFileBackend backend, final String md5sum) async {
    try {
      final artifact = await backend.loadArtifact(md5sum);
      final remarks = await backend.loadRemarks(md5sum: md5sum);
      stdout.writeln('MD5: $md5sum');
      if (artifact == null) {
        stdout.writeln('No artifact record for this hash yet.');
      } else {
        final label = artifact.path.isNotEmpty ? artifact.path : artifact.name;
        stdout.writeln(
            'Artifact: ${label.isEmpty ? '(unnamed)' : label} (${artifact.md5sum})');
      }
      if (remarks.isEmpty) {
        stdout.writeln('No remarks yet.');
      } else {
        stdout.writeln('Remarks:');
        for (final remark in remarks) {
          final author = remark.author ?? 'unknown';
          final when = remark.timestamp == null
              ? ''
              : ' [${remark.timestamp!.toIso8601String()}]';
          stdout.writeln('- $author$when: ${remark.text}');
        }
      }
      return 0;
    } catch (e) {
      stderr.writeln('lore: lookup failed: $e');
      return 5;
    }
  }

  /// `lore delete-remark <id>` — delete a remark the caller authored.
  /// Author-only deletion is enforced SERVER-side (the verified identity —
  /// Firebase sub or `agent:<slug>` — must match the remark's userId); the
  /// CLI only forwards the credential. Same precedence and exit-code
  /// contract as the positional --remark write path.
  Future<int> _deleteRemark(final String id) async {
    if (!RegExp(r'^[A-Za-z0-9_-]{1,64}$').hasMatch(id)) {
      stderr.writeln('lore: remark id must be 1-64 URL-safe characters');
      _printCommandUsage('delete-remark');
      return 1;
    }
    final backend = fileBackend;
    if (backend == null) {
      stderr.writeln('lore: no file backend configured for this entry point');
      return 2;
    }
    try {
      await backend.deleteRemark(id: id);
      stdout.writeln('Remark $id deleted.');
      return 0;
    } on CliCredentialsMissingException {
      stderr.writeln('lore: delete-remark requires authentication; no write '
          'credential is available.');
      stderr.writeln(
          '    Issue an agent token in the Lore app (LORE_AGENT_TOKEN), or '
          'sign in first: `lore login <jwt>`.');
      return 2;
    } on ServerRestLoreException catch (e) {
      if (e.statusCode == 401 || e.statusCode == 403) {
        final kind = e.statusCode == 401 ? 'authentication' : 'authorization';
        stderr.writeln(
            'lore: $kind failed (${e.statusCode}): ${e.message}');
        if (e.statusCode == 401) {
          stderr.writeln(
              '    Re-run `lore login <jwt>` to refresh your session, or set '
              'LORE_AGENT_TOKEN.');
        }
        return 4;
      }
      if (e.statusCode == 429) {
        stderr.writeln('lore: rate limited by the server; retry later.');
        return 6;
      }
      stderr.writeln('lore: failed to delete remark: ${e.message}');
      return 5;
    } catch (e) {
      stderr.writeln('lore: failed to delete remark: $e');
      return 5;
    }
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
    stdout.writeln('  lore <file|md5> [--remark TEXT] [--name NAME]');
    stdout.writeln('  lore <command> [arguments]\n');
    stdout.writeln('File / MD5 form:');
    stdout
        .writeln('  Hashes a local file chunk by chunk. File bytes are never');
    stdout.writeln('  uploaded, and the local filename is never sent');
    stdout.writeln('  automatically. Without --remark this is an anonymous');
    stdout.writeln('  lookup of the artifact and its remarks.');
    stdout.writeln('  --remark TEXT  Post a remark (sign-in required).');
    stdout
        .writeln('  --name NAME    Optional display name, sent only together');
    stdout.writeln('                 with --remark and only when this hash is');
    stdout.writeln('                 first registered — first writer wins;');
    stdout.writeln('                 later names are ignored.');
    stdout.writeln('\nAvailable commands:');
    stdout.writeln('  help                   Show this help message');
    stdout.writeln('  get <md5|text>         Get artifact by MD5 hash or text');
    stdout.writeln('  add-remark <md5> <text>  Add a remark to an artifact');
    stdout
        .writeln('  delete-remark <id>      Delete your own remark (author only)');
    stdout.writeln('  login <jwt>            Login with a JWT token');
    stdout.writeln('  list-favorites         List your favorite artifacts');
  }

  void _printFileUsage() {
    stderr.writeln('Usage: lore <file|md5> [--remark TEXT] [--name NAME]');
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

      case 'delete-remark':
        stdout.writeln('Usage: lore delete-remark <remark-id>');
        stdout.writeln('  Deletes your own remark (author only; an agent '
            'token deletes the remarks it authored).');

      case 'login':
        stdout.writeln('Usage: lore login <jwt>');
        stdout.writeln('  Authenticates using a Firebase auth token.');
    }
  }
}
