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
import 'dart:io';

import 'package:shelf/shelf.dart';
import '../request_identity.dart';

import '../../application/member/create_member_use_case.dart';
import '../../application/member/delete_member_use_case.dart';
import '../../application/member/get_member_use_case.dart';
import '../../application/member/import_members_use_case.dart';
import '../../application/member/list_member_equipment_training_use_case.dart';
import '../../application/member/list_members_use_case.dart';
import '../../application/member/list_training_equipment_use_case.dart';
import '../../application/member/set_member_equipment_training_use_case.dart';
import '../../application/member/update_member_use_case.dart';
import '../../application/o365/create_member_mailbox_use_case.dart';
import '../../application/o365/rename_member_mailbox_use_case.dart';
import '../../application/o365/list_available_o365_licenses_use_case.dart';
import '../../application/o365/set_member_app_role_use_case.dart';
import '../../application/o365/sync_members_to_o365_use_case.dart';
import '../../domain/entities/member.dart';
import '../../domain/entities/member_equipment_training.dart';
import '../../domain/exceptions/app_role_exception.dart';
import '../../domain/exceptions/member_exception.dart';
import '../../domain/exceptions/o365_sync_exception.dart';
import '../audit_changes.dart';
import '../dto/create_mailbox_request.dart';
import '../dto/create_mailbox_response.dart';
import '../dto/create_member_request.dart';
import '../dto/import_member_request.dart';
import '../dto/member_equipment_training_response.dart';
import '../dto/member_response.dart';
import '../dto/o365_available_licenses_response.dart';
import '../dto/o365_sync_result_response.dart';
import '../dto/set_app_role_request.dart';
import '../dto/set_equipment_training_request.dart';
import 'handler_diff.dart';

/// Shelf request handlers for the /members REST resource.
class MemberHandler {
  final CreateMemberUseCase _create;
  final GetMemberUseCase _get;
  final ListMembersUseCase _list;
  final UpdateMemberUseCase _update;
  final DeleteMemberUseCase _delete;
  final ImportMembersUseCase _import;
  final SyncMembersToO365UseCase _syncO365;
  final ListAvailableO365LicensesUseCase _availableLicenses;
  final CreateMemberMailboxUseCase _createMailbox;
  final RenameMemberMailboxUseCase _renameMailbox;
  final SetMemberAppRoleUseCase _setAppRole;
  final ListTrainingEquipmentUseCase _trainingEquipment;
  final ListMemberEquipmentTrainingUseCase _listTraining;
  final SetMemberEquipmentTrainingUseCase _setTraining;

  const MemberHandler({
    required CreateMemberUseCase create,
    required GetMemberUseCase get,
    required ListMembersUseCase list,
    required UpdateMemberUseCase update,
    required DeleteMemberUseCase delete,
    required ImportMembersUseCase import,
    required SyncMembersToO365UseCase syncO365,
    required ListAvailableO365LicensesUseCase availableLicenses,
    required CreateMemberMailboxUseCase createMailbox,
    required RenameMemberMailboxUseCase renameMailbox,
    required SetMemberAppRoleUseCase setAppRole,
    required ListTrainingEquipmentUseCase trainingEquipment,
    required ListMemberEquipmentTrainingUseCase listTraining,
    required SetMemberEquipmentTrainingUseCase setTraining,
  })  : _create = create,
        _get = get,
        _list = list,
        _update = update,
        _delete = delete,
        _import = import,
        _syncO365 = syncO365,
        _availableLicenses = availableLicenses,
        _createMailbox = createMailbox,
        _renameMailbox = renameMailbox,
        _setAppRole = setAppRole,
        _trainingEquipment = trainingEquipment,
        _listTraining = listTraining,
        _setTraining = setTraining;

  /// GET /members
  Future<Response> handleList(Request request) async {
    final entityId = _entityId(request);
    if (entityId == null) return _orgRequired();
    final members = await _list.execute(entityId: entityId);
    final Map<String, List<MemberEquipmentTraining>> training =
        await _listTraining.execute(entityId: entityId);
    return Response.ok(
      jsonEncode(members
          .map((m) => MemberResponse.fromEntity(
                m,
                equipmentTraining: training[m.id] ?? const [],
              ).toJson())
          .toList()),
      headers: _jsonHeaders,
    );
  }

