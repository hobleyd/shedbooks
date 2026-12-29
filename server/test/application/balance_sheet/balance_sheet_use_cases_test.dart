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

import 'package:test/test.dart';

import 'package:shedbooks_server/application/balance_sheet/get_balance_sheet_use_case.dart';
import 'package:shedbooks_server/application/balance_sheet/save_balance_sheet_items_use_case.dart';
import 'package:shedbooks_server/domain/entities/balance_sheet.dart';
import 'package:shedbooks_server/domain/exceptions/balance_sheet_exception.dart';
import 'package:shedbooks_server/domain/repositories/i_balance_sheet_repository.dart';

class _FakeRepository implements IBalanceSheetRepository {
  List<BankBalanceAt> banks = [];
  int? cash;
  ({int totalCents, int gstCents}) invoices = (totalCents: 0, gstCents: 0);
  EquipmentTotals equipment = const EquipmentTotals(totalCents: 0, unvaluedCount: 0);
  int gst = 0;
  List<BalanceSheetItem> items = [];
  (DateTime, DateTime)? gstPeriod;
  List<BalanceSheetItem>? saved;

  @override
  Future<List<BankBalanceAt>> findBankBalances(DateTime date, {required String entityId}) async =>
      banks;
  @override
  Future<int?> findCashBalance(DateTime date, {required String entityId}) async => cash;
  @override
  Future<({int totalCents, int gstCents})> findUnpaidInvoices(DateTime date,
          {required String entityId}) async =>
      invoices;
  @override
  Future<EquipmentTotals> findEquipment({required String entityId}) async => equipment;
  @override
  Future<int> findNetGst(DateTime from, DateTime to, {required String entityId}) async {
    gstPeriod = (from, to);
    return gst;
  }

  @override
  Future<List<BalanceSheetItem>> findItems(DateTime date, {required String entityId}) async =>
      items;
  @override
  Future<void> replaceItems(DateTime date, List<BalanceSheetItem> items,
          {required String entityId}) async =>
      saved = items;
}

void main() {
  final DateTime yearEnd = DateTime.utc(2025, 12, 31);
  late _FakeRepository repository;
  setUp(() => repository = _FakeRepository());

  BalanceSheetItem item(BalanceSheetItemCategory c, int cents, [String d = 'X']) =>
      BalanceSheetItem(category: c, description: d, amountCents: cents);
  BankBalanceAt bank(int cents, {DateTime? on, String id = 'b1'}) => BankBalanceAt(
      bankAccountId: id, accountName: 'Everyday', balanceDate: on, balanceCents: cents);

  group('GetBalanceSheetUseCase', () {
    Future<BalanceSheet> run({DateTime? now}) =>
        GetBalanceSheetUseCase(repository, now: () => now ?? yearEnd)
            .execute(yearEnd, entityId: 'e');

    test('nets every kind of asset and liability', () async {
      // Arrange
      repository
        ..banks = [bank(100000, on: yearEnd)]
        ..cash = 5000
        ..invoices = (totalCents: 11000, gstCents: 1000)
        ..equipment = const EquipmentTotals(totalCents: 500000, unvaluedCount: 0)
        ..items = [
          item(BalanceSheetItemCategory.gstPayable, 2000),
          item(BalanceSheetItemCategory.unpaidBills, 3000),
          item(BalanceSheetItemCategory.otherCurrentAsset, 700),
          item(BalanceSheetItemCategory.otherNonCurrentAsset, 800),
          item(BalanceSheetItemCategory.otherCurrentLiability, 900),
          item(BalanceSheetItemCategory.nonCurrentLiability, 10000),
        ];

      // Act
      final BalanceSheet sheet = await run();

      // Assert — 617,500 of assets less 16,900 of liabilities.
      expect(sheet.netAssetsCents, 600600);
      expect(sheet.warnings, isEmpty);
      expect(sheet.hasBankBalances, isTrue);
    });

    test('an overdrawn account is a liability', () async {
      repository.banks = [bank(-2500, on: yearEnd)];

      final BalanceSheet sheet = await run();

      expect(sheet.lines.single.section, BalanceSheetSection.currentLiabilities);
      expect(sheet.lines.single.amountCents, 2500);
      expect(sheet.netAssetsCents, -2500);
    });

    test('warns about missing and out-of-date balances', () async {
      repository.banks = [
        bank(0, id: 'none'),
        bank(100, on: DateTime.utc(2025, 11, 30), id: 'old'),
      ];

      final BalanceSheet sheet = await run();

      expect(sheet.lines.map((l) => l.key), ['bank:old']);
      expect(sheet.warnings[0], contains('no closing balance'));
      expect(sheet.warnings[1], contains('from 30/11/2025, not 31/12/2025'));
    });

    test('warns when equipment is at present-day values or not valued', () async {
      repository.equipment = const EquipmentTotals(totalCents: 100, unvaluedCount: 2);

      final BalanceSheet sheet = await run(now: DateTime(2026, 3, 1));

      expect(sheet.warnings, contains(contains('as they are today (01/03/2026)')));
      expect(sheet.warnings, contains(contains('2 assets have no estimated value')));
    });

    test('a typed equipment value replaces the register and its warnings', () async {
      repository
        ..equipment = const EquipmentTotals(totalCents: 100, unvaluedCount: 2)
        ..items = [
          item(BalanceSheetItemCategory.equipment, 9000, 'Equipment'),
          item(BalanceSheetItemCategory.gstPayable, 0),
        ];

      final BalanceSheet sheet = await run(now: DateTime(2026, 3, 1));

      expect(sheet.lines.map((l) => (l.key, l.amountCents)), [('equipment', 9000)]);
      expect(sheet.warnings, isEmpty);
      expect(sheet.registerEquipmentCents, 100);
    });

    test('suggests GST for the quarter so far, and warns until it is confirmed', () async {
      repository.gst = -4200;

      final BalanceSheet sheet = await run();

      expect(repository.gstPeriod, (DateTime.utc(2025, 10, 1), yearEnd));
      expect(sheet.suggestedGstCents, -4200);
      expect(sheet.lines, isEmpty, reason: 'an unconfirmed figure is not reported');
      expect(sheet.warnings.single, contains('has not been confirmed'));
    });
  });

  group('SaveBalanceSheetItemsUseCase', () {
    Future<void> save(List<BalanceSheetItem> items) =>
        SaveBalanceSheetItemsUseCase(repository).execute(yearEnd, items, entityId: 'e');

    test('saves valid items', () async {
      final List<BalanceSheetItem> items = [item(BalanceSheetItemCategory.unpaidBills, 100)];

      await save(items);

      expect(repository.saved, items);
    });

    for (final (String name, List<BalanceSheetItem> items) in [
      ('a blank description', [item(BalanceSheetItemCategory.unpaidBills, 1, ' ')]),
      ('a long description', [item(BalanceSheetItemCategory.unpaidBills, 1, 'x' * 201)]),
      ('a negative amount', [item(BalanceSheetItemCategory.unpaidBills, -1)]),
      ('GST both ways', [
        item(BalanceSheetItemCategory.gstPayable, 1),
        item(BalanceSheetItemCategory.gstRefundable, 1),
      ]),
      ('equipment twice', [
        item(BalanceSheetItemCategory.equipment, 1),
        item(BalanceSheetItemCategory.equipment, 1),
      ]),
      ('too many items', List.filled(101, item(BalanceSheetItemCategory.unpaidBills, 1))),
    ]) {
      test('rejects $name', () async {
        await expectLater(save(items), throwsA(isA<BalanceSheetValidationException>()));
        expect(repository.saved, isNull);
      });
    }
  });
}
