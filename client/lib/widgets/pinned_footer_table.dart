import 'package:flutter/material.dart';

/// The standard table layout, modelled on the Contacts table: a fixed
/// [header], a divider, the scrolling rows (divided from each other, or a
/// centred [emptyMessage] when there are none), a divider, and a [footer] —
/// usually a [TableAddButton], or the inline add form while adding — pinned
/// to the bottom of the available space.
///
/// The table fills the width it is given. When [minWidth] is set and the
/// space is narrower, the whole table (header, rows and footer together)
/// scrolls horizontally so the columns stay aligned.
///
/// Must be given a bounded height (e.g. inside an [Expanded]).
class PinnedFooterTable extends StatelessWidget {
  /// Creates a table whose rows are built lazily by [itemBuilder].
  const PinnedFooterTable({
    super.key,
    required this.header,
    required int this.itemCount,
    required IndexedWidgetBuilder this.itemBuilder,
    this.emptyMessage,
    this.footer,
    this.controller,
    this.minWidth,
    this.maxFooterFraction = 0.6,
  }) : body = null;

  /// Creates a table around a ready-made scrolling [body] (e.g. a
  /// [ReorderableListView]) that draws its own row dividers.
  const PinnedFooterTable.custom({
    super.key,
    required this.header,
    required Widget this.body,
    this.footer,
    this.minWidth,
    this.maxFooterFraction = 0.6,
  })  : itemCount = null,
        itemBuilder = null,
        emptyMessage = null,
        controller = null;

  /// Column headings, kept visible above the scrolling rows.
  final Widget header;

  /// Number of data rows.
  final int? itemCount;

  /// Builds data row [index]. Rows must not draw their own dividers.
  final IndexedWidgetBuilder? itemBuilder;

  /// A ready-made scrolling body, used instead of [itemBuilder].
  final Widget? body;

  /// Shown centred in the row area when [itemCount] is zero.
  final String? emptyMessage;

  /// The add button or inline add form, pinned below the rows.
  final Widget? footer;

  /// Optional controller for the rows' scroll view.
  final ScrollController? controller;

  /// The narrowest the table may get before it scrolls horizontally.
  final double? minWidth;

  /// The largest share of the available height the footer may take before
  /// it scrolls internally.
  final double maxFooterFraction;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double width = minWidth != null && minWidth! > constraints.maxWidth
            ? minWidth!
            : constraints.maxWidth;
        final Widget table = SizedBox(
          width: width,
          height: constraints.maxHeight,
          child: _buildTable(context, constraints.maxHeight),
        );
        if (width <= constraints.maxWidth) return table;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: table,
        );
      },
    );
  }

  Widget _buildTable(BuildContext context, double maxHeight) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        const Divider(height: 1),
        Expanded(child: body ?? _buildRows(context)),
        if (footer != null) ...[
          const Divider(height: 1),
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxHeight * maxFooterFraction),
            child: SingleChildScrollView(child: footer),
          ),
        ],
      ],
    );
  }

  Widget _buildRows(BuildContext context) {
    if (itemCount == 0 && emptyMessage != null) {
      return Center(child: Text(emptyMessage!));
    }
    return ListView.separated(
      controller: controller,
      padding: EdgeInsets.zero,
      itemCount: itemCount!,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: itemBuilder!,
    );
  }
}

/// The standard "+ Add …" button pinned under a [PinnedFooterTable].
class TableAddButton extends StatelessWidget {
  /// Creates an add button; a null [onPressed] shows it disabled.
  const TableAddButton({super.key, required this.label, this.onPressed});

  /// Button text, e.g. "Add contact".
  final String label;

  /// Starts adding a row; null disables the button.
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: onPressed,
          icon: const Icon(Icons.add),
          label: Text(label),
        ),
      ),
    );
  }
}
