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
        if (sha256 != null) 'sha256': sha256,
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
