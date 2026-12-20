import 'package:flutter/material.dart';
import 'package:lore/l10n/app_localizations.dart';

class RemarkEntryWidget extends StatefulWidget {
  const RemarkEntryWidget(
      {super.key,
      required this.onSubmitted,
      this.enabled = true,
      this.onTap,
      this.onLogin});

  final bool enabled;

  /// Persists the draft; resolves to whether the save succeeded. The field
  /// only clears its text when the save actually landed, and blocks re-entry
  /// while a save is in flight.
  final Future<bool> Function(String value) onSubmitted;
  final void Function()? onTap;
  final void Function()? onLogin;

  @override
  State<RemarkEntryWidget> createState() => _RemarkEntryWidgetState();
}

class _RemarkEntryWidgetState extends State<RemarkEntryWidget> {
  late final TextEditingController _controller;

  /// True while a save is awaiting its backend outcome: suppresses duplicate
  /// submits (double Enter / double send-action) for the same draft.
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController();
  }

  @override
  void dispose() {
    // Clean up the controller when the widget is removed from the
    // widget tree.
    _controller.dispose();
    super.dispose();
  }

  Future<void> _handleSubmit(final String value) async {
    if (_submitting) return; // submit disabled while a save is in flight
    setState(() => _submitting = true);
    final bool saved = await widget.onSubmitted(value);
    if (!mounted) return;
    setState(() {
      _submitting = false;
      // Clear only on success: on failure the error SnackBar explains the
      // retry that the still-visible draft enables.
      if (saved) _controller.clear();
    });
  }

  @override
  Widget build(final BuildContext context) {
    final AppLocalizations? l10n = AppLocalizations.of(context);
    return Tooltip(
        message: widget.enabled ? l10n?.addRemarkTooltip : l10n?.loginPrompt,
        child: GestureDetector(
            onTap: () {
              if (!widget.enabled) widget.onLogin?.call();
            },
            child: Container(
              margin: const EdgeInsets.all(16.0),
              color: Theme.of(context).colorScheme.surface,
              child: TextField(
                style: Theme.of(context).textTheme.bodyMedium,
                controller: _controller,
                enabled: widget.enabled,
                textInputAction: TextInputAction.send,
                onSubmitted: _handleSubmit,
                onTap: widget.onTap,
                // WCAG 3.3.2: a persistent label, independent of the hint.
                // The busy state is announced via the live-region progress
                // affordance below (WCAG 4.1.3 status messages).
                decoration: InputDecoration(
                  labelText: l10n?.addRemark,
                  hintText: l10n?.addRemarkTooltip,
                  // Persistent pre-post disclosure (external review
                  // 2026-12-20 §2.3): what becomes public, stated
                  // before the post is committed — not a dialog that
                  // can be skipped.
                  helperText: l10n?.postDisclosure,
                  // 6 lines fits the full disclosure at narrow widths
                  // (peer review 2026-12-20: truncation would defeat
                  // §2.3's "seen before posting" requirement).
                  helperMaxLines: 6,
                  helperStyle: Theme.of(context)
                      .textTheme
                      .labelSmall
                      ?.copyWith(
                          color: Theme.of(context)
                              .colorScheme
                              .onSurfaceVariant),
                  border: const OutlineInputBorder(),
                  suffixIcon: _submitting
                      ? Semantics(
                          liveRegion: true,
                          label: l10n?.loadingArtifact ?? 'Working...',
                          child: const Padding(
                            padding: EdgeInsets.all(12.0),
                            child: SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          ),
                        )
                      : null,
                ),
              ),
            )));
  }
}
