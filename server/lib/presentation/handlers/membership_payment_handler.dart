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

import '../../application/member/get_membership_payment_status_use_case.dart';
import '../dto/membership_payment_status_response.dart';
import '../request_identity.dart';

/// Shelf handler for GET /members/membership-payments (read-only, so no
/// audit changes are recorded).
class MembershipPaymentHandler {
  final GetMembershipPaymentStatusUseCase _getStatus;

  /// Creates the handler.
  const MembershipPaymentHandler({required GetMembershipPaymentStatusUseCase getStatus})
      : _getStatus = getStatus;

  /// GET /members/membership-payments — each member's latest fully-paid
  /// year, plus paying contacts that match no member.
  Future<Response> handleGet(Request request) async {
    final String? entityId = resolveEntityId(request);
    if (entityId == null) {
      return Response.unauthorized(
        jsonEncode({'error': 'Organization authentication required'}),
        headers: _jsonHeaders,
      );
    }
    final MembershipPaymentStatus status = await _getStatus.execute(entityId: entityId);
    return Response.ok(
      MembershipPaymentStatusResponse(status).toJsonString(),
      headers: _jsonHeaders,
    );
  }

  static const Map<String, String> _jsonHeaders = {
    HttpHeaders.contentTypeHeader: 'application/json',
  };
}
