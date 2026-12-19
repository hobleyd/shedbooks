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
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../models/membership_fee_entry.dart';
import '../models/permission_page.dart';
import '../services/api_client.dart';
import '../services/navigation_guard.dart';
import '../services/permission_service.dart';
import '../utils/read_only_field.dart';
import '../widgets/pinned_footer_table.dart';

class _FeeRow {
  /// The year as last saved, or null for a row added since the last load.
  final int? savedYear;
  final int? _savedFeeCents;
  final TextEditingController yearController;
  final TextEditingController feeController; // dollars, e.g. "70"

  _FeeRow.fromEntry(MembershipFeeEntry e)
      : savedYear = e.year,
        _savedFeeCents = e.feeCents,
        yearController = TextEditingController(text: '${e.year}'),
        feeController =
            TextEditingController(text: MembershipFeeEntry.formatDollars(e.feeCents));

  _FeeRow.blank()
      : savedYear = null,
        _savedFeeCents = null,
        yearController = TextEditingController(),
        feeController = TextEditingController();

  bool get isNew => savedYear == null;

  int? get year => int.tryParse(yearController.text.trim());

  int? get feeCents => MembershipFeeEntry.parseDollars(feeController.text);

  bool get isModified => !isNew && (year != savedYear || feeCents != _savedFeeCents);

  void dispose() {
    yearController.dispose();
    feeController.dispose();
  }
}

/// Admin screen that sets the annual membership fee for each year.
///
/// Fees are stored in cents on the server and shown in dollars. Changes are
/// batched and sent on Save; navigation is blocked while unsaved changes
/// exist.
class MembershipFeesScreen extends StatefulWidget {
  const MembershipFeesScreen({super.key});

  @override
  State<MembershipFeesScreen> createState() => _MembershipFeesScreenState();
}

