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
import 'package:pdf/widgets.dart' as pw;
import 'package:shedbooks_client/models/capex_request_entry.dart';
import 'package:shedbooks_client/utils/formatters.dart';
import 'package:shedbooks_client/widgets/capex_request_form_pdf.dart';

void main() {
  group('CapexRequestFormPdf.buildDocument', () {
    test('a pending request with only the required fields saves', () async {
      // Arrange
      const CapexRequestEntry request = CapexRequestEntry(
        id: 'id-1',
        requestNo: 'CER-2026-001',
        requestDate: '2026-12-01',
        preparedByName: 'A Member',
        description: 'Bandsaw',
        whatIsRequested: 'A new bandsaw',
        needOrBenefit: 'The old one is broken',
        purchaseCostCents: 150000,
        totalAmountCents: 150000,
        status: 'pending',
      );

      // Act
      final pw.Document doc = CapexRequestFormPdf.buildDocument(
        request: request,
        entity: null,
        formatCents: Formatters.formatCents,
        generated: '22/12/2026',
      );
      final List<int> bytes = await doc.save();

      // Assert
      expect(bytes, isNotEmpty);
    });

    test('an approved, executed request with every field and long text saves',
        () async {
      // Arrange
      final String longText = List.filled(200, 'word').join(' ');
      final CapexRequestEntry request = CapexRequestEntry(
        id: 'id-2',
        requestNo: 'CER-2026-002',
        requestDate: '2026-11-01',
        preparedByName: 'A Member',
        description: 'Dust extraction',
        whatIsRequested: longText,
        needOrBenefit: longText,
        alternativesConsidered: longText,
        purchaseCostCents: 300000,
        ongoingCostsCents: 5000,
        otherCostsCents: 12000,
        costNotes: 'Freight and installation',
        totalAmountCents: 317000,
        quotesReceivedCount: 3,
        status: 'approved',
        decisionByName: 'Treasurer',
        decisionAt: '2026-11-10T03:00:00Z',
        decisionNotes: 'Approved at committee meeting',
        executedDate: '2026-12-15',
        actualSpentCents: 310000,
        invoiceNumber: 'INV-42',
        invoiceTotalCents: 310000,
      );

      // Act
      final pw.Document doc = CapexRequestFormPdf.buildDocument(
        request: request,
        entity: null,
        formatCents: Formatters.formatCents,
        generated: '22/12/2026',
      );
      final List<int> bytes = await doc.save();

      // Assert
      expect(bytes, isNotEmpty);
    });
  });
}
