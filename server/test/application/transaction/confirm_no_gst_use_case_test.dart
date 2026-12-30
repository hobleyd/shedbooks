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

import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

import 'package:shedbooks_server/application/transaction/confirm_no_gst_use_case.dart';
import 'package:shedbooks_server/domain/repositories/i_transaction_repository.dart';

class MockTransactionRepository extends Mock implements ITransactionRepository {}

void main() {
  late MockTransactionRepository repository;
  late ConfirmNoGstUseCase sut;

  setUp(() {
    repository = MockTransactionRepository();
    sut = ConfirmNoGstUseCase(repository);
    when(() => repository.setGstConfirmed(any(),
        confirmed: any(named: 'confirmed'),
        entityId: any(named: 'entityId'))).thenAnswer((_) async => const []);
  });

  test('passes the ids and state to the repository', () async {
    // Act
    await sut.execute(ids: ['a', 'b'], confirmed: false, entityId: 'e1');

    // Assert
    verify(() => repository.setGstConfirmed(['a', 'b'], confirmed: false, entityId: 'e1'))
        .called(1);
  });

  test('does nothing without ids', () async {
    // Act
    await sut.execute(ids: const [], confirmed: true, entityId: 'e1');

    // Assert
    verifyNever(() => repository.setGstConfirmed(any(),
        confirmed: any(named: 'confirmed'), entityId: any(named: 'entityId')));
  });
}
