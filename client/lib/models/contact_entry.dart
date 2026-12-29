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

/// Contact type classification.
enum ContactType { person, company }

/// A contact entry returned from the API.
class ContactEntry {
  final String id;
  final String name;
  final ContactType contactType;
  final bool gstRegistered;

  /// ABN (11 digits). Only present for company contacts.
  final String? abn;

  /// BSB (6 digits) for ABA payments.
  final String? bsb;

  /// Account number (6-10 digits) for ABA payments.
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

  /// The member this contact belongs to, or null when it isn't a member. A
  /// member's name is changed on the Membership screen, not here.
  final String? memberId;

  const ContactEntry({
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
  });

  /// Whether this contact belongs to a member.
  bool get isMember => memberId != null;

  /// Whether the details needed to pay this contact are complete, as far as
  /// this user can see — the server only sends them to administrators.
  bool get hasPaymentDetails => isBpay
      ? (bpayBillerCode ?? '').isNotEmpty
      : (bsb ?? '').isNotEmpty && (accountNumber ?? '').isNotEmpty;

  factory ContactEntry.fromJson(Map<String, dynamic> json) {
    return ContactEntry(
      id: json['id'] as String,
      name: json['name'] as String,
      contactType: ContactType.values.byName(json['contactType'] as String),
      gstRegistered: json['gstRegistered'] as bool,
      abn: json['abn'] as String?,
      bsb: json['bsb'] as String?,
      accountNumber: json['accountNumber'] as String?,
      isBpay: json['isBpay'] as bool? ?? false,
      bpayBillerCode: json['bpayBillerCode'] as String?,
      bpayReference: json['bpayReference'] as String?,
      address: json['address'] as String?,
      memberId: json['memberId'] as String?,
    );
  }
}
