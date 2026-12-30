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

import '../models/contact_entry.dart';
import '../models/general_ledger_entry.dart';
import '../models/transaction_entry.dart';

/// Why a purchase with no GST is worth checking, judged from its contact as it
/// is now.
enum MissingGstReason {
  /// The contact is GST registered, so GST was probably left out by mistake.
  registered,

  /// The contact is a person, who can't charge GST, but it may have been a
  /// reimbursement for something a shop charged GST on.
  person,

  /// Somebody has checked it and confirmed that no GST is right.
  confirmed,
}

/// The Money Out transactions in [transactions] that have no GST although
/// their account normally carries it, whoever they were paid to.
List<TransactionEntry> purchasesWithoutGst(
  Iterable<TransactionEntry> transactions,
  Map<String, GeneralLedgerEntry> accounts,
) =>
    transactions
        .where((t) =>
            !t.isCredit &&
            t.gstAmount == 0 &&
            (accounts[t.generalLedgerId]?.gstApplicable ?? false))
        .toList();

/// The [purchasesWithoutGst] worth checking, grouped by reason and oldest
/// first. Reasons with no transactions are left out.
///
/// A company that isn't GST registered is never queried: its registration
/// comes from the ABN lookup, so having no GST is right.
Map<MissingGstReason, List<TransactionEntry>> findMissingGst({
  required Iterable<TransactionEntry> transactions,
  required Map<String, GeneralLedgerEntry> accounts,
  required Map<String, ContactEntry> contacts,
}) {
  MissingGstReason? reasonFor(TransactionEntry t) {
    final ContactEntry? contact = contacts[t.contactId];
    if (contact == null) return null;
    if (!contact.gstRegistered && contact.contactType != ContactType.person) return null;
    if (t.gstConfirmed) return MissingGstReason.confirmed;
    return contact.gstRegistered ? MissingGstReason.registered : MissingGstReason.person;
  }

  final List<TransactionEntry> missing = purchasesWithoutGst(transactions, accounts)
    ..sort((a, b) {
      final int byDate = a.transactionDate.compareTo(b.transactionDate);
      return byDate != 0 ? byDate : a.receiptNumber.compareTo(b.receiptNumber);
    });

  return {
    for (final MissingGstReason reason in MissingGstReason.values)
      if (missing.where((t) => reasonFor(t) == reason).toList()
          case final List<TransactionEntry> group when group.isNotEmpty)
        reason: group,
  };
}

/// The GST inside [totalCents] when all of it includes GST at [rate]
/// (0.1 = 10%), worked out as the transaction form does.
int gstWithin(int totalCents, double rate) => (totalCents * rate / (1 + rate)).round();
