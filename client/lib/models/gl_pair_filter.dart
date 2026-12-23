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

import 'general_ledger_entry.dart';

/// Passed as route extra when navigating to /transactions from the Special
/// Initiatives widget — carries both the income and expense GL so the
/// transactions screen can show all activity for the initiative.
///
/// When either account has sub-accounts they are rolled up: [incomeGlIds]
/// and [expenseGlIds] hold the account plus all its descendants.
class GlPairFilter {
  final GeneralLedgerEntry incomeGl;
  final GeneralLedgerEntry expenseGl;

  /// [incomeGl]'s id plus the ids of all accounts beneath it.
  final Set<String> incomeGlIds;

  /// [expenseGl]'s id plus the ids of all accounts beneath it.
  final Set<String> expenseGlIds;

  const GlPairFilter({
    required this.incomeGl,
    required this.expenseGl,
    required this.incomeGlIds,
    required this.expenseGlIds,
  });

  /// Builds the filter for [incomeGl] and [expenseGl], rolling up their
  /// descendants found in [all].
  factory GlPairFilter.rollUp({
    required GeneralLedgerEntry incomeGl,
    required GeneralLedgerEntry expenseGl,
    required List<GeneralLedgerEntry> all,
  }) =>
      GlPairFilter(
        incomeGl: incomeGl,
        expenseGl: expenseGl,
        incomeGlIds: glIdsWithDescendants({incomeGl.id}, all),
        expenseGlIds: glIdsWithDescendants({expenseGl.id}, all),
      );

  /// Whether a transaction coded to [generalLedgerId] belongs to this
  /// initiative (either side).
  bool matches(String generalLedgerId) =>
      incomeGlIds.contains(generalLedgerId) || expenseGlIds.contains(generalLedgerId);
}