  /// GET /members/training-equipment — the Wood Shop / Metal Shop equipment
  /// from the Asset register that a member can be trained on. Served under
  /// /members (not /assets) so it follows the Members page permission.
  Future<Response> handleTrainingEquipment(Request request) async {
    final entityId = _entityId(request);
    if (entityId == null) return _orgRequired();
    final List<TrainingEquipment> equipment =
        await _trainingEquipment.execute(entityId: entityId);
    return Response.ok(
      jsonEncode(equipment.map(TrainingEquipmentResponse.toJson).toList()),
      headers: _jsonHeaders,
    );
  }

  /// PUT /members/:id/equipment-training — replaces the full list of
  /// equipment the member is trained on. Body: `{assetIds: [...],
  /// trainedOn?: 'YYYY-MM-DD'}`; newly listed equipment is dated
  /// `trainedOn`, equipment already recorded keeps its original date.
  Future<Response> handleSetEquipmentTraining(Request request, String id) async {
    final entityId = _entityId(request);
    if (entityId == null) return _orgRequired();

    final SetEquipmentTrainingRequest dto;
    try {
      final json = jsonDecode(await request.readAsString()) as Map<String, dynamic>;
      dto = SetEquipmentTrainingRequest.fromJson(json);
    } on FormatException catch (e) {
      return _badRequest(e.message);
    } catch (_) {
      return _badRequest('Request body must be valid JSON');
    }

    try {
      final List<MemberEquipmentTraining> before =
          await _listTraining.executeForMember(id, entityId: entityId);
      final List<MemberEquipmentTraining> after = await _setTraining.execute(
        memberId: id,
        entityId: entityId,
        assetIds: dto.assetIds,
        trainedOn: dto.trainedOn ?? DateTime.now(),
      );
      final Map<String, dynamic> diff = diffMaps(
        {'equipmentTraining': _trainingSnapshot(before)},
        {'equipmentTraining': _trainingSnapshot(after)},
      );
      if (diff.isNotEmpty) {
        _auditChanges(request)?.set({'memberId': id, ...diff});
      }
      return Response.ok(
        jsonEncode({
          'memberId': id,
          'equipmentTraining': MemberEquipmentTrainingResponse.listToJson(after),
        }),
        headers: _jsonHeaders,
      );
    } on MemberNotFoundException catch (e) {
      return _notFound(e.message);
    } on MemberValidationException catch (e) {
      return _badRequest(e.message);
    }
  }

  /// One audit-friendly line per record: `<asset no> <description> (<date>)`.
  static String _trainingSnapshot(List<MemberEquipmentTraining> training) =>
      training
          .map((t) => '${t.equipment.assetNo} ${t.equipment.description ?? ''} '
              '(${t.trainedOn.toIso8601String().substring(0, 10)})')
          .join('; ');

  /// POST /members
  Future<Response> handleCreate(Request request) async {
    final entityId = _entityId(request);
    if (entityId == null) return _orgRequired();

    final CreateMemberRequest dto;
    try {
      final json = jsonDecode(await request.readAsString()) as Map<String, dynamic>;
      dto = CreateMemberRequest.fromJson(json);
    } on FormatException catch (e) {
      return _badRequest(e.message);
    } catch (_) {
      return _badRequest('Request body must be valid JSON');
    }

    try {
      final member = await _create.execute(
        entityId: entityId,
        firstName: dto.firstName,
        lastName: dto.lastName,
        dateJoined: dto.dateJoined,
        membershipStatus: dto.membershipStatus,
        membershipTypeId: dto.membershipTypeId,
        streetAddress: dto.streetAddress,
        poBox: dto.poBox,
        email: dto.email,
        phone: dto.phone,
        dateOfBirth: dto.dateOfBirth,
        emergencyContactName: dto.emergencyContactName,
        emergencyContactPhone: dto.emergencyContactPhone,
        woodworkingInduction: dto.woodworkingInduction,
        metalworkingInduction: dto.metalworkingInduction,
        gymWaiver: dto.gymWaiver,
      );
      _auditChanges(request)?.set(_snapshot(member));
      return Response(
        201,
        body: MemberResponse.fromEntity(member).toJsonString(),
        headers: _jsonHeaders,
      );
    } on MemberValidationException catch (e) {
      return _badRequest(e.message);
    }
  }

