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

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:shedbooks_client/models/capex_request_entry.dart';
import 'package:shedbooks_client/utils/formatters.dart';
import 'package:shedbooks_client/widgets/capex_requests_pdf_report.dart';

CapexRequestEntry _request(int i, {String status = 'pending'}) =>
    CapexRequestEntry(
      id: 'id-$i',
      requestNo: 'CER-$i',
      requestDate: '2026-12-0${(i % 9) + 1}',
      preparedByName: 'Person $i',
      description: 'Request number $i with a reasonably long description',
      whatIsRequested: 'Thing',
      needOrBenefit: 'Benefit',
      purchaseCostCents: 10000,
      totalAmountCents: 10000 + i,
      status: status,
      executedDate: i.isEven ? '2026-12-20' : null,
      actualSpentCents: i.isEven ? 9500 : null,
      invoiceNumber: i % 3 == 0 ? 'INV-$i' : null,
      invoiceTotalCents: i % 3 == 0 ? 9000 : null,
    );

void main() {
  group('CapexRequestsPdfReport helpers', () {
    test('formatDate converts ISO to dd/mm/yyyy and null to a dash', () {
      // Arrange / Act / Assert
      expect(CapexRequestsPdfReport.formatDate('2026-12-22'), '22/12/2026');
      expect(CapexRequestsPdfReport.formatDate(null), '-');
    });

    test('statusLabel capitalises the status', () {
      // Arrange / Act / Assert
      expect(CapexRequestsPdfReport.statusLabel('approved'), 'Approved');
      expect(CapexRequestsPdfReport.statusLabel(''), '');
    });
  });

  group('CapexRequestsPdfReport.build', () {
    test('produces a multi-page PDF that saves without error', () async {
      // Arrange
      final pw.Document doc = pw.Document();
      final List<CapexRequestEntry> requests = List.generate(
          60,
          (i) => _request(i,
              status: ['pending', 'approved', 'rejected'][i % 3]));

      // Act
      doc.addPage(pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        build: (ctx) => CapexRequestsPdfReport.build(
          requests: requests,
          asOf: '22/12/2026',
          formatCents: Formatters.formatCents,
        ),
      ));
      final List<int> bytes = await doc.save();

      // Assert
      expect(bytes, isNotEmpty);
    });

    test('handles an empty list', () async {
      // Arrange
      final pw.Document doc = pw.Document();

      // Act
      doc.addPage(pw.MultiPage(
        build: (ctx) => CapexRequestsPdfReport.build(
          requests: const [],
          asOf: '22/12/2026',
          formatCents: Formatters.formatCents,
        ),
      ));
      final List<int> bytes = await doc.save();

      // Assert
      expect(bytes, isNotEmpty);
    });
  });
}
