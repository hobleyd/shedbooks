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

/// Where a line sits on the balance sheet.
enum BalanceSheetSection {
  currentAssets,
  nonCurrentAssets,
  currentLiabilities,
  nonCurrentLiabilities;

  /// Whether amounts in this section add to (rather than reduce) net assets.
  bool get isAsset => this == currentAssets || this == nonCurrentAssets;
}

/// What a typed-in figure represents. The enum name is what is stored.
enum BalanceSheetItemCategory {
  gstRefundable(BalanceSheetSection.currentAssets),
  gstPayable(BalanceSheetSection.currentLiabilities),

  /// Equipment value on the balance date, replacing the Asset Register's
  /// present-day total.
  equipment(BalanceSheetSection.nonCurrentAssets),
  unpaidBills(BalanceSheetSection.currentLiabilities),
  otherCurrentAsset(BalanceSheetSection.currentAssets),
  otherNonCurrentAsset(BalanceSheetSection.nonCurrentAssets),
  otherCurrentLiability(BalanceSheetSection.currentLiabilities),
  nonCurrentLiability(BalanceSheetSection.nonCurrentLiabilities);

  /// Section the figure is reported in.
  final BalanceSheetSection section;

  const BalanceSheetItemCategory(this.section);

  /// Whether this records the GST position (either direction).
  bool get isGst => this == gstRefundable || this == gstPayable;
}

/// A figure typed in for one balance date.
class BalanceSheetItem {
  final BalanceSheetItemCategory category;
  final String description;

  /// Amount in cents, never negative.
  final int amountCents;

  /// Creates an item.
  const BalanceSheetItem({
    required this.category,
    required this.description,
    required this.amountCents,
  });
}

/// One line of the balance sheet.
class BalanceSheetLine {
  /// Identifies the same line on another date's balance sheet, for the
  /// prior-year comparison.
  final String key;
  final BalanceSheetSection section;
  final String label;
  final int amountCents;

  /// Creates a line.
  const BalanceSheetLine({
    required this.key,
    required this.section,
    required this.label,
    required this.amountCents,
  });
}

/// An entity's financial position on [date].
class BalanceSheet {
  final DateTime date;
  final List<BalanceSheetLine> lines;

  /// The typed-in figures behind some of the [lines].
  final List<BalanceSheetItem> items;

  /// Problems the reader must know about, e.g. a missing bank balance.
  final List<String> warnings;

  /// GST collected less GST paid from the start of the quarter to [date], on
  /// the same basis as the BAS report. Positive when owed to the ATO.
  final int suggestedGstCents;

  /// The Asset Register's present-day total of estimated values.
  final int registerEquipmentCents;

  /// Whether any bank or cash balance is known on or before [date].
  final bool hasBankBalances;

  /// Creates a balance sheet.
  const BalanceSheet({
    required this.date,
    required this.lines,
    required this.items,
    required this.warnings,
    required this.suggestedGstCents,
    required this.registerEquipmentCents,
    required this.hasBankBalances,
  });

  /// Assets less liabilities, in cents.
  int get netAssetsCents => lines.fold(
      0, (int sum, l) => sum + (l.section.isAsset ? l.amountCents : -l.amountCents));
}

/// A bank account's latest closing balance on or before a balance date.
class BankBalanceAt {
  final String bankAccountId;
  final String accountName;

  /// Null when no closing balance has been recorded by then.
  final DateTime? balanceDate;
  final int balanceCents;

  /// Creates a balance.
  const BankBalanceAt({
    required this.bankAccountId,
    required this.accountName,
    required this.balanceDate,
    required this.balanceCents,
  });
}

/// The Asset Register's present-day totals.
class EquipmentTotals {
  final int totalCents;

  /// Number of assets with no estimated value.
  final int unvaluedCount;

  /// Creates totals.
  const EquipmentTotals({required this.totalCents, required this.unvaluedCount});
}
