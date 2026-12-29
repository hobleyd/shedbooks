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

import '../../domain/entities/general_ledger.dart';
import '../../domain/exceptions/general_ledger_exception.dart';
import '../../domain/repositories/i_general_ledger_repository.dart';

/// Updates an existing general ledger account.
class UpdateGeneralLedgerUseCase {
  final IGeneralLedgerRepository _repository;

  const UpdateGeneralLedgerUseCase(this._repository);

  /// Updates account [id]. A changed [parentId] must be an active account of
  /// the same entity and direction, and not [id] itself or beneath it.
  Future<GeneralLedger> execute({
    required String id,
    required String entityId,
    required String label,
    required String description,
    required bool gstApplicable,
    required GlDirection direction,
    String? parentId,
  }) async {
    if (label.trim().isEmpty) {
      throw const GeneralLedgerValidationException('Label must not be empty');
    }
    if (description.trim().isEmpty) {
      throw const GeneralLedgerValidationException('Description must not be empty');
    }

    if (parentId != null) {
      await _validateParent(id, entityId, direction, parentId);
    }

    return _repository.update(
      id: id,
      entityId: entityId,
      label: label.trim(),
      description: description.trim(),
      gstApplicable: gstApplicable,
      direction: direction,
      parentId: parentId,
    );
  }

  Future<void> _validateParent(
      String id, String entityId, GlDirection direction, String parentId) async {
    final Map<String, GeneralLedger> byId = {
      for (final GeneralLedger g in await _repository.findAll(entityId: entityId)) g.id: g,
    };
    // An unchanged parent is left alone, so old data never blocks other edits.
    if (byId[id]?.parentId == parentId) return;

    final GeneralLedger? parent = byId[parentId];
    if (parent == null) {
      throw const GeneralLedgerValidationException('Parent account not found');
    }
    if (parent.direction != direction) {
      throw const GeneralLedgerValidationException(
          'An account and its parent must both be Money In or both be Money Out');
    }
    final Set<String> seen = {};
    for (GeneralLedger? a = parent; a != null && seen.add(a.id); a = byId[a.parentId]) {
      if (a.id == id) {
        throw const GeneralLedgerValidationException(
            'An account cannot be moved under itself or one of its sub-accounts');
      }
    }
  }
}
