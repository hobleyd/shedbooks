// Copyright (C) 2026 David Hobley
//
// This file is part of Shedbooks.
//
// Shedbooks is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version.
//
// Shedbooks is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
// GNU General Public License for more details.
//
// You should have received a copy of the GNU General Public License
// along with Shedbooks. If not, see <https://www.gnu.org/licenses/>.

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/entity_details.dart';
import '../models/pnl_data.dart';
import '../models/transaction_entry.dart';
import '../utils/formatters.dart';
import 'pdf_report_components.dart';

/// Prints the Profit & Loss on as little paper as possible: A4 with narrow
/// margins and tightly spaced lines. Text is as large, and as loosely spaced,
/// as it can be (within [_styles]) without needing an extra page.
class PnlPdfReport {
  /// Text sizes and line gaps to try, roomiest first. The last decides how
  /// many pages are needed.
  static const List<(double size, double gap)> _styles = [
    (10, 2),
    (10, 0.5),
    (9.5, 0.5),
    (9, 0.5),
    (8.5, 0.5),
    (8, 0.5),
    (8, 0),
  ];

  /// Above this many lines the report runs to several pages whatever the
  /// style, so the tightest is used without trying the others.
  static const int _maxLinesToFit = 300;

  static const double _margin = 30;

  /// Adds the report to the end of [doc], starting on a new page.
  ///
  /// When [selectedGlIds] is non-empty, only the GL lines whose id is in the
  /// set are included, each followed by its individual transactions, and the
  /// totals cover just those lines. When it is empty every line is shown, as
  /// a summary only.
  static void addTo(
    pw.Document doc, {
    required PnLData data,
    required EntityDetails? entity,
    required String periodEndedLabel,
    required String generated,
    Set<String> selectedGlIds = const {},
  }) {
    final _Content content = _Content(data, selectedGlIds);

    void addAs(pw.Document target, (double, double) style) => target.addPage(_page(
          _Layout(content, style.$1, style.$2),
          entity: entity,
          periodEndedLabel: periodEndedLabel,
          generated: generated,
          firstPage: target.document.pdfPageList.pages.length + 1,
        ));
    int pagesAs((double, double) style) {
      final pw.Document trial = pw.Document();
      addAs(trial, style);
      return trial.document.pdfPageList.pages.length;
    }

    (double, double) style = _styles.last;
    if (content.lineCount <= _maxLinesToFit) {
      final int fewestPages = pagesAs(style);
      style = _styles.firstWhere((s) => s == _styles.last || pagesAs(s) == fewestPages);
    }
    addAs(doc, style);
  }

  static pw.MultiPage _page(
    _Layout layout, {
    required EntityDetails? entity,
    required String periodEndedLabel,
    required String generated,
    required int firstPage,
  }) {
    final String name = PdfReportComponents.printable(entity?.name ?? '');
    const pw.TextStyle small = pw.TextStyle(fontSize: 8, color: PdfColors.grey700);
    final pw.TextStyle title = pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold);

    pw.Widget spread(String left, String right, pw.TextStyle style) => pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(child: pw.Text(left, style: style)),
            pw.SizedBox(width: 12),
            pw.Text(right, style: style),
          ],
        );

    return pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.symmetric(horizontal: _margin, vertical: 24),
      maxPages: 200,
      header: (ctx) => ctx.pageNumber == firstPage
          ? pw.Column(children: [
              spread(name, 'Profit & Loss', title),
              pw.SizedBox(height: 2),
              spread(
                entity == null
                    ? ''
                    : PdfReportComponents.printable(
                        'ABN: ${Formatters.formatAbn(entity.abn)} | ${entity.incorporationIdentifier}'),
                periodEndedLabel,
                small,
              ),
            ])
          : pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 6),
              child: spread(name, 'Profit & Loss - $periodEndedLabel (continued)', small),
            ),
      footer: (ctx) => PdfReportComponents.pageFooter(ctx, generated),
      build: (_) => layout.build(),
    );
  }
}

/// The lines and totals to print.
class _Content {
  final bool showTransactions;
  final List<GlLine> income;
  final List<GlLine> expenses;

  _Content(PnLData data, Set<String> selectedGlIds)
      : showTransactions = selectedGlIds.isNotEmpty,
        income = _selected(data.incomeLines, selectedGlIds),
        expenses = _selected(data.expenseLines, selectedGlIds);

  static List<GlLine> _selected(List<GlLine> lines, Set<String> ids) =>
      ids.isEmpty ? lines : lines.where((l) => ids.contains(l.gl.id)).toList();

  static int _total(List<GlLine> lines) => lines.fold(0, (s, l) => s + l.totalCents);

  int get totalIncome => _total(income);
  int get totalExpenses => _total(expenses);

  int get transactionCount =>
      [...income, ...expenses].fold(0, (s, l) => s + l.transactions.length);

  int get lineCount =>
      income.length + expenses.length + (showTransactions ? transactionCount : 0);
}

/// Lays out [content] at one text size and line gap.
///
/// Every line is its own widget, so a page can break between any two of them.
class _Layout {
  final _Content content;
  final double size;

  /// Space above and below each account line.
  final double gap;

  const _Layout(this.content, this.size, this.gap);

  double get _codeWidth => size * 7.5;
  double get _amountWidth => size * 9;
  double get _detailSize => size - 1;

