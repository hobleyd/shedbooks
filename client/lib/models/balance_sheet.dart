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

/// Where a line sits on the balance sheet. Names match the server's.
enum BalanceSheetSection {
  currentAssets('Current assets'),
  nonCurrentAssets('Non-current assets'),
  currentLiabilities('Current liabilities'),
  nonCurrentLiabilities('Non-current liabilities');

  /// Heading shown on the report.
  final String label;

  const BalanceSheetSection(this.label);

  /// Whether amounts in this section add to (rather than reduce) net assets.
  bool get isAsset => this == currentAssets || this == nonCurrentAssets;
}

/// What a typed-in figure represents. Names match the server's.
enum BalanceSheetItemCategory {
  gstRefundable('GST refundable'),
  gstPayable('GST owed to the ATO'),
  equipment('Equipment'),
  unpaidBills('Unpaid bill'),
  otherCurrentAsset('Other current asset'),
  otherNonCurrentAsset('Other non-current asset'),
  otherCurrentLiability('Other current liability'),
  nonCurrentLiability('Long-term loan or liability');

  /// Name shown when picking a category.
  final String label;

  const BalanceSheetItemCategory(this.label);

  /// Whether this records the GST position (either direction).
  bool get isGst => this == gstRefundable || this == gstPayable;

  /// The categories entered as free-form rows; GST and equipment have
  /// fields of their own.
  static List<BalanceSheetItemCategory> get freeForm =>
      values.where((c) => !c.isGst && c != equipment).toList();
}

/// A figure typed in for one balance date.
class BalanceSheetItem {
  final BalanceSheetItemCategory category;
  final String description;
  final int amountCents;

  /// Creates an item.
  const BalanceSheetItem(
      {required this.category, required this.description, required this.amountCents});

  /// Parses an item from the API.
  factory BalanceSheetItem.fromJson(Map<String, dynamic> json) => BalanceSheetItem(
        category: BalanceSheetItemCategory.values.byName(json['category'] as String),
        description: json['description'] as String,
        amountCents: json['amountCents'] as int,
      );

  /// Serialises the item for the API.
  Map<String, dynamic> toJson() => {
        'category': category.name,
        'description': description,
        'amountCents': amountCents,
      };
}

/// One line of the balance sheet.
class BalanceSheetLine {
  /// Identifies the same line on another date's balance sheet.
  final String key;
  final BalanceSheetSection section;
  final String label;
  final int amountCents;

  /// Creates a line.
  const BalanceSheetLine(
      {required this.key, required this.section, required this.label, required this.amountCents});

  /// Parses a line from the API.
  factory BalanceSheetLine.fromJson(Map<String, dynamic> json) => BalanceSheetLine(
        key: json['key'] as String,
        section: BalanceSheetSection.values.byName(json['section'] as String),
        label: json['label'] as String,
        amountCents: json['amountCents'] as int,
      );
}

/// The financial position on one date, from `GET /balance-sheet/{date}`.
class BalanceSheet {
  final DateTime date;
  final List<BalanceSheetLine> lines;
  final List<BalanceSheetItem> items;
  final List<String> warnings;

  /// GST for the quarter so far on the BAS basis; positive when owed.
  final int suggestedGstCents;

  /// The Asset Register's present-day total.
  final int registerEquipmentCents;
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

  /// Parses a balance sheet from the API.
  factory BalanceSheet.fromJson(Map<String, dynamic> json) => BalanceSheet(
        date: DateTime.parse(json['date'] as String),
        lines: (json['lines'] as List)
            .map((e) => BalanceSheetLine.fromJson(e as Map<String, dynamic>))
            .toList(),
        items: (json['items'] as List)
            .map((e) => BalanceSheetItem.fromJson(e as Map<String, dynamic>))
            .toList(),
        warnings: (json['warnings'] as List).cast<String>(),
        suggestedGstCents: json['suggestedGstCents'] as int,
        registerEquipmentCents: json['registerEquipmentCents'] as int,
        hasBankBalances: json['hasBankBalances'] as bool,
      );

  /// Total of [section] in cents.
  int sectionTotal(BalanceSheetSection section) =>
      lines.where((l) => l.section == section).fold(0, (sum, l) => sum + l.amountCents);

  /// Total assets in cents.
  int get totalAssets => _total(isAsset: true);

  /// Total liabilities in cents.
  int get totalLiabilities => _total(isAsset: false);

  /// Assets less liabilities, in cents.
  int get netAssets => totalAssets - totalLiabilities;

  int _total({required bool isAsset}) => BalanceSheetSection.values
      .where((s) => s.isAsset == isAsset)
      .fold(0, (sum, s) => sum + sectionTotal(s));
}

/// One report row: a line's amount on the balance date and a year earlier.
/// An amount is null when the line doesn't appear on that date.
typedef BalanceSheetRow = ({String label, int? current, int? prior});

/// A balance sheet beside the one from a year earlier.
class BalanceSheetComparison {
  final BalanceSheet current;

  /// Null when nothing was recorded for that date, so there is nothing
  /// meaningful to compare with.
  final BalanceSheet? prior;

  /// Compares [current] with [prior], ignoring a [prior] with no records of
  /// its own (the Asset Register alone, being present-day, doesn't count).
  BalanceSheetComparison(this.current, BalanceSheet prior)
      : prior = prior.hasBankBalances || prior.items.isNotEmpty ? prior : null;

  /// The rows of [section], in order, with lines that only existed a year
  /// earlier last.
  List<BalanceSheetRow> rows(BalanceSheetSection section) {
    Iterable<BalanceSheetLine> linesOf(BalanceSheet? s) =>
        s?.lines.where((l) => l.section == section) ?? const [];
    final Map<String, BalanceSheetRow> byKey = {};
    void add(BalanceSheetLine l, {int? current, int? prior}) {
      final BalanceSheetRow? existing = byKey[l.key];
      byKey[l.key] = (
        label: existing?.label ?? l.label,
        // Lines sharing a key (two items with one description) are added up.
        current: _plus(existing?.current, current),
        prior: _plus(existing?.prior, prior),
      );
    }

    for (final BalanceSheetLine l in linesOf(current)) {
      add(l, current: l.amountCents);
    }
    for (final BalanceSheetLine l in linesOf(prior)) {
      add(l, prior: l.amountCents);
    }
    return byKey.values.toList();
  }

  static int? _plus(int? a, int? b) => a == null ? b : (b == null ? a : a + b);

  /// Everything the reader should know about the figures.
  List<String> get notes => [
        ...current.warnings,
        if (prior case final BalanceSheet p)
          for (final String w in p.warnings) 'Previous year: $w'
        else
          'No figures are recorded for a year earlier, so there is no comparison.',
      ];

  /// How the figures were arrived at.
  static const List<String> basis = [
    'Bank accounts are at their closing statement balances. Cash on hand is the running '
        'total of cash transactions recorded in Shedbooks.',
    'Unpaid invoices are those raised by the balance date and not paid by then.',
    "Equipment is at the estimated market value in the Asset Register unless a value was "
        'entered for the balance date. It is not depreciated cost.',
    "GST, unpaid bills and other items are as entered by the treasurer.",
    "The change in members' funds includes changes in equipment values, so it can differ "
        'from the surplus in the P&L report.',
  ];
}
