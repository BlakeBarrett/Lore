class Remark {
  const Remark(this.text, this.author, this.timestamp, [this.id]);

  /// Named constructor for callers that don't carry a positional triple.
  const Remark.simple({
    required this.text,
    this.author,
    this.timestamp,
    this.id,
  });

  /// Firestore document ID of this remark (both repos load it from
  /// `doc.id`). Deletion keys off this id — remarks are never matched by
  /// text — so a Remark without one cannot be deleted.
  final String? id;
  final String text;
  final String? author;
  final DateTime? timestamp;

  /// Normalized identity for ==/hashCode: an absent (null) id falls back to
  /// the timestamp, so locally-built remarks without a document id still
  /// compare sensibly against each other.
  int get _identityHash {
    return Object.hash(id == null ? timestamp?.hashCode : id.hashCode, text);
  }

  @override
  bool operator ==(final Object other) {
    if (identical(this, other)) return true;
    if (other is! Remark) return false;
    if (id != other.id) return false;
    // Both ids absent: identity falls back to timestamp.
    if (id == null && other.timestamp != timestamp) return false;
    return other.text == text;
  }

  @override
  int get hashCode => _identityHash;
}
