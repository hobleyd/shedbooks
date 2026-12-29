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

import '../../domain/entities/balance_sheet.dart';
import '../../domain/exceptions/balance_sheet_exception.dart';
import '../../domain/repositories/i_balance_sheet_repository.dart';

/// Replaces the figures typed in for one balance date.
class SaveBalanceSheetItemsUseCase {
  /// Most figures accepted for one date.
  static const int maxItems = 100;

  /// Longest description accepted.
  static const int maxDescriptionLength = 200;

  final IBalanceSheetRepository _repository;

  /// Creates the use case.
  const SaveBalanceSheetItemsUseCase(this._repository);

  /// Validates [items], then saves them as the complete set for [date].
  Future<void> execute(DateTime date, List<BalanceSheetItem> items,
      {required String entityId}) async {
    if (items.length > maxItems) {
      throw const BalanceSheetValidationException('Too many items (at most $maxItems)');
    }
    for (final BalanceSheetItem i in items) {
      if (i.description.trim().isEmpty) {
        throw const BalanceSheetValidationException('Every item needs a description');
      }
      if (i.description.length > maxDescriptionLength) {
        throw const BalanceSheetValidationException(
            'Descriptions can be at most $maxDescriptionLength characters');
      }
      if (i.amountCents < 0) {
        throw const BalanceSheetValidationException('Amounts cannot be negative');
      }
    }
    if (items.where((i) => i.category.isGst).length > 1) {
      throw const BalanceSheetValidationException(
          'GST can be either owed or refundable, entered once');
    }
    if (items.where((i) => i.category == BalanceSheetItemCategory.equipment).length > 1) {
      throw const BalanceSheetValidationException('Equipment can only be entered once');
    }
    await _repository.replaceItems(date, items, entityId: entityId);
  }
}
