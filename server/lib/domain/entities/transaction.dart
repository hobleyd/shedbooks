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

/// Classifies whether money is flowing out of or into the account.
enum TransactionType { debit, credit }

/// How a Money-Out payment is sent to the bank. The enum names are stored
/// verbatim in `transactions.payment_method` and sent over the API.
enum PaymentMethod {
  /// Paid to the contact's BSB / account number via the ABA upload file.
  directDebit,

  /// Paid to the contact's BPAY biller via the CommBiz BPAY upload file.
  bpay,
}

/// A financial transaction posted against a contact and a general ledger account.
class Transaction {
  /// Unique identifier (UUID v4).
  final String id;

  /// FK — the contact this transaction is associated with.
  final String contactId;

  /// FK — the general ledger account this transaction is coded to.
  final String generalLedgerId;

  /// Transaction value in cents (always positive; direction is given by [transactionType]).
  final int amount;

  /// GST component of the transaction in cents (0 when GST does not apply).
  final int gstAmount;

  /// Whether this transaction is a debit or a credit.
  final TransactionType transactionType;

  /// External receipt or reference number for document tracking.
  final String receiptNumber;

  /// Optional Money-Out payment reference. When set, used in place of
  /// [receiptNumber] as the lodgement reference on the generated bank (ABA) upload file.
  final String? paymentReference;

  /// Optional free-text description for this transaction.
  final String description;

  /// The date the transaction occurred.
  final DateTime transactionDate;

  /// Timestamp when the record was created.
  final DateTime createdAt;

  /// Timestamp when the record was last updated.
  final DateTime updatedAt;

  /// Soft-delete timestamp; null when the record is active.
  final DateTime? deletedAt;

  /// Whether this transaction has been matched to a bank statement entry.
  final bool bankMatched;

  /// Whether this transaction was recorded as a cash payment (bypasses bank rec).
  final bool isCash;

  /// How this payment is sent to the bank — selects the upload file it goes in.
  final PaymentMethod paymentMethod;

  /// The bank upload batch this transaction was included in, if any — a WMS
  /// ABA batch (e.g. WMS260620001) or a BPY BPAY batch (e.g. BPY260620001).
  final String? abaBatchName;

  /// FK — the bank account (or the entity's system Cash account) this
  /// transaction relates to, if known. Set explicitly on create/edit, or
  /// when the transaction is bank-matched during reconciliation; null for
  /// legacy transactions recorded before this was tracked.
  final String? bankAccountId;

  /// Shared by every row of one split transaction (a single payment coded to
  /// several general ledger accounts); null for an ordinary transaction.
  final String? splitGroupId;

  /// 1-based position of this row within its split; null for an ordinary
  /// transaction.
  final int? splitLineNo;

  /// Whether somebody has confirmed that this purchase rightly has no GST, so
  /// the BAS Report no longer queries it.
  final bool gstConfirmed;

  const Transaction({
    required this.id,
    required this.contactId,
    required this.generalLedgerId,
    required this.amount,
    required this.gstAmount,
    required this.transactionType,
    required this.receiptNumber,
    this.paymentReference,
    required this.description,
    required this.transactionDate,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
    this.bankMatched = false,
    this.isCash = false,
    this.paymentMethod = PaymentMethod.directDebit,
    this.abaBatchName,
    this.bankAccountId,
    this.splitGroupId,
    this.splitLineNo,
    this.gstConfirmed = false,
  });

  bool get isDeleted => deletedAt != null;

  /// Whether this row is one line of a split transaction.
  bool get isSplit => splitGroupId != null;

  /// Total value of the transaction including GST, in cents.
  int get totalAmount => amount + gstAmount;
}
