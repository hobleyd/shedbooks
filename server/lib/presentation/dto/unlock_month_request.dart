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

/// Parsed request body for DELETE /locked-months/:monthYear/:bankAccountId.
///
/// Unlocking a month re-opens a closed period for editing, so the caller
/// must say why; the reason is written to the audit log.
class UnlockMonthRequest {
  /// Longest reason accepted, in characters.
  static const int maxReasonLength = 500;

  /// Why the month is being unlocked (trimmed, never empty).
  final String reason;

  /// Creates a request carrying [reason].
  const UnlockMonthRequest({required this.reason});

  /// Parses [json], throwing a [FormatException] when `reason` is missing,
  /// blank or longer than [maxReasonLength].
  factory UnlockMonthRequest.fromJson(Map<String, dynamic> json) {
    final Object? raw = json['reason'];
    final String reason = raw is String ? raw.trim() : '';
    if (reason.isEmpty) {
      throw const FormatException('A reason for unlocking is required');
    }
    if (reason.length > maxReasonLength) {
      throw const FormatException(
          'reason must be at most $maxReasonLength characters');
    }
    return UnlockMonthRequest(reason: reason);
  }
}
