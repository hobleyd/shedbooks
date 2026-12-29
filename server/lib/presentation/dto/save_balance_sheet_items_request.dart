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

/// Body of PUT /balance-sheet/{date}: the complete set of typed-in figures.
class SaveBalanceSheetItemsRequest {
  final List<BalanceSheetItem> items;

  /// Creates the request.
  const SaveBalanceSheetItemsRequest(this.items);

  /// Parses [json], throwing [FormatException] when it is malformed.
  factory SaveBalanceSheetItemsRequest.fromJson(Object? json) {
    final Object? items = json is Map<String, dynamic> ? json['items'] : null;
    if (items is! List) throw const FormatException('items must be a list');
    return SaveBalanceSheetItemsRequest(items.map((Object? raw) {
      if (raw is! Map<String, dynamic>) {
        throw const FormatException('each item must be an object');
      }
      final Object? description = raw['description'];
      final Object? amountCents = raw['amountCents'];
      final BalanceSheetItemCategory? category = BalanceSheetItemCategory.values
          .where((c) => c.name == raw['category'])
          .firstOrNull;
      if (category == null) throw const FormatException('category is not recognised');
      if (description is! String) throw const FormatException('description must be text');
      if (amountCents is! int) {
        throw const FormatException('amountCents must be a whole number');
      }
      return BalanceSheetItem(
          category: category, description: description.trim(), amountCents: amountCents);
    }).toList());
  }
}
