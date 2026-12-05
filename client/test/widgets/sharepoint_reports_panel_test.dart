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

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';
import 'package:shedbooks_client/services/api_client.dart';
import 'package:shedbooks_client/widgets/sharepoint_reports_panel.dart';
import 'package:shedbooks_client/widgets/sharepoint_upload_dialog.dart';

/// Serves GET /sharepoint/folder from [folders] (folder path -> files);
/// folders not in the map don't exist yet.
class _FakeApiClient implements ApiClient {
  final Map<String, List<Map<String, dynamic>>> folders;
  final int status;
  final List<String> requested = [];

  _FakeApiClient(this.folders, {this.status = 200});

  @override
  Future<http.Response> get(String path) async {
    final String folder = Uri.parse(path).queryParameters['path']!;
    requested.add(folder);
    if (status != 200) {
      return http.Response(jsonEncode({'error': 'SharePoint upload is not configured'}), status);
    }
    final files = folders[folder];
    return http.Response(
        jsonEncode({
          'exists': files != null,
          'webUrl': files == null ? null : 'https://sp/$folder',
          'files': files ?? [],
        }),
        200);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  const tNov = 'Treasurer/2026/Monthly Financial Reports/2026-11 November';
  const tOct = 'Treasurer/2026/Monthly Financial Reports/2026-10 October';
  const tNov2025 = 'Treasurer/2025/Monthly Financial Reports/2025-11 November';
  final novFiles = [
    {
      'name': "2026-11 Treasurer's Financial Report.pdf",
      'webUrl': 'https://sp/report',
      'size': 2 * 1024 * 1024,
      'lastModified': '2026-12-05T00:40:00Z',
    },
    {'name': 'Operating statement Nov.pdf', 'webUrl': 'https://sp/st', 'size': 51200},
  ];

  Future<(List<String>, GlobalKey<SharePointReportsPanelState>)> pump(
      WidgetTester tester, _FakeApiClient api) async {
    final opened = <String>[];
    final key = GlobalKey<SharePointReportsPanelState>();
    await tester.pumpWidget(Provider<ApiClient>.value(
      value: api,
      child: MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SharePointReportsPanel(
              key: key,
              latestYear: 2026,
              latestMonth: 11,
              onOpen: opened.add,
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    return (opened, key);
  }

  testWidgets('lists the report month\'s files and opens one', (tester) async {
    // Arrange
    final api = _FakeApiClient({tNov: novFiles});

    // Act
    final (opened, _) = await pump(tester, api);
    await tester.tap(find.text("2026-11 Treasurer's Financial Report.pdf"));

    // Assert
    expect(api.requested, [tNov]);
    expect(find.text('November 2026'), findsOneWidget);
    expect(find.text('2 files'), findsOneWidget);
    expect(find.text('Monthly report'), findsOneWidget);
    expect(find.text('Bank statement'), findsOneWidget);
    expect(find.text('5 Dec 2026 · 2.0 MB'), findsOneWidget);
    expect(opened, ['https://sp/report']);
  });

  testWidgets('navigates back a month and a year, but not past the report month',
      (tester) async {
    // Arrange
    final api = _FakeApiClient({tNov: novFiles, tNov2025: novFiles});
    await pump(tester, api);

    // Act — back one month (empty), then forward is allowed again, then back a year.
    await tester.tap(find.byTooltip('Previous month'));
    await tester.pumpAndSettle();
    final emptyShown = find.text('Nothing filed for October 2026 yet.').evaluate().isNotEmpty;
    await tester.tap(find.byTooltip('Next month'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Previous year'));
    await tester.pumpAndSettle();

    // Assert
    expect(emptyShown, isTrue);
    expect(find.text('November 2025'), findsOneWidget);
    expect(api.requested, [tNov, tOct, tNov2025]); // November 2026 came from cache
    await tester.tap(find.byTooltip('Next year'));
    await tester.pumpAndSettle();
    final IconButton next = tester.widget(find.widgetWithIcon(IconButton, Icons.chevron_right));
    expect(next.onPressed, isNull);
  });

  testWidgets('stays hidden when SharePoint upload is not configured', (tester) async {
    // Arrange
    final api = _FakeApiClient({}, status: 409);

    // Act
    await pump(tester, api);

    // Assert
    expect(find.text('Filed in SharePoint'), findsNothing);
  });

  testWidgets('after an upload, refreshes that month and marks the new files',
      (tester) async {
    // Arrange
    final api = _FakeApiClient({tNov: novFiles});
    final (_, key) = await pump(tester, api);

    // Act
    key.currentState!.showUpload(
      2026,
      11,
      const SharePointUploadOutcome(
        folder: tNov,
        folderWebUrl: 'https://sp/folder',
        files: [(name: "2026-11 Treasurer's Financial Report.pdf", description: 'Generated report')],
      ),
    );
    await tester.pumpAndSettle();

    // Assert
    expect(api.requested, [tNov, tNov]); // reloaded, not served from cache
    expect(find.textContaining('Uploaded 1 file at'), findsOneWidget);
    expect(find.text('New'), findsOneWidget);
  });
}
