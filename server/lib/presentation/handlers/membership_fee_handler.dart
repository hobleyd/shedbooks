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

import '../../application/membership_fee/delete_membership_fee_use_case.dart';
import '../../application/membership_fee/list_membership_fees_use_case.dart';
import '../../application/membership_fee/set_membership_fee_use_case.dart';
import '../../domain/entities/membership_fee.dart';
import '../../domain/exceptions/membership_fee_exception.dart';
import '../../domain/repositories/i_membership_fee_repository.dart';
import '../audit_changes.dart';
import '../dto/membership_fee_response.dart';
import '../dto/set_membership_fee_request.dart';
import '../request_identity.dart';
import 'handler_diff.dart';

/// Shelf request handlers for the /membership-fees resource.
class MembershipFeeHandler {
  final ListMembershipFeesUseCase _list;
  final SetMembershipFeeUseCase _set;
  final DeleteMembershipFeeUseCase _delete;
  final IMembershipFeeRepository _repository;

  /// Creates the handler. [repository] is read directly only to capture the
  /// "before" state for audit logging.
  const MembershipFeeHandler({
    required ListMembershipFeesUseCase list,
    required SetMembershipFeeUseCase set,
    required DeleteMembershipFeeUseCase delete,
    required IMembershipFeeRepository repository,
  })  : _list = list,
        _set = set,
        _delete = delete,
        _repository = repository;

  /// GET /membership-fees — every active fee, newest year first.
  Future<Response> handleList(Request request) async {
    final String? entityId = resolveEntityId(request);
    if (entityId == null) return _orgRequired();

    final List<MembershipFee> fees = await _list.execute(entityId: entityId);
    return Response.ok(
      jsonEncode(fees.map((f) => MembershipFeeResponse.fromEntity(f).toJson()).toList()),
      headers: _jsonHeaders,
    );
  }

  /// PUT /membership-fees/:year — creates or replaces that year's fee.
  Future<Response> handleSet(Request request, String yearParam) async {
    final String? entityId = resolveEntityId(request);
    if (entityId == null) return _orgRequired();

    final int? year = int.tryParse(yearParam);
    if (year == null) return _badRequest('year must be a whole number');

    final Map<String, dynamic> json;
    try {
      json = jsonDecode(await request.readAsString()) as Map<String, dynamic>;
    } catch (_) {
      return _badRequest('Request body must be valid JSON');
    }

    final SetMembershipFeeRequest dto;
    try {
      dto = SetMembershipFeeRequest.fromJson(json);
    } on FormatException catch (e) {
      return _badRequest(e.message);
    }

    final MembershipFee? before = await _repository.findByYear(year, entityId: entityId);

    try {
      final MembershipFee fee =
          await _set.execute(entityId: entityId, year: year, feeCents: dto.feeCents);
      if (before == null) {
        _auditChanges(request)?.set(_snapshot(fee));
      } else {
        final Map<String, dynamic> diff = diffMaps(_snapshot(before), _snapshot(fee));
        if (diff.isNotEmpty) _auditChanges(request)?.set(diff);
      }
      return Response(
        before == null ? 201 : 200,
        body: MembershipFeeResponse.fromEntity(fee).toJsonString(),
        headers: _jsonHeaders,
      );
    } on MembershipFeeValidationException catch (e) {
      return _badRequest(e.message);
    }
  }

  /// DELETE /membership-fees/:year
  Future<Response> handleDelete(Request request, String yearParam) async {
    final String? entityId = resolveEntityId(request);
    if (entityId == null) return _orgRequired();

    final int? year = int.tryParse(yearParam);
    if (year == null) return _badRequest('year must be a whole number');

    final MembershipFee? before = await _repository.findByYear(year, entityId: entityId);

    try {
      await _delete.execute(year, entityId: entityId);
      if (before != null) _auditChanges(request)?.set(_snapshot(before));
      return Response(204);
    } on MembershipFeeNotFoundException catch (e) {
      return Response.notFound(jsonEncode({'error': e.message}), headers: _jsonHeaders);
    }
  }

  static AuditChanges? _auditChanges(Request r) => r.context['audit.changes'] as AuditChanges?;

  static Map<String, dynamic> _snapshot(MembershipFee f) => {
        'year': f.year,
        'feeCents': f.feeCents,
      };

  static Response _orgRequired() => Response.unauthorized(
        jsonEncode({'error': 'Organization authentication required'}),
        headers: _jsonHeaders,
      );

  static Response _badRequest(String message) =>
      Response(400, body: jsonEncode({'error': message}), headers: _jsonHeaders);

  static const Map<String, String> _jsonHeaders = {
    HttpHeaders.contentTypeHeader: 'application/json',
  };
}
