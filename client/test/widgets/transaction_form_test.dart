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

import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shedbooks_client/models/bank_account_summary.dart';
import 'package:shedbooks_client/models/contact_entry.dart';
import 'package:shedbooks_client/models/general_ledger_entry.dart';
import 'package:shedbooks_client/models/payment_method.dart';
import 'package:shedbooks_client/models/transaction_entry.dart';
import 'package:shedbooks_client/services/api_client.dart';
import 'package:shedbooks_client/services/reference_data_cache.dart';
import 'package:shedbooks_client/widgets/transaction_form.dart';

/// [TransactionForm] reads the entity's GST rate history from
/// [ReferenceDataCache] (falling back to 10% when the cache holds no rates,
/// which it never does in these tests since nothing calls
/// `ensureGstRatesLoaded`/`refreshGstRates`) — every harness needs one as an
/// ancestor so `context.read<ReferenceDataCache>()` doesn't throw.
Widget _withGstRateCache(Widget child) => ChangeNotifierProvider<ReferenceDataCache>.value(
      value: ReferenceDataCache(ApiClient(baseUrl: '', getToken: () => null)),
      child: child,
    );

const _gl = GeneralLedgerEntry(
  id: 'gl1',
  label: 'Stationery',
  description: 'Stationery',
  gstApplicable: true,
  direction: GlDirection.moneyOut,
);

const _glOther = GeneralLedgerEntry(
  id: 'gl3',
  label: 'Postage',
  description: 'Postage',
  gstApplicable: true,
  direction: GlDirection.moneyOut,
);

const _glNoGst = GeneralLedgerEntry(
  id: 'gl2',
  label: 'Wages',
  description: 'Wages',
  gstApplicable: false,
  direction: GlDirection.moneyOut,
);

final _tx = TransactionEntry(
  id: 't1',
  contactId: 'c1',
  generalLedgerId: 'gl1',
  receiptNumber: 'P-26001',
  description: '',
  transactionType: 'debit',
  amount: 10000,
  gstAmount: 1000,
  totalAmount: 11000,
  transactionDate: '2026-04-01',
);

const _glIn = GeneralLedgerEntry(
  id: 'gl4',
  label: 'Membership Fees',
  description: 'Membership Fees',
  gstApplicable: true,
  direction: GlDirection.moneyIn,
);

const _contacts = [
  ContactEntry(id: 'c1', name: 'Acme', contactType: ContactType.company, gstRegistered: true),
  ContactEntry(id: 'c2', name: 'Bob', contactType: ContactType.person, gstRegistered: false),
];

const _bankCash = BankAccountSummary(
  id: 'cash1',
  accountName: 'Cash',
  bankName: 'Cash',
  bsb: '000000',
  accountNumber: '000000000',
  accountType: 'cash',
);
const _bankA = BankAccountSummary(
  id: 'bank1',
  accountName: 'Everyday Account',
  bankName: 'CBA',
  bsb: '062000',
  accountNumber: '12345678',
  accountType: 'transaction',
);
const _bankB = BankAccountSummary(
  id: 'bank2',
  accountName: 'Savings Account',
  bankName: 'CBA',
  bsb: '062000',
  accountNumber: '87654321',
  accountType: 'savings',
);
// Two non-cash accounts — deliberately ambiguous, so the form must not
// silently default to either one; the user has to pick.
const _multiBankAccounts = [_bankCash, _bankA, _bankB];

Widget _editHarness() => _withGstRateCache(MaterialApp(
      home: Scaffold(
        body: TransactionForm(
          contacts: _contacts,
          glEntries: const [_gl, _glOther, _glNoGst],
          nextMoneyOutReceipt: 'P-26002',
          initial: _tx,
          compact: true,
          isSaving: false,
          onSave: (_) {},
        ),
      ),
    ));

/// Mirrors the real "Add transaction" row: no [initial], so the form starts
/// with no GL account selected — matching the reported bug scenario.
Widget _addHarness() => _withGstRateCache(MaterialApp(
      home: Scaffold(
        body: TransactionForm(
          contacts: _contacts,
          glEntries: const [_gl, _glNoGst],
          nextMoneyOutReceipt: 'P-26002',
          initialDirection: GlDirection.moneyOut,
          compact: true,
          isSaving: false,
          onSave: (_) {},
        ),
      ),
    ));

/// Compact "Add transaction" harness with multiple bank accounts, so the
/// account dropdown has real choices instead of just Cash.
Widget _multiAccountHarness(
  GlDirection direction, {
  void Function(TransactionFormData)? onSave,
}) =>
    _withGstRateCache(MaterialApp(
      home: Scaffold(
        body: TransactionForm(
          contacts: _contacts,
          glEntries: const [_gl, _glNoGst, _glIn],
          bankAccounts: _multiBankAccounts,
          nextMoneyOutReceipt: 'P-26002',
          initialDirection: direction,
          compact: true,
          isSaving: false,
          onSave: onSave ?? (_) {},
        ),
      ),
    ));

Finder _fieldLabeled(String label) => find.ancestor(
      of: find.text(label),
      matching: find.byType(TextFormField),
    );

Future<void> _selectGlAccount(WidgetTester tester, String description) async {
  await tester.tap(find.byType(DropdownButton<GeneralLedgerEntry>));
  await tester.pumpAndSettle();
  await tester.tap(find.text(description).last);
  await tester.pumpAndSettle();
}

Future<void> _selectAccount(WidgetTester tester, String accountName) async {
  await tester.tap(find.byType(DropdownButton<String>));
  await tester.pumpAndSettle();
  await tester.tap(find.text(accountName).last);
  await tester.pumpAndSettle();
}

Future<void> _selectContact(WidgetTester tester, String name) async {
  await tester.enterText(_fieldLabeled('Contact'), name);
  await tester.pumpAndSettle();
  await tester.tap(find.text(name).last);
  await tester.pumpAndSettle();
}

/// Compact edit harness for [_tx] with optional further split lines, capturing
/// what the form passes to its save handler.
Widget _splitHarness({
  List<TransactionEntry> splitLines = const [],
  void Function(TransactionFormData)? onSave,
}) =>
    _withGstRateCache(MaterialApp(
      home: Scaffold(
        body: TransactionForm(
          contacts: _contacts,
          glEntries: const [_gl, _glOther, _glNoGst],
          bankAccounts: const [_bankCash, _bankA],
          nextMoneyOutReceipt: 'P-26002',
          initial: _tx,
          initialSplitLines: splitLines,
          compact: true,
          isSaving: false,
          onSave: onSave ?? (_) {},
        ),
      ),
    ));

