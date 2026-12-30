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

import 'payment_method.dart';

/// A transaction record returned from the API.
class TransactionEntry {
  final String id;
  final String contactId;
  final String generalLedgerId;
  final String receiptNumber;
  final String? paymentReference;
  final String description;
  final String transactionType; // 'debit' | 'credit'
  final int amount;
  final int gstAmount;
  final int totalAmount; // in cents
  final String transactionDate; // 'YYYY-MM-DD'
  final bool bankMatched;
  final bool isCash;

  /// How this payment is sent to the bank — selects the upload file it goes in.
  final PaymentMethod paymentMethod;
  final String? abaBatchName;
  final String? bankAccountId;

  /// Shared by every row of one split transaction (a single payment coded to
  /// several GL accounts); null for an ordinary transaction.
  final String? splitGroupId;

  /// 1-based position of this row within its split; null when not split.
  final int? splitLineNo;

  /// Whether somebody confirmed that this purchase rightly has no GST, so the
  /// BAS Report stops querying it.
  final bool gstConfirmed;

  const TransactionEntry({
    required this.id,
    required this.contactId,
    required this.generalLedgerId,
    required this.receiptNumber,
    this.paymentReference,
    required this.description,
    required this.transactionType,
    required this.amount,
    required this.gstAmount,
    required this.totalAmount,
    required this.transactionDate,
    this.bankMatched = false,
    this.isCash = false,
    this.paymentMethod = PaymentMethod.directDebit,
    this.abaBatchName,
    this.bankAccountId,
    this.splitGroupId,
    this.splitLineNo,
    this.gstConfirmed = false,
  });

  factory TransactionEntry.fromJson(Map<String, dynamic> json) => TransactionEntry(
        id: json['id'] as String,
        contactId: json['contactId'] as String,
        generalLedgerId: json['generalLedgerId'] as String,
        receiptNumber: json['receiptNumber'] as String,
        paymentReference: json['paymentReference'] as String?,
        description: (json['description'] as String?) ?? '',
        transactionType: json['transactionType'] as String,
        amount: json['amount'] as int,
        gstAmount: json['gstAmount'] as int,
        totalAmount: json['totalAmount'] as int,
        transactionDate: json['transactionDate'] as String,
        bankMatched: (json['bankMatched'] as bool?) ?? false,
        isCash: (json['isCash'] as bool?) ?? false,
        paymentMethod: PaymentMethod.fromJson(json['paymentMethod']),
        abaBatchName: json['abaBatchName'] as String?,
        bankAccountId: json['bankAccountId'] as String?,
        splitGroupId: json['splitGroupId'] as String?,
        splitLineNo: json['splitLineNo'] as int?,
        gstConfirmed: (json['gstConfirmed'] as bool?) ?? false,
      );

  bool get isCredit => transactionType == 'credit';

  /// Whether this payment goes in the BPAY upload file rather than the ABA one.
  bool get isBpay => paymentMethod == PaymentMethod.bpay;

  /// Whether this row is one line of a split transaction.
  bool get isSplit => splitGroupId != null;

  TransactionEntry copyWith({
    bool? bankMatched,
    String? bankAccountId,
    String? transactionDate,
  }) =>
      TransactionEntry(
        id: id,
        contactId: contactId,
        generalLedgerId: generalLedgerId,
        receiptNumber: receiptNumber,
        paymentReference: paymentReference,
        description: description,
        transactionType: transactionType,
        amount: amount,
        gstAmount: gstAmount,
        totalAmount: totalAmount,
        transactionDate: transactionDate ?? this.transactionDate,
        bankMatched: bankMatched ?? this.bankMatched,
        isCash: isCash,
        paymentMethod: paymentMethod,
        abaBatchName: abaBatchName,
        bankAccountId: bankAccountId ?? this.bankAccountId,
        splitGroupId: splitGroupId,
        splitLineNo: splitLineNo,
        gstConfirmed: gstConfirmed,
      );
}
