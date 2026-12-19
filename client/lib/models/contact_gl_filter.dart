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

/// Passed as route extra when navigating to /transactions from a member's
/// Status on the Membership screen — shows a year of the transactions from
/// [contactIds] coded to any of [glIds] (an account and its children).
class ContactGlFilter {
  /// The contacts whose transactions are shown (more than one when
  /// duplicate contacts share a member's name).
  final Set<String> contactIds;

  /// The GL accounts whose transactions are shown.
  final Set<String> glIds;

  /// Heading for the filtered view, e.g. "David Hobley — Membership".
  final String title;

  /// The calendar year shown first.
  final int year;

  const ContactGlFilter({
    required this.contactIds,
    required this.glIds,
    required this.title,
    required this.year,
  });

  /// The ids of the account labelled [label] and all its descendants in
  /// [all] (empty when no account has that label).
  static Set<String> glIdsUnder(String label, List<GeneralLedgerEntry> all) {
    final Set<String> ids = {
      for (final GeneralLedgerEntry g in all)
        if (g.label == label) g.id,
    };
    bool added = ids.isNotEmpty;
    while (added) {
      added = false;
      for (final GeneralLedgerEntry g in all) {
        if (g.parentId != null && ids.contains(g.parentId) && ids.add(g.id)) {
          added = true;
        }
      }
    }
    return ids;
  }

  /// Whether a transaction for [contactId] coded to [generalLedgerId] is
  /// in this filter.
  bool matches(String contactId, String generalLedgerId) =>
      contactIds.contains(contactId) && glIds.contains(generalLedgerId);

}
