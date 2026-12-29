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

import '../models/balance_sheet.dart';
import '../models/entity_details.dart';
import '../utils/formatters.dart';
import 'pdf_report_components.dart';

/// Builds the Balance Sheet PDF given to the auditors.
class BalanceSheetPdfReport {
  static const double _amountWidth = 95;

  /// Builds the document for [comparison]. [generated] is the print date.
  static pw.Document build({
    required BalanceSheetComparison comparison,
    required EntityDetails? entity,
    required String generated,
  }) {
    final BalanceSheet current = comparison.current;
    final BalanceSheet? prior = comparison.prior;
    final String asAt = Formatters.formatDateShort(current.date);

    pw.Widget row(String label, int? now, int? before,
        {bool bold = false, double indent = 0, bool rule = false}) {
      final pw.TextStyle style =
          pw.TextStyle(fontSize: 9, fontWeight: bold ? pw.FontWeight.bold : null);
      pw.Widget amount(int? cents) => pw.SizedBox(
            width: _amountWidth,
            child: pw.Text(cents == null ? '-' : Formatters.formatCents(cents),
                style: style, textAlign: pw.TextAlign.right),
          );
      return pw.Container(
        decoration: rule
            ? const pw.BoxDecoration(border: pw.Border(top: pw.BorderSide(width: 0.5)))
            : null,
        padding: pw.EdgeInsets.fromLTRB(indent, 3, 0, 3),
        child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Expanded(child: pw.Text(label, style: style)),
          amount(now),
          if (prior != null) amount(before),
        ]),
      );
    }

    pw.Widget heading(String text) => pw.Padding(
          padding: const pw.EdgeInsets.only(top: 12, bottom: 2),
          child: pw.Text(text,
              style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
        );

    List<pw.Widget> section(BalanceSheetSection s) {
      final List<BalanceSheetRow> rows = comparison.rows(s);
      if (rows.isEmpty) return const [];
      return [
        pw.Padding(
          padding: const pw.EdgeInsets.only(top: 6),
          child: pw.Text(s.label,
              style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
        ),
        for (final BalanceSheetRow r in rows) row(r.label, r.current, r.prior, indent: 10),
        row('Total ${s.label.toLowerCase()}', current.sectionTotal(s), prior?.sectionTotal(s),
            bold: true, rule: true),
      ];
    }

    List<pw.Widget> bullets(String title, List<String> lines) => [
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 14, bottom: 3),
            child: pw.Text(title,
                style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)),
          ),
          for (final String l in lines)
            pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 2),
              child: pw.Text('- $l',
                  style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey800)),
            ),
        ];

    pw.Widget columnTitle(DateTime d) => pw.SizedBox(
          width: _amountWidth,
          child: pw.Text(Formatters.formatDateShort(d),
              style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
              textAlign: pw.TextAlign.right),
        );

    final pw.Document doc = pw.Document(title: 'Balance Sheet $asAt');
    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(50),
      footer: (ctx) => PdfReportComponents.pageFooter(ctx, generated),
      build: (_) => [
        PdfReportComponents.entityHeader(entity),
        pw.Text('Balance Sheet',
            style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold)),
        pw.Text('As at $asAt - unaudited',
            style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700)),
        pw.SizedBox(height: 10),
        pw.Row(children: [
          pw.Spacer(),
          columnTitle(current.date),
          if (prior != null) columnTitle(prior.date),
        ]),
        pw.Divider(thickness: 1),
        heading('Assets'),
        ...section(BalanceSheetSection.currentAssets),
        ...section(BalanceSheetSection.nonCurrentAssets),
        row('Total assets', current.totalAssets, prior?.totalAssets, bold: true, rule: true),
        heading('Liabilities'),
        ...section(BalanceSheetSection.currentLiabilities),
        ...section(BalanceSheetSection.nonCurrentLiabilities),
        row('Total liabilities', current.totalLiabilities, prior?.totalLiabilities,
            bold: true, rule: true),
        pw.SizedBox(height: 6),
        pw.Container(
          color: PdfColors.grey200,
          child: row('Net assets', current.netAssets, prior?.netAssets, bold: true),
        ),
        heading("Members' funds"),
        if (prior != null) ...[
          row("Members' funds a year earlier", prior.netAssets, null, indent: 10),
          row('Change during the year', current.netAssets - prior.netAssets, null, indent: 10),
        ],
        row("Total members' funds", current.netAssets, prior?.netAssets,
            bold: true, rule: true),
        if (comparison.notes.isNotEmpty) ...bullets('Points to note', comparison.notes),
        ...bullets('Basis of preparation', BalanceSheetComparison.basis),
      ],
    ));
    return doc;
  }
}
