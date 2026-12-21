import 'package:flutter/material.dart';

/// The animated search bar in the app bar.
///
/// Replaces `package:anim_search_bar` (last published 2022, MIT), whose
/// hardcoded geometry broke inside our app bar: its 48px pill overflowed
/// the toolbar row and was clipped, and its clear glyph was centered by
/// icon-font line-box metrics — the Material icon font has descender 0, so
/// the ink sits ~3px BELOW the line-box center and the X read as off-center
/// in its bubble (owner report 2026-12-13). Here every bubble is a fixed
/// box centered with layout (not fonts), and the X is painted with
/// [CustomPaint] so its ink is centered by construction.
///
/// Behavior parity with the old widget: tap the circle to expand, tap the
/// X to clear (collapsing when already empty), submit to search + collapse
/// + clear. The text controller stays owned by the caller.
const double kSearchBarHeight = 48.0;
const double _kCollapsedWidth = 48.0;
const double _kSuffixBubble = 36.0;
const double _kSuffixInset = 6.0; // (48 - 36) / 2 — centers the bubble.
const double _kCrossSize = 20.0;
const double _kCrossStroke = 2.0;
const Duration _kAnim = Duration(milliseconds: 375);

class LoreSearchBar extends StatefulWidget {
  const LoreSearchBar({
    super.key,
    required this.width,
    required this.textController,
    required this.color,
    required this.textFieldColor,
    required this.iconColor,
    required this.helpText,
    required this.onSubmitted,
    this.style,
    this.openTooltip = '',
    this.closeTooltip = '',
    this.clearTooltip = '',
  });

  /// Expanded width; collapsed the bar is a [_kCollapsedWidth] circle.
  final double width;
  final TextEditingController textController;

  /// Bubble color when collapsed (also the clear-button bubble).
  final Color color;

  /// Pill color when expanded.
  final Color textFieldColor;

  /// Toggle icon and clear-cross color.
  final Color iconColor;

  final String helpText;
  final TextStyle? style;
  final void Function(String query) onSubmitted;

  /// Accessible names for the toggle (state-aware) and the clear button
  /// (a11y expert 2026-12-21: icon-only controls need a name).
  final String openTooltip;
  final String closeTooltip;
  final String clearTooltip;

  @override
  State<LoreSearchBar> createState() => _LoreSearchBarState();
}

class _LoreSearchBarState extends State<LoreSearchBar> {
  bool _open = false;
  String _query = '';

  void _unfocus() {
    final FocusScopeNode scope = FocusScope.of(context);
    if (!scope.hasPrimaryFocus && scope.hasFocus) {
      FocusManager.instance.primaryFocus?.unfocus();
    }
  }

  void _clear() {
    widget.textController.clear();
    _query = '';
  }

  void _collapse() {
    setState(() => _open = false);
  }

  void _onToggleTap() {
    setState(() => _open = !_open);
    if (!_open) {
      _unfocus();
    }
  }

  void _onClearTap() {
    // Parity with the old widget: clearing an EMPTY field also collapses.
    final bool wasEmpty = _query.isEmpty;
    _clear();
    if (wasEmpty) {
      _collapse();
    }
  }