  /// GET /members/:id
  Future<Response> handleGet(Request request, String id) async {
    final entityId = _entityId(request);
    if (entityId == null) return _orgRequired();
    try {
      final member = await _get.execute(id, entityId: entityId);
      final List<MemberEquipmentTraining> training =
          await _listTraining.executeForMember(id, entityId: entityId);
      return Response.ok(
        MemberResponse.fromEntity(member, equipmentTraining: training)
            .toJsonString(),
        headers: _jsonHeaders,
      );
    } on MemberNotFoundException catch (e) {
      return _notFound(e.message);
    }
  }

  /// PUT /members/:id
  Future<Response> handleUpdate(Request request, String id) async {
    final entityId = _entityId(request);
    if (entityId == null) return _orgRequired();

    final CreateMemberRequest dto;
    try {
      final json = jsonDecode(await request.readAsString()) as Map<String, dynamic>;
      dto = CreateMemberRequest.fromJson(json);
    } on FormatException catch (e) {
      return _badRequest(e.message);
    } catch (_) {
      return _badRequest('Request body must be valid JSON');
    }

    Member? before;
    try {
      before = await _get.execute(id, entityId: entityId);
    } catch (_) {}

    try {
      final member = await _update.execute(
        id: id,
        entityId: entityId,
        firstName: dto.firstName,
        lastName: dto.lastName,
        dateJoined: dto.dateJoined,
        membershipStatus: dto.membershipStatus,
        membershipTypeId: dto.membershipTypeId,
        streetAddress: dto.streetAddress,
        poBox: dto.poBox,
        email: dto.email,
        phone: dto.phone,
        dateOfBirth: dto.dateOfBirth,
        emergencyContactName: dto.emergencyContactName,
        emergencyContactPhone: dto.emergencyContactPhone,
        woodworkingInduction: dto.woodworkingInduction,
        metalworkingInduction: dto.metalworkingInduction,
        gymWaiver: dto.gymWaiver,
      );
      if (before != null) {
        final diff = diffMaps(_snapshot(before), _snapshot(member));
        if (diff.isNotEmpty) _auditChanges(request)?.set(diff);
      }
      return Response.ok(
        MemberResponse.fromEntity(member).toJsonString(),
        headers: _jsonHeaders,
      );
    } on MemberNotFoundException catch (e) {
      return _notFound(e.message);
    } on MemberValidationException catch (e) {
      return _badRequest(e.message);
    }
  }

  /// DELETE /members/:id
  Future<Response> handleDelete(Request request, String id) async {
    final entityId = _entityId(request);
    if (entityId == null) return _orgRequired();

    Member? before;
    try {
      before = await _get.execute(id, entityId: entityId);
    } catch (_) {}

    try {
      await _delete.execute(id, entityId: entityId);
      if (before != null) _auditChanges(request)?.set(_snapshot(before));
      return Response(204);
    } on MemberNotFoundException catch (e) {
      return _notFound(e.message);
    }
  }

  /// POST /members/import — bulk-creates members from a JSON array.
  ///
  /// Accepts: `[{ name, dateJoined, membershipStatus, ... }, ...]`
  /// Returns the list of created members on success.
  Future<Response> handleImport(Request request) async {
    final entityId = _entityId(request);
    if (entityId == null) return _orgRequired();

    final List<dynamic> jsonArray;
    try {
      final body = await request.readAsString();
      jsonArray = jsonDecode(body) as List<dynamic>;
    } catch (_) {
      return _badRequest('Request body must be a JSON array');
    }

    final ImportMembersRequest dto;
    try {
      dto = ImportMembersRequest.fromJson(jsonArray);
    } on FormatException catch (e) {
      return _badRequest(e.message);
    }

    try {
      final members = await _import.execute(
        entityId: entityId,
        members: dto.members,
      );
      _auditChanges(request)?.set({'imported': members.length});
      return Response(
        201,
        body: jsonEncode(
          members.map((m) => MemberResponse.fromEntity(m).toJson()).toList(),
        ),
        headers: _jsonHeaders,
      );
    } on MemberValidationException catch (e) {
      return _badRequest(e.message);
    }
  }

