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

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';
import 'package:shedbooks_client/services/api_client.dart';
import 'package:shedbooks_client/widgets/sharepoint_upload_dialog.dart';

/// Answers GET /sharepoint/folder and POST /sharepoint/upload, recording
/// what was sent.
class _FakeApiClient implements ApiClient {
  final http.Response folderResponse;
  final List<String> getPaths = [];
  Map<String, dynamic>? uploadBody;

  _FakeApiClient(this.folderResponse);

  @override
  Future<http.Response> get(String path) async {
    getPaths.add(path);
    return folderResponse;
  }

  @override
  Future<http.Response> post(String path, String body) async {
    uploadBody = jsonDecode(body) as Map<String, dynamic>;
    return http.Response(
        jsonEncode({'folderWebUrl': 'https://sp/folder', 'files': []}), 200);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  const tFolder = 'Treasurer/2026/Monthly Financial Reports/2026-10 October';
  final Uint8List tPdf = Uint8List.fromList(utf8.encode('%PDF-1.7'));

  Future<SharePointUploadOutcome?> pumpAndUpload(
    WidgetTester tester,
    _FakeApiClient api, {
    Future<void> Function()? beforeUpload,
  }) async {
    SharePointUploadOutcome? outcome;
    await tester.pumpWidget(Provider<ApiClient>.value(
      value: api,
      child: MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              outcome = await SharePointUploadDialog.show(
                context,
                initialFolder: tFolder,
                files: [
                  SharePointUploadCandidate(
                      defaultName: 'Report.pdf', description: 'Generated report', bytes: tPdf),
                  SharePointUploadCandidate(
                      defaultName: 'Statement.pdf', description: 'Bank statement', bytes: tPdf),
                ],
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    if (beforeUpload != null) await beforeUpload();
    return outcome;
  }

  testWidgets('checks the folder, flags a replaced file and uploads renamed files',
      (tester) async {
    // Arrange
    final api = _FakeApiClient(http.Response(
        jsonEncode({'exists': true, 'webUrl': 'https://sp/folder', 'fileNames': ['report.pdf']}),
        200));

    // Act
    await pumpAndUpload(tester, api, beforeUpload: () async {
      expect(find.text('Replaces the existing file with this name'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, 'Statement.pdf'), 'Oct Statement.pdf');
      await tester.pump();
      await tester.tap(find.text('Upload'));
      await tester.pumpAndSettle();
    });

    // Assert
    expect(api.getPaths.single, contains(Uri.encodeQueryComponent(tFolder)));
    expect(api.uploadBody!['folder'], tFolder);
    final names = (api.uploadBody!['files'] as List).map((f) => f['name']).toList();
    expect(names, ['Report.pdf', 'Oct Statement.pdf']);
    expect(find.byType(SharePointUploadDialog), findsNothing);
  });

  testWidgets('a changed folder must be re-checked before Upload is enabled',
      (tester) async {
    // Arrange
    final api = _FakeApiClient(http.Response(
        jsonEncode({'exists': false, 'webUrl': null, 'fileNames': []}), 200));

    // Act
    await pumpAndUpload(tester, api, beforeUpload: () async {
      expect(find.textContaining('will be created'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, tFolder), 'Treasurer/Other');
      await tester.pump();
    });

    // Assert
    final FilledButton upload =
        tester.widget(find.ancestor(of: find.text('Upload'), matching: find.byType(FilledButton)));
    expect(upload.onPressed, isNull);
    expect(find.textContaining('press Check folder'), findsOneWidget);
  });

  testWidgets('shows the not-configured message when the server returns 409',
      (tester) async {
    // Arrange
    final api = _FakeApiClient(http.Response(
        jsonEncode({'error': 'SharePoint upload is not configured'}), 409));

    // Act
    await pumpAndUpload(tester, api);

    // Assert
    expect(find.text('SharePoint upload is not configured'), findsOneWidget);
    expect(find.text('Close'), findsOneWidget);
    expect(find.text('Upload'), findsNothing);
  });
}
