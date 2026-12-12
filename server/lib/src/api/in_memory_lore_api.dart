import 'dart:math';

import 'lore_api.dart';
import 'firestore_value_codec.dart' show generateFirestoreId;
import '../models.dart';

/// [LoreApi] over process memory: local dev (`dart run bin/server.dart`
/// with no credentials) and every route test.
///
/// Mirrors the Firestore document shapes the production impl maps, so
/// route behaviour (ids, ordering, ownership fields) matches what the app
/// will see against the real backend.
class InMemoryLoreApi implements LoreApi {
  final Map<String, Artifact> _artifacts = <String, Artifact>{};
  final Map<String, Remark> _remarks = <String, Remark>{};
  final Random _random = Random.secure();

  /// Test/dev seed: register artifacts and remarks directly.
  void seedArtifact(final Artifact artifact) =>
      _artifacts[artifact.md5sum] = artifact;

  Remark seedRemark(final String md5sum, final Remark remark) {
    final stored = Remark(
      id: remark.id ?? generateFirestoreId(),
      text: remark.text,
      userId: remark.userId,
      timestamp: remark.timestamp ??
          DateTime.now().subtract(Duration(seconds: _random.nextInt(1 << 20))),
    );
    _remarks[stored.id!] = stored;
    _remarkArtifactIds[stored.id!] = md5sum;
    return stored;
  }

  @override
  Future<Artifact?> loadArtifact(final String md5sum) async =>
      _artifacts[md5sum];

  @override
  Future<List<Remark>> loadRemarks(final String md5sum) async {
    final remarks =
        _remarks.values.where((final r) => _artifactOf(r) == md5sum).toList()
          ..sort((final a, final b) {
            final at = a.timestamp, bt = b.timestamp;
            if (at == null || bt == null) return 0;
            return bt.compareTo(at); // newest first, like the Firestore query
          });
    return remarks;
  }

  // Remarks carry their artifact via a side map so [Remark] can stay a
  // faithful copy of the app model (which has no artifactMd5 field).
  final Map<String, String> _remarkArtifactIds = <String, String>{};

  String? _artifactOf(final Remark remark) =>
      _remarkArtifactIds[remark.id ?? ''];

  @override
  Future<Remark?> loadRemark(final String id) async => _remarks[id];

  @override
  Future<Remark> createRemark({
    required final String md5sum,
    required final String userId,
    required final String text,
  }) async {
    final stored = Remark(
      id: generateFirestoreId(),
      text: text,
      userId: userId,
      timestamp: DateTime.now().toUtc(),
    );
    _remarks[stored.id!] = stored;
    _remarkArtifactIds[stored.id!] = md5sum;
    return stored;
  }

  @override
  Future<void> deleteRemark(final String id) async {
    if (_remarks.remove(id) == null) {
      throw LoreApiException(404, 'remark $id not found');
    }
    _remarkArtifactIds.remove(id);
  }

  @override
  Future<String?> readinessProblem() async => null;
}