const _bpayContact = ContactEntry(
  id: 'c3',
  name: 'Energy Co',
  contactType: ContactType.company,
  gstRegistered: true,
  isBpay: true,
  bpayBillerCode: '7334',
  bpayReference: '8923037123',
);

/// Compact edit harness for [initial] (default [_tx]) with one real bank
/// account, so the payment is non-cash Money-Out and the payment method
/// selector shows.
Widget _paymentMethodHarness({
  TransactionEntry? initial,
  void Function(TransactionFormData)? onSave,
}) =>
    _withGstRateCache(MaterialApp(
      home: Scaffold(
        body: TransactionForm(
          contacts: const [..._contacts, _bpayContact],
          glEntries: const [_gl, _glOther, _glNoGst],
          bankAccounts: const [_bankCash, _bankA],
          nextMoneyOutReceipt: 'P-26002',
          initial: initial ?? _tx,
          compact: true,
          isSaving: false,
          onSave: onSave ?? (_) {},
        ),
      ),
    ));

Finder _paymentMethodShowing(String label) => find.descendant(
      of: find.byKey(const ValueKey('payment-method-dropdown')),
      matching: find.text(label),
    );

void main() {
  group('Split across GL codes', () {
    final TransactionEntry secondLine = TransactionEntry(
      id: 't2',
      contactId: 'c1',
      generalLedgerId: 'gl2',
      receiptNumber: 'P-26001',
      description: 'Labour',
      transactionType: 'debit',
      amount: 5000,
      gstAmount: 0,
      totalAmount: 5000,
      transactionDate: '2026-04-01',
      splitGroupId: 'g1',
      splitLineNo: 2,
    );

    testWidgets('an ordinary Money-Out transaction saves with no extra lines',
        (tester) async {
      // Arrange
      TransactionFormData? saved;
      await tester.pumpWidget(_splitHarness(onSave: (d) => saved = d));
      await tester.pumpAndSettle();

      // Act
      await tester.tap(find.text('Save'));
      await tester.pump();

      // Assert
      expect(find.text('Split across GL codes'), findsOneWidget);
      expect(find.byKey(const ValueKey('split-payment-total')), findsNothing);
      expect(saved, isNotNull);
      expect(saved!.isSplit, isFalse);
      expect(saved!.lines.length, 1);
    });

    testWidgets('loads the other lines of a split and saves every line',
        (tester) async {
      // Arrange
      TransactionFormData? saved;
      await tester.pumpWidget(
          _splitHarness(splitLines: [secondLine], onSave: (d) => saved = d));
      await tester.pumpAndSettle();

      // Act
      await tester.tap(find.text('Save'));
      await tester.pump();

      // Assert
      expect(find.text('Payment total \$160.00  (incl. GST \$10.00)'), findsOneWidget);
      expect(saved!.isSplit, isTrue);
      expect(saved!.lines.map((l) => l.gl.id), ['gl1', 'gl2']);
      expect(saved!.lines.map((l) => l.amountCents), [10000, 5000]);
      expect(saved!.lines.map((l) => l.gstCents), [1000, 0]);
      expect(saved!.extraLines.single.description, 'Labour');
      expect(saved!.extraLines.single.toJson(), {
        'generalLedgerId': 'gl2',
        'amount': 5000,
        'gstAmount': 0,
        'description': 'Labour',
      });
    });

    testWidgets('adding a line without a GL account blocks the save',
        (tester) async {
      // Arrange
      TransactionFormData? saved;
      await tester.pumpWidget(_splitHarness(onSave: (d) => saved = d));
      await tester.pumpAndSettle();

      // Act
      await tester.tap(find.text('Split across GL codes'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pump();

      // Assert
      expect(find.text('Add GL line'), findsOneWidget);
      expect(saved, isNull);
      expect(
        find.text('GL line 2: please select a general ledger account'),
        findsOneWidget,
      );
    });

    testWidgets(
        'a new line is taken out of the first line, leaving the payment total unchanged',
        (tester) async {
      // Arrange — the transaction starts as a single $110.00 line.
      TransactionFormData? saved;
      await tester.pumpWidget(_splitHarness(onSave: (d) => saved = d));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Split across GL codes'));
      await tester.pumpAndSettle();

      // Act — second line: GST-applicable Postage, $22.00 inc GST.
      await tester.tap(find.byType(DropdownButton<GeneralLedgerEntry>).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Postage').last);
      await tester.pumpAndSettle();
      await tester.enterText(_fieldLabeled('Total').last, '22.00');
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pump();

      // Assert — first line drops to $88.00; the payment is still $110.00.
      expect(find.text('Payment total \$110.00  (incl. GST \$10.00)'), findsOneWidget);
      expect(
        tester.widget<TextFormField>(_fieldLabeled('Remaining')).controller!.text,
        '88.00',
      );
      expect(saved!.lines.map((l) => l.gl.id), ['gl1', 'gl3']);
      expect(saved!.lines.map((l) => l.amountCents), [8000, 2000]);
      expect(saved!.lines.map((l) => l.gstCents), [800, 200]);
    });

    testWidgets('editing the first line while split redefines the payment total',
        (tester) async {
      // Arrange — $110.00 + $50.00 split.
      await tester.pumpWidget(_splitHarness(splitLines: [secondLine]));
      await tester.pumpAndSettle();

      // Act — retype the first line, then grow the second line by $10.00.
      await tester.enterText(_fieldLabeled('Remaining'), '220.00');
      await tester.pump();
      await tester.enterText(_fieldLabeled('Total').last, '60.00');
      await tester.pump();

      // Assert — payment became $270.00 and stays there; first line gives up $10.00.
      expect(find.text('Payment total \$270.00  (incl. GST \$19.09)'), findsOneWidget);
      expect(
        tester.widget<TextFormField>(_fieldLabeled('Remaining')).controller!.text,
        '210.00',
      );
    });

    testWidgets('blocks the save when the split lines use up the whole payment',
        (tester) async {
      // Arrange — $110.00 + $50.00 split.
      TransactionFormData? saved;
      await tester.pumpWidget(
          _splitHarness(splitLines: [secondLine], onSave: (d) => saved = d));
      await tester.pumpAndSettle();

      // Act — the second line claims the whole $160.00.
      await tester.enterText(_fieldLabeled('Total').last, '160.00');
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pump();

      // Assert
      expect(saved, isNull);
      expect(find.textContaining('nothing is left on GL line 1'), findsOneWidget);
    });

    testWidgets('removing the extra line turns the split back into one line',
        (tester) async {
      // Arrange
      TransactionFormData? saved;
      await tester.pumpWidget(
          _splitHarness(splitLines: [secondLine], onSave: (d) => saved = d));
      await tester.pumpAndSettle();

      // Act
      await tester.tap(find.byTooltip('Remove this GL line'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pump();

      // Assert — the removed line's $50.00 goes back onto the first line.
      expect(saved!.isSplit, isFalse);
      expect(saved!.lines.single.gl.id, 'gl1');
      expect(saved!.amountCents + saved!.gstCents, 16000);
    });

    testWidgets(
        'once split, every GL field is numbered and the form explains there '
        'is no overall code', (tester) async {
      // Arrange
      await tester.pumpWidget(_splitHarness(onSave: (_) {}));
      await tester.pumpAndSettle();
      expect(find.text('GL line 1'), findsNothing);
      expect(find.byKey(const ValueKey('split-explanation')), findsNothing);

      // Act
      await tester.tap(find.text('Split across GL codes'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add GL line'));
      await tester.pumpAndSettle();

      // Assert
      expect(find.text('GL line 1'), findsOneWidget);
      expect(find.text('GL line 2'), findsOneWidget);
      expect(find.text('GL line 3'), findsOneWidget);
      expect(find.byKey(const ValueKey('split-explanation')), findsOneWidget);
    });

    testWidgets('removing the last extra line restores the plain GL label',
        (tester) async {
      // Arrange
      await tester.pumpWidget(
          _splitHarness(splitLines: [secondLine], onSave: (_) {}));
      await tester.pumpAndSettle();
      expect(find.text('GL line 1'), findsOneWidget);

      // Act
      await tester.tap(find.byTooltip('Remove this GL line'));
      await tester.pumpAndSettle();

      // Assert
      expect(find.text('GL line 1'), findsNothing);
      expect(find.byKey(const ValueKey('split-explanation')), findsNothing);
    });

    testWidgets('Money-In offers no split option', (tester) async {
      // Arrange / Act
      await tester.pumpWidget(_multiAccountHarness(GlDirection.moneyIn));
      await tester.pumpAndSettle();

      // Assert
      expect(find.text('Split across GL codes'), findsNothing);
    });
  });

  testWidgets('editing GST after Total was set recalculates Amount ex GST',
      (tester) async {
    await tester.pumpWidget(_editHarness());
    await tester.pumpAndSettle();

    // Sanity: initial state loaded from the transaction (Total anchor by default).
    expect(find.widgetWithText(TextFormField, '110.00'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, '100.00'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, '10.00'), findsOneWidget);

    // Re-enter Total (to a new value) to set the anchor to "total".
    await tester.enterText(_fieldLabeled('Total'), '121.00');
    await tester.pump();

    // Now edit GST directly — Amount ex GST should move, Total should stay put.
    await tester.enterText(_fieldLabeled('GST'), '5.00');
    await tester.pump();

    expect(find.widgetWithText(TextFormField, '121.00'), findsOneWidget); // Total unchanged
    expect(find.widgetWithText(TextFormField, '116.00'), findsOneWidget); // Amount = 121 - 5
  });

  testWidgets('editing GST after Amount ex GST was set recalculates Total',
      (tester) async {
    await tester.pumpWidget(_editHarness());
    await tester.pumpAndSettle();

    // Edit Amount ex GST directly (to a new value) to set the anchor to "amount".
    await tester.enterText(_fieldLabeled('Amt ex GST'), '120.00');
    await tester.pump();

    // Now edit GST directly — Total should move, Amount ex GST should stay put.
    await tester.enterText(_fieldLabeled('GST'), '5.00');
    await tester.pump();

    expect(find.widgetWithText(TextFormField, '120.00'), findsOneWidget); // Amount unchanged
    expect(find.widgetWithText(TextFormField, '125.00'), findsOneWidget); // Total = 120 + 5
  });

  testWidgets('GST field is editable when the GL account is GST-applicable',
      (tester) async {
    await tester.pumpWidget(_editHarness());
    await tester.pumpAndSettle();

    final gstField = tester.widget<TextFormField>(_fieldLabeled('GST'));
    expect(gstField.enabled, isTrue);
  });

  group('GST-exempt GL account', () {
    testWidgets('GST field stays editable (for manual override) but is pinned to 0.00 by default',
        (tester) async {
      await tester.pumpWidget(_editHarness());
      await tester.pumpAndSettle();

      await _selectGlAccount(tester, 'Wages');

      final gstField = tester.widget<TextFormField>(_fieldLabeled('GST'));
      expect(gstField.enabled, isTrue);
      expect(find.widgetWithText(TextFormField, '0.00'), findsOneWidget);
    });

    testWidgets('GST-exempt account still lets GST be manually overridden away from 0.00',
        (tester) async {
      await tester.pumpWidget(_editHarness());
      await tester.pumpAndSettle();

      await _selectGlAccount(tester, 'Wages');
      expect(find.widgetWithText(TextFormField, '0.00'), findsOneWidget);

      // Manual override — despite the GL account being GST-exempt, the user
      // can still type a GST amount and Total recalculates from it.
      await tester.enterText(_fieldLabeled('Total'), '110.00');
      await tester.pump();
      await tester.enterText(_fieldLabeled('GST'), '10.00');
      await tester.pump();

      expect(find.widgetWithText(TextFormField, '110.00'), findsOneWidget); // Total unchanged
      expect(find.widgetWithText(TextFormField, '100.00'), findsOneWidget); // Amount = 110 - 10
    });

    testWidgets('switching from a GST-applicable account folds Total into Amount ex GST',
        (tester) async {
      await tester.pumpWidget(_editHarness());
      await tester.pumpAndSettle();

      // Starts as the GST-applicable initial transaction: Total 110.00, Amount 100.00, GST 10.00.
      await _selectGlAccount(tester, 'Wages');

      expect(find.widgetWithText(TextFormField, '110.00'), findsNWidgets(2)); // Total & Amount
      expect(find.widgetWithText(TextFormField, '0.00'), findsOneWidget); // GST collapsed
    });
  });

  group('Add transaction (no GL account selected yet)', () {
    testWidgets('GST field is editable from the start, like Amount and Total', (tester) async {
      await tester.pumpWidget(_addHarness());
      await tester.pumpAndSettle();

      final gstField = tester.widget<TextFormField>(_fieldLabeled('GST'));
      expect(gstField.enabled, isTrue);
    });

    testWidgets(
        'selecting a GST-applicable account enables GST, and entering Total then editing '
        'GST recalculates Amount ex GST', (tester) async {
      await tester.pumpWidget(_addHarness());
      await tester.pumpAndSettle();

      await _selectGlAccount(tester, 'Stationery');
      await _selectContact(tester, 'Acme');
      expect(tester.widget<TextFormField>(_fieldLabeled('GST')).enabled, isTrue);

      await tester.enterText(_fieldLabeled('Total'), '110.00');
      await tester.pump();
      expect(find.widgetWithText(TextFormField, '100.00'), findsOneWidget); // Amount
      expect(find.widgetWithText(TextFormField, '10.00'), findsOneWidget); // GST

      await tester.enterText(_fieldLabeled('GST'), '5.00');
      await tester.pump();

      expect(find.widgetWithText(TextFormField, '110.00'), findsOneWidget); // Total unchanged
      expect(find.widgetWithText(TextFormField, '105.00'), findsOneWidget); // Amount = 110 - 5
    });

    testWidgets(
        'entering Amount ex GST then editing GST recalculates Total, leaving Amount unchanged',
        (tester) async {
      await tester.pumpWidget(_addHarness());
      await tester.pumpAndSettle();

      await _selectGlAccount(tester, 'Stationery');
      await _selectContact(tester, 'Acme');
      await tester.enterText(_fieldLabeled('Amt ex GST'), '100.00');
      await tester.pump();
      expect(find.widgetWithText(TextFormField, '10.00'), findsOneWidget); // GST
      expect(find.widgetWithText(TextFormField, '110.00'), findsOneWidget); // Total

      await tester.enterText(_fieldLabeled('GST'), '20.00');
      await tester.pump();

      expect(find.widgetWithText(TextFormField, '100.00'), findsOneWidget); // Amount unchanged
      expect(find.widgetWithText(TextFormField, '120.00'), findsOneWidget); // Total = 100 + 20
    });
  });

  group('Money-Out GST gated by contact GST-registration', () {
    testWidgets(
        'GST stays pinned to 0.00 after selecting a GST-applicable account until a contact is chosen',
        (tester) async {
      await tester.pumpWidget(_addHarness());
      await tester.pumpAndSettle();

      await _selectGlAccount(tester, 'Stationery');
      // Still editable (for manual override) even though not yet auto-applicable.
      expect(tester.widget<TextFormField>(_fieldLabeled('GST')).enabled, isTrue);

      await tester.enterText(_fieldLabeled('Total'), '110.00');
      await tester.pump();

      expect(find.widgetWithText(TextFormField, '110.00'), findsNWidgets(2)); // Total & Amount
      expect(find.widgetWithText(TextFormField, '0.00'), findsOneWidget); // GST
    });

    testWidgets('selecting a non-GST-registered contact keeps GST pinned to 0.00 by default',
        (tester) async {
      await tester.pumpWidget(_addHarness());
      await tester.pumpAndSettle();

      await _selectGlAccount(tester, 'Stationery');
      await _selectContact(tester, 'Bob');

      final gstField = tester.widget<TextFormField>(_fieldLabeled('GST'));
      expect(gstField.enabled, isTrue);

      await tester.enterText(_fieldLabeled('Total'), '110.00');
      await tester.pump();

      expect(find.widgetWithText(TextFormField, '110.00'), findsNWidgets(2)); // Total & Amount
      expect(find.widgetWithText(TextFormField, '0.00'), findsOneWidget); // GST
    });

    testWidgets('selecting a GST-registered contact enables GST', (tester) async {
      await tester.pumpWidget(_addHarness());
      await tester.pumpAndSettle();

      await _selectGlAccount(tester, 'Stationery');
      await _selectContact(tester, 'Acme');

      expect(tester.widget<TextFormField>(_fieldLabeled('GST')).enabled, isTrue);
    });

    testWidgets(
        'switching from a GST-registered to a non-GST-registered contact folds Total into '
        'Amount ex GST and zeroes GST', (tester) async {
      await tester.pumpWidget(_addHarness());
      await tester.pumpAndSettle();

      await _selectGlAccount(tester, 'Stationery');
      await _selectContact(tester, 'Acme');
      await tester.enterText(_fieldLabeled('Total'), '110.00');
      await tester.pump();
      expect(find.widgetWithText(TextFormField, '100.00'), findsOneWidget); // Amount
      expect(find.widgetWithText(TextFormField, '10.00'), findsOneWidget); // GST

      await _selectContact(tester, 'Bob');

      expect(tester.widget<TextFormField>(_fieldLabeled('GST')).enabled, isTrue);
      expect(find.widgetWithText(TextFormField, '110.00'), findsNWidgets(2)); // Total & Amount
      expect(find.widgetWithText(TextFormField, '0.00'), findsOneWidget); // GST
    });

    testWidgets('Money-In GST is unaffected by contact GST-registration status', (tester) async {
      await tester.pumpWidget(_multiAccountHarness(GlDirection.moneyIn));
      await tester.pumpAndSettle();

      await _selectGlAccount(tester, 'Membership Fees');
      await _selectContact(tester, 'Bob');

      expect(tester.widget<TextFormField>(_fieldLabeled('GST')).enabled, isTrue);
    });
  });

  group('Money-Out GST is worked out whatever order the form is filled in', () {
    String fieldText(WidgetTester tester, String label) => tester
        .widget<TextFormField>(_fieldLabeled(label))
        .controller!
        .text;

    Future<void> enter(WidgetTester tester, String label, String value) async {
      await tester.enterText(_fieldLabeled(label), value);
      await tester.pump();
    }

    final Map<String, Future<void> Function(WidgetTester)> steps = {
      'contact': (tester) => _selectContact(tester, 'Acme'),
      'GL': (tester) => _selectGlAccount(tester, 'Stationery'),
      'Total': (tester) => enter(tester, 'Total', '110.00'),
    };
    for (final List<String> order in const [
      ['contact', 'GL', 'Total'],
      ['contact', 'Total', 'GL'],
      ['GL', 'contact', 'Total'],
      ['GL', 'Total', 'contact'],
      ['Total', 'contact', 'GL'],
      ['Total', 'GL', 'contact'],
    ]) {
      testWidgets(order.join(' then '), (tester) async {
        // Arrange
        await tester.pumpWidget(_addHarness());
        await tester.pumpAndSettle();

        // Act
        for (final String step in order) {
          await steps[step]!(tester);
        }

        // Assert
        expect(fieldText(tester, 'Total'), '110.00');
        expect(fieldText(tester, 'Amt ex GST'), '100.00');
        expect(fieldText(tester, 'GST'), '10.00');
      });
    }

    testWidgets('Amt ex GST entered before the GL account is kept',
        (tester) async {
      await tester.pumpWidget(_addHarness());
      await tester.pumpAndSettle();
      await _selectContact(tester, 'Acme');
      await enter(tester, 'Amt ex GST', '100.00');

      await _selectGlAccount(tester, 'Stationery');

      expect(fieldText(tester, 'Amt ex GST'), '100.00');
      expect(fieldText(tester, 'GST'), '10.00');
      expect(fieldText(tester, 'Total'), '110.00');
    });

    testWidgets('switching from an exempt to a GST-applicable account adds GST',
        (tester) async {
      await tester.pumpWidget(_editHarness());
      await tester.pumpAndSettle();
      await _selectGlAccount(tester, 'Wages');
      expect(fieldText(tester, 'GST'), '0.00');

      await _selectGlAccount(tester, 'Postage');

      expect(fieldText(tester, 'GST'), '10.00');
      expect(fieldText(tester, 'Total'), '110.00');
    });

    testWidgets('switching between GST-applicable accounts keeps manual GST',
        (tester) async {
      await tester.pumpWidget(_editHarness());
      await tester.pumpAndSettle();
      await enter(tester, 'GST', '5.00');

      await _selectGlAccount(tester, 'Postage');

      expect(fieldText(tester, 'GST'), '5.00');
      expect(fieldText(tester, 'Amt ex GST'), '105.00');
    });

    Widget contactHarness({required bool registered, TransactionEntry? initial}) =>
        _withGstRateCache(MaterialApp(
          home: Scaffold(
            body: TransactionForm(
              contacts: [
                ContactEntry(
                    id: 'c1',
                    name: 'Acme',
                    contactType: ContactType.company,
                    gstRegistered: registered),
              ],
              glEntries: const [_gl],
              nextMoneyOutReceipt: 'P-26002',
              initial: initial,
              initialDirection: GlDirection.moneyOut,
              compact: true,
              isSaving: false,
              onSave: (_) {},
            ),
          ),
        ));

    testWidgets('marking the contact GST-registered while the form is open adds GST',
        (tester) async {
      await tester.pumpWidget(contactHarness(registered: false));
      await tester.pumpAndSettle();
      await _selectContact(tester, 'Acme');
      await _selectGlAccount(tester, 'Stationery');
      await enter(tester, 'Total', '220.00');
      expect(fieldText(tester, 'GST'), '0.00');

      await tester.pumpWidget(contactHarness(registered: true));
      await tester.pumpAndSettle();

      expect(fieldText(tester, 'GST'), '20.00');
      expect(fieldText(tester, 'Amt ex GST'), '200.00');
    });

    testWidgets('a contacts refresh without a GST change keeps manual GST',
        (tester) async {
      await tester.pumpWidget(contactHarness(registered: true, initial: _tx));
      await tester.pumpAndSettle();
      await enter(tester, 'GST', '5.00');

      await tester.pumpWidget(contactHarness(registered: true, initial: _tx));
      await tester.pumpAndSettle();

      expect(fieldText(tester, 'GST'), '5.00');
    });
  });

  group('Reimbursement', () {
    final Finder checkbox = find.byKey(const ValueKey('reimbursement-checkbox'));
    String fieldText(WidgetTester tester, String label) => tester
        .widget<TextFormField>(_fieldLabeled(label))
        .controller!
        .text;
    bool ticked(WidgetTester tester) => tester.widget<Checkbox>(checkbox).value!;

    Future<void> tick(WidgetTester tester) async {
      await tester.tap(checkbox);
      await tester.pumpAndSettle();
    }

    // Bob is not GST registered.
    Future<void> addPayment(WidgetTester tester, String account) async {
      await tester.pumpWidget(_addHarness());
      await tester.pumpAndSettle();
      await _selectContact(tester, 'Bob');
      await _selectGlAccount(tester, account);
    }

    Widget editHarness({required int gstCents, List<TransactionEntry> splitLines = const []}) =>
        _withGstRateCache(MaterialApp(
          home: Scaffold(
            body: TransactionForm(
              contacts: _contacts,
              glEntries: const [_gl, _glOther, _glNoGst],
              nextMoneyOutReceipt: 'P-26002',
              initial: TransactionEntry(
                id: 't1',
                contactId: 'c2',
                generalLedgerId: 'gl1',
                receiptNumber: 'P-26001',
                description: '',
                transactionType: 'debit',
                amount: 11000 - gstCents,
                gstAmount: gstCents,
                totalAmount: 11000,
                transactionDate: '2026-04-01',
              ),
              initialSplitLines: splitLines,
              compact: true,
              isSaving: false,
              onSave: (_) {},
            ),
          ),
        ));

    testWidgets('ticked before the Total: GST is worked out for an unregistered contact',
        (tester) async {
      await addPayment(tester, 'Stationery');
      expect(ticked(tester), isFalse);

      await tick(tester);
      await tester.enterText(_fieldLabeled('Total'), '110.00');
      await tester.pump();

      expect(fieldText(tester, 'GST'), '10.00');
      expect(fieldText(tester, 'Amt ex GST'), '100.00');
    });

    testWidgets('ticking after the Total adds GST and unticking removes it',
        (tester) async {
      await addPayment(tester, 'Stationery');
      await tester.enterText(_fieldLabeled('Total'), '110.00');
      await tester.pump();
      expect(fieldText(tester, 'GST'), '0.00');

      await tick(tester);
      expect(fieldText(tester, 'GST'), '10.00');

      await tick(tester);
      expect(fieldText(tester, 'GST'), '0.00');
      expect(fieldText(tester, 'Amt ex GST'), '110.00');
    });

    testWidgets('a GST-exempt account still gives no GST', (tester) async {
      await addPayment(tester, 'Wages');
      await tick(tester);

      await tester.enterText(_fieldLabeled('Total'), '110.00');
      await tester.pump();

      expect(fieldText(tester, 'GST'), '0.00');
    });

    testWidgets('editing a saved payment with GST to an unregistered contact '
        'opens ticked and keeps calculating', (tester) async {
      await tester.pumpWidget(editHarness(gstCents: 500));
      await tester.pumpAndSettle();
      expect(ticked(tester), isTrue);
      expect(fieldText(tester, 'GST'), '5.00', reason: 'saved GST is untouched');

      await tester.enterText(_fieldLabeled('Total'), '220.00');
      await tester.pump();

      expect(fieldText(tester, 'GST'), '20.00');
    });

    testWidgets('editing a saved payment without GST opens unticked',
        (tester) async {
      await tester.pumpWidget(editHarness(gstCents: 0));
      await tester.pumpAndSettle();

      expect(ticked(tester), isFalse);
    });

    testWidgets('applies to every line of a split', (tester) async {
      await tester.pumpWidget(editHarness(gstCents: 0, splitLines: [
        TransactionEntry(
          id: 't2',
          contactId: 'c2',
          generalLedgerId: 'gl3',
          receiptNumber: 'P-26001',
          description: '',
          transactionType: 'debit',
          amount: 5500,
          gstAmount: 0,
          totalAmount: 5500,
          transactionDate: '2026-04-01',
          splitGroupId: 'g1',
          splitLineNo: 2,
        ),
      ]));
      await tester.pumpAndSettle();

      await tick(tester);

      expect(find.textContaining('Payment total \$165.00  (incl. GST \$15.00)'),
          findsOneWidget);
    });

    testWidgets('is not offered on Money-In', (tester) async {
      await tester.pumpWidget(_multiAccountHarness(GlDirection.moneyIn));
      await tester.pumpAndSettle();

      expect(checkbox, findsNothing);
    });
  });

  group('Account dropdown (replaces the Cash checkbox)', () {
    testWidgets('Money-In: selecting Cash shows the receipt number field',
        (tester) async {
      await tester.pumpWidget(_multiAccountHarness(GlDirection.moneyIn));
      await tester.pumpAndSettle();

      expect(_fieldLabeled('Receipt No.'), findsNothing);

      await _selectAccount(tester, 'Cash');

      expect(_fieldLabeled('Receipt No.'), findsOneWidget);
    });

    testWidgets(
        'Money-In: selecting a bank account hides the receipt field and '
        'submits receiptNumber "Bank Transfer"', (tester) async {
      TransactionFormData? captured;
      await tester.pumpWidget(
        _multiAccountHarness(GlDirection.moneyIn, onSave: (d) => captured = d),
      );
      await tester.pumpAndSettle();

      await _selectAccount(tester, 'Everyday Account');
      expect(_fieldLabeled('Receipt No.'), findsNothing);

      await _selectGlAccount(tester, 'Membership Fees');
      await tester.enterText(_fieldLabeled('Contact'), 'Acme');
      await tester.enterText(_fieldLabeled('Total'), '110.00');
      await tester.pump();

      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      expect(captured, isNotNull);
      expect(captured!.receiptNumber, 'Bank Transfer');
      expect(captured!.isCash, isFalse);
      expect(captured!.bankAccountId, 'bank1');
    });

    testWidgets(
        'Money-Out: receipt number text survives switching between accounts',
        (tester) async {
      await tester.pumpWidget(_multiAccountHarness(GlDirection.moneyOut));
      await tester.pumpAndSettle();

      await _selectAccount(tester, 'Cash');
      expect(_fieldLabeled('Receipt No.'), findsOneWidget);
      await tester.enterText(_fieldLabeled('Receipt No.'), 'CASH-999');
      await tester.pump();

      // Switching to a bank account swaps to the auto-generated receipt
      // field — it must still hold its own untouched value.
      await _selectAccount(tester, 'Everyday Account');
      expect(find.widgetWithText(TextFormField, 'P-26002'), findsOneWidget);

      // Switching back to Cash must NOT have cleared what was typed earlier.
      await _selectAccount(tester, 'Cash');
      expect(find.widgetWithText(TextFormField, 'CASH-999'), findsOneWidget);
    });

    testWidgets(
        'editing a transaction whose bankAccountId is not in the current '
        'account list does not crash', (tester) async {
      final txStaleAccount = TransactionEntry(
        id: 't9',
        contactId: 'c1',
        generalLedgerId: 'gl1',
        receiptNumber: 'REC-777',
        description: '',
        transactionType: 'debit',
        amount: 5000,
        gstAmount: 500,
        totalAmount: 5500,
        transactionDate: '2026-04-01',
        bankAccountId: 'deleted-account-id',
      );

      await tester.pumpWidget(_withGstRateCache(MaterialApp(
        home: Scaffold(
          body: TransactionForm(
            contacts: _contacts,
            glEntries: const [_gl, _glOther, _glNoGst],
            bankAccounts: _multiBankAccounts,
            nextMoneyOutReceipt: 'P-26002',
            initial: txStaleAccount,
            compact: true,
            isSaving: false,
            onSave: (_) {},
          ),
        ),
      )));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });
  });

  group('Editing keeps what was saved', () {
    Future<TransactionFormData> editAndSave(
      WidgetTester tester, {
      required String receipt,
      bool moneyIn = false,
      bool isCash = false,
      String? accountId,
      List<BankAccountSummary> accounts = _multiBankAccounts,
      Future<void> Function()? edit,
    }) async {
      TransactionFormData? saved;
      await tester.pumpWidget(_withGstRateCache(MaterialApp(
        home: Scaffold(
          body: TransactionForm(
            contacts: _contacts,
            glEntries: const [_gl, _glIn],
            bankAccounts: accounts,
            nextMoneyOutReceipt: 'P-26002',
            initial: TransactionEntry(
              id: 't1',
              contactId: 'c1',
              generalLedgerId: moneyIn ? 'gl4' : 'gl1',
              receiptNumber: receipt,
              description: '',
              transactionType: moneyIn ? 'credit' : 'debit',
              amount: 5000,
              gstAmount: 500,
              totalAmount: 5500,
              transactionDate: '2026-04-01',
              isCash: isCash,
              bankAccountId: accountId,
            ),
            compact: true,
            isSaving: false,
            onSave: (d) => saved = d,
          ),
        ),
      )));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextFormField, receipt), findsOneWidget);
      await edit?.call();
      tester.state<TransactionFormState>(find.byType(TransactionForm)).submit();
      await tester.pump();
      return saved!;
    }

    testWidgets('a payment with no account recorded saves without picking one',
        (tester) async {
      final TransactionFormData saved = await editAndSave(tester, receipt: 'CFM-1');

      expect(find.text('Not recorded'), findsOneWidget);
      expect(saved.bankAccountId, isNull);
      expect(saved.receiptNumber, 'CFM-1');
      expect(saved.isCash, isFalse);
    });

    testWidgets('a cash payment stays cash when no Cash account is listed',
        (tester) async {
      final TransactionFormData saved = await editAndSave(tester,
          receipt: 'CASH-1', isCash: true, accounts: const [_bankA, _bankB]);

      expect(saved.receiptNumber, 'CASH-1');
      expect(saved.isCash, isTrue);
    });

    testWidgets('a Cash account payment shows its receipt even if not flagged cash',
        (tester) async {
      final TransactionFormData saved =
          await editAndSave(tester, receipt: 'CASH-2', accountId: 'cash1');

      expect(saved.receiptNumber, 'CASH-2');
    });

    testWidgets('Money In keeps its invoice number', (tester) async {
      final TransactionFormData saved = await editAndSave(tester,
          receipt: 'WMS-26-001', moneyIn: true, accountId: 'bank1');

      expect(saved.receiptNumber, 'WMS-26-001');
      expect(saved.bankAccountId, 'bank1');
    });

    testWidgets('Money In moved to Cash asks for a real receipt number', (tester) async {
      final TransactionFormData saved = await editAndSave(tester,
          receipt: 'Bank Transfer', moneyIn: true, accountId: 'bank1', edit: () async {
        await _selectAccount(tester, 'Cash');
        expect(find.widgetWithText(TextFormField, 'Bank Transfer'), findsNothing);
        await tester.enterText(_fieldLabeled('Receipt No.'), 'R-9');
      });

      expect(saved.receiptNumber, 'R-9');
      expect(saved.isCash, isTrue);
    });
  });

  group('Contact dropdown placement', () {
    // The add form sits below the transaction list, so on a short viewport
    // (a Windows laptop at 125–150% display scaling) there is almost no room
    // under the Contact field.
    testWidgets(
        'opens upwards with a usable height when the form is at the bottom of the screen',
        (tester) async {
      // Arrange
      tester.view.physicalSize = const Size(1280, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final List<ContactEntry> manyContacts = [
        for (int i = 0; i < 20; i++)
          ContactEntry(
            id: 'm$i',
            name: 'Contact $i',
            contactType: ContactType.person,
            gstRegistered: false,
          ),
      ];

      await tester.pumpWidget(_withGstRateCache(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: [
                // Stands in for the transaction rows above the form: leaves
                // the Contact field at the very bottom of the viewport.
                const SizedBox(height: 520),
                TransactionForm(
                  contacts: manyContacts,
                  glEntries: const [_gl],
                  nextMoneyOutReceipt: 'P-26002',
                  initialDirection: GlDirection.moneyOut,
                  compact: true,
                  isSaving: false,
                  onSave: (_) {},
                ),
              ],
            ),
          ),
        ),
      )));
      await tester.pumpAndSettle();

      // Act
      await tester.tap(_fieldLabeled('Contact'));
      await tester.pumpAndSettle();

      // Assert
      final Rect field = tester.getRect(_fieldLabeled('Contact'));
      final Rect options = tester.getRect(find
          .ancestor(of: find.text('Contact 0'), matching: find.byType(ListView))
          .first);
      expect(options.height, greaterThanOrEqualTo(200));
      expect(options.bottom, closeTo(field.top, 1.0));
      expect(options.top, greaterThanOrEqualTo(0));
    });

    testWidgets('opens downwards, flush under the field, when there is room below',
        (tester) async {
      // Arrange
      await tester.pumpWidget(_addHarness());
      await tester.pumpAndSettle();

      // Act
      await tester.tap(_fieldLabeled('Contact'));
      await tester.pumpAndSettle();

      // Assert
      final Rect field = tester.getRect(_fieldLabeled('Contact'));
      final Rect options = tester.getRect(find
          .ancestor(of: find.text('Acme'), matching: find.byType(ListView))
          .first);
      expect(options.top, closeTo(field.bottom, 1.0));
    });
  });

  group('Payment method (Direct Debit / BPAY)', () {
    final TransactionEntry bpayTx = TransactionEntry(
      id: 't1',
      contactId: 'c1',
      generalLedgerId: 'gl1',
      receiptNumber: 'P-26001',
      description: '',
      transactionType: 'debit',
      amount: 10000,
      gstAmount: 1000,
      totalAmount: 11000,
      transactionDate: '2026-04-01',
      paymentMethod: PaymentMethod.bpay,
    );

    testWidgets('an existing Direct Debit payment saves as Direct Debit',
        (tester) async {
      // Arrange
      TransactionFormData? saved;
      await tester.pumpWidget(_paymentMethodHarness(onSave: (d) => saved = d));
      await tester.pumpAndSettle();

      // Act
      await tester.tap(find.text('Save'));
      await tester.pump();

      // Assert
      expect(_paymentMethodShowing('Direct Debit'), findsOneWidget);
      expect(saved!.paymentMethod, PaymentMethod.directDebit);
    });

    testWidgets(
        'keeps the saved method on edit rather than re-deriving it from the contact',
        (tester) async {
      // Arrange — contact c1 is not a BPAY contact, but the payment was saved as BPAY.
      TransactionFormData? saved;
      await tester.pumpWidget(
          _paymentMethodHarness(initial: bpayTx, onSave: (d) => saved = d));
      await tester.pumpAndSettle();

      // Act
      await tester.tap(find.text('Save'));
      await tester.pump();

      // Assert
      expect(_paymentMethodShowing('BPAY'), findsOneWidget);
      expect(saved!.paymentMethod, PaymentMethod.bpay);
    });

    testWidgets('picking a BPAY contact defaults the method to BPAY',
        (tester) async {
      // Arrange
      TransactionFormData? saved;
      await tester.pumpWidget(_paymentMethodHarness(onSave: (d) => saved = d));
      await tester.pumpAndSettle();

      // Act
      await _selectContact(tester, 'Energy Co');
      await tester.tap(find.text('Save'));
      await tester.pump();

      // Assert
      expect(_paymentMethodShowing('BPAY'), findsOneWidget);
      expect(saved!.paymentMethod, PaymentMethod.bpay);
    });

    testWidgets('the method can be changed by hand', (tester) async {
      // Arrange
      TransactionFormData? saved;
      await tester.pumpWidget(_paymentMethodHarness(onSave: (d) => saved = d));
      await tester.pumpAndSettle();

      // Act
      await tester.tap(find.byKey(const ValueKey('payment-method-dropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('BPAY').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pump();

      // Assert
      expect(saved!.paymentMethod, PaymentMethod.bpay);
    });

    testWidgets('a BPAY payment reference that is not a digits-only CRN blocks the save',
        (tester) async {
      // Arrange
      TransactionFormData? saved;
      await tester.pumpWidget(
          _paymentMethodHarness(initial: bpayTx, onSave: (d) => saved = d));
      await tester.pumpAndSettle();

      // Act
      await tester.enterText(_fieldLabeled('Payment Ref.'), 'INV-42');
      await tester.tap(find.text('Save'));
      await tester.pump();

      // Assert
      expect(saved, isNull);
      expect(find.textContaining('must be 2-20 digits'), findsOneWidget);
    });

    testWidgets('a cash payment always saves as Direct Debit', (tester) async {
      // Arrange
      TransactionFormData? saved;
      await tester.pumpWidget(
          _paymentMethodHarness(initial: bpayTx, onSave: (d) => saved = d));
      await tester.pumpAndSettle();

      // Act
      await _selectAccount(tester, 'Cash');
      await tester.enterText(_fieldLabeled('Receipt No.'), 'C-1');
      await tester.tap(find.text('Save'));
      await tester.pump();

      // Assert
      expect(find.byKey(const ValueKey('payment-method-dropdown')), findsNothing);
      expect(saved!.paymentMethod, PaymentMethod.directDebit);
    });
  });

  group('Matching typed text to an existing contact', () {
    const List<ContactEntry> contacts = [
      ContactEntry(id: 'j', name: 'Joanne', contactType: ContactType.person, gstRegistered: false),
      ContactEntry(id: 'a', name: 'Ann', contactType: ContactType.person, gstRegistered: false),
      ContactEntry(id: 'e', name: 'Energy Co', contactType: ContactType.company, gstRegistered: true, isBpay: true),
    ];

    Future<void> pumpAndType(WidgetTester tester, String text,
        {bool compact = true}) async {
      await tester.pumpWidget(_withGstRateCache(MaterialApp(
        home: Scaffold(
          body: TransactionForm(
            contacts: contacts,
            // Growable: the full layout's GL dropdown sorts it in place.
            glEntries: [_gl],
            bankAccounts: const [_bankCash, _bankA],
            nextMoneyOutReceipt: 'P-26002',
            initialDirection: GlDirection.moneyOut,
            compact: compact,
            isSaving: false,
            onSave: (_) {},
          ),
        ),
      )));
      await tester.pumpAndSettle();
      await tester.enterText(_fieldLabeled('Contact'), text);
      await tester.pumpAndSettle();
    }

    String contactText(WidgetTester tester) => tester
        .widget<TextFormField>(_fieldLabeled('Contact'))
        .controller!
        .text;
    final Finder selectedTick = find.byIcon(Icons.check_circle_outline);

    for (final bool compact in [true, false]) {
      testWidgets(
          'Tab selects the first item listed and moves on (compact: $compact)',
          (tester) async {
        // Arrange
        await pumpAndType(tester, 'n', compact: compact);

        // Act
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();

        // Assert
        expect(contactText(tester), 'Joanne');
        expect(selectedTick, findsOneWidget);
        expect(find.byType(ListTile), findsNothing);
        final EditableText input = tester.widget<EditableText>(find.descendant(
            of: _fieldLabeled('Contact'), matching: find.byType(EditableText)));
        expect(input.focusNode.hasFocus, isFalse);
        expect(FocusManager.instance.primaryFocus, isNot(isA<FocusScopeNode>()));
      });
    }

    testWidgets('Tab prefers an exact name over an earlier partial match',
        (tester) async {
      await pumpAndType(tester, 'ann ');

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();

      expect(contactText(tester), 'Ann');
      expect(selectedTick, findsOneWidget);
    });

    testWidgets('Tab on an empty field selects nothing', (tester) async {
      await pumpAndType(tester, '');

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();

      expect(contactText(tester), isEmpty);
      expect(selectedTick, findsNothing);
    });

    testWidgets('Tab keeps a name that matches nobody as a new contact',
        (tester) async {
      await pumpAndType(tester, 'Zed');

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();

      expect(find.text('"Zed" will be added to contacts'), findsOneWidget);
    });

    testWidgets('clicking away selects the only match and its payment method',
        (tester) async {
      await pumpAndType(tester, 'ener');

      await tester.tapAt(const Offset(790, 590),
          kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();

      expect(contactText(tester), 'Energy Co');
      expect(selectedTick, findsOneWidget);
      expect(_paymentMethodShowing('BPAY'), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('clicking away selects nothing when several contacts match',
        (tester) async {
      await pumpAndType(tester, 'n');

      await tester.tapAt(const Offset(790, 590),
          kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();

      expect(contactText(tester), 'n');
      expect(selectedTick, findsNothing);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  });
}
