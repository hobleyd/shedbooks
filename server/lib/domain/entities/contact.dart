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

/// Classifies whether a contact is an individual or a business entity.
enum ContactType { person, company }

/// A contact — either a person or a company — that can appear on transactions.
class Contact {
  /// Unique identifier (UUID v4).
  final String id;

  /// Display name of the contact.
  final String name;

  /// Whether this is a person or a company.
  final ContactType contactType;

  /// Whether the contact is registered for GST.
  /// Always false for [ContactType.person] — enforced in the application layer.
  final bool gstRegistered;

  /// Australian Business Number (11 digits). Required for [ContactType.company],
  /// always null for [ContactType.person].
  final String? abn;

  /// Bank State Branch code (6 digits) for ABA payments.
  /// Always null when [isBpay] is true — mutually exclusive with BPAY.
  final String? bsb;

  /// Bank account number (6-10 digits) for ABA payments.
  /// Always null when [isBpay] is true — mutually exclusive with BPAY.
  final String? accountNumber;

  /// Whether this contact is paid via BPAY rather than direct bank transfer.
  /// When true, [bsb]/[accountNumber] are unused and [bpayBillerCode]/
  /// [bpayReference] apply instead; when false, the reverse.
  final bool isBpay;

  /// BPAY Biller Code. Only present when [isBpay] is true.
  final String? bpayBillerCode;

  /// BPAY Customer Reference Number. Only present when [isBpay] is true.
  final String? bpayReference;

  /// Multi-line postal/billing address, used on invoices raised against this contact.
  final String? address;

  /// The active member this contact belongs to, or null when the contact is
  /// not a member. The member owns the contact's name.
  final String? memberId;

  /// Timestamp when the record was created.
  final DateTime createdAt;

  /// Timestamp when the record was last updated.
  final DateTime updatedAt;

  /// Soft-delete timestamp; null when the record is active.
  final DateTime? deletedAt;

  const Contact({
    required this.id,
    required this.name,
    required this.contactType,
    required this.gstRegistered,
    this.abn,
    this.bsb,
    this.accountNumber,
    this.isBpay = false,
    this.bpayBillerCode,
    this.bpayReference,
    this.address,
    this.memberId,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
  });

  bool get isDeleted => deletedAt != null;

  /// Whether the contact has everything needed to be paid: a BSB and account
  /// number, or a BPAY biller code when [isBpay].
  bool get hasPaymentDetails => isBpay
      ? _isFilled(bpayBillerCode)
      : _isFilled(bsb) && _isFilled(accountNumber);

  static bool _isFilled(String? value) => value != null && value.trim().isNotEmpty;
}