  List<pw.Widget> build() {
    final int net = content.totalIncome - content.totalExpenses;
    final int count = content.transactionCount;
    return [
      ..._section('Income', content.income, content.totalIncome, isExpense: false),
      ..._section('Expenses', content.expenses, content.totalExpenses, isExpense: true),
      pw.SizedBox(height: size * 0.6),
      _line(
        name: net >= 0 ? 'Net Profit' : 'Net Loss',
        amount: _amount(net.abs(), negative: net < 0),
        style: _style(size: size + 1.5, bold: true, color: net < 0 ? PdfColors.red700 : null),
        border: const pw.Border(top: pw.BorderSide(width: 1), bottom: pw.BorderSide(width: 1)),
        padding: 2,
      ),
      pw.SizedBox(height: 3),
      pw.Text('$count transaction${count == 1 ? '' : 's'}',
          style: const pw.TextStyle(fontSize: 7, color: PdfColors.grey600)),
    ];
  }

  List<pw.Widget> _section(String title, List<GlLine> lines, int total,
      {required bool isExpense}) {
    final PdfColor? color = isExpense ? PdfColors.red700 : null;
    return [
      // Keeps the heading with the first few lines below it.
      pw.NewPage(freeSpace: size * 7),
      pw.SizedBox(height: size * 0.8),
      _line(
        code: 'Code',
        name: title,
        amount: 'Amount',
        style: _style(size: size + 1, bold: true),
        sideStyle: _style(size: size - 1, bold: true, color: PdfColors.grey700),
        amountStyle: _style(size: size - 1, bold: true, color: PdfColors.grey700),
        border: const pw.Border(bottom: pw.BorderSide(width: 0.6)),
      ),
      if (lines.isEmpty)
        pw.Text(
            'No ${content.showTransactions ? 'selected ' : ''}${title.toLowerCase()} '
            'recorded for this period',
            style: _style(color: PdfColors.grey600))
      else ...[
        for (final GlLine l in lines) ..._account(l, isExpense: isExpense, color: color),
        _line(
          name: 'Total $title',
          amount: _amount(total, negative: isExpense),
          style: _style(bold: true),
          amountStyle: _style(bold: true, color: color),
          border: const pw.Border(top: pw.BorderSide(width: 0.6)),
        ),
      ],
    ];
  }

  List<pw.Widget> _account(GlLine l, {required bool isExpense, PdfColor? color}) {
    final bool details = content.showTransactions;
    final List<TransactionEntry> transactions = details
        ? (List<TransactionEntry>.of(l.transactions)
          ..sort((a, b) => a.transactionDate.compareTo(b.transactionDate)))
        : const [];
    return [
      // Keeps an account with its first transaction.
      if (details) pw.NewPage(freeSpace: size * 3.5),
      if (details) pw.SizedBox(height: size * 0.3),
      _line(
        code: l.gl.label,
        name: l.gl.description,
        amount: _amount(l.totalCents, negative: isExpense),
        style: _style(bold: details),
        sideStyle: _style(size: size - 1, color: PdfColors.grey700),
        amountStyle: _style(bold: details, color: color),
        border: details
            ? null
            : const pw.Border(bottom: pw.BorderSide(width: 0.2, color: PdfColors.grey400)),
      ),
      for (final TransactionEntry t in transactions)
        _transaction(t, isExpense: isExpense, color: color),
    ];
  }

  pw.Widget _line({
    String code = '',
    required String name,
    required String amount,
    required pw.TextStyle style,
    pw.TextStyle? sideStyle,
    pw.TextStyle? amountStyle,
    pw.Border? border,
    double? padding,
  }) =>
      pw.Container(
        decoration: pw.BoxDecoration(border: border),
        padding: pw.EdgeInsets.symmetric(vertical: padding ?? gap),
        child: pw.Row(children: [
          pw.SizedBox(
              width: _codeWidth,
              child: pw.Text(PdfReportComponents.printable(code), style: sideStyle ?? style)),
          pw.Expanded(child: pw.Text(PdfReportComponents.printable(name), style: style)),
          pw.SizedBox(
              width: _amountWidth,
              child: pw.Text(amount,
                  style: amountStyle ?? style,
                  textAlign: pw.TextAlign.right)),
        ]),
      );

  pw.Widget _transaction(TransactionEntry t, {required bool isExpense, PdfColor? color}) {
    final pw.TextStyle style = _style(size: _detailSize);
    pw.Widget cell(double width, String text) => pw.SizedBox(
        width: width, child: pw.Text(PdfReportComponents.printable(text), style: style));
    return pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
      pw.SizedBox(width: _codeWidth),
      cell(_detailSize * 6, _date(t.transactionDate)),
      cell(_detailSize * 8, t.receiptNumber),
      pw.Expanded(
          child: pw.Text(
              t.description.isEmpty ? '-' : PdfReportComponents.printable(t.description),
              style: style)),
      // Set in from the account totals, so the two aren't read as one column.
      pw.SizedBox(
          width: _amountWidth,
          child: pw.Text(_amount(t.totalAmount, negative: isExpense),
              style: _style(size: _detailSize, color: color), textAlign: pw.TextAlign.right)),
      pw.SizedBox(width: _amountWidth),
    ]);
  }

  pw.TextStyle _style({double? size, bool bold = false, PdfColor? color}) => pw.TextStyle(
      fontSize: size ?? this.size, fontWeight: bold ? pw.FontWeight.bold : null, color: color);

  static String _amount(int cents, {required bool negative}) =>
      negative ? '(${Formatters.formatCents(cents)})' : Formatters.formatCents(cents);

  static String _date(String iso) {
    final List<String> parts = iso.split('-');
    return parts.length == 3 ? '${parts[2]}/${parts[1]}/${parts[0]}' : iso;
  }
}
