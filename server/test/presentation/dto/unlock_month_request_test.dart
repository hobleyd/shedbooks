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

import 'package:test/test.dart';

import 'package:shedbooks_server/presentation/dto/unlock_month_request.dart';

void main() {
  group('UnlockMonthRequest.fromJson', () {
    test('trims and keeps the reason', () {
      // Arrange
      final Map<String, dynamic> json = {'reason': '  Late bank fee  '};

      // Act
      final UnlockMonthRequest dto = UnlockMonthRequest.fromJson(json);

      // Assert
      expect(dto.reason, 'Late bank fee');
    });

    test('rejects a missing reason', () {
      // Arrange
      final Map<String, dynamic> json = {};

      // Act & Assert
      expect(() => UnlockMonthRequest.fromJson(json),
          throwsA(isA<FormatException>()));
    });

    test('rejects a blank reason', () {
      // Arrange
      final Map<String, dynamic> json = {'reason': '   '};

      // Act & Assert
      expect(() => UnlockMonthRequest.fromJson(json),
          throwsA(isA<FormatException>()));
    });

    test('rejects a non-string reason', () {
      // Arrange
      final Map<String, dynamic> json = {'reason': 42};

      // Act & Assert
      expect(() => UnlockMonthRequest.fromJson(json),
          throwsA(isA<FormatException>()));
    });

    test('rejects a reason longer than the limit', () {
      // Arrange
      final Map<String, dynamic> json = {
        'reason': 'x' * (UnlockMonthRequest.maxReasonLength + 1),
      };

      // Act & Assert
      expect(() => UnlockMonthRequest.fromJson(json),
          throwsA(isA<FormatException>()));
    });
  });
}
