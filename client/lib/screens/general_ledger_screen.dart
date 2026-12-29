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

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';
import '../widgets/pinned_footer_table.dart';

import '../models/general_ledger_entry.dart';
import '../models/permission_page.dart';
import '../services/api_client.dart';
import '../services/navigation_guard.dart';
import '../services/permission_service.dart';
import '../services/reference_data_cache.dart';
import '../utils/formatters.dart';
import '../utils/read_only_field.dart';
import '../widgets/general_ledger_pdf_report.dart';
import '../widgets/move_gl_account_dialog.dart';

/// A row in the editable general ledger table.
class _GlRow {
  final String? id;
  final TextEditingController labelController;
  final TextEditingController descriptionController;
  final FocusNode labelFocusNode;
  bool gstApplicable;
  GlDirection direction;

  /// Current parent account ID; null means top-level.
  String? parentId;

  final bool isNew;
  final String _origLabel;
  final String _origDescription;
  final bool _origGstApplicable;
  final GlDirection _origDirection;
  final String? _origParentId;

  _GlRow.fromEntry(GeneralLedgerEntry e)
      : id = e.id,
        labelController = TextEditingController(text: e.label),
        descriptionController = TextEditingController(text: e.description),
        labelFocusNode = FocusNode(),
        gstApplicable = e.gstApplicable,
        direction = e.direction,
        parentId = e.parentId,
        isNew = false,
        _origLabel = e.label,
        _origDescription = e.description,
        _origGstApplicable = e.gstApplicable,
        _origDirection = e.direction,
        _origParentId = e.parentId;

  _GlRow.blank({required this.direction, this.parentId})
      : id = null,
        labelController = TextEditingController(),
        descriptionController = TextEditingController(),
        labelFocusNode = FocusNode(),
        gstApplicable = false,
        isNew = true,
        _origLabel = '',
        _origDescription = '',
        _origGstApplicable = false,
        _origDirection = direction,
        _origParentId = parentId;

  bool get isModified =>
      !isNew &&
      (labelController.text != _origLabel ||
          descriptionController.text != _origDescription ||
          gstApplicable != _origGstApplicable ||
          direction != _origDirection ||
          parentId != _origParentId);

  void dispose() {
    labelController.dispose();
    descriptionController.dispose();
    labelFocusNode.dispose();
  }
}

/// Displays the General Ledger chart of accounts with inline editing,
/// split into Money In and Money Out tabs. Accounts are displayed as a tree
/// based on their parent/child relationships.
class GeneralLedgerScreen extends StatefulWidget {
  const GeneralLedgerScreen({super.key});

  @override
  State<GeneralLedgerScreen> createState() => _GeneralLedgerScreenState();
}

class _GeneralLedgerScreenState extends State<GeneralLedgerScreen> {
  List<_GlRow> _rows = [];
  final Set<String> _pendingDeletions = {};
  bool _loading = true;
  bool _saving = false;
  String? _loadError;
  bool _isDirty = false;

  /// Kept because `context` can't be used to look it up in [dispose].
  late final NavigationGuard _navigationGuard;

  @override
  void initState() {
    super.initState();
    _navigationGuard = context.read<NavigationGuard>();
    _load();
  }

