import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shedbooks_client/widgets/pinned_footer_table.dart';

/// Hosts [table] in a 600×400 box, like a screen's Expanded table area.
Widget _host(Widget table, {double width = 600}) => MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: width, height: 400, child: table),
        ),
      ),
    );

PinnedFooterTable _table(int rowCount,
        {Widget? footer, double? minWidth, String? emptyMessage}) =>
    PinnedFooterTable(
      header: const SizedBox(height: 30, child: Text('Header')),
      itemCount: rowCount,
      itemBuilder: (_, int i) => SizedBox(height: 40, child: Text('Row $i')),
      emptyMessage: emptyMessage,
      minWidth: minWidth,
      footer: footer ?? const TableAddButton(label: 'Add row'),
    );

void main() {
  group('PinnedFooterTable', () {
    testWidgets('footer is pinned to the bottom even with few rows',
        (WidgetTester tester) async {
      // Arrange
      await tester.pumpWidget(_host(_table(2)));

      // Act
      final Rect footer = tester.getRect(find.byType(TableAddButton));

      // Assert
      expect(footer.bottom, 400);
      expect(tester.getRect(find.text('Header')).top, 0);
    });

    testWidgets('rows scroll while header and footer stay put',
        (WidgetTester tester) async {
      // Arrange
      await tester.pumpWidget(_host(_table(50)));

      // Act
      await tester.drag(find.text('Row 1'), const Offset(0, -300));
      await tester.pumpAndSettle();

      // Assert
      expect(find.text('Row 1').hitTestable(), findsNothing);
      expect(tester.getRect(find.text('Header')).top, 0);
      expect(tester.getRect(find.byType(TableAddButton)).bottom, 400);
    });

    testWidgets('table stretches to the full width available',
        (WidgetTester tester) async {
      // Arrange
      await tester.pumpWidget(_host(_table(3), width: 780));

      // Act
      final double rowWidth =
          tester.getSize(find.byType(ListView)).width;

      // Assert
      expect(rowWidth, 780);
    });

    testWidgets('narrower than minWidth scrolls horizontally',
        (WidgetTester tester) async {
      // Arrange
      await tester.pumpWidget(_host(_table(3, minWidth: 900)));

      // Act
      final double rowWidth = tester.getSize(find.byType(ListView)).width;

      // Assert
      expect(rowWidth, 900);
      expect(
          find.byWidgetPredicate((Widget w) =>
              w is SingleChildScrollView && w.scrollDirection == Axis.horizontal),
          findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('shows the empty message when there are no rows',
        (WidgetTester tester) async {
      // Arrange
      await tester.pumpWidget(
          _host(_table(0, emptyMessage: 'No rows yet.')));

      // Act
      final Finder message = find.text('No rows yet.');

      // Assert
      expect(message, findsOneWidget);
    });

    testWidgets('a footer taller than the space scrolls instead of overflowing',
        (WidgetTester tester) async {
      // Arrange
      await tester.pumpWidget(_host(_table(10,
          footer: const SizedBox(height: 1000, child: Text('Big form')))));

      // Act
      final Object? error = tester.takeException();

      // Assert
      expect(error, isNull);
      expect(find.text('Header'), findsOneWidget);
    });

    testWidgets('a disabled add button cannot be tapped',
        (WidgetTester tester) async {
      // Arrange
      await tester.pumpWidget(_host(_table(1)));

      // Act
      final TextButton button = tester.widget<TextButton>(find.byType(TextButton));

      // Assert
      expect(button.onPressed, isNull);
    });
  });
}
