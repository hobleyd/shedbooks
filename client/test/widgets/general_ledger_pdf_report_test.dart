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

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:shedbooks_client/models/general_ledger_entry.dart';
import 'package:shedbooks_client/widgets/general_ledger_pdf_report.dart';

/// [count] accounts shaped like the real chart: every sixth is a parent.
List<GeneralLedgerEntry> _accounts(int count) => [
      for (int i = 0; i < count; i++)
        GeneralLedgerEntry(
          id: 'g$i',
          label: '${i < count ~/ 3 ? 4 : 6}-${(1000 + i ~/ 6 * 10)}'
              '${i % 6 == 0 ? '' : '-${i % 6 * 10}'}',
          description: i % 6 == 0
              ? 'Parent account $i'
              : i % 10 == 1
                  ? 'A rather long sub-account description that needs a second line'
                  : 'Sub-account $i',
          gstApplicable: i.isEven,
          direction: i < count ~/ 3 ? GlDirection.moneyIn : GlDirection.moneyOut,
          parentId: i % 6 == 0 ? null : 'g${i - i % 6}',
        ),
    ];

pw.Document _build(List<GeneralLedgerEntry> accounts) => GeneralLedgerPdfReport.build(
    accounts: accounts, entityName: 'Woodgate Men\u2019s Shed', asOf: '29/12/2026');

int _pages(pw.Document doc) => doc.document.pdfPageList.pages.length;

void main() {
  test('a chart of 72 accounts fits on one page', () async {
    final pw.Document doc = _build(_accounts(72));

    final List<int> bytes = await doc.save();

    expect(_pages(doc), 1);
    final String? out = Platform.environment['GL_PDF_OUT'];
    if (out != null) File(out).writeAsBytesSync(bytes);
  });

  test('a longer chart runs onto further pages', () async {
    final pw.Document doc = _build(_accounts(300));

    final List<int> bytes = await doc.save();

    expect(_pages(doc), 3);
    final String? out = Platform.environment['GL_PDF_OUT'];
    if (out != null) File('$out.long.pdf').writeAsBytesSync(bytes);
  });

  test('copes with no accounts, odd characters and unbreakable words', () async {
    final pw.Document empty = _build(const []);
    await empty.save();
    expect(_pages(empty), 1);

    final pw.Document odd = _build([
      GeneralLedgerEntry(
        id: 'x',
        label: 'L' * 120,
        description: 'Caf\u00e9 \u2013 \u{1F527} ${'W' * 200}',
        gstApplicable: true,
        direction: GlDirection.moneyIn,
      ),
    ]);
    await odd.save();
    expect(_pages(odd), 1);
  });
}