  @override
  void dispose() {
    for (final row in _rows) {
      row.dispose();
    }
    _navigationGuard.setDirty(false);
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
      _saving = false;
    });
    final cache = context.read<ReferenceDataCache>();
    await cache.refreshGl();
    if (!mounted) return;
    if (cache.glStatus == LoadStatus.error) {
      setState(() {
        _loadError = cache.glError ?? 'Failed to load';
        _loading = false;
      });
      return;
    }
    for (final row in _rows) {
      row.dispose();
    }
    setState(() {
      _rows = cache.glEntries.map(_GlRow.fromEntry).toList();
      _pendingDeletions.clear();
      _isDirty = false;
      _loading = false;
    });
    context.read<NavigationGuard>().setDirty(false);
  }

  void _markDirty() {
    if (_isDirty) return;
    setState(() => _isDirty = true);
    context.read<NavigationGuard>().setDirty(true);
  }

  void _addRow(GlDirection direction, {String? parentId}) {
    final newRow = _GlRow.blank(direction: direction, parentId: parentId);
    setState(() => _rows.add(newRow));
    _markDirty();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => newRow.labelFocusNode.requestFocus(),
    );
  }

  /// Lets the user put [row] under another account and relabel it. Like
  /// every other edit here, nothing is sent until Save.
  Future<void> _moveRow(_GlRow row) async {
    GeneralLedgerEntry entryOf(_GlRow r) => GeneralLedgerEntry(
          id: r.id!,
          label: r.labelController.text,
          description: r.descriptionController.text,
          gstApplicable: r.gstApplicable,
          direction: r.direction,
          parentId: r.parentId,
        );
    final GlAccountMove? move = await showDialog<GlAccountMove>(
      context: context,
      builder: (_) => MoveGlAccountDialog(
        account: entryOf(row),
        accounts: _rows.where((r) => r.id != null).map(entryOf).toList(),
      ),
    );
    if (move == null || !mounted) return;
    setState(() {
      row.parentId = move.parentId;
      row.labelController.text = move.label;
    });
    if (row.isModified) _markDirty();
  }

  void _deleteRow(_GlRow row) {
    setState(() {
      _rows.remove(row);
      if (!row.isNew && row.id != null) {
        _pendingDeletions.add(row.id!);
      }
      row.dispose();
    });
    _markDirty();
  }

  Future<void> _discard() => _load();

  Future<void> _save() async {
    for (int i = 0; i < _rows.length; i++) {
      if (_rows[i].labelController.text.trim().isEmpty) {
        _showSnackbar('Row ${i + 1}: label must not be empty');
        return;
      }
      if (_rows[i].descriptionController.text.trim().isEmpty) {
        _showSnackbar('Row ${i + 1}: description must not be empty');
        return;
      }
    }

    setState(() => _saving = true);

    try {
      final client = context.read<ApiClient>();

      for (final id in List<String>.from(_pendingDeletions)) {
        final res = await client.delete('/general-ledger/$id');
        if (res.statusCode == 409) {
          throw Exception(
              'Cannot delete — account has child accounts. Remove or reassign children first.');
        }
        if (res.statusCode != 204) {
          throw Exception('Delete failed (${res.statusCode})');
        }
        _pendingDeletions.remove(id);
      }

      for (final row in _rows) {
        final body = jsonEncode({
          'label': row.labelController.text.trim(),
          'description': row.descriptionController.text.trim(),
          'gstApplicable': row.gstApplicable,
          'direction':
              row.direction == GlDirection.moneyIn ? 'moneyIn' : 'moneyOut',
          'parentId': row.parentId,
        });
        if (row.isNew) {
          final res = await client.post('/general-ledger', body);
          if (res.statusCode != 201) {
            throw Exception('Create failed (${res.statusCode})');
          }
        } else if (row.isModified) {
          final res = await client.put('/general-ledger/${row.id}', body);
          if (res.statusCode != 200) {
            String reason = '${res.statusCode}';
            try {
              reason = (jsonDecode(res.body) as Map<String, dynamic>)['error'] as String;
            } catch (_) {
              // Not a JSON error body, so the status code has to do.
            }
            throw Exception('Update failed ($reason)');
          }
        }
      }

      await _load();
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        _showSnackbar('Save failed: $e');
      }
    }
  }

  void _showSnackbar(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  /// Opens the browser print dialog with every saved account, Money In and
  /// Money Out together. Unsaved edits are not included.
  Future<void> _generatePdf() async {
    final ReferenceDataCache cache = context.read<ReferenceDataCache>();
    await cache.refreshEntityDetails();
    final doc = GeneralLedgerPdfReport.build(
      accounts: cache.glEntries,
      entityName: cache.entityDetails?.name ?? '',
      asOf: Formatters.formatDateShort(DateTime.now()),
    );
    await Printing.layoutPdf(onLayout: (_) async => doc.save());
  }

  Future<bool> _confirmLeave() async {
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Unsaved changes'),
        content: const Text('Leave without saving?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Stay'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Leave'),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  /// Flattens [rows] into a depth-ordered list for tree rendering.
  ///
  /// Children are inserted immediately after their parent. Rows whose parentId
  /// does not match any sibling (orphans, cross-direction refs) appear at depth 0.
  List<({_GlRow row, int depth})> _buildTreeItems(List<_GlRow> rows) {
    final byId = <String, _GlRow>{
      for (final r in rows)
        if (r.id != null) r.id!: r,
    };
    final visited = <_GlRow>{};
    final result = <({_GlRow row, int depth})>[];

    void visit(_GlRow row, int depth) {
      if (visited.contains(row)) return;
      visited.add(row);
      result.add((row: row, depth: depth));
      for (final r in rows) {
        if (r.parentId != null && r.parentId == row.id) visit(r, depth + 1);
      }
    }

    for (final row in rows) {
      final hasValidParent =
          row.parentId != null && byId.containsKey(row.parentId);
      if (!hasValidParent) visit(row, 0);
    }

    return result;
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: PopScope(
        canPop: !_isDirty,
        onPopInvokedWithResult: (didPop, _) async {
          if (didPop) return;
          final leave = await _confirmLeave();
          if (leave && mounted) {
            context.read<NavigationGuard>().setDirty(false);
            context.pop();
          }
        },
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildTitleRow(),
              const SizedBox(height: 16),
              Expanded(child: _buildBody()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTitleRow() {
    final bool canEdit =
        context.watch<PermissionService>().canWritePage(PermissionPage.adminGeneralLedger);
    return Row(
      children: [
        Text(
          'General Ledger',
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        const Spacer(),
        if (!_loading && _loadError == null)
          Tooltip(
            message: _isDirty ? 'Prints the saved accounts, not unsaved changes' : '',
            child: OutlinedButton.icon(
              onPressed: _saving ? null : _generatePdf,
              icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
              label: const Text('PDF'),
            ),
          ),
        if (_isDirty && !_loading && canEdit) ...[
          const SizedBox(width: 8),
          OutlinedButton(
            onPressed: _saving ? null : _discard,
            child: const Text('Discard'),
          ),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Text('Save'),
          ),
        ],
      ],
    );
  }

  Widget _buildBody() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_loadError != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SelectableText(
              _loadError!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            const SizedBox(height: 16),
            FilledButton(onPressed: _load, child: const Text('Retry')),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const TabBar(
          tabs: [
            Tab(text: 'Money In'),
            Tab(text: 'Money Out'),
          ],
        ),
        const SizedBox(height: 8),
        Expanded(
          child: TabBarView(
            children: [
              _buildTable(GlDirection.moneyIn),
              _buildTable(GlDirection.moneyOut),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTable(GlDirection direction) {
    final dirRows = _rows.where((r) => r.direction == direction).toList();
    final treeItems = _buildTreeItems(dirRows);
    final bool canEdit =
        context.watch<PermissionService>().canWritePage(PermissionPage.adminGeneralLedger);

    return PinnedFooterTable(
      header: _buildTableHeader(),
      itemCount: treeItems.length,
      itemBuilder: (_, i) => _buildTableRow(
        treeItems[i].row,
        treeItems[i].depth,
        direction,
      ),
      emptyMessage: 'No entries yet. Use "Add entry" to create one.',
      footer: TableAddButton(
        label: 'Add entry',
        onPressed: (_saving || !canEdit) ? null : () => _addRow(direction),
      ),
    );
  }

  Widget _buildTableHeader() {
    final labelStyle = Theme.of(context)
        .textTheme
        .labelLarge
        ?.copyWith(fontWeight: FontWeight.bold);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
      child: Row(
        children: [
          SizedBox(width: 200, child: Text('Label', style: labelStyle)),
          const SizedBox(width: 8),
          Expanded(child: Text('Description', style: labelStyle)),
          const SizedBox(width: 8),
          SizedBox(
            width: 80,
            child: Center(child: Text('GST', style: labelStyle)),
          ),
          const SizedBox(width: 144),
        ],
      ),
    );
  }

  Widget _buildTableRow(_GlRow row, int depth, GlDirection direction) {
    final bool canEdit =
        context.watch<PermissionService>().canWritePage(PermissionPage.adminGeneralLedger);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // Label — indented by depth to show hierarchy.
          SizedBox(
            width: 200,
            child: Padding(
              padding: EdgeInsets.only(left: depth * 16.0),
              child: TextFormField(
                controller: row.labelController,
                focusNode: row.labelFocusNode,
                readOnly: _saving || !canEdit,
                decoration: readOnlyDecoration(const InputDecoration(
                  border: OutlineInputBorder(),
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  isDense: true,
                ), readOnly: _saving || !canEdit),
                onChanged: (_) => _markDirty(),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextFormField(
              controller: row.descriptionController,
              readOnly: _saving || !canEdit,
              decoration: readOnlyDecoration(const InputDecoration(
                border: OutlineInputBorder(),
                contentPadding:
                    EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                isDense: true,
              ), readOnly: _saving || !canEdit),
              onChanged: (_) => _markDirty(),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 80,
            child: Center(
              child: Checkbox(
                value: row.gstApplicable,
                onChanged: (_saving || !canEdit)
                    ? null
                    : (v) {
                        setState(() => row.gstApplicable = v ?? false);
                        _markDirty();
                      },
              ),
            ),
          ),
          SizedBox(
            width: 48,
            child: IconButton(
              icon: const Icon(Icons.add_circle_outline),
              onPressed: (_saving || !canEdit || row.id == null)
                  ? null
                  : () => _addRow(direction, parentId: row.id),
              tooltip: 'Add child account',
            ),
          ),
          SizedBox(
            width: 48,
            child: IconButton(
              icon: const Icon(Icons.drive_file_move_outlined),
              onPressed:
                  (_saving || !canEdit || row.id == null) ? null : () => _moveRow(row),
              tooltip: 'Move under another account',
            ),
          ),
          SizedBox(
            width: 48,
            child: IconButton(
              icon: Icon(
                Icons.delete_outline,
                color: Theme.of(context).colorScheme.error,
              ),
              onPressed: (_saving || !canEdit) ? null : () => _deleteRow(row),
              tooltip: 'Delete',
            ),
          ),
        ],
      ),
    );
  }
}
