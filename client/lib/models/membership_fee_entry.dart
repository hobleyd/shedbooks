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

/// A membership fee for one calendar year, as returned by the API.
class MembershipFeeEntry {
  /// Calendar year the fee applies to, e.g. 2027.
  final int year;

  /// Fee in cents, e.g. 7000 for $70.00.
  final int feeCents;

  const MembershipFeeEntry({required this.year, required this.feeCents});

  /// Parses one element of the `GET /membership-fees` response.
  factory MembershipFeeEntry.fromJson(Map<String, dynamic> json) => MembershipFeeEntry(
        year: json['year'] as int,
        feeCents: json['feeCents'] as int,
      );

  /// Formats [cents] as a dollar string without a symbol: 7000 → "70",
  /// 6550 → "65.50".
  static String formatDollars(int cents) =>
      cents % 100 == 0 ? '${cents ~/ 100}' : (cents / 100).toStringAsFixed(2);

  /// Parses a dollar string ("70", "65.5", "65.50") to cents, or null when
  /// it isn't a non-negative amount with at most two decimal places.
  static int? parseDollars(String text) {
    final RegExpMatch? m = RegExp(r'^(\d+)(?:\.(\d{1,2}))?$').firstMatch(text.trim());
    if (m == null) return null;
    final int dollars = int.parse(m.group(1)!);
    final int cents = int.parse((m.group(2) ?? '0').padRight(2, '0'));
    return dollars * 100 + cents;
  }
}
