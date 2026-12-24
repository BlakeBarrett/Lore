import 'dart:io';

import 'package:lore/artifact.dart';
import 'package:lore/search_bar.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show KeyDownEvent, LogicalKeyboardKey;
import 'package:lore/l10n/app_localizations.dart';
import 'package:like_button/like_button.dart';
import 'package:regexpattern/regexpattern.dart';

/// Collapsed app-bar height.
const double _kCollapsedAppBarHeight = 150.0;

/// Share of the viewport height the expanded image preview may occupy.
const double _kExpandedAppBarHeightFactor = 0.7;

/// Oversampling factor for the parallax background image height.
const double _kPreviewParallaxHeightFactor = 3.0;

/// Touch-target size for the favorite toggle. WCAG 2.5.5 / Material
/// ask for >= 48x48 logical px (expert review 2026-12-21 raised the
/// old 44; the 41x41 predates that).
const double _kFavoriteButtonSize = 48.0;

// Width the actions row reserves for the Browse button + the visible
// "Search" label and their gaps, so the expanded search bar (width -
// reserve) leaves room for them and the toolbar cannot overflow (peer
// review 2026-12-21 #4). Sized for the widest localized labels; the
// floor is deliberately BELOW the narrowest realistic leftover so it
// never forces the bar wider than the space available.
const double _kAppBarControlsReserve = 235.0;
const double _kSearchBarMinWidth = 80.0;
// Cap for the expanded bar: width-reserve alone stretches to nearly the
// full toolbar on wide screens, squeezing the title and shoving the
// Browse/Search labels out of alignment (owner report 2026-12-21).
const double _kSearchBarMaxWidth = 380.0;

class LoreAppBar extends StatefulWidget {
  const LoreAppBar(
      {super.key,
      required this.artifact,
      required this.onOpenFileTap,
      required this.onSearch,
      required this.onFavoriteTap,
      required this.isFavorite});

  final Artifact? artifact;
  final void Function() onOpenFileTap;
  final void Function(String query) onSearch;
  final void Function() onFavoriteTap;
  final bool isFavorite;

  @override
  State<LoreAppBar> createState() => _LoreAppBarState();
}

class _LoreAppBarState extends State<LoreAppBar> {
  late Widget? previewBackgroundImage;

  final TextEditingController _animatedSearchBarController =
      TextEditingController();

  @override
  void dispose() {
    _animatedSearchBarController.dispose();
    super.dispose();
  }

