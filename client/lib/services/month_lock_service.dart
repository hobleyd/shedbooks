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

import 'package:http/http.dart' as http;

import 'api_client.dart';

/// Locks a month for one bank account, the same way from every screen that
/// offers it (Locked Months admin page, Monthly Report's unlocked-accounts
/// check).
class MonthLockService {
  final ApiClient _client;

  /// Creates a service that talks to the API through [client].
  const MonthLockService(this._client);

  static const List<String> _monthNames = [
    '', 'January', 'February', 'March', 'April', 'May', 'June',
    'July', 'August', 'September', 'October', 'November', 'December',
  ];

  /// Locks [monthYear] (`YYYY-MM`) for [bankAccountId].
  ///
  /// For a term deposit, pass [isTermDeposit]: with [manualClosingCents]
  /// null the server carries the last recorded closing balance over to the
  /// month end; otherwise [manualClosingCents] is saved as the month's
  /// closing balance first. Throws an [Exception] carrying the server's
  /// error message if either call fails.
  Future<void> lockMonth({
    required String monthYear,
    required String bankAccountId,
    bool isTermDeposit = false,
    int? manualClosingCents,
  }) async {
    final List<String> parts = monthYear.split('-');
    final int year = int.parse(parts[0]);
    final int month = int.parse(parts[1]);

    if (isTermDeposit && manualClosingCents != null) {
      final DateTime lastDay = DateTime(year, month + 1, 0);
      final String lastDayStr = '${lastDay.year}-'
          '${lastDay.month.toString().padLeft(2, '0')}-'
          '${lastDay.day.toString().padLeft(2, '0')}';
      final http.Response balanceRes = await _client.post(
        '/closing-bank-balances',
        jsonEncode({
          'bankAccountId': bankAccountId,
          'balanceDate': lastDayStr,
          'balanceCents': manualClosingCents,
          'statementPeriod': '${_monthNames[month]} $year (manual entry)',
        }),
      );
      if (balanceRes.statusCode != 201) {
        throw Exception(
            'Failed to save closing balance: ${_errorOf(balanceRes)}');
      }
    }

    final http.Response res = await _client.post(
      '/locked-months',
      jsonEncode({
        'monthYear': monthYear,
        'bankAccountId': bankAccountId,
        if (isTermDeposit) 'carryOverBalance': manualClosingCents == null,
      }),
    );
    if (res.statusCode != 204) throw Exception(_errorOf(res));
  }

  static String _errorOf(http.Response res) {
    try {
      final Object? body = jsonDecode(res.body);
      if (body is Map && body['error'] != null) return body['error'].toString();
    } catch (_) {
      // Not JSON — fall back to the status code.
    }
    return res.statusCode.toString();
  }
}
