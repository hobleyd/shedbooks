import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shedbooks_client/widgets/pinned_footer_table.dart';

/// Hosts [table] in a 400px-tall box, like a screen's Expanded table area.
Widget _host(Widget table) => MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: 600, height: 400, child: table),
        ),
      ),
    );

List<Widget> _rows(int count) => [
      for (int i = 0; i < count; i++)
        SizedBox(height: 40, child: Text('Row $i')),
    ];

void main() {
  group('PinnedFooterTable', () {
    testWidgets('footer stays visible at the bottom when rows overflow',
        (WidgetTester tester) async {
      // Arrange
      await tester.pumpWidget(_host(PinnedFooterTable(
        header: const SizedBox(height: 30, child: Text('Header')),
        rows: _rows(50),
        footer: const SizedBox(height: 30, child: Text('Add row')),
      )));

      // Act
      final Rect footer = tester.getRect(find.text('Add row'));
      final Rect header = tester.getRect(find.text('Header'));

      // Assert
      expect(header.top, 0);
      expect(footer.bottom, 400);
      expect(tester.takeException(), isNull);
    });

    testWidgets('rows scroll while header and footer stay put',
        (WidgetTester tester) async {
      // Arrange
      await tester.pumpWidget(_host(PinnedFooterTable(
        header: const SizedBox(height: 30, child: Text('Header')),
        rows: _rows(50),
        footer: const SizedBox(height: 30, child: Text('Add row')),
      )));

      // Act
      await tester.drag(find.text('Row 1'), const Offset(0, -300));
      await tester.pumpAndSettle();

      // Assert
      expect(find.text('Row 1').hitTestable(), findsNothing);
      expect(tester.getRect(find.text('Header')).top, 0);
      expect(tester.getRect(find.text('Add row')).bottom, 400);
    });

    testWidgets('footer sits directly under the last row when rows fit',
        (WidgetTester tester) async {
      // Arrange
      await tester.pumpWidget(_host(PinnedFooterTable(
        header: const SizedBox(height: 30, child: Text('Header')),
        rows: _rows(2),
        footer: const SizedBox(height: 30, child: Text('Add row')),
      )));

      // Act
      final double lastRowBottom =
          tester.getRect(find.ancestor(of: find.text('Row 1'), matching: find.byType(SizedBox)).first).bottom;
      final double footerTop =
          tester.getRect(find.ancestor(of: find.text('Add row'), matching: find.byType(SizedBox)).first).top;

      // Assert
      expect(footerTop, lastRowBottom);
    });

    testWidgets('a footer taller than the space scrolls instead of overflowing',
        (WidgetTester tester) async {
      // Arrange
      await tester.pumpWidget(_host(PinnedFooterTable(
        header: const SizedBox(height: 30, child: Text('Header')),
        rows: _rows(10),
        footer: const SizedBox(height: 1000, child: Text('Big form')),
      )));

      // Act
      final Object? error = tester.takeException();

      // Assert
      expect(error, isNull);
      expect(find.text('Header'), findsOneWidget);
    });
  });
}
