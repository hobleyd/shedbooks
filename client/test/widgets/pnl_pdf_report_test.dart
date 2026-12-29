import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:shedbooks_client/models/entity_details.dart';
import 'package:shedbooks_client/models/general_ledger_entry.dart';
import 'package:shedbooks_client/models/pnl_data.dart';
import 'package:shedbooks_client/models/transaction_entry.dart';
import 'package:shedbooks_client/widgets/pnl_pdf_report.dart';

const EntityDetails _entity = EntityDetails(
  name: 'Woodgate Men\u2019s Shed',
  abn: '12345678901',
  incorporationIdentifier: 'IA12345',
  moneyInReceiptFormat: '',
  moneyOutReceiptFormat: '',
  invoiceNumberFormat: 'WMS-YY-###',
  assetNoFormat: 'YYYY-{S}-####',
);

/// [accounts] accounts (a third of them income) with [each] transactions.
PnLData _data(int accounts, int each) {
  bool isIncome(int i) => i < accounts ~/ 3;
  return PnLData.compute(
    glMap: {
      for (int i = 0; i < accounts; i++)
        'g$i': GeneralLedgerEntry(
          id: 'g$i',
          label: '${isIncome(i) ? 4 : 6}-${1000 + i}-10',
          description: 'Account number $i',
          gstApplicable: true,
          direction: isIncome(i) ? GlDirection.moneyIn : GlDirection.moneyOut,
        ),
    },
    filter: (_) => true,
    allTransactions: [
      for (int i = 0; i < accounts; i++)
        for (int j = 0; j < each; j++)
          TransactionEntry(
            id: 't$i-$j',
            contactId: 'c',
            generalLedgerId: 'g$i',
            receiptNumber: 'P-26${100 + j}',
            description: j == 0 ? 'Caf\u00e9 \u2013 ${'long description ' * 8}' : 'Purchase $j',
            transactionType: isIncome(i) ? 'credit' : 'debit',
            amount: 100000,
            gstAmount: 10000,
            totalAmount: 110000 + j,
            transactionDate: '2026-01-${(j % 28 + 1).toString().padLeft(2, '0')}',
          ),
    ],
  );
}

/// Pages used by the report; also written to PNL_PDF_OUT, when set.
Future<int> _pages(PnLData data, {Set<String> selected = const {}, pw.Document? into}) async {
  final pw.Document doc = into ?? pw.Document();
  final int before = doc.document.pdfPageList.pages.length;
  PnlPdfReport.addTo(
    doc,
    data: data,
    entity: _entity,
    periodEndedLabel: 'For the year ended 31 December 2026',
    generated: '29/12/2026',
    selectedGlIds: selected,
  );
  final int pages = doc.document.pdfPageList.pages.length - before;
  final List<int> bytes = await doc.save();
  final String? out = Platform.environment['PNL_PDF_OUT'];
  if (out != null) {
    File('$out-${data.incomeLines.length}-${selected.length}.pdf').writeAsBytesSync(bytes);
  }
  return pages;
}

void main() {
  test('a P&L of 40 accounts fits on one page', () async {
    expect(await _pages(_data(40, 3)), 1);
  });

  test('a P&L of 70 accounts still fits on one page', () async {
    expect(await _pages(_data(70, 3)), 1);
  });

  test('selected accounts list their transactions, several to a page', () async {
    final PnLData data = _data(10, 30);

    final int all = await _pages(data, selected: {for (int i = 0; i < 10; i++) 'g$i'});
    final int one = await _pages(data, selected: {'g1'});

    expect(all, lessThanOrEqualTo(5));
    expect(one, 1);
  });

  test('an account with more transactions than fit on a page runs on', () async {
    expect(await _pages(_data(3, 400), selected: {'g1'}), greaterThan(4));
  });

  test('can follow other pages, and copes with no transactions', () async {
    final pw.Document doc = pw.Document()..addPage(pw.Page(build: (_) => pw.Text('Cover')));

    expect(await _pages(_data(0, 0), into: doc), 1);
  });
}
