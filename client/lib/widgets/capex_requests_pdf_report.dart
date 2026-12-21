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
import '../models/capex_request_entry.dart';

/// Printable list of Capital Expenditure Requests, mirroring the columns of
/// the Capex Requests screen.
class CapexRequestsPdfReport {
  static Map<int, pw.TableColumnWidth> get _columnWidths => {
        0: const pw.FixedColumnWidth(55),
        1: const pw.FixedColumnWidth(48),
        2: const pw.FlexColumnWidth(2),
        3: const pw.FlexColumnWidth(4),
        4: const pw.FixedColumnWidth(55),
        5: const pw.FixedColumnWidth(55),
        6: const pw.FixedColumnWidth(60),
        7: const pw.FixedColumnWidth(45),
        8: const pw.FixedColumnWidth(48),
      };

  /// Builds the PDF widgets for [requests], kept in the order given (the
  /// screen's current sort). [asOf] is shown beneath the title.
  static List<pw.Widget> build({
    required List<CapexRequestEntry> requests,
    required String asOf,
    required String Function(int) formatCents,
  }) {
    final int totalRequested =
        requests.fold(0, (s, r) => s + r.totalAmountCents);
    final int totalSpent = requests
        .where((r) => r.actualSpentCents != null)
        .fold(0, (s, r) => s + r.actualSpentCents!);

    return [
      pw.Text(
        'Capital Expenditure Requests',
        style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold),
      ),
      pw.Text(
        'As at $asOf',
        style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
      ),
      pw.SizedBox(height: 14),
      if (requests.isEmpty)
        pw.Text(
          'No capex requests.',
          style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600),
        )
      else
        pw.Table(
          columnWidths: _columnWidths,
          border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.5),
          children: [
            _headerRow(),
            ...requests.map((r) => _dataRow(r, formatCents)),
            _totalRow(totalRequested, totalSpent, formatCents),
          ],
        ),
    ];
  }

  /// "approved" → "Approved".
  static String statusLabel(String status) => status.isEmpty
      ? status
      : '${status[0].toUpperCase()}${status.substring(1)}';

  /// ISO "yyyy-mm-dd" → "dd/mm/yyyy"; anything else is returned unchanged,
  /// and null becomes an em dash.
  static String formatDate(String? iso) {
    if (iso == null || iso.isEmpty) return '—';
    final List<String> parts = iso.split('-');
    return parts.length == 3 ? '${parts[2]}/${parts[1]}/${parts[0]}' : iso;
  }

  static pw.TableRow _headerRow() {
    return pw.TableRow(
      decoration: const pw.BoxDecoration(color: PdfColors.grey100),
      children: [
        _cell('Request No', bold: true),
        _cell('Date', bold: true),
        _cell('Prepared By', bold: true),
        _cell('Description', bold: true),
        _cell('Total', bold: true, align: pw.TextAlign.right),
        _cell('Spent', bold: true, align: pw.TextAlign.right),
        _cell('Invoice', bold: true),
        _cell('Status', bold: true),
        _cell('Executed', bold: true),
      ],
    );
  }

  static pw.TableRow _dataRow(
      CapexRequestEntry r, String Function(int) formatCents) {
    final int? delta = r.invoiceDeltaCents;
    final String invoiceText = r.invoiceNumber == null
        ? '—'
        : delta == null
            ? r.invoiceNumber!
            : '${r.invoiceNumber!}\n${delta >= 0 ? '+' : '-'}${formatCents(delta.abs())}';
    return pw.TableRow(
      children: [
        _cell(r.requestNo),
        _cell(formatDate(r.requestDate)),
        _cell(r.preparedByName),
        _cell(r.description),
        _cell(formatCents(r.totalAmountCents), align: pw.TextAlign.right),
        _cell(r.actualSpentCents == null ? '—' : formatCents(r.actualSpentCents!),
            align: pw.TextAlign.right),
        _cell(invoiceText,
            color: delta == null
                ? null
                : delta >= 0
                    ? PdfColors.green800
                    : PdfColors.red700),
        _cell(statusLabel(r.status),
            color: r.isRejected
                ? PdfColors.red700
                : r.isApproved
                    ? PdfColors.green800
                    : null),
        _cell(formatDate(r.executedDate)),
      ],
    );
  }

  static pw.TableRow _totalRow(
      int totalRequested, int totalSpent, String Function(int) formatCents) {
    return pw.TableRow(
      decoration: const pw.BoxDecoration(color: PdfColors.grey100),
      children: [
        _cell('Total', bold: true),
        _cell(''),
        _cell(''),
        _cell(''),
        _cell(formatCents(totalRequested), bold: true, align: pw.TextAlign.right),
        _cell(formatCents(totalSpent), bold: true, align: pw.TextAlign.right),
        _cell(''),
        _cell(''),
        _cell(''),
      ],
    );
  }

  static pw.Widget _cell(
    String text, {
    bool bold = false,
    pw.TextAlign align = pw.TextAlign.left,
    PdfColor? color,
  }) {
    return pw.Padding(
      padding: const pw.EdgeInsets.all(3),
      child: pw.Text(
        text,
        textAlign: align,
        style: pw.TextStyle(
          fontSize: 7,
          fontWeight: bold ? pw.FontWeight.bold : null,
          color: color ?? PdfColors.black,
        ),
      ),
    );
  }
}
