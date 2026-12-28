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

import 'package:flutter_test/flutter_test.dart';
import 'package:shedbooks_client/models/contact_entry.dart';
import 'package:shedbooks_client/utils/contact_matching.dart';

ContactEntry _contact(String id, String name) => ContactEntry(
    id: id,
    name: name,
    contactType: ContactType.person,
    gstRegistered: false);

void main() {
  final List<ContactEntry> contacts = [
    _contact('1', 'Joanne'),
    _contact('2', 'Ann'),
    _contact('3', 'Bob'),
  ];

  test('matchContacts lists exact matches first, ignoring case and spaces', () {
    final List<ContactEntry> result = matchContacts(contacts, ' ANN ');

    expect(result.map((c) => c.id), ['2', '1']);
  });

  test('matchContacts returns everyone for a blank query', () {
    expect(matchContacts(contacts, ' '), contacts);
  });

  test('singleContactMatch accepts one partial or one exact match', () {
    expect(singleContactMatch(contacts, 'bo')?.id, '3');
    expect(singleContactMatch(contacts, 'ann')?.id, '2');
  });

  test('singleContactMatch is null when blank, unknown or ambiguous', () {
    final List<ContactEntry> twins = [_contact('1', 'Bob'), _contact('2', 'Bob')];

    expect(singleContactMatch(contacts, ''), isNull);
    expect(singleContactMatch(contacts, 'zed'), isNull);
    expect(singleContactMatch(contacts, 'n'), isNull);
    expect(singleContactMatch(twins, 'bob'), isNull);
  });
}
