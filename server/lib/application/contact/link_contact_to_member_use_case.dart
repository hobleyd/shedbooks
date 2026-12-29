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
import '../../domain/entities/member.dart';
import '../../domain/exceptions/contact_exception.dart';
import '../../domain/exceptions/member_exception.dart';
import '../../domain/repositories/i_contact_repository.dart';
import '../../domain/repositories/i_member_repository.dart';
import 'merge_contacts_use_case.dart';

/// Records that a contact is really one of the members, e.g. when somebody's
/// membership payments were entered against a differently spelt name.
class LinkContactToMemberUseCase {
  final IContactRepository _contacts;
  final IMemberRepository _members;
  final MergeContactsUseCase _merge;

  const LinkContactToMemberUseCase(this._contacts, this._members, this._merge);

  /// Links [contactId] to [memberId] and returns the member's contact.
  ///
  /// A member who already has a contact keeps it, and [contactId] is merged
  /// into it ([merged] is then true). Otherwise [contactId] becomes the
  /// member's contact and takes the member's name.
  ///
  /// Throws [ContactNotFoundException] or [MemberNotFoundException] when
  /// either doesn't exist, and [ContactMemberConflictException] when the
  /// contact is a company or belongs to another member.
  Future<({Contact contact, bool merged})> execute({
    required String contactId,
    required String memberId,
    required String entityId,
  }) async {
    final Contact? contact = await _contacts.findById(contactId, entityId: entityId);
    if (contact == null) throw ContactNotFoundException(contactId);
    final Member? member = await _members.findById(memberId, entityId: entityId);
    if (member == null) throw MemberNotFoundException(memberId);

    if (contact.memberId == memberId) return (contact: contact, merged: false);
    if (contact.memberId != null) {
      throw const ContactMemberConflictException('That contact belongs to another member');
    }
    if (contact.contactType == ContactType.company) {
      throw const ContactMemberConflictException("A company can't be linked to a member");
    }

    final String? ownContactId = member.contactId;
    if (ownContactId == null) {
      final Contact linked = await _contacts.linkToMember(
        entityId: entityId,
        contactId: contactId,
        memberId: memberId,
      );
      return (contact: linked, merged: false);
    }
    final result = await _merge.execute(
      keepId: ownContactId,
      mergeIds: [contactId],
      entityId: entityId,
    );
    return (contact: result.kept, merged: true);
  }
}
