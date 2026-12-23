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

import 'package:shedbooks_client/widgets/unlock_month_dialog.dart';

void main() {
  /// Pumps a button that opens the dialog, opens it, and reports the
  /// dialog's result through [onResult] once it closes.
  Future<void> openDialog(
      WidgetTester tester, void Function(String?) onResult) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (BuildContext context) => TextButton(
          onPressed: () async => onResult(await UnlockMonthDialog.show(context,
              monthLabel: 'November 2026', accountName: 'Cheque')),
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  FilledButton unlockButton(WidgetTester tester) =>
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Unlock'));

  testWidgets('Unlock is disabled until a reason is typed', (tester) async {
    // Arrange
    await openDialog(tester, (_) {});

    // Act
    final bool disabledBefore = unlockButton(tester).onPressed == null;
    await tester.enterText(find.byType(TextField), '   ');
    await tester.pump();
    final bool disabledWhenBlank = unlockButton(tester).onPressed == null;
    await tester.enterText(find.byType(TextField), 'Missed fee');
    await tester.pump();

    // Assert
    expect(disabledBefore, isTrue);
    expect(disabledWhenBlank, isTrue);
    expect(unlockButton(tester).onPressed, isNotNull);
  });

  testWidgets('returns the trimmed reason on Unlock', (tester) async {
    // Arrange
    String? result;
    await openDialog(tester, (String? r) => result = r);

    // Act
    await tester.enterText(find.byType(TextField), '  Missed bank fee  ');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Unlock'));
    await tester.pumpAndSettle();

    // Assert
    expect(result, 'Missed bank fee');
  });

  testWidgets('returns null on Cancel', (tester) async {
    // Arrange
    String? result = 'unset';
    await openDialog(tester, (String? r) => result = r);

    // Act
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    // Assert
    expect(result, isNull);
  });
}
