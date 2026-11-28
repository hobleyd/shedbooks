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

import '../../application/transaction/cashflow_manager_gl_mapping_use_cases.dart';
import '../../domain/entities/cashflow_manager_gl_mapping.dart';
import '../audit_changes.dart';
import '../request_identity.dart';

/// Shelf handlers for /transactions/cfm-gl-mappings — the CashFlow Manager
/// importer's saved code → GL account mappings. Mounted behind the
/// Transactions page permission in the router.
class CashflowManagerMappingHandler {
  final GetCashflowManagerGlMappingsUseCase _get;
  final SaveCashflowManagerGlMappingsUseCase _save;

  const CashflowManagerMappingHandler({
    required GetCashflowManagerGlMappingsUseCase get,
    required SaveCashflowManagerGlMappingsUseCase save,
  })  : _get = get,
        _save = save;

  /// GET — `[{ externalCode, generalLedgerId }]`.
  Future<Response> handleList(Request request) async {
    final String? entityId = resolveEntityId(request);
    if (entityId == null) return _json(401, {'error': 'Organization authentication required'});
    final List<CashflowManagerGlMapping> mappings =
        await _get.execute(entityId: entityId);
    return Response.ok(jsonEncode(mappings.map(_toJson).toList()),
        headers: const {HttpHeaders.contentTypeHeader: 'application/json'});
  }

  /// PUT — body `[{ externalCode, generalLedgerId }]`; upserts each.
  Future<Response> handleSave(Request request) async {
    final String? entityId = resolveEntityId(request);
    if (entityId == null) return _json(401, {'error': 'Organization authentication required'});

    final List<CashflowManagerGlMapping> mappings = [];
    try {
      final Object? body = jsonDecode(await request.readAsString());
      if (body is! List) return _json(400, {'error': 'Body must be an array'});
      for (final Object? item in body) {
        if (item is! Map ||
            item['externalCode'] is! String ||
            item['generalLedgerId'] is! String) {
          return _json(400, {'error': 'Each mapping needs externalCode and generalLedgerId strings'});
        }
        mappings.add(CashflowManagerGlMapping(
          externalCode: item['externalCode'] as String,
          generalLedgerId: item['generalLedgerId'] as String,
        ));
      }
    } on FormatException {
      return _json(400, {'error': 'Request body must be valid JSON'});
    }

    try {
      await _save.execute(mappings, entityId: entityId);
    } on CashflowManagerMappingValidationException catch (e) {
      return _json(400, {'error': e.message});
    }
    (request.context['audit.changes'] as AuditChanges?)?.set({
      'mappings': {for (final m in mappings) m.externalCode.trim(): m.generalLedgerId},
    });
    return handleList(request);
  }

  static Map<String, String> _toJson(CashflowManagerGlMapping m) => {
        'externalCode': m.externalCode,
        'generalLedgerId': m.generalLedgerId,
      };

  static Response _json(int status, Map<String, dynamic> body) => Response(status,
      body: jsonEncode(body),
      headers: const {HttpHeaders.contentTypeHeader: 'application/json'});
}