  Widget? getBackgroundImage(final BuildContext context) {
    if (previewBackgroundImage is SizedBox || previewBackgroundImage == null) {
      return null;
    }
    final Color fadeColor = Theme.of(context).colorScheme.inverseSurface;

    return ClipRRect(
      child: Stack(
        children: [
          SizedBox.expand(
            child: previewBackgroundImage,
          ),
          SizedBox.expand(
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: <Color>[
                    fadeColor,
                    Colors.transparent,
                    Colors.transparent,
                    Colors.transparent,
                    fadeColor,
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Heart toggle with an accessible name, tooltip, >=48px target, and
  /// keyboard activation (WCAG 2.1.1 / 2.5.5 / 4.1.2). The LikeButton keeps
  /// its animation; the wrapping Semantics/Focus carry the a11y contract,
  /// so Enter/Space toggle exactly like a pointer tap.
  Widget _buildFavoriteToggle(final BuildContext context) {
    final AppLocalizations? l10n = AppLocalizations.of(context);
    // State-aware name (WCAG 4.1.2): activation toggles, so the label must
    // describe the action that WILL happen — "Remove..." when favorited.
    final String label = widget.isFavorite
        ? l10n?.removeFromFavorites ?? 'Remove from favorites'
        : l10n?.addToFavorites ?? 'Add to favorites';
    final Color? iconColor = Theme.of(context).primaryIconTheme.color;

    return SizedBox(
      width: _kFavoriteButtonSize,
      height: _kFavoriteButtonSize,
      child: Tooltip(
        message: label,
        child: Semantics(
          label: label,
          button: true,
          container: true,
          enabled: true,
          child: Focus(
            // Keyboard: activate the same callback the pointer tap runs.
            onKeyEvent: (final node, final event) {
              if (event is KeyDownEvent &&
                  (event.logicalKey == LogicalKeyboardKey.enter ||
                      event.logicalKey == LogicalKeyboardKey.space)) {
                widget.onFavoriteTap();
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: LikeButton(
              padding: const EdgeInsets.fromLTRB(0, 0, 8.0, 0),
              circleColor: CircleColor(
                start: Theme.of(context).iconTheme.color ??
                    iconColor ??
                    Colors.white,
                end: iconColor ?? Colors.white,
              ),
              bubblesColor: BubblesColor(
                dotPrimaryColor: iconColor ?? Colors.white,
                dotSecondaryColor: iconColor ?? Colors.white,
              ),
              animationDuration: const Duration(milliseconds: 666),
              likeBuilder: (final bool isLiked) {
                return Icon(
                  (isLiked) ? Icons.favorite : Icons.favorite_outline,
                  color: iconColor,
                  // No semanticLabel here: the enclosing Semantics wrapper
                  // names the merged node (a second label would merge into
                  // "Add to favorites\nAdd to favorites" and double-read).
                );
              },
              isLiked: widget.isFavorite,
              onTap: (final bool isLiked) async {
                widget.onFavoriteTap();
                // No optimistic flip (WP-APP): return the CURRENT state and
                // let the controller's post-backend rebuild of [isFavorite]
                // move the heart. A failed toggle therefore never needs a
                // visual rollback.
                return isLiked;
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget? getFlexibleSpace(final BuildContext context, final Artifact? artifact,
      final bool hasImagePreview) {
    final String name = artifact?.name ?? '';
    final String md5sum = artifact?.md5sum ?? '';
    return FlexibleSpaceBar(
      stretchModes: const [
        StretchMode.blurBackground,
        StretchMode.zoomBackground
      ],
      collapseMode: CollapseMode.parallax,
      expandedTitleScale: 1.0,
      titlePadding: const EdgeInsets.all(8),
      centerTitle: false,
      title: ListTile(
        iconColor: Theme.of(context).appBarTheme.toolbarTextStyle?.color,
        title: Text(
          maxLines: 2,
          overflow: TextOverflow.visible,
          name,
          style: Theme.of(context).primaryTextTheme.titleMedium,
        ),
        subtitle: SelectableText(
          md5sum,
          style: Theme.of(context).primaryTextTheme.titleSmall,
        ),
        trailing: (artifact != null) ? _buildFavoriteToggle(context) : null,
      ),
      background: (hasImagePreview)
          // Scrim (external review 2026-12-20 §1.2): the white title
          // text must stay readable over ANY preview image, not just
          // dark ones.
          ? DecoratedBox(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.black54, Colors.black26],
                ),
              ),
              child: getBackgroundImage(context),
            )
          : null,
    );
  }

  @override
  Widget build(final BuildContext context) {
    final AppLocalizations? l10n = AppLocalizations.of(context);
    final double fullHeight = MediaQuery.of(context).size.height;
    final double fullWidth = MediaQuery.of(context).size.width;

    final double maxHeight = fullHeight * _kExpandedAppBarHeightFactor;
    Size maxSize = Size(fullWidth, _kCollapsedAppBarHeight);

    bool hasImagePreview = false;

    final File? artifactFile = widget.artifact?.file;
    final bool isImage = artifactFile?.path.toLowerCase().isImage() ?? false;

    if (kIsWeb) {
      maxSize = Size(fullWidth, _kCollapsedAppBarHeight);
      previewBackgroundImage = null;
    } else if (isImage && artifactFile != null && artifactFile.existsSync()) {
      try {
        hasImagePreview = true;
        maxSize = Size(fullWidth, maxHeight);
        previewBackgroundImage = Image.file(
          artifactFile,
          fit: BoxFit.cover,
          height: fullHeight * _kPreviewParallaxHeightFactor,
          // WCAG 1.1.1/4.1.2: the decorative preview needs a name tied to
          // the artifact it illustrates.
          semanticLabel: l10n?.imagePreviewLabel(widget.artifact?.name ?? '') ??
              '${widget.artifact?.name ?? ''} preview',
          errorBuilder: (final _, final __, final ___) {
            maxSize = Size(fullWidth, _kCollapsedAppBarHeight);
            hasImagePreview = false;
            return const SizedBox.shrink();
          },
        );
      } catch (e) {
        // Image setup failed: there is NO preview — the flag must go false
        // (it was set true optimistically above before the try). Keeping it
        // true rendered the FlexibleSpaceBar background machinery around a
        // null image.
        maxSize = Size(fullWidth, _kCollapsedAppBarHeight);
        hasImagePreview = false;
        previewBackgroundImage = null;
      }
    } else {
      maxSize = Size(fullWidth, _kCollapsedAppBarHeight);
      previewBackgroundImage = null;
    }

    return SliverAppBar(
      foregroundColor: Theme.of(context).colorScheme.onPrimary,
      backgroundColor: Theme.of(context).primaryColor,
      iconTheme: Theme.of(context).primaryIconTheme,
      titleTextStyle: Theme.of(context).primaryTextTheme.titleLarge,
      shape: Theme.of(context).appBarTheme.shape,
      pinned: true,
      snap: true,
      floating: true,
      expandedHeight: maxSize.height,
      collapsedHeight: Size(fullWidth, _kCollapsedAppBarHeight).height,
      clipBehavior: Clip.antiAlias,
      systemOverlayStyle: Theme.of(context).appBarTheme.systemOverlayStyle,
      title: Text(
        l10n?.appTitle ?? 'Lore',
        overflow: TextOverflow.fade,
        style: Theme.of(context).primaryTextTheme.titleLarge,
      ),
      actions: [
        // Visible label (external review 2026-12-20 §1.2): icon-only
        // controls need a text label, not just a tooltip.
        TextButton.icon(
          onPressed: widget.onOpenFileTap,
          icon: const Icon(Icons.folder_open, size: 18),
          label: Text(l10n?.browseForFile ?? 'Browse for file'),
          style: TextButton.styleFrom(
            foregroundColor: Theme.of(context).colorScheme.onPrimary,
          ),
        ),
        // Visible label + search bubble form ONE composite control
        // (external review 2026-12-20 §1.2 + peer review: a floating
        // label is cosmetic — WCAG 2.5.3 wants the visible text tied
        // to the control's name, so both live under one Semantics
        // node; the container label still names the control
        // independently of the placeholder).
        Padding(
          // Vertical 4 (not 8): the toolbar row is ~56 tall, and the bar
          // itself is 48 — any more padding and the app bar clips the pill.
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Semantics(
            container: true,
            textField: true,
            label: l10n?.searchByMd5OrURL,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  l10n?.searchLabel ?? 'Search',
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: Theme.of(context).colorScheme.onPrimary),
                ),
                const SizedBox(width: 4),
                Tooltip(
                  message: l10n?.searchByMd5OrURL,
                  child: LoreSearchBar(
                    width: (maxSize.width - _kAppBarControlsReserve) >
                            _kSearchBarMaxWidth
                        ? _kSearchBarMaxWidth
                        : (maxSize.width - _kAppBarControlsReserve) >
                                _kSearchBarMinWidth
                            ? maxSize.width - _kAppBarControlsReserve
                            : _kSearchBarMinWidth,
                    color: Theme.of(context).colorScheme.surface,
                    textFieldColor: Theme.of(context).colorScheme.surface,
                    iconColor: Theme.of(context).primaryColor,
                    textController: _animatedSearchBarController,
                    helpText: l10n?.searchByMd5OrURL ?? '',
                    openTooltip: l10n?.searchOpenTooltip ?? 'Open search',
                    closeTooltip: l10n?.searchCloseTooltip ?? 'Close search',
                    clearTooltip: l10n?.searchClearTooltip ?? 'Clear search',
                    onSubmitted: widget.onSearch,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
      flexibleSpace:
          getFlexibleSpace(context, widget.artifact, hasImagePreview),
    );
  }
}
