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
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';

import '../models/membership_type_entry.dart';
import '../models/permission_page.dart';
import '../services/api_client.dart';
import '../services/navigation_guard.dart';
import '../services/permission_service.dart';
import '../utils/read_only_field.dart';
import '../widgets/pinned_footer_table.dart';

class _TypeRow {
  /// The saved type, or null for a row added since the last load.
  final MembershipTypeEntry? saved;
  final TextEditingController nameController;

  _TypeRow.fromEntry(MembershipTypeEntry e)
      : saved = e,
        nameController = TextEditingController(text: e.name);

  _TypeRow.blank()
      : saved = null,
        nameController = TextEditingController();

  bool get isNew => saved == null;

  String get name => nameController.text.trim();

  bool get isModified => !isNew && name != saved!.name;

  /// Active members assigned this type (0 for a new row).
  int get memberCount => saved?.memberCount ?? 0;

  void dispose() => nameController.dispose();
}

/// Admin screen listing the membership types members can be assigned on the
/// Membership screen (Ordinary, Active Life, Honorary, ...).
///
/// Changes are batched and sent on Save; navigation is blocked while unsaved
/// changes exist. A type still assigned to members cannot be deleted.
class MembershipTypesScreen extends StatefulWidget {
  const MembershipTypesScreen({super.key});

  @override
  State<MembershipTypesScreen> createState() => _MembershipTypesScreenState();
}

class _MembershipTypesScreenState extends State<MembershipTypesScreen> {
  List<_TypeRow> _rows = [];
  final Set<String> _pendingDeletions = {};
  bool _loading = true;
  bool _saving = false;
  String? _loadError;
  bool _isDirty = false;

  /// Held so [dispose] can clear the dirty flag without looking up the
  /// (by then deactivated) widget tree.
  late final NavigationGuard _navigationGuard;

  @override
  void initState() {
    super.initState();
    _navigationGuard = context.read<NavigationGuard>();
    _load();
  }

  @override
  void dispose() {
    for (final _TypeRow row in _rows) {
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
    try {
      final http.Response res = await context.read<ApiClient>().get('/membership-types');
      if (res.statusCode != 200) throw Exception('Failed to load (${res.statusCode})');
      final List<MembershipTypeEntry> types = (jsonDecode(res.body) as List)
          .map((j) => MembershipTypeEntry.fromJson(j as Map<String, dynamic>))
          .toList();
      if (!mounted) return;
      for (final _TypeRow row in _rows) {
        row.dispose();
      }
      setState(() {
        _rows = types.map(_TypeRow.fromEntry).toList();
        _pendingDeletions.clear();
        _isDirty = false;
        _loading = false;
      });
      _navigationGuard.setDirty(false);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError = '$e';
        _loading = false;
      });
    }
  }

  bool get _canWrite =>
      context.watch<PermissionService>().canWritePage(PermissionPage.adminMembershipTypes);

  void _markDirty() {
    if (_isDirty) return;
    setState(() => _isDirty = true);
    _navigationGuard.setDirty(true);
  }

  void _addRow() {
    setState(() => _rows.add(_TypeRow.blank()));
    _markDirty();
  }

  void _deleteRow(int index) {
    setState(() {
      final _TypeRow row = _rows.removeAt(index);
      if (row.saved != null) _pendingDeletions.add(row.saved!.id);
      row.dispose();
    });
    _markDirty();
  }

  /// Returns the first validation error, or null when every row is valid.
  String? _validate() {
    final Set<String> seen = {};
    for (final _TypeRow row in _rows) {
      if (row.name.isEmpty) return 'Every membership type needs a name';
      if (row.name.length > 100) return '"${row.name}" is longer than 100 characters';
      if (!seen.add(row.name.toLowerCase())) return '"${row.name}" is listed more than once';
    }
    return null;
  }

  /// Throws with the server's error message unless [res] has one of [ok].
  static void _check(http.Response res, Set<int> ok, String action) {
    if (ok.contains(res.statusCode)) return;
    String? message;
    try {
      message = (jsonDecode(res.body) as Map<String, dynamic>)['error'] as String?;
    } catch (_) {}
    throw Exception('$action: ${message ?? 'error ${res.statusCode}'}');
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
      for (final String id in _pendingDeletions) {
        _check(await client.delete('/membership-types/$id'), {204, 404}, 'Delete failed');
      }
      for (final _TypeRow row in _rows.where((r) => r.isModified)) {
        _check(
          await client.put('/membership-types/${row.saved!.id}', jsonEncode({'name': row.name})),
          {200},
          'Rename "${row.saved!.name}" failed',
        );
      }
      for (final _TypeRow row in _rows.where((r) => r.isNew)) {
        _check(
          await client.post('/membership-types', jsonEncode({'name': row.name})),
          {201},
          'Add "${row.name}" failed',
        );
      }
      await _load();
    } catch (e) {
      if (mounted) {
        // Reload so the screen shows what did save before the failure.
        await _load();
        _showSnackbar('$e'.replaceFirst('Exception: ', ''));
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
          _navigationGuard.setDirty(false);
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
        Text('Membership Types', style: Theme.of(context).textTheme.headlineMedium),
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
            SizedBox(width: 280, child: Text('Name', style: headerStyle)),
            const SizedBox(width: 8),
            SizedBox(width: 100, child: Text('Members', style: headerStyle)),
            const SizedBox(width: 48),
          ],
        ),
      ),
      itemCount: _rows.length,
      itemBuilder: (_, i) => _buildRow(i, canWrite),
      emptyMessage: 'No membership types yet. Use "Add type" to create one.',
      footer: TableAddButton(
        label: 'Add type',
        onPressed: (_saving || !canWrite) ? null : _addRow,
      ),
    );
  }

  Widget _buildRow(int index, bool canWrite) {
    final _TypeRow row = _rows[index];
    final bool readOnly = _saving || !canWrite;
    final bool inUse = row.memberCount > 0;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
      child: Row(
        children: [
          SizedBox(
            width: 280,
            child: TextFormField(
              controller: row.nameController,
              readOnly: readOnly,
              maxLength: 100,
              decoration: readOnlyDecoration(
                const InputDecoration(
                  border: OutlineInputBorder(),
                  contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  isDense: true,
                  counterText: '',
                ),
                readOnly: readOnly,
              ),
              onChanged: (_) => _markDirty(),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 100,
            child: Text(row.isNew ? '—' : '${row.memberCount}'),
          ),
          SizedBox(
            width: 40,
            child: IconButton(
              icon: Icon(Icons.delete_outline,
                  color: inUse ? null : Theme.of(context).colorScheme.error),
              onPressed: readOnly || inUse ? null : () => _deleteRow(index),
              tooltip: inUse
                  ? 'Assigned to ${row.memberCount} member(s) — change their type first'
                  : 'Delete',
            ),
          ),
        ],
      ),
    );
  }
}