  @override
  Widget build(final BuildContext context) {
    return AnimatedContainer(
      duration: _kAnim,
      curve: Curves.easeOut,
      height: kSearchBarHeight,
      width: _open ? widget.width : _kCollapsedWidth,
      decoration: BoxDecoration(
        color: _open ? widget.textFieldColor : widget.color,
        borderRadius: BorderRadius.circular(kSearchBarHeight / 2),
      ),
      child: Stack(
        children: [
          // The input bubble: inset between the toggle and the clear
          // button, vertically centered by Center (not by font metrics).
          // Left starts AT the toggle's right edge (kSearchBarHeight): the
          // toggle's opaque Material is painted above this child in the
          // Stack, so anything under it is hidden — owner report
          // 2026-12-13: first character of the hint/text was cut off.
          Positioned(
            left: kSearchBarHeight,
            right: _kSuffixInset + _kSuffixBubble + 2,
            top: 0,
            bottom: 0,
            child: AnimatedOpacity(
              opacity: _open ? 1.0 : 0.0,
              duration: const Duration(milliseconds: 200),
              // Collapsed: do not build the field at all — an
              // opacity-0 TextField stayed focusable and semantic
              // (a11y expert 2026-12-21). The controller is caller-
              // owned, so the draft survives collapse.
              child: _open
                  ? Center(
                      child: TextField(
                        controller: widget.textController,
                        style: widget.style ??
                            const TextStyle(color: Colors.black),
                        cursorColor: widget.iconColor,
                        cursorRadius: const Radius.circular(10.0),
                        cursorWidth: 2.0,
                        onChanged: (final String value) =>
                            setState(() => _query = value),
                        onSubmitted: (final String value) {
                          widget.onSubmitted(value);
                          _unfocus();
                          _clear();
                          _collapse();
                        },
                        onEditingComplete: () {
                          _unfocus();
                          _collapse();
                        },
                        decoration: InputDecoration(
                          isDense: true,
                          hintText: widget.helpText,
                          // Theme role, not a hardcoded gray (a11y
                          // expert 2026-12-21): survives dark surfaces.
                          hintStyle: TextStyle(
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant,
                            fontSize: 17.0,
                            fontWeight: FontWeight.w500,
                          ),
                          border: InputBorder.none,
                          contentPadding: const EdgeInsets.only(
                              left: 8, right: 4, top: 6, bottom: 6),
                        ),
                      ),
                    )
                  : null,
            ),
          ),
          // The clear (X) button: 48px target with button semantics and
          // a name (a11y expert 2026-12-21); built only while open. The
          // 36px bubble sits centered in the 48px target, so the visual
          // position is unchanged. Ink centered by CustomPaint.
          if (_open)
            Positioned(
              top: 0,
              right: 0,
              child: Semantics(
                button: true,
                label: widget.clearTooltip,
                child: Tooltip(
                  message: widget.clearTooltip,
                  child: GestureDetector(
                    onTap: _onClearTap,
                    child: SizedBox(
                      width: kSearchBarHeight,
                      height: kSearchBarHeight,
                      child: Center(
                        child: Container(
                          key: const ValueKey<String>('search-clear-bubble'),
                          width: _kSuffixBubble,
                          height: _kSuffixBubble,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: widget.color,
                            borderRadius:
                                BorderRadius.circular(_kSuffixBubble / 2),
                          ),
                          child: CustomPaint(
                            size: const Size.square(_kCrossSize),
                            painter: _CrossPainter(widget.iconColor),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          // The toggle: search when closed, back-arrow when open.
          Material(
            color: _open ? widget.textFieldColor : widget.color,
            borderRadius: BorderRadius.circular(kSearchBarHeight / 2),
            child: IconButton(
              tooltip: _open ? widget.closeTooltip : widget.openTooltip,
              splashRadius: 19.0,
              constraints:
                  BoxConstraints.tight(const Size.square(kSearchBarHeight)),
              padding: EdgeInsets.zero,
              icon: Icon(
                _open ? Icons.arrow_back_ios : Icons.search,
                size: 20.0,
                color: widget.iconColor,
              ),
              onPressed: _onToggleTap,
            ),
          ),
        ],
      ),
    );
  }
}

/// Paints a centered X (Material `close` look: two round-capped diagonals).
class _CrossPainter extends CustomPainter {
  const _CrossPainter(this.color);

  final Color color;

  @override
  void paint(final Canvas canvas, final Size size) {
    const double inset = _kCrossStroke / 2;
    final Paint paint = Paint()
      ..color = color
      ..strokeWidth = _kCrossStroke
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      const Offset(inset, inset),
      Offset(size.width - inset, size.height - inset),
      paint,
    );
    canvas.drawLine(
      Offset(size.width - inset, inset),
      Offset(inset, size.height - inset),
      paint,
    );
  }

  @override
  bool shouldRepaint(final _CrossPainter old) => old.color != color;
}
