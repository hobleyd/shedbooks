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

import 'dart:math' as math;

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/general_ledger_entry.dart';

/// Builds the printable list of general ledger accounts, using as little
/// paper as possible: A4 in two columns with narrow margins, a one-line
/// header and no shading. Text is as large as it can be (within
/// [_fontSizes]) without needing an extra page.
class GeneralLedgerPdfReport {
  /// Text sizes to try, largest first. The last is the smallest that stays
  /// comfortable to read on paper, and decides how many pages are needed.
  static const List<double> _fontSizes = [11, 10.5, 10, 9.5, 9, 8.5, 8];

  static const double _margin = 28;
  static const double _headerHeight = 22;
  static const double _columnGap = 18;

  /// Slack so that rounding can never push a column off the page.
  static const double _slack = 2;

  /// Builds the document listing [accounts] under [entityName].
  static pw.Document build({
    required List<GeneralLedgerEntry> accounts,
    required String entityName,
    required String asOf,
  }) {
    final pw.Document doc = pw.Document(title: 'General Ledger');
    final PdfFont regular = PdfFont.helvetica(doc.document);
    final PdfFont bold = PdfFont.helveticaBold(doc.document);
    const PdfPageFormat format = PdfPageFormat.a4;
    final double columnWidth = (format.width - 2 * _margin - _columnGap) / 2;
    final double columnHeight = format.height - 2 * _margin - _headerHeight - _slack;

    List<List<_Row>> columnsAt(double size) => _fill(
        _rows(accounts, _Metrics(size, columnWidth, regular, bold, accounts)), columnHeight);
    int pagesFor(List<List<_Row>> columns) => math.max(1, (columns.length / 2).ceil());

    final int fewestPages = pagesFor(columnsAt(_fontSizes.last));
    final List<List<_Row>> columns =
        _fontSizes.map(columnsAt).firstWhere((c) => pagesFor(c) == fewestPages);

    for (int page = 0; page < fewestPages; page++) {
      pw.Widget column(int index) => pw.SizedBox(
            width: columnWidth,
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                if (index < columns.length)
                  for (final _Row r in columns[index]) r.build(),
              ],
            ),
          );
      doc.addPage(pw.Page(
        pageFormat: format,
        margin: const pw.EdgeInsets.all(_margin),
        build: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            pw.SizedBox(
              height: _headerHeight,
              child: pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Expanded(
                    child: pw.Text(
                      _printable(entityName.isEmpty
                          ? 'General Ledger'
                          : '$entityName - General Ledger'),
                      maxLines: 1,
                      style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
                    ),
                  ),
                  pw.Text(
                    '$asOf${fewestPages > 1 ? '   Page ${page + 1} of $fewestPages' : ''}',
                    style: const pw.TextStyle(fontSize: 8),
                  ),
                ],
              ),
            ),
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [column(page * 2), pw.SizedBox(width: _columnGap), column(page * 2 + 1)],
            ),
          ],
        ),
      ));
    }
    return doc;
  }

  static List<_Row> _rows(List<GeneralLedgerEntry> accounts, _Metrics metrics) => [
        for (final (GlDirection direction, String title) in const [
          (GlDirection.moneyIn, 'Money In'),
          (GlDirection.moneyOut, 'Money Out'),
        ])
          if (accounts.where((a) => a.direction == direction).toList()
              case final List<GeneralLedgerEntry> group when group.isNotEmpty) ...[
            _Row.heading(title, metrics),
            for (final GeneralLedgerEntry a in sortGlHierarchically(group))
              _Row.account(a, glDepth(group, a.id), metrics),
          ],
      ];

  /// Fills columns top to bottom, never leaving a heading alone at the foot
  /// of one.
  static List<List<_Row>> _fill(List<_Row> rows, double columnHeight) {
    final List<List<_Row>> columns = [];
    double used = double.infinity;
    for (int i = 0; i < rows.length; i++) {
      final _Row row = rows[i];
      final double needed =
          row.height + (row.isHeading && i + 1 < rows.length ? rows[i + 1].height : 0);
      if (used + needed > columnHeight) {
        columns.add([]);
        used = 0;
      }
      columns.last.add(row);
      used += row.height;
    }
    return columns;
  }

  /// Swaps characters the built-in PDF fonts can't draw for ones they can.
  static String _printable(String s) => s
      .replaceAll(RegExp('[\u2018\u2019]'), "'")
      .replaceAll(RegExp('[\u201C\u201D]'), '"')
      .replaceAll(RegExp('[\u2010-\u2015]'), '-')
      .replaceAll('\u2026', '...')
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll(RegExp('[^\u0020-\u007E\u00A1-\u00FF]'), '?')
      .trim();
}

