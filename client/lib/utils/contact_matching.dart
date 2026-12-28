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

import '../models/contact_entry.dart';

/// Contacts whose name contains [query], ignoring case and surrounding
/// spaces, in their original order except that exact name matches come first
/// (so typing "Ann" offers Ann ahead of Joanne). A blank [query] matches all.
List<ContactEntry> matchContacts(List<ContactEntry> contacts, String query) {
  final String q = query.trim().toLowerCase();
  if (q.isEmpty) return contacts;
  final List<ContactEntry> exact = [];
  final List<ContactEntry> partial = [];
  for (final ContactEntry c in contacts) {
    final String name = c.name.trim().toLowerCase();
    if (name == q) {
      exact.add(c);
    } else if (name.contains(q)) {
      partial.add(c);
    }
  }
  return [...exact, ...partial];
}

/// The one contact [query] unambiguously refers to: the only exact name match,
/// otherwise the only partial match. Null when [query] is blank, matches
/// nothing, or could mean several contacts.
ContactEntry? singleContactMatch(List<ContactEntry> contacts, String query) {
  final String q = query.trim().toLowerCase();
  if (q.isEmpty) return null;
  final List<ContactEntry> matches = matchContacts(contacts, query);
  final int exactCount =
      matches.where((c) => c.name.trim().toLowerCase() == q).length;
  return matches.length == 1 || exactCount == 1 ? matches.first : null;
}
