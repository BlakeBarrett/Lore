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

  /// Onboarding conversation shown before any artifact is selected. The
  /// entries here are pure data (author labels + timestamps): the displayed
  /// text comes from the ARB onboarding keys, zipped positionally with this
  /// list in `remark_list_widget.localizedOnboardingRemarks` — keep the two
  /// lists in sync when adding, removing, or reordering entries.
  static List<Remark> get dummyData => [
        Remark('First!', '', DateTime.now()),
        Remark('How did I get here?', 'You', DateTime.now()),
        Remark('This is cool, how does it work?', 'You', DateTime.now()),
        Remark(
            'Drop a file from anywhere on your computer into this window to start the conversation around it.',
            'Lore',
            DateTime.now()),
        Remark('What happens to my file?', 'You', DateTime.now()),
        Remark('Your file stays on your computer.', 'Lore', DateTime.now()),
        Remark(
            'A hash is generated and used as a stand in for the file. '
                'Lore identifies everything by that hash.',
            'Lore',
            DateTime.now()),
        Remark('Cool! I\'ll see you in the comments.', 'You', DateTime.now()),
      ];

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
