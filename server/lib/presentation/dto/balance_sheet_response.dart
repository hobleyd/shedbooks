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

/// JSON shape of a [BalanceSheet].
class BalanceSheetResponse {
  /// Serialises [sheet].
  static Map<String, dynamic> toJson(BalanceSheet sheet) => {
        'date': sheet.date.toIso8601String().substring(0, 10),
        'lines': [
          for (final BalanceSheetLine l in sheet.lines)
            {
              'key': l.key,
              'section': l.section.name,
              'label': l.label,
              'amountCents': l.amountCents,
            },
        ],
        'items': itemsToJson(sheet.items),
        'warnings': sheet.warnings,
        'suggestedGstCents': sheet.suggestedGstCents,
        'registerEquipmentCents': sheet.registerEquipmentCents,
        'hasBankBalances': sheet.hasBankBalances,
        'netAssetsCents': sheet.netAssetsCents,
      };

  /// Serialises typed-in figures.
  static List<Map<String, dynamic>> itemsToJson(List<BalanceSheetItem> items) => [
        for (final BalanceSheetItem i in items)
          {
            'category': i.category.name,
            'description': i.description,
            'amountCents': i.amountCents,
          },
      ];
}
