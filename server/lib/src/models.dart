/// Wire/storage models for the Lore server.
///
/// These are HAND-COPIES of the app's `lib/artifact.dart` / `lib/remark.dart`
/// shapes (the server is a standalone package and must not import the Flutter
/// app). Keep field names in sync with the Firestore documents written by
/// `lib/repo/firestore_rest_repo.dart` and `lib/repo/firebase_lore_repo.dart`:
///
/// * `artifacts/<md5>` — doc id is the md5 join key; fields `name`, `md5`,
///   `sha256`, `path`.
/// * `remarks/<id>` — fields `artifactMd5`, `userId`, `text`, `createdAt`.
library;

/// The hash formats Lore accepts as lookup keys. Deliberately an OPEN
/// set at the API level: new formats join here (and in [LoreHash.parse])
/// without callers needing to know which algorithm a hash is.
enum HashFormat {
  /// 32 hex chars — the record key (Firestore doc id / join field).
  md5(32),

  /// 64 hex chars — an alias resolved through the record's stored digest
  /// field; a miss means "not resolvable this way", never "unknown".
  sha256(64);

  const HashFormat(this.hexLength);

  /// Hex-character length of this format's digests.
  final int hexLength;
}

/// Copy for an alias-format miss. The permanence invariant requires it
/// to read as "not resolvable THIS way" — never as "the file is unknown"
/// (a record may exist under the record-key format this lookup can't
/// see). Algorithm names appear only here and in tool copy: agents must
/// be told what to compute.
const String kHashAliasMiss = 'No artifact is registered under this hash. '
    'Lore records are keyed by MD5 today: the file may still be '
    'registered under its MD5 hash, which this lookup cannot resolve. '
    'Compute the MD5 (md5sum <file>) and try again.';

/// A parsed Lore lookup hash: a validated digest plus the format it is.
///
/// Code above the storage layer deals in [LoreHash], never raw strings —
/// algorithm knowledge (which lengths exist, which format is the record
/// key vs an alias) lives HERE and in the store implementations only.
/// Adding a format = one enum entry + one parse case; nothing downstream
/// changes.
class LoreHash {
  const LoreHash._(this.value, this.format);

  /// The digest, lowercased (the canonical stored form).
  final String value;

  /// Which format [value] is.
  final HashFormat format;

  /// Parses [input] (case-insensitive hex) into a [LoreHash], or null
  /// when it is not a hash Lore accepts.
  static LoreHash? tryParse(final String input) {
    if (!RegExp(r'^[0-9a-fA-F]+$').hasMatch(input)) return null;
    for (final format in HashFormat.values) {
      if (input.length == format.hexLength) {
        return LoreHash._(input.toLowerCase(), format);
      }
    }
    return null;
  }

  /// True when this hash IS the record key (direct document lookup);
  /// false for alias formats, which resolve through stored digests.
  bool get isRecordKey => format == HashFormat.md5;

  /// The user-facing name of this format (for copy that must tell an
  /// agent what to compute — the only place algorithm names surface).
  String get displayName => format.name;

  @override
  String toString() => '$displayName:$value';

  @override
  bool operator ==(final Object other) =>
      other is LoreHash && other.value == value && other.format == format;

  @override
  int get hashCode => Object.hash(format, value);
}

/// A Lore artifact: an opaque hash (md5) that users attach remarks to.
class Artifact {
  Artifact({
    required this.md5sum,
    required this.path,
    this.sha256,
  });

  /// Build from the API JSON shape ([toJson]'s inverse).
  factory Artifact.fromJson(final Map<String, dynamic> json) => Artifact(
        md5sum: json['md5']! as String,
        path: json['path'] as String? ?? json['name'] as String? ?? '',
        sha256: json['sha256'] as String?,
      );

  /// The md5 join key; also the Firestore document id.
  final String md5sum;

  /// Display path/name of the underlying file (never used as identity).
  final String path;

  /// The record's stored SHA-256 (alias-lookup support; owner decision
  /// 2026-12-14). INTERNAL ONLY — deliberately excluded from [toJson]:
  /// API/MCP responses never echo it (the feature is wired in but not
  /// advertised).
  final String? sha256;

  String get name {
    if (path.isEmpty) return '';
    final slash = path.lastIndexOf('/');
    final backslash = path.lastIndexOf(r'\');
    final cut = slash > backslash ? slash : backslash;
    return path.substring(cut + 1);
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'md5': md5sum,
        'name': name,
        'path': path,
      };

  @override
  bool operator ==(final Object other) =>
      other is Artifact && other.md5sum == md5sum;

  @override
  int get hashCode => md5sum.hashCode;

  @override
  String toString() => '$md5sum $path';
}

/// A remark (comment) attached to an artifact, authored by a user.
class Remark {
  Remark({
    required this.text,
    this.id,
    this.userId,
    this.timestamp,
  });

  /// Build from the API JSON shape ([toJson]'s inverse).
  factory Remark.fromJson(final Map<String, dynamic> json) => Remark(
        id: json['id'] as String?,
        text: json['text'] as String? ?? '',
        userId: json['userId'] as String?,
        timestamp: json['timestamp'] == null
            ? null
            : DateTime.tryParse(json['timestamp']! as String),
      );

  /// Firestore document id (the only safe deletion key).
  final String? id;

  final String text;

  /// Firebase Auth uid of the author; the server MUST derive this from the
  /// ID token's `sub` claim on writes, never from the request body.
  final String? userId;

  final DateTime? timestamp;

  Map<String, dynamic> toJson() => <String, dynamic>{
        if (id != null) 'id': id,
        'text': text,
        if (userId != null) 'userId': userId,
        if (timestamp != null)
          'timestamp': timestamp!.toUtc().toIso8601String(),
      };

  @override
  String toString() => 'Remark($id, $userId: $text)';
}
