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

import '../../application/membership_type/create_membership_type_use_case.dart';
import '../../application/membership_type/delete_membership_type_use_case.dart';
import '../../application/membership_type/list_membership_types_use_case.dart';
import '../../application/membership_type/update_membership_type_use_case.dart';
import '../../domain/entities/membership_type.dart';
import '../../domain/exceptions/membership_type_exception.dart';
import '../../domain/repositories/i_membership_type_repository.dart';
import '../audit_changes.dart';
import '../dto/membership_type_request.dart';
import '../dto/membership_type_response.dart';
import '../request_identity.dart';
import 'handler_diff.dart';

/// Shelf request handlers for the /membership-types resource. [handleList]
/// also serves GET /members/membership-types for the Membership screen.
class MembershipTypeHandler {
  final ListMembershipTypesUseCase _list;
  final CreateMembershipTypeUseCase _create;
  final UpdateMembershipTypeUseCase _update;
  final DeleteMembershipTypeUseCase _delete;
  final IMembershipTypeRepository _repository;

  static final RegExp _uuidPattern = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
    caseSensitive: false,
  );

  /// Creates the handler. [repository] is read directly only to capture the
  /// "before" state for audit logging.
  const MembershipTypeHandler({
    required ListMembershipTypesUseCase list,
    required CreateMembershipTypeUseCase create,
    required UpdateMembershipTypeUseCase update,
    required DeleteMembershipTypeUseCase delete,
    required IMembershipTypeRepository repository,
  })  : _list = list,
        _create = create,
        _update = update,
        _delete = delete,
        _repository = repository;

  /// GET /membership-types — every active type, ordered by name.
  Future<Response> handleList(Request request) async {
    final String? entityId = resolveEntityId(request);
    if (entityId == null) return _orgRequired();

    final List<MembershipType> types = await _list.execute(entityId: entityId);
    return Response.ok(
      jsonEncode(types.map((t) => MembershipTypeResponse.fromEntity(t).toJson()).toList()),
      headers: _jsonHeaders,
    );
  }

  /// POST /membership-types
  Future<Response> handleCreate(Request request) async {
    final String? entityId = resolveEntityId(request);
    if (entityId == null) return _orgRequired();

    final MembershipTypeRequest dto;
    try {
      dto = await _readBody(request);
    } on FormatException catch (e) {
      return _error(400, e.message);
    }

    try {
      final MembershipType type = await _create.execute(entityId: entityId, name: dto.name);
      _auditChanges(request)?.set(_snapshot(type));
      return Response(
        201,
        body: MembershipTypeResponse.fromEntity(type).toJsonString(),
        headers: _jsonHeaders,
      );
    } on MembershipTypeValidationException catch (e) {
      return _error(400, e.message);
    } on MembershipTypeDuplicateNameException catch (e) {
      return _error(409, e.message);
    }
  }

  /// PUT /membership-types/:id — renames the type.
  Future<Response> handleUpdate(Request request, String id) async {
    final String? entityId = resolveEntityId(request);
    if (entityId == null) return _orgRequired();
    if (!_uuidPattern.hasMatch(id)) return _error(400, 'id must be a UUID');

    final MembershipTypeRequest dto;
    try {
      dto = await _readBody(request);
    } on FormatException catch (e) {
      return _error(400, e.message);
    }

    final MembershipType? before = await _repository.findById(id, entityId: entityId);

    try {
      final MembershipType type =
          await _update.execute(id, entityId: entityId, name: dto.name);
      if (before != null) {
        final Map<String, dynamic> diff = diffMaps(_snapshot(before), _snapshot(type));
        if (diff.isNotEmpty) _auditChanges(request)?.set(diff);
      }
      return Response.ok(
        MembershipTypeResponse.fromEntity(type).toJsonString(),
        headers: _jsonHeaders,
      );
    } on MembershipTypeValidationException catch (e) {
      return _error(400, e.message);
    } on MembershipTypeNotFoundException catch (e) {
      return _error(404, e.message);
    } on MembershipTypeDuplicateNameException catch (e) {
      return _error(409, e.message);
    }
  }

  /// DELETE /membership-types/:id — refused (409) while members have it.
  Future<Response> handleDelete(Request request, String id) async {
    final String? entityId = resolveEntityId(request);
    if (entityId == null) return _orgRequired();
    if (!_uuidPattern.hasMatch(id)) return _error(400, 'id must be a UUID');

    try {
      final MembershipType deleted = await _delete.execute(id, entityId: entityId);
      _auditChanges(request)?.set(_snapshot(deleted));
      return Response(204);
    } on MembershipTypeNotFoundException catch (e) {
      return _error(404, e.message);
    } on MembershipTypeInUseException catch (e) {
      return _error(409, e.message);
    }
  }

  static Future<MembershipTypeRequest> _readBody(Request request) async {
    final Object? json;
    try {
      json = jsonDecode(await request.readAsString());
    } catch (_) {
      throw const FormatException('Request body must be valid JSON');
    }
    if (json is! Map<String, dynamic>) {
      throw const FormatException('Request body must be a JSON object');
    }
    return MembershipTypeRequest.fromJson(json);
  }

  static AuditChanges? _auditChanges(Request r) => r.context['audit.changes'] as AuditChanges?;

  static Map<String, dynamic> _snapshot(MembershipType t) => {'name': t.name};

  static Response _orgRequired() => Response.unauthorized(
        jsonEncode({'error': 'Organization authentication required'}),
        headers: _jsonHeaders,
      );

  static Response _error(int status, String message) =>
      Response(status, body: jsonEncode({'error': message}), headers: _jsonHeaders);

  static const Map<String, String> _jsonHeaders = {
    HttpHeaders.contentTypeHeader: 'application/json',
  };
}
