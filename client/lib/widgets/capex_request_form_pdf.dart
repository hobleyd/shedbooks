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

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../models/capex_request_entry.dart';
import '../models/entity_details.dart';
import 'capex_requests_pdf_report.dart';
import 'pdf_report_components.dart';

/// The club's Capital Expenditure Request (CER) form, filled in from one
/// saved request, for printing.
class CapexRequestFormPdf {
  /// Opens the print dialog for [request]'s filled CER form.
  static Future<void> generateAndPrint({
    required CapexRequestEntry request,
    required EntityDetails? entity,
    required String Function(int) formatCents,
  }) async {
    final pw.Document doc = buildDocument(
      request: request,
      entity: entity,
      formatCents: formatCents,
      generated: DateFormat('dd/MM/yyyy').format(DateTime.now()),
    );
    await Printing.layoutPdf(
      name: 'CER ${request.requestNo}',
      onLayout: (_) => doc.save(),
    );
  }

  /// Builds the CER form for [request]. Separate from [generateAndPrint] so
  /// it can be tested without the printing plugin.
  static pw.Document buildDocument({
    required CapexRequestEntry request,
    required EntityDetails? entity,
    required String Function(int) formatCents,
    required String generated,
  }) {
    final CapexRequestEntry r = request;
    final pw.Document doc =
        pw.Document(title: 'Capital Expenditure Request ${r.requestNo}');
    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(36),
      footer: (ctx) => PdfReportComponents.pageFooter(ctx, generated),
      build: (ctx) => [
        PdfReportComponents.entityHeader(entity),
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          crossAxisAlignment: pw.CrossAxisAlignment.end,
          children: [
            pw.Text('Capital Expenditure Request',
                style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold)),
            pw.Text(r.requestNo,
                style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
          ],
        ),
        pw.SizedBox(height: 12),
        _fieldGrid([
          ('Request No', r.requestNo),
          ('Request Date', CapexRequestsPdfReport.formatDate(r.requestDate)),
          ('Prepared By', r.preparedByName),
          ('Status', CapexRequestsPdfReport.statusLabel(r.status)),
        ]),
        _field('Description', r.description),
        _section('Asset Details'),
        _field('What is being requested?', r.whatIsRequested),
        _field('What need or benefit is being met?', r.needOrBenefit),
        _field('Alternatives or options considered',
            _orDash(r.alternativesConsidered)),
        _section('Expenditure Details'),
        _fieldGrid([
          ('Purchase Cost', formatCents(r.purchaseCostCents)),
          ('Ongoing Service Costs', _cents(r.ongoingCostsCents, formatCents)),
          ('Other Additional Costs', _cents(r.otherCostsCents, formatCents)),
          ('Quotes Received', r.quotesReceivedCount?.toString() ?? '-'),
        ]),
        _field('Cost notes', _orDash(r.costNotes)),
        _field('Total Amount Being Requested', formatCents(r.totalAmountCents),
            bold: true),
        _section('Decision'),
        _fieldGrid([
          ('Decision', r.isPending ? '' : CapexRequestsPdfReport.statusLabel(r.status)),
          ('Decision By', r.decisionByName ?? ''),
          ('Decision Date', _decisionDate(r.decisionAt)),
          ('Signature', ''),
        ]),
        _field('Decision notes', r.decisionNotes ?? '', minHeight: 36),
        if (r.executedDate != null ||
            r.actualSpentCents != null ||
            r.invoiceNumber != null) ...[
          _section('Execution'),
          _fieldGrid([
            ('Executed Date', CapexRequestsPdfReport.formatDate(r.executedDate)),
            ('Actual Amount Spent', _cents(r.actualSpentCents, formatCents)),
            ('Linked Invoice', r.invoiceNumber ?? '-'),
            ('Invoice Total', _cents(r.invoiceTotalCents, formatCents)),
          ]),
        ],
      ],
    ));
    return doc;
  }

  static String _orDash(String? s) =>
      (s == null || s.trim().isEmpty) ? '-' : s;

  static String _cents(int? cents, String Function(int) formatCents) =>
      cents == null ? '-' : formatCents(cents);

  static String _decisionDate(String? iso) {
    if (iso == null) return '';
    final DateTime? dt = DateTime.tryParse(iso);
    return dt == null ? iso : DateFormat('dd/MM/yyyy').format(dt.toLocal());
  }

  static pw.Widget _section(String title) => pw.Padding(
        padding: const pw.EdgeInsets.only(top: 14, bottom: 6),
        child: pw.Container(
          width: double.infinity,
          padding: const pw.EdgeInsets.symmetric(vertical: 3, horizontal: 6),
          color: PdfColors.grey200,
          child: pw.Text(title,
              style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
        ),
      );

  /// A labelled box, sized to its value (at least [minHeight]).
  static pw.Widget _field(String label, String value,
      {bool bold = false, double minHeight = 0}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 6),
      child: pw.Container(
        width: double.infinity,
        constraints: pw.BoxConstraints(minHeight: minHeight),
        padding: const pw.EdgeInsets.all(5),
        decoration: pw.BoxDecoration(
          border: pw.Border.all(color: PdfColors.grey400, width: 0.5),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(label,
                style: const pw.TextStyle(fontSize: 7, color: PdfColors.grey700)),
            pw.SizedBox(height: 2),
            pw.Text(value,
                style: pw.TextStyle(
                    fontSize: 10, fontWeight: bold ? pw.FontWeight.bold : null)),
          ],
        ),
      ),
    );
  }

  /// Short fields side by side, one row.
  static pw.Widget _fieldGrid(List<(String, String)> fields) {
    return pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        for (int i = 0; i < fields.length; i++) ...[
          if (i > 0) pw.SizedBox(width: 6),
          pw.Expanded(
              child: _field(fields[i].$1, fields[i].$2, minHeight: 30)),
        ],
      ],
    );
  }
}
