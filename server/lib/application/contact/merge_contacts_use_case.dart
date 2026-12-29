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

import '../../domain/entities/contact.dart';
import '../../domain/exceptions/contact_exception.dart';
import '../../domain/repositories/i_contact_repository.dart';

/// Merges one or more contacts into a single surviving contact.
///
/// The merged contacts' transactions, invoices and member link move to the
/// survivor, then those contacts are soft-deleted. The survivor keeps its own
/// payment details when it has a complete set. Otherwise it takes the first
/// complete set among the merged contacts, so choosing the "wrong" survivor
/// can't lose somebody's bank details. A missing address is filled likewise.
class MergeContactsUseCase {
  final IContactRepository _contacts;

  const MergeContactsUseCase(this._contacts);

  /// Merges [mergeIds] into [keepId] and returns the surviving contact, the
  /// merged contacts' names, and the name of the contact whose payment
  /// details were carried over (null when the survivor kept its own).
  ///
  /// Throws [ContactNotFoundException] if any contact doesn't exist, and
  /// [ContactMemberConflictException] if the merge would combine two members
  /// or turn a member into a company.
  Future<({Contact kept, List<String> mergedNames, String? paymentDetailsFrom})> execute({
    required String keepId,
    required List<String> mergeIds,
    required String entityId,
  }) async {
    final Contact? kept = await _contacts.findById(keepId, entityId: entityId);
    if (kept == null) throw ContactNotFoundException(keepId);

    final List<Contact> merged = [];
    for (final String id in mergeIds.toSet()) {
      final Contact? contact = await _contacts.findById(id, entityId: entityId);
      if (contact == null) throw ContactNotFoundException(id);
      merged.add(contact);
    }

    final int memberCount = [kept, ...merged].where((c) => c.memberId != null).length;
    if (memberCount > 1) {
      throw const ContactMemberConflictException(
        'These contacts belong to different members. If a member is entered '
        'twice, delete the duplicate on the Membership screen first.',
      );
    }
    if (memberCount == 1 && kept.contactType == ContactType.company) {
      throw const ContactMemberConflictException(
        "A member's contact can't be merged into a company",
      );
    }

    final Contact? donor =
        kept.hasPaymentDetails ? null : merged.where((c) => c.hasPaymentDetails).firstOrNull;
    final Contact payee = donor ?? kept;
    final String? address = _isBlank(kept.address)
        ? merged.map((c) => c.address).where((a) => !_isBlank(a)).firstOrNull
        : kept.address;

    final Contact saved = await _contacts.merge(
      entityId: entityId,
      kept: Contact(
        id: kept.id,
        name: kept.name,
        contactType: kept.contactType,
        gstRegistered: kept.gstRegistered,
        abn: kept.abn,
        bsb: payee.bsb,
        accountNumber: payee.accountNumber,
        isBpay: payee.isBpay,
        bpayBillerCode: payee.bpayBillerCode,
        bpayReference: payee.bpayReference,
        address: address,
        memberId: kept.memberId,
        createdAt: kept.createdAt,
        updatedAt: kept.updatedAt,
      ),
      mergeIds: merged.map((c) => c.id).toList(),
    );

    return (
      kept: saved,
      mergedNames: merged.map((c) => c.name).toList(),
      paymentDetailsFrom: donor?.name,
    );
  }

  static bool _isBlank(String? value) => value == null || value.trim().isEmpty;
}