  /// POST /members/sync-o365 — pushes members pending an O365 push.
  ///
  /// Processes one batch per call; the client re-invokes this while
  /// `remaining > 0` in the response to fully drain a large backlog.
  Future<Response> handleSyncO365(Request request) async {
    final entityId = _entityId(request);
    if (entityId == null) return _orgRequired();

    try {
      final result = await _syncO365.execute(entityId: entityId);
      _auditChanges(request)?.set({
        'synced': result.synced,
        'failed': result.failed,
        'remaining': result.remaining,
      });
      return Response.ok(
        O365SyncResultResponse.fromResult(result).toJsonString(),
        headers: _jsonHeaders,
      );
    } on O365SyncNotConfiguredException catch (e) {
      return _badRequest(e.message);
    } on O365ContactSyncException catch (e) {
      // The Exchange Online session itself failed (bad certificate, module
      // missing, network error) — no member in this run was attempted.
      return _syncFailed(e.message);
    }
  }

  /// GET /members/available-licenses — Microsoft 365 license SKUs with
  /// spare seats, for the admin to pick from before creating a mailbox.
  /// Read-only: not audited.
  Future<Response> handleAvailableLicenses(Request request) async {
    final entityId = _entityId(request);
    if (entityId == null) return _orgRequired();

    try {
      final licenses = await _availableLicenses.execute(entityId: entityId);
      return Response.ok(
        O365AvailableLicensesResponse(licenses).toJsonString(),
        headers: _jsonHeaders,
      );
    } on O365SyncNotConfiguredException catch (e) {
      return _badRequest(e.message);
    } on O365MailboxException catch (e) {
      return _syncFailed(e.message);
    }
  }

  /// POST /members/:id/create-mailbox — creates a tenant sign-in account
  /// for the member and returns the one-time temporary password. The
  /// password is never persisted or included in the audit trail — only the
  /// resulting address is.
  Future<Response> handleCreateMailbox(Request request, String id) async {
    final entityId = _entityId(request);
    if (entityId == null) return _orgRequired();

    final CreateMailboxRequest dto;
    try {
      final json = jsonDecode(await request.readAsString()) as Map<String, dynamic>;
      dto = CreateMailboxRequest.fromJson(json);
    } on FormatException catch (e) {
      return _badRequest(e.message);
    } catch (_) {
      return _badRequest('Request body must be valid JSON');
    }

    try {
      final result = await _createMailbox.execute(
        memberId: id,
        entityId: entityId,
        licenseSkuId: dto.licenseSkuId,
      );
      _auditChanges(request)?.set({
        'memberId': id,
        'upn': result.upn,
        'licenseAssigned': result.licenseAssigned,
      });
      return Response.ok(
        CreateMailboxResponse.fromResult(result).toJsonString(),
        headers: _jsonHeaders,
      );
    } on MemberNotFoundException catch (e) {
      return _notFound(e.message);
    } on O365SyncNotConfiguredException catch (e) {
      return _badRequest(e.message);
    } on O365MailboxConflictException catch (e) {
      return _conflict(e.message);
    } on O365MailboxException catch (e) {
      return _syncFailed(e.message);
    }
  }

  /// POST /members/:id/rename-mailbox — gives the member's O365 account their
  /// saved name and a new address, keeping the old address as an alias.
  Future<Response> handleRenameMailbox(Request request, String id) async {
    final entityId = _entityId(request);
    if (entityId == null) return _orgRequired();

    final String localPart;
    try {
      final json = jsonDecode(await request.readAsString()) as Map<String, dynamic>;
      localPart = json['localPart'] as String;
    } catch (_) {
      return _badRequest('Request body must be JSON with a localPart string');
    }

    try {
      final result = await _renameMailbox.execute(
        memberId: id,
        entityId: entityId,
        localPart: localPart,
      );
      _auditChanges(request)?.set({
        'memberId': id,
        'o365MailboxUpn': {'from': result.previousUpn, 'to': result.upn},
      });
      return Response.ok(
        jsonEncode({'previousUpn': result.previousUpn, 'upn': result.upn}),
        headers: _jsonHeaders,
      );
    } on MemberValidationException catch (e) {
      return _badRequest(e.message);
    } on MemberNotFoundException catch (e) {
      return _notFound(e.message);
    } on O365SyncNotConfiguredException catch (e) {
      return _badRequest(e.message);
    } on O365MailboxConflictException catch (e) {
      return _conflict(e.message);
    } on O365MailboxException catch (e) {
      return _syncFailed(e.message);
    }
  }

