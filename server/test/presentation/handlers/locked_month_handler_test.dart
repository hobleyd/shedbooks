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

import 'package:mocktail/mocktail.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

import 'package:shedbooks_server/application/closing_bank_balance/list_closing_bank_balances_use_case.dart';
import 'package:shedbooks_server/application/closing_bank_balance/save_closing_bank_balance_use_case.dart';
import 'package:shedbooks_server/application/locked_month/list_locked_months_use_case.dart';
import 'package:shedbooks_server/application/locked_month/lock_month_use_case.dart';
import 'package:shedbooks_server/application/locked_month/unlock_month_use_case.dart';
import 'package:shedbooks_server/domain/repositories/i_closing_bank_balance_repository.dart';
import 'package:shedbooks_server/domain/repositories/i_locked_month_repository.dart';
import 'package:shedbooks_server/presentation/audit_changes.dart';
import 'package:shedbooks_server/presentation/handlers/locked_month_handler.dart';

class MockLockedMonthRepository extends Mock implements ILockedMonthRepository {}

class MockClosingBankBalanceRepository extends Mock
    implements IClosingBankBalanceRepository {}

void main() {
  late MockLockedMonthRepository repository;
  late LockedMonthHandler sut;

  const String tEntityId = 'entity-1';
  const String tMonth = '2026-11';
  const String tAccount = 'ba-1';

  Request unlockRequest(String? body, AuditChanges audit) => Request(
        'DELETE',
        Uri.parse('http://localhost/locked-months/$tMonth/$tAccount'),
        body: body,
        context: {
          'auth.claims': {'https://shedbooks.com/entity_id': tEntityId},
          'audit.changes': audit,
        },
      );

  setUp(() {
    repository = MockLockedMonthRepository();
    final MockClosingBankBalanceRepository balances =
        MockClosingBankBalanceRepository();
    sut = LockedMonthHandler(
      list: ListLockedMonthsUseCase(repository),
      lock: LockMonthUseCase(repository),
      unlock: UnlockMonthUseCase(repository),
      listBalances: ListClosingBankBalancesUseCase(balances),
      saveBalance: SaveClosingBankBalanceUseCase(balances),
    );
    when(() => repository.unlock(any(), any(), any()))
        .thenAnswer((_) async {});
  });

  group('LockedMonthHandler.handleUnlock', () {
    test('unlocks and records the reason in the audit log', () async {
      // Arrange
      final AuditChanges audit = AuditChanges();
      final Request request =
          unlockRequest(jsonEncode({'reason': 'Missed bank fee'}), audit);

      // Act
      final Response response =
          await sut.handleUnlock(request, tMonth, tAccount);

      // Assert
      expect(response.statusCode, 204);
      verify(() => repository.unlock(tEntityId, tMonth, tAccount)).called(1);
      expect(audit.data, {
        'monthYear': tMonth,
        'bankAccountId': tAccount,
        'reason': 'Missed bank fee',
      });
    });

    test('rejects an unlock without a reason and leaves the month locked',
        () async {
      // Arrange
      final AuditChanges audit = AuditChanges();
      final Request request = unlockRequest(jsonEncode({'reason': ' '}), audit);

      // Act
      final Response response =
          await sut.handleUnlock(request, tMonth, tAccount);

      // Assert
      expect(response.statusCode, 400);
      verifyNever(() => repository.unlock(any(), any(), any()));
      expect(audit.data, isNull);
    });

    test('rejects an unlock with no body', () async {
      // Arrange
      final AuditChanges audit = AuditChanges();
      final Request request = unlockRequest(null, audit);

      // Act
      final Response response =
          await sut.handleUnlock(request, tMonth, tAccount);

      // Assert
      expect(response.statusCode, 400);
      verifyNever(() => repository.unlock(any(), any(), any()));
    });
  });
}
