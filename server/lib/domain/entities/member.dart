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

import '../services/o365_local_part.dart';

/// A club member record.
///
/// [membershipStatus] is stored verbatim from source data and may be:
/// - A year string (e.g. `"2026"`) — paid up to that year.
/// - `"FLM"` — Full Life Member.
/// - `"GN 2024"`, `"Guest"` — guest/non-member statuses treated as lapsed.
/// - `null` — unknown status.
class Member {
  /// Unique identifier (UUID v4).
  final String id;

  /// Organisation (entity) identifier.
  final String entityId;

  /// The member's own row in contacts, or null while the match is ambiguous
  /// (see migration 075).
  final String? contactId;

  /// Given name(s).
  final String firstName;

  /// Family name.
  final String lastName;

  /// Date the member first joined the club.
  final DateTime? dateJoined;

  /// Raw membership status string as stored in source data.
  final String? membershipStatus;

  /// The member's [MembershipType] id, or null when none has been chosen.
  final String? membershipTypeId;

  /// Street address.
  final String? streetAddress;

  /// PO Box.
  final String? poBox;

  /// Email address.
  final String? email;

  /// Phone number(s).
  final String? phone;

  /// Date of birth.
  final DateTime? dateOfBirth;

  /// Emergency contact person's name.
  final String? emergencyContactName;

  /// Emergency contact phone number.
  final String? emergencyContactPhone;

  /// Date of woodworking induction.
  final DateTime? woodworkingInduction;

  /// Date of metalworking induction.
  final DateTime? metalworkingInduction;

  /// Date gym waiver was signed.
  final DateTime? gymWaiver;

  /// CardDAV ETag — changes on every update to drive sync.
  final String etag;

  /// The GAL mail contact's Exchange `.Identity` once this member has been
  /// pushed to O365 (not a Microsoft Graph contact id — Graph has no write
  /// path for organization-wide contacts; see
  /// ExchangeOnlineMailContactSyncService).
  final String? o365ContactId;

  /// Timestamp of the last successful push to O365.
  final DateTime? o365SyncedAt;

  /// Timestamp of the most recent failed push to O365, or null if the last
  /// attempt (if any) succeeded. Used only to order the O365 sync batch
  /// query — see [hasSyncableEmail] and `findPendingO365Sync` — so a
  /// member stuck failing every attempt (e.g. an unresolved duplicate GAL
  /// contact) sinks behind never-attempted members instead of permanently
  /// occupying every batch ahead of them.
  final DateTime? o365SyncFailedAt;

  /// The tenant sign-in address (`firstname.surname@<tenant domain>`)
  /// assigned to this member via the "Create O365 mailbox" admin action, or
  /// null if no mailbox has been created for them. Distinct from [email]
  /// (the member's own personal address, used for GAL contact matching) —
  /// see migration 057.
  final String? o365MailboxUpn;

  /// Timestamp the mailbox in [o365MailboxUpn] was created, or null.
  final DateTime? o365MailboxCreatedAt;

  /// The Shedbooks app role ('viewer'/'contributor'/'administrator') last
  /// granted to this member's [o365MailboxUpn] account, or null if they
  /// have no access. A cache of Microsoft Graph state written by
  /// SetMemberAppRoleUseCase — see migration 060.
  final String? shedbooksAppRole;

  /// Timestamp [shedbooksAppRole] was last changed, or null if never set.
  final DateTime? shedbooksAppRoleSetAt;

  /// Timestamp when the record was created.
  final DateTime createdAt;

  /// Timestamp when the record was last updated.
  final DateTime updatedAt;

  /// Soft-delete timestamp; null when the record is active.
  final DateTime? deletedAt;

  const Member({
    required this.id,
    required this.entityId,
    this.contactId,
    required this.firstName,
    required this.lastName,
    this.dateJoined,
    this.membershipStatus,
    this.membershipTypeId,
    this.streetAddress,
    this.poBox,
    this.email,
    this.phone,
    this.dateOfBirth,
    this.emergencyContactName,
    this.emergencyContactPhone,
    this.woodworkingInduction,
    this.metalworkingInduction,
    this.gymWaiver,
    required this.etag,
    this.o365ContactId,
    this.o365SyncedAt,
    this.o365SyncFailedAt,
    this.o365MailboxUpn,
    this.o365MailboxCreatedAt,
    this.shedbooksAppRole,
    this.shedbooksAppRoleSetAt,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
  });

  /// Returns the display name as "firstName lastName" (or just whichever is non-empty).
  String get displayName {
    if (firstName.isEmpty) return lastName;
    if (lastName.isEmpty) return firstName;
    return '$firstName $lastName';
  }

  /// Returns true when the record has been soft-deleted.
  bool get isDeleted => deletedAt != null;

  /// Returns true when status is `"FLM"` (Full Life Member).
  bool get isLifeMember => membershipStatus == 'FLM';

  /// Returns true when status is a year equal to or after [year].
  bool isCurrentFor(int year) {
    final parsed = int.tryParse(membershipStatus ?? '');
    return parsed != null && parsed >= year;
  }

  static final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  /// Returns true when [email] is a plausible email address (basic
  /// `x@y.z` shape) — rejects placeholder text like `"N/A"` or `"-"` that
  /// data entry sometimes leaves in an email field instead of leaving it
  /// blank. Not a full RFC 5322 validator; just enough to catch obvious junk.
  static bool isValidEmailFormat(String email) => _emailPattern.hasMatch(email);

  /// Returns true when [email] is non-null and looks like a real address
  /// (see [isValidEmailFormat]) — i.e. this member can receive a synced
  /// O365 GAL contact.
  bool get hasSyncableEmail => email != null && isValidEmailFormat(email!);

  /// The address [o365MailboxUpn] would have if it followed the member's
  /// current name, or null without a mailbox or a usable name.
  String? get suggestedO365Upn {
    final String? upn = o365MailboxUpn;
    if (upn == null) return null;
    try {
      final String local = buildO365LocalPart(firstName: firstName, lastName: lastName);
      return '$local${upn.substring(upn.lastIndexOf('@'))}';
    } on O365LocalPartException {
      return null;
    }
  }

  /// True once a tenant sign-in account has been created for this member.
  bool get hasO365Mailbox => o365MailboxUpn != null;
}