  /// PUT /members/:id/app-role — grants, changes, or revokes the member's
  /// Shedbooks access (their O365 mailbox account's app role). Requires the
  /// member to already have a mailbox — see [SetMemberAppRoleUseCase].
  Future<Response> handleSetAppRole(Request request, String id) async {
    final entityId = _entityId(request);
    if (entityId == null) return _orgRequired();

    final SetAppRoleRequest dto;
    try {
      final json = jsonDecode(await request.readAsString()) as Map<String, dynamic>;
      dto = SetAppRoleRequest.fromJson(json);
    } on FormatException catch (e) {
      return _badRequest(e.message);
    } catch (_) {
      return _badRequest('Request body must be valid JSON');
    }

    try {
      final role = await _setAppRole.execute(
        memberId: id,
        entityId: entityId,
        appRole: dto.role,
        callerEmail: resolveEmail(request),
      );
      _auditChanges(request)?.set({'memberId': id, 'role': role});
      return Response.ok(
        jsonEncode({'memberId': id, 'role': role}),
        headers: _jsonHeaders,
      );
    } on MemberNotFoundException catch (e) {
      return _notFound(e.message);
    } on MemberValidationException catch (e) {
      return _badRequest(e.message);
    } on SelfRoleChangeException catch (e) {
      return _forbidden(e.message);
    } on O365SyncNotConfiguredException catch (e) {
      return _badRequest(e.message);
    } on GraphAppRoleException catch (e) {
      return _syncFailed(e.message);
    }
  }

  // ── Private helpers ────────────────────────────────────────────────────────

  static String? _entityId(Request request) => resolveEntityId(request);

  static AuditChanges? _auditChanges(Request request) =>
      request.context['audit.changes'] as AuditChanges?;

  static Map<String, dynamic> _snapshot(Member m) => {
        'firstName': m.firstName,
        'lastName': m.lastName,
        'dateJoined': m.dateJoined?.toIso8601String().substring(0, 10),
        'membershipStatus': m.membershipStatus,
        'membershipTypeId': m.membershipTypeId,
        'streetAddress': m.streetAddress,
        'poBox': m.poBox,
        'email': m.email,
        'phone': m.phone,
        'dateOfBirth': m.dateOfBirth?.toIso8601String().substring(0, 10),
        'emergencyContactName': m.emergencyContactName,
        'emergencyContactPhone': m.emergencyContactPhone,
        'woodworkingInduction':
            m.woodworkingInduction?.toIso8601String().substring(0, 10),
        'metalworkingInduction':
            m.metalworkingInduction?.toIso8601String().substring(0, 10),
        'gymWaiver': m.gymWaiver?.toIso8601String().substring(0, 10),
      };

  static Response _orgRequired() => Response.unauthorized(
        jsonEncode({'error': 'Organization authentication required'}),
        headers: _jsonHeaders,
      );

  static Response _badRequest(String message) => Response(
        400,
        body: jsonEncode({'error': message}),
        headers: _jsonHeaders,
      );

  static Response _notFound(String message) => Response.notFound(
        jsonEncode({'error': message}),
        headers: _jsonHeaders,
      );

  static Response _conflict(String message) => Response(
        409,
        body: jsonEncode({'error': message}),
        headers: _jsonHeaders,
      );

  static Response _forbidden(String message) => Response.forbidden(
        jsonEncode({'error': message}),
        headers: _jsonHeaders,
      );

  static Response _syncFailed(String message) => Response(
        502,
        body: jsonEncode({'error': message}),
        headers: _jsonHeaders,
      );

  static const Map<String, String> _jsonHeaders = {
    HttpHeaders.contentTypeHeader: 'application/json',
  };
}
