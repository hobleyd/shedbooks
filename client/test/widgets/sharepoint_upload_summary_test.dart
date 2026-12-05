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
import 'package:shedbooks_client/widgets/sharepoint_upload_dialog.dart';
import 'package:shedbooks_client/widgets/sharepoint_upload_summary.dart';

void main() {
  const tOutcome = SharePointUploadOutcome(
    folder: 'Treasurer/2026/Monthly Financial Reports/2026-11 November',
    folderWebUrl: 'https://sp/folder',
    files: [
      (name: "2026-11 Treasurer's Financial Report.pdf", description: 'Generated report'),
      (name: 'Operating Nov.pdf', description: 'Bank statement'),
      (name: 'Secondary Nov.pdf', description: 'Bank statement'),
    ],
  );

  Future<List<String>> pump(WidgetTester tester, SharePointUploadOutcome outcome) async {
    final opened = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SharePointUploadSummary(
          outcome: outcome,
          uploadedAt: DateTime(2026, 12, 5, 10, 42),
          onOpenFolder: opened.add,
        ),
      ),
    ));
    return opened;
  }

  testWidgets('describes what was filed, where and when', (tester) async {
    // Arrange & Act
    await pump(tester, tOutcome);

    // Assert
    expect(find.text('Filed in SharePoint'), findsOneWidget);
    expect(find.text('The monthly report and 2 bank statements'), findsOneWidget);
    expect(find.text('Uploaded 10:42 AM, Sat 5 Dec'), findsOneWidget);
    expect(find.text('2026-11 November'), findsOneWidget);
    expect(find.text("2026-11 Treasurer's Financial Report.pdf"), findsOneWidget);
    expect(find.text('Bank statement'), findsNWidgets(2));
  });

  testWidgets('Open folder hands back the SharePoint folder link', (tester) async {
    // Arrange
    final opened = await pump(tester, tOutcome);

    // Act
    await tester.tap(find.text('Open folder in SharePoint'));

    // Assert
    expect(opened, ['https://sp/folder']);
  });

  testWidgets('hides the button when SharePoint returned no folder link', (tester) async {
    // Arrange & Act
    await pump(
        tester,
        const SharePointUploadOutcome(
            folder: 'Treasurer', folderWebUrl: '', files: [(name: 'a.pdf', description: 'Bank statement')]));

    // Assert
    expect(find.text('Open folder in SharePoint'), findsNothing);
    expect(find.text('1 bank statement'), findsOneWidget);
  });
}
