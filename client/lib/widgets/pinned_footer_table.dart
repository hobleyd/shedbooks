import 'package:flutter/material.dart';

/// Lays out a table as a fixed [header], a scrolling list of [rows] and a
/// [footer] — the "Add …" row, or the inline add form — that is always
/// visible directly below the rows.
///
/// While the rows fit, the footer sits right under the last row; once they
/// overflow, only the rows scroll and the footer stays pinned to the bottom
/// of the available space. A footer taller than [maxFooterFraction] of the
/// available height scrolls on its own, so the table never overflows.
///
/// Must be given a bounded height (e.g. inside an [Expanded]).
class PinnedFooterTable extends StatelessWidget {
  /// Creates a table with a fixed header, scrolling rows and pinned footer.
  const PinnedFooterTable({
    super.key,
    required this.header,
    required this.rows,
    this.footer,
    this.controller,
    this.crossAxisAlignment = CrossAxisAlignment.stretch,
    this.maxFooterFraction = 0.6,
  });

  /// Column headings, kept visible above the scrolling rows.
  final Widget header;

  /// The data rows (and any empty-state message) — the only part that scrolls.
  final List<Widget> rows;

  /// The add row or inline add form, pinned below the rows.
  final Widget? footer;

  /// Optional controller for the rows' scroll view.
  final ScrollController? controller;

  /// Horizontal alignment of header, rows and footer. Use
  /// [CrossAxisAlignment.start] when the table sits inside a horizontal
  /// scroll view (unbounded width), where `stretch` is not allowed.
  final CrossAxisAlignment crossAxisAlignment;

  /// The largest share of the available height the footer may take before
  /// it scrolls internally.
  final double maxFooterFraction;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double maxFooterHeight = constraints.maxHeight.isFinite
            ? constraints.maxHeight * maxFooterFraction
            : double.infinity;
        return Column(
          crossAxisAlignment: crossAxisAlignment,
          children: [
            header,
            Flexible(
              child: SingleChildScrollView(
                controller: controller,
                child: Column(
                  crossAxisAlignment: crossAxisAlignment,
                  children: rows,
                ),
              ),
            ),
            if (footer != null)
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: maxFooterHeight),
                child: SingleChildScrollView(child: footer),
              ),
          ],
        );
      },
    );
  }
}
