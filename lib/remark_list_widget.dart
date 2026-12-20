import 'package:lore/remark.dart';
import 'package:lore/remark_widget.dart';
import 'package:flutter/material.dart';

/// Reserve at the bottom of the list so the floating remark field never
/// covers the last entry.
const double _kBottomReserveHeight = 80.0;

class RemarkList extends StatelessWidget {
  const RemarkList({
    super.key,
    required this.remarks,
    required this.userId,
    this.emptyMessage,
    this.onAuthorDelete,
  });
  final List<Remark>? remarks;
  final String? userId;

  /// Forwarded to each row: author-only delete (see [RemarkWidget]).
  final Future<bool> Function(Remark remark)? onAuthorDelete;

  /// Shown as a tile when [remarks] holds no entries — the caller passes
  /// `l10n.noRemarksYet` for a real artifact so an empty thread is a visible
  /// state, not a blank void (WCAG 3.3.1-style status availability).
  final String? emptyMessage;

  @override
  Widget build(final BuildContext context) {
    final List<Remark> items = remarks ?? const <Remark>[];
    final bool showEmptyMessage =
        items.isEmpty && (emptyMessage?.isNotEmpty ?? false);
    // Layout: [optional empty-state tile] + remarks + bottom reserve spacer.
    final int firstSpacerIndex = items.length + (showEmptyMessage ? 1 : 0);
    return SliverList(
      delegate: SliverChildBuilderDelegate(
        (final BuildContext context, final int index) {
          if (showEmptyMessage && index == 0) {
            return ListTile(
              enabled: false,
              title: Text(
                emptyMessage!,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            );
          }
          if (index == firstSpacerIndex) {
            return const SizedBox(height: _kBottomReserveHeight);
          }
          final Remark remark = items[index];
          return RemarkWidget(
            remark: remark,
            currentUser: userId ?? '',
            onAuthorDelete: onAuthorDelete,
          );
        },
        childCount: firstSpacerIndex + 1,
      ),
    );
  }
}