class _MembershipFeesScreenState extends State<MembershipFeesScreen> {
  List<_FeeRow> _rows = [];
  final Set<int> _pendingDeletions = {};
  bool _loading = true;
  bool _saving = false;
  String? _loadError;
  bool _isDirty = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final _FeeRow row in _rows) {
      row.dispose();
    }
    context.read<NavigationGuard>().setDirty(false);
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
      _saving = false;
    });
    try {
      final res = await context.read<ApiClient>().get('/membership-fees');
      if (res.statusCode != 200) throw Exception('Failed to load (${res.statusCode})');
      final List<MembershipFeeEntry> fees = (jsonDecode(res.body) as List)
          .map((j) => MembershipFeeEntry.fromJson(j as Map<String, dynamic>))
          .toList();
      if (!mounted) return;
      for (final _FeeRow row in _rows) {
        row.dispose();
      }
      setState(() {
        _rows = fees.map(_FeeRow.fromEntry).toList();
        _pendingDeletions.clear();
        _isDirty = false;
        _loading = false;
      });
      context.read<NavigationGuard>().setDirty(false);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError = '$e';
        _loading = false;
      });
    }
  }

  bool get _canWrite =>
      context.watch<PermissionService>().canWritePage(PermissionPage.adminMembershipFees);

  void _markDirty() {
    if (_isDirty) return;
    setState(() => _isDirty = true);
    context.read<NavigationGuard>().setDirty(true);
  }

  void _addRow() {
    final int nextYear = _rows
        .map((r) => r.year ?? 0)
        .fold<int>(DateTime.now().year - 1, (a, b) => b > a ? b : a) + 1;
    final _FeeRow row = _FeeRow.blank()..yearController.text = '$nextYear';
    setState(() => _rows.insert(0, row));
    _markDirty();
  }

  void _deleteRow(int index) {
    setState(() {
      final _FeeRow row = _rows.removeAt(index);
      if (row.savedYear != null) _pendingDeletions.add(row.savedYear!);
      row.dispose();
    });
    _markDirty();
  }

  /// Returns the first validation error, or null when every row is valid.
  String? _validate() {
    final Set<int> seen = {};
    for (final _FeeRow row in _rows) {
      final int? year = row.year;
      if (year == null || year < 2000 || year > 2100) {
        return 'Year "${row.yearController.text}" must be between 2000 and 2100';
      }
      if (!seen.add(year)) return 'Year $year is listed more than once';
      if (row.feeCents == null) {
        return '$year: fee must be a dollar amount, e.g. 70 or 65.50';
      }
    }
    return null;
  }

  Future<void> _save() async {
    final String? error = _validate();
    if (error != null) {
      _showSnackbar(error);
      return;
    }

    setState(() => _saving = true);
    try {
      final ApiClient client = context.read<ApiClient>();
      final Set<int> keptYears = _rows.map((r) => r.year!).toSet();

      // A row whose year was edited frees up its old year.
      final Set<int> deletions = {
        ..._pendingDeletions,
        for (final _FeeRow r in _rows)
          if (r.isModified && r.savedYear != r.year) r.savedYear!,
      }.difference(keptYears);

      for (final int year in deletions) {
        final res = await client.delete('/membership-fees/$year');
        if (res.statusCode != 204 && res.statusCode != 404) {
          throw Exception('Delete $year failed (${res.statusCode})');
        }
      }

      for (final _FeeRow row in _rows) {
        if (!row.isNew && !row.isModified) continue;
        final res = await client.put(
          '/membership-fees/${row.year}',
          jsonEncode({'feeCents': row.feeCents}),
        );
        if (res.statusCode != 200 && res.statusCode != 201) {
          throw Exception('Save ${row.year} failed (${res.statusCode})');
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

  Future<bool> _confirmLeave() async {
    final bool? result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Unsaved changes'),
        content: const Text('Leave without saving?'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Stay')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Leave')),
        ],
      ),
    );
    return result ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final bool canWrite = _canWrite;
    return PopScope(
      canPop: !_isDirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final bool leave = await _confirmLeave();
        if (leave && context.mounted) {
          context.read<NavigationGuard>().setDirty(false);
          context.pop();
        }
      },
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildTitleRow(canWrite),
            const SizedBox(height: 16),
            Expanded(child: _buildBody(canWrite)),
          ],
        ),
      ),
    );
  }

  Widget _buildTitleRow(bool canWrite) {
    return Row(
      children: [
        Text('Membership Fees', style: Theme.of(context).textTheme.headlineMedium),
        const Spacer(),
        if (_isDirty && !_loading && canWrite) ...[
          OutlinedButton(
            onPressed: _saving ? null : _load,
            child: const Text('Discard'),
          ),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                : const Text('Save'),
          ),
        ],
      ],
    );
  }

  Widget _buildBody(bool canWrite) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_loadError != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_loadError!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            const SizedBox(height: 16),
            FilledButton(onPressed: _load, child: const Text('Retry')),
          ],
        ),
      );
    }
    final TextStyle? headerStyle = Theme.of(context).textTheme.labelLarge;
    return PinnedFooterTable(
      header: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        child: Row(
          children: [
            SizedBox(width: 120, child: Text('Year', style: headerStyle)),
            const SizedBox(width: 8),
            SizedBox(width: 160, child: Text('Annual Fee', style: headerStyle)),
            const SizedBox(width: 48),
          ],
        ),
      ),
      itemCount: _rows.length,
      itemBuilder: (_, i) => _buildRow(i, canWrite),
      emptyMessage: 'No fees yet. Use "Add year" to create one.',
      footer: TableAddButton(
        label: 'Add year',
        onPressed: (_saving || !canWrite) ? null : _addRow,
      ),
    );
  }

  Widget _buildRow(int index, bool canWrite) {
    final _FeeRow row = _rows[index];
    final bool readOnly = _saving || !canWrite;
    InputDecoration decoration({String? prefixText}) => readOnlyDecoration(
          InputDecoration(
            border: const OutlineInputBorder(),
            contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            isDense: true,
            prefixText: prefixText,
          ),
          readOnly: readOnly,
        );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
      child: Row(
        children: [
          SizedBox(
            width: 120,
            child: TextFormField(
              controller: row.yearController,
              readOnly: readOnly,
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(4),
              ],
              decoration: decoration(),
              onChanged: (_) => _markDirty(),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 160,
            child: TextFormField(
              controller: row.feeController,
              readOnly: readOnly,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
              decoration: decoration(prefixText: r'$ '),
              onChanged: (_) => _markDirty(),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 40,
            child: IconButton(
              icon: Icon(Icons.delete_outline, color: Theme.of(context).colorScheme.error),
              onPressed: readOnly ? null : () => _deleteRow(index),
              tooltip: 'Delete',
            ),
          ),
        ],
      ),
    );
  }
}
