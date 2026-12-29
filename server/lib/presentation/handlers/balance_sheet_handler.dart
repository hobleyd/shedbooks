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

import '../../application/balance_sheet/get_balance_sheet_use_case.dart';
import '../../application/balance_sheet/save_balance_sheet_items_use_case.dart';
import '../../domain/entities/balance_sheet.dart';
import '../../domain/exceptions/balance_sheet_exception.dart';
import '../../domain/repositories/i_balance_sheet_repository.dart';
import '../audit_changes.dart';
import '../dto/balance_sheet_response.dart';
import '../dto/save_balance_sheet_items_request.dart';
import '../request_identity.dart';

/// Shelf request handlers for the /balance-sheet resource.
class BalanceSheetHandler {
  final GetBalanceSheetUseCase _get;
  final SaveBalanceSheetItemsUseCase _save;
  final IBalanceSheetRepository _repository;

  /// Creates the handler. [repository] is read directly only to capture the
  /// "before" state for audit logging.
  const BalanceSheetHandler({
    required GetBalanceSheetUseCase get,
    required SaveBalanceSheetItemsUseCase save,
    required IBalanceSheetRepository repository,
  })  : _get = get,
        _save = save,
        _repository = repository;

  /// GET /balance-sheet/:date — the balance sheet as at that date.
  Future<Response> handleGet(Request request, String dateParam) async {
    final String? entityId = resolveEntityId(request);
    if (entityId == null) return _orgRequired();
    final DateTime? date = _parseDate(dateParam);
    if (date == null) return _badRequest('date must be a real date as YYYY-MM-DD');
    return _sheet(date, entityId);
  }

  /// PUT /balance-sheet/:date — replaces the figures typed in for that date
  /// and returns the updated balance sheet.
  Future<Response> handleSave(Request request, String dateParam) async {
    final String? entityId = resolveEntityId(request);
    if (entityId == null) return _orgRequired();
    final DateTime? date = _parseDate(dateParam);
    if (date == null) return _badRequest('date must be a real date as YYYY-MM-DD');

    final Object? json;
    try {
      json = jsonDecode(await request.readAsString());
    } on FormatException {
      return _badRequest('Request body must be valid JSON');
    }
    try {
      final SaveBalanceSheetItemsRequest dto = SaveBalanceSheetItemsRequest.fromJson(json);
      final List<BalanceSheetItem> before =
          await _repository.findItems(date, entityId: entityId);
      await _save.execute(date, dto.items, entityId: entityId);
      _auditChanges(request)?.set({
        'balanceDate': dateParam,
        'items': {
          'from': BalanceSheetResponse.itemsToJson(before),
          'to': BalanceSheetResponse.itemsToJson(dto.items),
        },
      });
    } on FormatException catch (e) {
      return _badRequest(e.message);
    } on BalanceSheetValidationException catch (e) {
      return _badRequest(e.message);
    }
    return _sheet(date, entityId);
  }

  Future<Response> _sheet(DateTime date, String entityId) async => Response.ok(
        jsonEncode(
            BalanceSheetResponse.toJson(await _get.execute(date, entityId: entityId))),
        headers: _jsonHeaders,
      );

  /// Parses a strict `YYYY-MM-DD`; null for anything else, including dates
  /// that don't exist (Dart would roll 31 June over into July).
  static DateTime? _parseDate(String s) {
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(s)) return null;
    final DateTime? d = DateTime.tryParse('${s}T00:00:00Z');
    return d != null && d.toIso8601String().startsWith(s) ? d : null;
  }

  static AuditChanges? _auditChanges(Request r) => r.context['audit.changes'] as AuditChanges?;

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
