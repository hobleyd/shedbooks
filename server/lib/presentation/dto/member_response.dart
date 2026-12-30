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

import 'dart:convert';

import '../../domain/entities/member.dart';
import '../../domain/entities/member_equipment_training.dart';
import 'member_equipment_training_response.dart';

/// JSON response shape for a member.
class MemberResponse {
  final String id;
  /// The member's own contact, or null while the match is ambiguous.
  final String? contactId;
  final String firstName;
  final String lastName;
  final String? dateJoined;
  final String? membershipStatus;
  final String? membershipTypeId;
  final String? streetAddress;
  final String? poBox;
  final String? email;
  final String? phone;
  final String? dateOfBirth;
  final String? emergencyContactName;
  final String? emergencyContactPhone;
  final String? woodworkingInduction;
  final String? metalworkingInduction;
  final String? gymWaiver;
  final String? o365SyncedAt;
  final String? o365SyncFailedAt;
  final String? o365MailboxUpn;

  /// The address the mailbox would have under the member's current name.
  final String? suggestedO365Upn;
  final String? o365MailboxCreatedAt;
  final String? shedbooksAppRole;
  final String? shedbooksAppRoleSetAt;

  /// The equipment this member has been trained on, or null when the
  /// endpoint did not load it (the key is then omitted from the JSON).
  final List<Map<String, dynamic>>? equipmentTraining;
  final String etag;
  final String createdAt;
  final String updatedAt;

  const MemberResponse({
    required this.id,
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
    this.o365SyncedAt,
    this.o365SyncFailedAt,
    this.o365MailboxUpn,
    this.suggestedO365Upn,
    this.o365MailboxCreatedAt,
    this.shedbooksAppRole,
    this.shedbooksAppRoleSetAt,
    this.equipmentTraining,
    required this.etag,
    required this.createdAt,
    required this.updatedAt,
  });

  factory MemberResponse.fromEntity(
    Member entity, {
    List<MemberEquipmentTraining>? equipmentTraining,
  }) {
    return MemberResponse(
      id: entity.id,
      contactId: entity.contactId,
      firstName: entity.firstName,
      lastName: entity.lastName,
      dateJoined: entity.dateJoined?.toIso8601String().substring(0, 10),
      membershipStatus: entity.membershipStatus,
      membershipTypeId: entity.membershipTypeId,
      streetAddress: entity.streetAddress,
      poBox: entity.poBox,
      email: entity.email,
      phone: entity.phone,
      dateOfBirth: entity.dateOfBirth?.toIso8601String().substring(0, 10),
      emergencyContactName: entity.emergencyContactName,
      emergencyContactPhone: entity.emergencyContactPhone,
      woodworkingInduction:
          entity.woodworkingInduction?.toIso8601String().substring(0, 10),
      metalworkingInduction:
          entity.metalworkingInduction?.toIso8601String().substring(0, 10),
      gymWaiver: entity.gymWaiver?.toIso8601String().substring(0, 10),
      o365SyncedAt: entity.o365SyncedAt?.toUtc().toIso8601String(),
      o365SyncFailedAt: entity.o365SyncFailedAt?.toUtc().toIso8601String(),
      o365MailboxUpn: entity.o365MailboxUpn,
      suggestedO365Upn: entity.suggestedO365Upn,
      o365MailboxCreatedAt: entity.o365MailboxCreatedAt?.toUtc().toIso8601String(),
      shedbooksAppRole: entity.shedbooksAppRole,
      shedbooksAppRoleSetAt: entity.shedbooksAppRoleSetAt?.toUtc().toIso8601String(),
      equipmentTraining: equipmentTraining == null
          ? null
          : MemberEquipmentTrainingResponse.listToJson(equipmentTraining),
      etag: entity.etag,
      createdAt: entity.createdAt.toUtc().toIso8601String(),
      updatedAt: entity.updatedAt.toUtc().toIso8601String(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'contactId': contactId,
        'firstName': firstName,
        'lastName': lastName,
        'dateJoined': dateJoined,
        'membershipStatus': membershipStatus,
        'membershipTypeId': membershipTypeId,
        'streetAddress': streetAddress,
        'poBox': poBox,
        'email': email,
        'phone': phone,
        'dateOfBirth': dateOfBirth,
        'emergencyContactName': emergencyContactName,
        'emergencyContactPhone': emergencyContactPhone,
        'woodworkingInduction': woodworkingInduction,
        'metalworkingInduction': metalworkingInduction,
        'gymWaiver': gymWaiver,
        'o365SyncedAt': o365SyncedAt,
        'o365SyncFailedAt': o365SyncFailedAt,
        'o365MailboxUpn': o365MailboxUpn,
        'suggestedO365Upn': suggestedO365Upn,
        'o365MailboxCreatedAt': o365MailboxCreatedAt,
        'shedbooksAppRole': shedbooksAppRole,
        'shedbooksAppRoleSetAt': shedbooksAppRoleSetAt,
        if (equipmentTraining != null) 'equipmentTraining': equipmentTraining,
        'etag': etag,
        'createdAt': createdAt,
        'updatedAt': updatedAt,
      };

  String toJsonString() => jsonEncode(toJson());
}
