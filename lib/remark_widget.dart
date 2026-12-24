import 'package:lore/remark.dart';
import 'package:flutter/material.dart';
import 'package:lore/l10n/app_localizations.dart';
import 'package:intl/intl.dart';

/// Machine-readable timestamp format. Used verbatim in tests; the UI uses
/// the locale-aware [DateFormat.yMd] + [DateFormat.Hms] pair instead.
const String kMachineTimestampFormat = 'yyyy-MM-dd HH:mm:ss';

/// Renders one remark. Remarks are permanent to everyone except their author:
/// the security rules deny edits outright and deny deletes except by the
/// author (owner decision 2026-12-12). This widget therefore offers NO edit
/// affordance, and a delete affordance ONLY when [onAuthorDelete] is provided
/// and this remark is the current user's own, deletable entry.
class RemarkWidget extends StatelessWidget {
  const RemarkWidget({
    super.key,
    required this.remark,
    required this.currentUser,
    this.onAuthorDelete,
  });
  final Remark remark;
  final String currentUser;

  /// Called when the author confirms deletion of this remark. Null disables
  /// the affordance for viewers who cannot (or, on dummy/onboarding rows,
  /// should not) delete.
  final Future<bool> Function(Remark remark)? onAuthorDelete;

  /// True when this row is the signed-in user's own, real (document-backed)
  /// remark and a delete handler was supplied.
  bool get _canDelete =>
      onAuthorDelete != null &&
      (remark.id?.isNotEmpty ?? false) &&
      remark.author != null &&
      remark.author == currentUser;

  Future<void> _confirmDelete(
      final BuildContext context, final AppLocalizations? l10n) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (final ctx) => AlertDialog(
        title: Text(l10n?.deleteRemarkTitle ?? 'Delete your remark?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SelectableText(remark.text),
            const SizedBox(height: 8),
            // Irreversibility stated before confirmation (a11y/UX
            // expert 2026-12-21). The dialog pops on confirm, so a
            // busy state here would be unobservable; deleting an
            // absent doc is a no-op, so repeat activation is harmless.
            Text(l10n?.deleteRemarkIrreversible ?? 'This cannot be undone.'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l10n?.deleteRemarkCancelButton ?? 'Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(l10n?.deleteRemarkConfirmButton ?? 'Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await onAuthorDelete?.call(remark);
    }
  }

  static final DateFormat _defaultFormatter =
      DateFormat(kMachineTimestampFormat);

  /// Locale-aware display format (e.g. `9/25/2026 3:04:05 PM` for en-US,
  /// `25.09.2026 15:04:05` for de). Built per locale and cached so the
  /// regex/pattern work happens once per locale, not once per row.
  static final Map<String, DateFormat> _localeFormatters =
      <String, DateFormat>{};

  static DateFormat _formatterFor(final BuildContext context) {
    final String localeName = Localizations.localeOf(context).toString();
    return _localeFormatters.putIfAbsent(
        localeName, () => DateFormat.yMd(localeName).add_Hms());
  }

  String getFormattedDate(final Remark value, final BuildContext context) =>
      value.timestamp == null
          ? ''
          : _formatterFor(context).format(value.timestamp!.toLocal());

  /// Test-visible escape hatch for asserting exact machine timestamps.
  @visibleForTesting
  static String formatMachine(final DateTime timestamp) =>
      _defaultFormatter.format(timestamp.toLocal());

  @override
  Widget build(final BuildContext context) {
    final AppLocalizations? l10n = AppLocalizations.of(context);
    final String author = remark.author ?? '';
    // Agent authorship is knowable from the id shape (owner decision
    // 2026-12-14: agent remarks are stamped "agent:<slug>").
    // `author` IS the author id string (the repo maps Firestore userId
    // straight into it — firestore_rest_repo.dart), so the agent:
    // prefix check below is the documented contract.
    final bool isAgent = author.startsWith('agent:');
    return ListTile(
      // Owner decision 2026-12-21: remarks read like comments on any
      // social network — the per-remark "contributor claim" caption is
      // gone; authorship stays visible in the attribution row below.
      title: SelectableText(remark.text),
      // Attribution is VISIBLE text (external review 2026-12-20 §2.2 +
      // peer review): author id, agent badge and timestamp are their
      // own accessible names now — the old icon-only row needed a
      // Semantics label; keeping one here would double-read.
      // Wrap, not FittedBox(scaleDown): visual downscaling shrinks the
      // attribution at narrow widths / large text scales (a11y expert
      // 2026-12-21); wrapping keeps it readable at any scale.
      subtitle: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2.0, right: 8.0),
            child: Row(
              children: [
                if (isAgent)
                  Padding(
                    padding: const EdgeInsets.only(right: 4.0),
                    child: Row(
                      children: [
                        Icon(
                          Icons.smart_toy_outlined,
                          size: 12,
                          color: Theme.of(context).primaryColor,
                        ),
                        const SizedBox(width: 2),
                        Text(
                          l10n?.agentBadgeLabel ?? 'Agent',
                          style: Theme.of(context)
                              .textTheme
                              .labelSmall
                              ?.copyWith(
                                  color: Theme.of(context).primaryColor,
                                  fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                Text(
                  author,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          Text(
            getFormattedDate(remark, context),
            style: Theme.of(context).textTheme.labelSmall,
          ),
        ],
      ),
      trailing: _canDelete
          ? IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: l10n?.deleteRemarkTooltip ?? 'Delete your remark',
              onPressed: () => _confirmDelete(context, l10n),
            )
          : null,
    );
  }
}
