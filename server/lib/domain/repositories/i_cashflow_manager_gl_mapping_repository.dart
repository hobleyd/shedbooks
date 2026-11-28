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

import '../entities/cashflow_manager_gl_mapping.dart';

/// Persistence for CashFlow Manager code → GL account mappings.
abstract interface class ICashflowManagerGlMappingRepository {
  /// Every mapping for [entityId], ordered by code.
  Future<List<CashflowManagerGlMapping>> findAll({required String entityId});

  /// Inserts or replaces each of [mappings] for [entityId] in one
  /// transaction. Codes not in [mappings] are left as they are.
  Future<void> upsertAll(List<CashflowManagerGlMapping> mappings,
      {required String entityId});
}
