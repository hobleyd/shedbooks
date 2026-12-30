import 'package:flutter_test/flutter_test.dart';
import 'package:shedbooks_client/models/contact_entry.dart';
import 'package:shedbooks_client/models/general_ledger_entry.dart';
import 'package:shedbooks_client/models/transaction_entry.dart';
import 'package:shedbooks_client/utils/missing_gst.dart';

TransactionEntry _t(String id, String contact,
        {String gl = 'gst', int gst = 0, String type = 'debit', String date = '2026-09-15',
        bool confirmed = false}) =>
    TransactionEntry(
      id: id,
      contactId: contact,
      generalLedgerId: gl,
      receiptNumber: id,
      description: '',
      transactionType: type,
      amount: 1100 - gst,
      gstAmount: gst,
      totalAmount: 1100,
      transactionDate: date,
      gstConfirmed: confirmed,
    );

void main() {
  const Map<String, ContactEntry> contacts = {
    'reg': ContactEntry(
        id: 'reg', name: 'Reg', contactType: ContactType.company, gstRegistered: true),
    'co': ContactEntry(
        id: 'co', name: 'Co', contactType: ContactType.company, gstRegistered: false),
    'per': ContactEntry(
        id: 'per', name: 'Per', contactType: ContactType.person, gstRegistered: false),
  };
  final Map<String, GeneralLedgerEntry> accounts = {
    for (final (String id, bool gst) in [('gst', true), ('free', false)])
      id: GeneralLedgerEntry(
          id: id,
          label: id,
          description: id,
          gstApplicable: gst,
          direction: GlDirection.moneyOut),
  };
  Map<MissingGstReason, List<String>> find(List<TransactionEntry> transactions) =>
      findMissingGst(transactions: transactions, accounts: accounts, contacts: contacts)
          .map((reason, group) => MapEntry(reason, [for (final t in group) t.id]));

  test('groups by contact, oldest first, skipping unregistered companies', () {
    final Map<MissingGstReason, List<String>> found = find([
      _t('late', 'reg', date: '2026-09-20'),
      _t('early', 'reg', date: '2026-09-01'),
      _t('person', 'per'),
      _t('company', 'co'),
      _t('gone', 'deleted'),
    ]);

    expect(found, {
      MissingGstReason.registered: ['early', 'late'],
      MissingGstReason.person: ['person'],
    });
  });

  test('sets confirmed purchases apart', () {
    expect(find([_t('done', 'reg', confirmed: true), _t('open', 'per')]), {
      MissingGstReason.person: ['open'],
      MissingGstReason.confirmed: ['done'],
    });
  });

  test('leaves out income, purchases with GST and GST-free accounts', () {
    expect(
        find([
          _t('in', 'reg', type: 'credit'),
          _t('has', 'reg', gst: 100),
          _t('free', 'reg', gl: 'free'),
          _t('unknown', 'reg', gl: 'nope'),
        ]),
        isEmpty);
  });

  test('GST within a total at 10% is an eleventh, rounded to the cent', () {
    expect(gstWithin(1100, 0.1), 100);
    expect(gstWithin(1000, 0.1), 91);
  });
}
