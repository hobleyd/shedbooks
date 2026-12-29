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

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shedbooks_client/models/contact_entry.dart';
import 'package:shedbooks_client/widgets/merge_contacts_dialog.dart';

ContactEntry _contact(String id,
        {String? bsb, String? memberId, ContactType type = ContactType.person}) =>
    ContactEntry(
      id: id,
      name: 'Name $id',
      contactType: type,
      gstRegistered: false,
      bsb: bsb,
      accountNumber: bsb == null ? null : '12345678',
      memberId: memberId,
    );

void main() {
  group('suggestedSurvivor', () {
    test('prefers a member, then bank details, then the first', () {
      // Arrange
      final ContactEntry plain = _contact('a');
      final ContactEntry banked = _contact('b', bsb: '062000');
      final ContactEntry member = _contact('c', memberId: 'm1');

      // Act / Assert
      expect(suggestedSurvivor([plain, banked, member]).id, 'c');
      expect(suggestedSurvivor([plain, banked]).id, 'b');
      expect(suggestedSurvivor([plain, _contact('d')]).id, 'a');
    });
  });

  group('MergeContactsDialog', () {
    late Future<String?> result;

    Future<void> open(WidgetTester tester, List<ContactEntry> contacts) async {
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (BuildContext context) => TextButton(
            onPressed: () => result = showDialog<String>(
              context: context,
              builder: (_) => MergeContactsDialog(contacts: contacts),
            ),
            child: const Text('open'),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('keeps the contact with bank details unless another is chosen',
        (WidgetTester tester) async {
      // Arrange
      await open(tester, [_contact('a'), _contact('b', bsb: '062000')]);
      expect(find.textContaining('Has bank details'), findsOneWidget);

      // Act
      await tester.tap(find.widgetWithText(FilledButton, 'Merge'));
      await tester.pumpAndSettle();

      // Assert
      expect(await result, 'b');
    });

    testWidgets('says the details will be copied when the other one is kept',
        (WidgetTester tester) async {
      // Arrange
      await open(tester, [_contact('a'), _contact('b', bsb: '062000')]);

      // Act
      await tester.tap(find.text('Name a'));
      await tester.pumpAndSettle();
      expect(find.textContaining('will be copied from "Name b"'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Merge'));
      await tester.pumpAndSettle();

      // Assert
      expect(await result, 'a');
    });

    testWidgets('warns about different bank details, and a company cannot '
        'replace a member', (WidgetTester tester) async {
      // Arrange / Act
      await open(tester, [
        _contact('a', bsb: '062000', type: ContactType.company),
        _contact('b', bsb: '063000', memberId: 'm1'),
      ]);
      expect(find.textContaining('different bank details'), findsOneWidget);
      await tester.tap(find.text('Name a'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Merge'));
      await tester.pumpAndSettle();

      // Assert
      expect(await result, 'b');
    });
  });
}