/// Column measurements at one text size.
class _Metrics {
  final double size;
  final double columnWidth;
  final PdfFont _regular;
  final PdfFont _bold;
  late final double codeWidth;
  late final double gstWidth;

  _Metrics(this.size, this.columnWidth, this._regular, this._bold,
      List<GeneralLedgerEntry> accounts) {
    final double widest = accounts.fold(
        0,
        (double w, a) =>
            math.max(w, textWidth(GeneralLedgerPdfReport._printable(a.label), bold: true)));
    codeWidth = math.min(widest + size, columnWidth * 0.4);
    gstWidth = textWidth('GST') + size * 0.6;
  }

  double get lineHeight => size * 1.22;

  double textWidth(String s, {bool bold = false}) =>
      (bold ? _bold : _regular).stringMetrics(s).advanceWidth * size;

  /// Breaks [text] into lines no wider than [width].
  List<String> wrap(String text, double width, {required bool bold}) {
    final List<String> lines = [''];
    void place(String word) {
      final String joined = lines.last.isEmpty ? word : '${lines.last} $word';
      if (textWidth(joined, bold: bold) <= width) {
        lines.last = joined;
      } else if (textWidth(word, bold: bold) <= width || word.length == 1) {
        lines.last.isEmpty ? lines.last = word : lines.add(word);
      } else {
        // A single word wider than the column: split it.
        int cut = word.length - 1;
        while (cut > 1 && textWidth(word.substring(0, cut), bold: bold) > width) {
          cut--;
        }
        place(word.substring(0, cut));
        lines.add('');
        place(word.substring(cut));
      }
    }

    text.split(' ').forEach(place);
    return lines;
  }
}

/// One line of the list: a Money In/Out heading or an account.
class _Row {
  final bool isHeading;
  final double height;
  final pw.Widget Function() build;

  const _Row._({required this.isHeading, required this.height, required this.build});

  factory _Row.heading(String title, _Metrics m) {
    final double height = m.lineHeight * 1.9;
    return _Row._(
      isHeading: true,
      height: height,
      build: () => pw.Container(
        height: height,
        alignment: pw.Alignment.bottomLeft,
        padding: const pw.EdgeInsets.only(bottom: 2),
        child: pw.Container(
          decoration:
              const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(width: 0.6))),
          child: pw.Row(children: [
            pw.Text(title,
                style: pw.TextStyle(fontSize: m.size + 1, fontWeight: pw.FontWeight.bold)),
          ]),
        ),
      ),
    );
  }

  factory _Row.account(GeneralLedgerEntry account, int depth, _Metrics m) {
    final bool bold = depth == 0;
    final double indent = math.min(depth, 4) * m.size;
    final double width = m.columnWidth - m.codeWidth - indent - m.gstWidth;
    // Wrapped here rather than by the PDF library, so the height is known
    // when filling columns.
    final List<String> code =
        m.wrap(GeneralLedgerPdfReport._printable(account.label), m.codeWidth, bold: bold);
    final List<String> description =
        m.wrap(GeneralLedgerPdfReport._printable(account.description), width, bold: bold);
    final double height =
        math.max(code.length, description.length) * m.lineHeight + m.size * 0.15;
    final pw.TextStyle style =
        pw.TextStyle(fontSize: m.size, fontWeight: bold ? pw.FontWeight.bold : null);
    pw.Widget lines(List<String> texts) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            for (final String t in texts)
              pw.SizedBox(
                  height: m.lineHeight,
                  child: pw.Text(t, style: style, maxLines: 1, softWrap: false)),
          ],
        );
    return _Row._(
      isHeading: false,
      height: height,
      build: () => pw.SizedBox(
        height: height,
        child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.SizedBox(width: m.codeWidth, child: lines(code)),
          pw.SizedBox(width: indent),
          pw.Expanded(child: lines(description)),
          pw.SizedBox(
            width: m.gstWidth,
            child: account.gstApplicable
                ? pw.Text('GST',
                    style: pw.TextStyle(fontSize: m.size), textAlign: pw.TextAlign.right)
                : null,
          ),
        ]),
      ),
    );
  }
}
