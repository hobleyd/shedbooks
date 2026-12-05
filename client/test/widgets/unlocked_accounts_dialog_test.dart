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

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shedbooks_client/models/bank_account_entry.dart';
import 'package:shedbooks_client/services/api_client.dart';
import 'package:shedbooks_client/services/month_lock_service.dart';
import 'package:shedbooks_client/widgets/unlocked_accounts_dialog.dart';

/// Records every POST and answers it successfully.
class _FakeApiClient implements ApiClient {
  final List<(String, Map<String, dynamic>)> posts = [];

  @override
  Future<http.Response> post(String path, String body) async {
    posts.add((path, jsonDecode(body) as Map<String, dynamic>));
    return http.Response('', path == '/locked-months' ? 204 : 201);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

BankAccountEntry _account(String id, String name, BankAccountType type) => BankAccountEntry(
      id: id,
      bankName: 'CBA',
      accountName: name,
      bsb: '062000',
      accountNumber: '1',
      accountType: type,
      currency: 'AUD',
      isSystem: false,
      sortOrder: 0,
    );

void main() {
  final BankAccountEntry tCheque = _account('chq', 'Cheque', BankAccountType.transaction);
  final BankAccountEntry tTd = _account('td', 'Term Deposit', BankAccountType.termDeposit);
  final BankAccountEntry tCash = _account('cash', 'Petty Cash', BankAccountType.cash);

  Future<({bool? result, String? bankRecId})> pumpDialog(
    WidgetTester tester, {
    required List<BankAccountEntry> accounts,
    required MonthLockService? lockService,
    required Future<void> Function() interact,
  }) async {
    bool? result;
    String? bankRecId;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            result = await UnlockedAccountsDialog.show(
              context,
              monthYear: '2026-11',
              monthLabel: 'November 2026',
              unlockedAccounts: accounts,
              lockService: lockService,
              onOpenBankReconciliation: (id) => bankRecId = id,
            );
          },
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await interact();
    await tester.pumpAndSettle();
    return (result: result, bankRecId: bankRecId);
  }

  testWidgets('bank account links to Bank Reconciliation and closes', (tester) async {
    // Arrange
    final _FakeApiClient api = _FakeApiClient();

    // Act
    final outcome = await pumpDialog(
      tester,
      accounts: [tCheque],
      lockService: MonthLockService(api),
      interact: () => tester.tap(find.text('Bank Reconciliation')),
    );

    // Assert
    expect(outcome.bankRecId, 'chq');
    expect(outcome.result, isFalse);
    expect(api.posts, isEmpty);
  });

  testWidgets('cash locks directly, then Generate report is enabled', (tester) async {
    // Arrange
    final _FakeApiClient api = _FakeApiClient();

    // Act
    final outcome = await pumpDialog(
      tester,
      accounts: [tCash],
      lockService: MonthLockService(api),
      interact: () async {
        expect(find.text('Accounts not locked for November 2026'), findsOneWidget);
        await tester.tap(find.text('Lock'));
        await tester.pumpAndSettle();
        expect(find.text('November 2026 is locked'), findsOneWidget);
        await tester.tap(find.text('Generate report'));
      },
    );

    // Assert
    expect(outcome.result, isTrue);
    expect(api.posts, hasLength(1));
    expect(api.posts.single.$1, '/locked-months');
    expect(api.posts.single.$2, {'monthYear': '2026-11', 'bankAccountId': 'cash'});
  });

  testWidgets('term deposit carries last month\'s balance over by default', (tester) async {
    // Arrange
    final _FakeApiClient api = _FakeApiClient();

    // Act
    await pumpDialog(
      tester,
      accounts: [tTd],
      lockService: MonthLockService(api),
      interact: () => tester.tap(find.text('Lock')),
    );

    // Assert
    expect(api.posts.single.$2,
        {'monthYear': '2026-11', 'bankAccountId': 'td', 'carryOverBalance': true});
  });

  testWidgets('term deposit with a manual balance saves it before locking', (tester) async {
    // Arrange
    final _FakeApiClient api = _FakeApiClient();

    // Act
    await pumpDialog(
      tester,
      accounts: [tTd],
      lockService: MonthLockService(api),
      interact: () async {
        await tester.tap(find.text('Enter this month\'s closing balance'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), '10,250.50');
        await tester.tap(find.text('Lock'));
      },
    );

    // Assert
    expect(api.posts.map((p) => p.$1), ['/closing-bank-balances', '/locked-months']);
    expect(api.posts[0].$2['balanceCents'], 1025050);
    expect(api.posts[0].$2['balanceDate'], '2026-11-30');
    expect(api.posts[1].$2['carryOverBalance'], isFalse);
  });

  testWidgets('Generate report stays disabled until every account is locked', (tester) async {
    // Arrange
    final _FakeApiClient api = _FakeApiClient();

    // Act
    await pumpDialog(
      tester,
      accounts: [tCash, tCheque],
      lockService: MonthLockService(api),
      interact: () => tester.tap(find.text('Lock')),
    );

    // Assert
    final FilledButton generate =
        tester.widget(find.widgetWithText(FilledButton, 'Generate report'));
    expect(generate.onPressed, isNull);
    expect(find.text('Locked'), findsOneWidget);
  });

  testWidgets('without lock permission, no Lock buttons are offered', (tester) async {
    // Arrange / Act
    await pumpDialog(
      tester,
      accounts: [tCash, tTd, tCheque],
      lockService: null,
      interact: () async {},
    );

    // Assert
    expect(find.text('Lock'), findsNothing);
    expect(find.text('Ask an administrator to lock this account.'), findsNWidgets(2));
    expect(find.text('Bank Reconciliation'), findsOneWidget);
  });
}
