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
import '../../domain/exceptions/member_exception.dart';
import '../../domain/exceptions/o365_sync_exception.dart';
import '../../domain/repositories/i_member_repository.dart';
import '../../domain/repositories/i_o365_sync_settings_repository.dart';
import '../../domain/services/i_o365_mailbox_service.dart';

/// Outcome of a successful [RenameMemberMailboxUseCase] run.
class RenameMailboxResult {
  /// The address saved before the rename, now an alias.
  final String previousUpn;

  /// The new email and sign-in address.
  final String upn;

  const RenameMailboxResult({required this.previousUpn, required this.upn});
}

/// Gives a member's O365 account the member's saved name and a new address
/// in the same domain, then records the address.
class RenameMemberMailboxUseCase {
  static final RegExp _localPart = RegExp(r'^[a-z0-9]+([._-][a-z0-9]+)*$');

  final IO365SyncSettingsRepository _settingsRepository;
  final IMemberRepository _memberRepository;
  final IO365MailboxService _mailboxService;

  const RenameMemberMailboxUseCase(
    this._settingsRepository,
    this._memberRepository,
    this._mailboxService,
  );

  /// Renames the account of [memberId] to [localPart] (the part before the
  /// @). Running it again with the same address is harmless.
  ///
  /// Throws:
  /// - [MemberValidationException] if [localPart] isn't usable, or the member
  ///   has no mailbox.
  /// - [O365SyncNotConfiguredException] if no O365 settings have been saved.
  /// - [MemberNotFoundException] if [memberId] doesn't exist for [entityId].
  /// - [O365MailboxConflictException] if somebody else has the address, or
  ///   the mailbox no longer exists.
  /// - [O365MailboxException] if the O365 session fails.
  Future<RenameMailboxResult> execute({
    required String memberId,
    required String entityId,
    required String localPart,
  }) async {
    final String local = localPart.trim().toLowerCase();
    if (local.length > 64 || !_localPart.hasMatch(local)) {
      throw const MemberValidationException(
          'The address can only contain letters and digits, separated by single '
          'dots, hyphens or underscores.');
    }

    final settings = await _settingsRepository.find(entityId);
    if (settings == null) throw O365SyncNotConfiguredException();

    final member = await _memberRepository.findById(memberId, entityId: entityId);
    if (member == null) throw MemberNotFoundException(memberId);

    final String? current = member.o365MailboxUpn;
    if (current == null) {
      throw const MemberValidationException('This member has no O365 mailbox to rename.');
    }

    final String upn = '$local${current.substring(current.lastIndexOf('@'))}';
    await _mailboxService.renameMailbox(
      settings: settings,
      currentAddress: current,
      newAddress: upn,
      firstName: member.firstName,
      lastName: member.lastName,
    );
    await _memberRepository.setO365MailboxUpn(id: memberId, entityId: entityId, upn: upn);

    return RenameMailboxResult(previousUpn: current, upn: upn);
  }
}
