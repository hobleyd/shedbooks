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
import '../widgets/merge_contacts_dialog.dart';
import '../widgets/pinned_footer_table.dart';

import '../models/contact_entry.dart';
import '../models/permission_action.dart';
import '../models/permission_page.dart';
import '../services/api_client.dart';
import '../services/navigation_guard.dart';
import '../services/permission_service.dart';
import '../services/reference_data_cache.dart';
import '../utils/read_only_field.dart';

/// Which contacts the table shows.
enum _ContactFilter { all, members, others }

enum _AbnLookupState { idle, loading, found, notFound, error }

class _ContactRow {
  final String? id;
  final TextEditingController nameController;
  final TextEditingController abnController;
  final TextEditingController bsbController;
  final TextEditingController accountNumberController;
  final TextEditingController billerCodeController;
  final TextEditingController referenceController;
  final FocusNode nameFocusNode;
  ContactType contactType;
  bool gstRegistered;
  bool isBpay;
  _AbnLookupState abnLookupState;
  final bool isNew;

  /// The member this contact belongs to; their name and type are fixed here.
  final String? memberId;

  /// Invoice address. Not shown here, but a save replaces every field, so it
  /// is passed through unchanged.
  final String? address;
  final String _origName;
  final String? _origAbn;
  final String? _origBsb;
  final String? _origAccountNumber;
  final bool _origIsBpay;
  final String? _origBillerCode;
  final String? _origReference;
  final ContactType _origContactType;
  final bool _origGstRegistered;

  _ContactRow.fromEntry(ContactEntry e)
      : id = e.id,
        nameController = TextEditingController(text: e.name),
        abnController = TextEditingController(text: e.abn ?? ''),
        bsbController = TextEditingController(text: e.bsb ?? ''),
        accountNumberController = TextEditingController(text: e.accountNumber ?? ''),
        billerCodeController = TextEditingController(text: e.bpayBillerCode ?? ''),
        referenceController = TextEditingController(text: e.bpayReference ?? ''),
        nameFocusNode = FocusNode(),
        contactType = e.contactType,
        gstRegistered = e.gstRegistered,
        isBpay = e.isBpay,
        abnLookupState = _AbnLookupState.idle,
        isNew = false,
        memberId = e.memberId,
        address = e.address,
        _origName = e.name,
        _origAbn = e.abn,
        _origBsb = e.bsb,
        _origAccountNumber = e.accountNumber,
        _origIsBpay = e.isBpay,
        _origBillerCode = e.bpayBillerCode,
        _origReference = e.bpayReference,
        _origContactType = e.contactType,
        _origGstRegistered = e.gstRegistered;

  _ContactRow.blank()
      : id = null,
        nameController = TextEditingController(),
        abnController = TextEditingController(),
        bsbController = TextEditingController(),
        accountNumberController = TextEditingController(),
        billerCodeController = TextEditingController(),
        referenceController = TextEditingController(),
        nameFocusNode = FocusNode(),
        contactType = ContactType.person,
        gstRegistered = false,
        isBpay = false,
        abnLookupState = _AbnLookupState.idle,
        isNew = true,
        memberId = null,
        address = null,
        _origName = '',
        _origAbn = null,
        _origBsb = null,
        _origAccountNumber = null,
        _origIsBpay = false,
        _origBillerCode = null,
        _origReference = null,
        _origContactType = ContactType.person,
        _origGstRegistered = false;

  /// Whether this contact belongs to a member.
  bool get isMember => memberId != null;

  /// The row's current values as a [ContactEntry]. Only for saved rows.
  ContactEntry toEntry() => ContactEntry(
        id: id!,
        name: nameController.text,
        contactType: contactType,
        gstRegistered: gstRegistered,
        abn: contactType == ContactType.company ? abnController.text.trim() : null,
        bsb: isBpay ? null : bsbController.text.replaceAll('-', '').trim(),
        accountNumber: isBpay ? null : accountNumberController.text.trim(),
        isBpay: isBpay,
        bpayBillerCode: isBpay ? billerCodeController.text.trim() : null,
        bpayReference: isBpay ? referenceController.text.trim() : null,
        address: address,
        memberId: memberId,
      );

  bool get isModified {
    if (isNew) return false;
    return nameController.text != _origName ||
        abnController.text != (_origAbn ?? '') ||
        bsbController.text != (_origBsb ?? '') ||
        accountNumberController.text != (_origAccountNumber ?? '') ||
        isBpay != _origIsBpay ||
        billerCodeController.text != (_origBillerCode ?? '') ||
        referenceController.text != (_origReference ?? '') ||
        contactType != _origContactType ||
        gstRegistered != _origGstRegistered;
  }

  /// Clears the payment fields that don't apply to the current [isBpay]
  /// selection, enforcing the either/or between bank transfer and BPAY.
  void clearInactivePaymentFields() {
    if (isBpay) {
      bsbController.clear();
      accountNumberController.clear();
    } else {
      billerCodeController.clear();
      referenceController.clear();
    }
  }

  void dispose() {
    nameController.dispose();
    abnController.dispose();
    bsbController.dispose();
    accountNumberController.dispose();
    billerCodeController.dispose();
    referenceController.dispose();
    nameFocusNode.dispose();
  }

  /// The text of whichever "first" payment field (BSB or Biller Code) is
  /// currently active, for sorting.
  String get paymentFieldA =>
      isBpay ? billerCodeController.text : bsbController.text;

  /// The text of whichever "second" payment field (Account No. or
  /// Reference) is currently active, for sorting.
  String get paymentFieldB =>
      isBpay ? referenceController.text : accountNumberController.text;
}

/// Displays the Contacts screen with inline editing.
///
/// Changes are batched and sent on Save. Navigation is blocked while
/// unsaved changes exist.
class ContactsScreen extends StatefulWidget {
  const ContactsScreen({super.key});

  @override
  State<ContactsScreen> createState() => _ContactsScreenState();
}

class _ContactsScreenState extends State<ContactsScreen> {
  List<_ContactRow> _rows = [];
  final Set<String> _pendingDeletions = {};
  final Set<String> _bankDetailsRevealed = {};
  final ScrollController _scrollController = ScrollController();
  bool _loading = true;
  bool _saving = false;
  bool _merging = false;
  String? _loadError;
  bool _isDirty = false;
  int? _sortColumn;
  bool _sortAscending = true;
  final Set<String> _selectedIds = {};
  Set<String> _contactsWithTransactions = {};
  _ContactFilter _filter = _ContactFilter.all;

  // Kept because providers can't be looked up in dispose().
  late final NavigationGuard _navigationGuard;

  /// The rows the filter lets through. New rows always show, so an unsaved
  /// one can't get lost.
  List<_ContactRow> get _visibleRows => switch (_filter) {
        _ContactFilter.all => _rows,
        _ContactFilter.members => _rows.where((r) => r.isNew || r.isMember).toList(),
        _ContactFilter.others => _rows.where((r) => r.isNew || !r.isMember).toList(),
      };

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
    _scrollController.dispose();
    _navigationGuard.setDirty(false);
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
      _saving = false;
      _merging = false;
    });
    try {
      final cache = context.read<ReferenceDataCache>();
      await Future.wait([cache.refreshContacts(), cache.refreshTransactions()]);
      if (!mounted) return;

      if (cache.contactsStatus == LoadStatus.error) {
        setState(() {
          _loadError = cache.contactsError ?? 'Failed to load';
          _loading = false;
        });
        return;
      }

      final entries = cache.contacts;

      final contactsWithTxns = <String>{
        for (final t in cache.transactions) t.contactId,
      };

      for (final row in _rows) {
        row.dispose();
      }
      setState(() {
        _rows = entries.map(_ContactRow.fromEntry).toList();
        _pendingDeletions.clear();
        _selectedIds.clear();
        _bankDetailsRevealed.clear();
        _contactsWithTransactions = contactsWithTxns;
        _isDirty = false;
        _loading = false;
        _applySort();
      });
      context.read<NavigationGuard>().setDirty(false);
    } catch (e) {
      if (mounted) {
        setState(() {
          _loadError = 'Failed to load: $e';
          _loading = false;
        });
      }
    }
  }

  void _applySort() {
    if (_sortColumn == null) return;
    _rows.sort((a, b) {
      final int cmp;
      switch (_sortColumn) {
        case 0:
          cmp = a.nameController.text
              .toLowerCase()
              .compareTo(b.nameController.text.toLowerCase());
        case 1:
          cmp = a.abnController.text.compareTo(b.abnController.text);
        case 2:
          cmp = a.contactType.name.compareTo(b.contactType.name);
        case 3:
          cmp = (a.gstRegistered ? 1 : 0).compareTo(b.gstRegistered ? 1 : 0);
        case 4:
          cmp = a.paymentFieldA.compareTo(b.paymentFieldA);
        case 5:
          cmp = a.paymentFieldB.compareTo(b.paymentFieldB);
        default:
          return 0;
      }
      return _sortAscending ? cmp : -cmp;
    });
  }

  Widget _colHeader(String label, int col,
      {MainAxisAlignment align = MainAxisAlignment.start}) {
    final isActive = _sortColumn == col;
    return InkWell(
      onTap: () => setState(() {
        if (_sortColumn == col) {
          _sortAscending = !_sortAscending;
        } else {
          _sortColumn = col;
          _sortAscending = true;
        }
        _applySort();
      }),
      borderRadius: BorderRadius.circular(4),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 2),
        child: Row(
          mainAxisAlignment: align,
          children: [
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context)
                    .textTheme
                    .labelLarge
                    ?.copyWith(fontWeight: FontWeight.bold),
              ),
            ),
            if (isActive) ...[
              const SizedBox(width: 2),
              Icon(
                _sortAscending
                    ? Icons.arrow_upward_rounded
                    : Icons.arrow_downward_rounded,
                size: 12,
                color: Theme.of(context).colorScheme.primary,
              ),
            ],
          ],
        ),
      ),
    );
  }

  void _markDirty() {
    if (_isDirty) return;
    setState(() => _isDirty = true);
    context.read<NavigationGuard>().setDirty(true);
  }

  void _addRow() {
    final newRow = _ContactRow.blank();
    setState(() => _rows.add(newRow));
    _markDirty();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
      newRow.nameFocusNode.requestFocus();
    });
  }

  void _deleteRow(_ContactRow row) {
    setState(() {
      _rows.remove(row);
      if (!row.isNew && row.id != null) {
        _pendingDeletions.add(row.id!);
      }
      row.dispose();
    });
    _markDirty();
  }

  Future<void> _lookupAbn(_ContactRow row) async {
    final abn = row.abnController.text.trim();
    if (!RegExp(r'^\d{11}$').hasMatch(abn)) return;

    setState(() => row.abnLookupState = _AbnLookupState.loading);

    try {
      final res =
          await context.read<ApiClient>().get('/abn-lookup?abn=$abn');
      if (!mounted) return;

      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final found = data['found'] as bool;
        if (!found) {
          setState(() => row.abnLookupState = _AbnLookupState.notFound);
          return;
        }
        setState(() {
          row.gstRegistered = data['gstRegistered'] as bool;
          row.abnLookupState = _AbnLookupState.found;
        });
        _markDirty();
      } else {
        setState(() => row.abnLookupState = _AbnLookupState.error);
      }
    } catch (_) {
      if (mounted) setState(() => row.abnLookupState = _AbnLookupState.error);
    }
  }

  Future<void> _discard() => _load();

  /// Reports a problem with [row], showing every row first if the filter
  /// hides it.
  void _showRowError(_ContactRow row, String message) {
    if (!_visibleRows.contains(row)) setState(() => _filter = _ContactFilter.all);
    _showSnackbar('Row ${_visibleRows.indexOf(row) + 1}: $message');
  }

  Future<void> _save() async {
    for (final row in _rows) {
      if (row.nameController.text.trim().isEmpty) {
        _showRowError(row, 'name must not be empty');
        return;
      }
      if (row.contactType == ContactType.company) {
        final abn = row.abnController.text.trim();
        if (!RegExp(r'^\d{11}$').hasMatch(abn)) {
          _showRowError(row, 'ABN must be 11 digits for a company');
          return;
        }
      }
      if (row.isBpay) {
        final billerCode = row.billerCodeController.text.trim();
        if (billerCode.isNotEmpty && !RegExp(r'^\d{3,10}$').hasMatch(billerCode)) {
          _showRowError(row, 'BPAY biller code must be 3-10 digits');
          return;
        }
        final reference = row.referenceController.text.trim();
        if (reference.isNotEmpty && !RegExp(r'^\d{2,20}$').hasMatch(reference)) {
          _showRowError(row, 'BPAY reference must be 2-20 digits');
          return;
        }
      }
    }

    setState(() => _saving = true);

    try {
      final client = context.read<ApiClient>();

      for (final id in List<String>.from(_pendingDeletions)) {
        final res = await client.delete('/contacts/$id');
        if (res.statusCode != 204) {
          throw Exception(
              _errorMessage(res.body, 'Delete failed (${res.statusCode})'));
        }
        _pendingDeletions.remove(id);
      }

      for (final row in _rows) {
        if (!row.isNew && !row.isModified) continue;

        final isCompany = row.contactType == ContactType.company;
        final body = jsonEncode({
          'name': row.nameController.text.trim(),
          'contactType': row.contactType.name,
          'gstRegistered': row.gstRegistered,
          if (isCompany) 'abn': row.abnController.text.trim(),
          'bsb': row.isBpay
              ? ''
              : row.bsbController.text.replaceAll('-', '').trim(),
          'accountNumber':
              row.isBpay ? '' : row.accountNumberController.text.trim(),
          'isBpay': row.isBpay,
          'bpayBillerCode':
              row.isBpay ? row.billerCodeController.text.trim() : '',
          'bpayReference':
              row.isBpay ? row.referenceController.text.trim() : '',
          'address': row.address,
        });

        if (row.isNew) {
          final res = await client.post('/contacts', body);
          if (res.statusCode != 201) {
            throw Exception(
                _errorMessage(res.body, 'Create failed (${res.statusCode})'));
          }
        } else {
          final res = await client.put('/contacts/${row.id}', body);
          if (res.statusCode != 200) {
            throw Exception(
                _errorMessage(res.body, 'Update failed (${res.statusCode})'));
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

  String _errorMessage(String body, String fallback) {
    try {
      final json = jsonDecode(body) as Map<String, dynamic>;
      return json['error'] as String? ?? fallback;
    } catch (_) {
      return fallback;
    }
  }

  Future<void> _mergeContacts() async {
    if (_selectedIds.length < 2) return;

    final List<ContactEntry> selected = [
      for (final row in _rows)
        if (row.id != null && _selectedIds.contains(row.id)) row.toEntry(),
    ];
    if (selected.where((c) => c.isMember).length > 1) {
      _showSnackbar('These contacts belong to different members, so they can\'t be merged. '
          'If a member is entered twice, delete the duplicate on the Membership screen first.');
      return;
    }

    final String? keepId = await showDialog<String>(
      context: context,
      builder: (_) => MergeContactsDialog(contacts: selected),
    );
    if (keepId == null || !mounted) return;
    final List<String> mergeIds = [
      for (final ContactEntry c in selected)
        if (c.id != keepId) c.id,
    ];

    setState(() => _merging = true);

    try {
      final body = jsonEncode({'keepId': keepId, 'mergeIds': mergeIds});
      final res = await context.read<ApiClient>().post('/contacts/merge', body);
      if (!mounted) return;
      if (res.statusCode == 200) {
        await _load();
      } else {
        setState(() => _merging = false);
        _showSnackbar(_errorMessage(res.body, 'Merge failed (${res.statusCode})'));
      }
    } catch (e) {
      if (mounted) {
        setState(() => _merging = false);
        _showSnackbar('Merge failed: $e');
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

  @override
  Widget build(BuildContext context) {
    return PopScope(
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
    );
  }

  Widget _buildTitleRow() {
    final busy = _saving || _merging;
    final bool canEdit = context.watch<PermissionService>().canWritePage(PermissionPage.adminContacts);
    return Row(
      children: [
        Text('Contacts', style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(width: 24),
        SegmentedButton<_ContactFilter>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: _ContactFilter.all, label: Text('All')),
            ButtonSegment(value: _ContactFilter.members, label: Text('Members')),
            ButtonSegment(value: _ContactFilter.others, label: Text('Others')),
          ],
          selected: {_filter},
          onSelectionChanged: (Set<_ContactFilter> s) => setState(() => _filter = s.first),
        ),
        const Spacer(),
        if (_selectedIds.length >= 2 && canEdit) ...[
          FilledButton.icon(
            onPressed: busy ? null : _mergeContacts,
            icon: _merging
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Colors.white),
                  )
                : const Icon(Icons.merge_outlined, size: 18),
            label: Text('Merge ${_selectedIds.length}'),
          ),
          const SizedBox(width: 8),
        ],
        if (_isDirty && !_loading && canEdit) ...[
          OutlinedButton(
            onPressed: busy ? null : _discard,
            child: const Text('Discard'),
          ),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: busy ? null : _save,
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
            Text(
              _loadError!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            const SizedBox(height: 16),
            FilledButton(onPressed: _load, child: const Text('Retry')),
          ],
        ),
      );
    }
    return _buildTable();
  }

  Widget _buildTable() {
    final bool canEdit = context.watch<PermissionService>().canWritePage(PermissionPage.adminContacts);
    final List<_ContactRow> rows = _visibleRows;
    return PinnedFooterTable(
      header: _buildTableHeader(),
      controller: _scrollController,
      itemCount: rows.length,
      itemBuilder: (_, i) => _buildTableRow(rows[i]),
      emptyMessage: _rows.isEmpty
          ? 'No contacts yet. Use "Add contact" to create one.'
          : 'No contacts match this filter.',
      footer: TableAddButton(
        label: 'Add contact',
        onPressed: (_saving || !canEdit) ? null : _addRow,
      ),
    );
  }

  Widget _buildTableHeader() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          const SizedBox(width: 40),
          Expanded(child: _colHeader('Name', 0)),
          const SizedBox(width: 8),
          SizedBox(width: 160, child: _colHeader('Type', 2)),
          const SizedBox(width: 8),
          SizedBox(width: 130, child: _colHeader('ABN', 1)),
          const SizedBox(width: 8),
          SizedBox(width: 90, child: _colHeader('BSB / Biller', 4)),
          const SizedBox(width: 8),
          SizedBox(width: 120, child: _colHeader('Acc No. / Ref', 5)),
          const SizedBox(width: 8),
          const SizedBox(width: 32), // bank reveal toggle
          const SizedBox(width: 8),
          SizedBox(
            width: 64,
            child: Center(
              child: Text(
                'BPAY',
                style: Theme.of(context)
                    .textTheme
                    .labelLarge
                    ?.copyWith(fontWeight: FontWeight.bold),
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 128,
            child: _colHeader('GST Registered', 3,
                align: MainAxisAlignment.center),
          ),
          const SizedBox(width: 48), // delete
          const SizedBox(width: 40), // view transactions
        ],
      ),
    );
  }

  Widget _buildTableRow(_ContactRow row) {
    final isCompany = row.contactType == ContactType.company;
    final isSelected = row.id != null && _selectedIds.contains(row.id);
    final hasTxns = row.id != null && _contactsWithTransactions.contains(row.id);
    final busy = _saving || _merging;
    final permissions = context.watch<PermissionService>();
    final bool canEdit = permissions.canWritePage(PermissionPage.adminContacts);
    final bool canRevealBankDetails =
        permissions.canPerform(PermissionAction.contactsRevealBankDetails);

    final hasBankDetails = row.isBpay
        ? row.billerCodeController.text.isNotEmpty ||
            row.referenceController.text.isNotEmpty
        : row.bsbController.text.isNotEmpty ||
            row.accountNumberController.text.isNotEmpty;
    final rowKey = row.id ?? '';
    final bankHidden =
        !row.isNew && hasBankDetails && !_bankDetailsRevealed.contains(rowKey);
    // Existing rows carry hidden encrypted data a contributor can't see, so
    // only a role with contactsTogglePaymentMethod may switch payment method
    // on them (server also enforces this — see ContactHandler.handleUpdate).
    // New rows have nothing hidden.
    final bool canTogglePaymentMethod = canEdit &&
        (row.isNew || permissions.canPerform(PermissionAction.contactsTogglePaymentMethod));

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: 40,
            child: Checkbox(
              value: isSelected,
              onChanged: (row.id == null || busy)
                  ? null
                  : (v) => setState(() {
                        if (v == true) {
                          _selectedIds.add(row.id!);
                        } else {
                          _selectedIds.remove(row.id!);
                        }
                      }),
            ),
          ),
          Expanded(
            child: TextFormField(
              controller: row.nameController,
              focusNode: row.nameFocusNode,
              readOnly: _saving || !canEdit || row.isMember,
              decoration: readOnlyDecoration(InputDecoration(
                border: const OutlineInputBorder(),
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                isDense: true,
                suffixIcon: row.isMember ? const _MemberBadge() : null,
                suffixIconConstraints: const BoxConstraints(),
              ), readOnly: _saving || !canEdit || row.isMember),
              onChanged: (_) => _markDirty(),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 160,
            child: InputDecorator(
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                contentPadding:
                    EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                isDense: true,
              ),
              child: DropdownButton<ContactType>(
                value: row.contactType,
                isExpanded: true,
                isDense: true,
                underline: const SizedBox.shrink(),
                items: const [
                  DropdownMenuItem(
                    value: ContactType.person,
                    child: Text('Person'),
                  ),
                  DropdownMenuItem(
                    value: ContactType.company,
                    child: Text('Company'),
                  ),
                ],
                onChanged: (_saving || !canEdit || row.isMember)
                    ? null
                    : (value) {
                        if (value == null) return;
                        setState(() {
                          row.contactType = value;
                          if (value == ContactType.person) {
                            row.gstRegistered = false;
                            row.abnController.clear();
                            row.abnLookupState = _AbnLookupState.idle;
                          }
                        });
                        _markDirty();
                      },
              ),
            ),
          ),
          const SizedBox(width: 8),
          _buildAbnField(row, isCompany),
          const SizedBox(width: 8),
          if (bankHidden)
            _buildBankMask(90, '•••-•••')
          else if (row.isBpay)
            SizedBox(
              width: 90,
              child: TextFormField(
                controller: row.billerCodeController,
                readOnly: _saving || !canEdit,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(10),
                ],
                decoration: readOnlyDecoration(const InputDecoration(
                  border: OutlineInputBorder(),
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  isDense: true,
                  hintText: 'Biller code',
                ), readOnly: _saving || !canEdit),
                onChanged: (_) => _markDirty(),
              ),
            )
          else
            SizedBox(
              width: 90,
              child: TextFormField(
                controller: row.bsbController,
                readOnly: _saving || !canEdit,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[\d-]')),
                  LengthLimitingTextInputFormatter(7),
                ],
                decoration: readOnlyDecoration(const InputDecoration(
                  border: OutlineInputBorder(),
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  isDense: true,
                  hintText: 'XXX-XXX',
                ), readOnly: _saving || !canEdit),
                onChanged: (_) => _markDirty(),
              ),
            ),
          const SizedBox(width: 8),
          if (bankHidden)
            _buildBankMask(120, '••••••••••')
          else if (row.isBpay)
            SizedBox(
              width: 120,
              child: TextFormField(
                controller: row.referenceController,
                readOnly: _saving || !canEdit,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(20),
                ],
                decoration: readOnlyDecoration(const InputDecoration(
                  border: OutlineInputBorder(),
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  isDense: true,
                  hintText: 'Reference',
                ), readOnly: _saving || !canEdit),
                onChanged: (_) => _markDirty(),
              ),
            )
          else
            SizedBox(
              width: 120,
              child: TextFormField(
                controller: row.accountNumberController,
                readOnly: _saving || !canEdit,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(10),
                ],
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
            width: 32,
            child: hasBankDetails && !row.isNew
                ? AnimatedRotation(
                    turns: bankHidden ? 0 : 0.5,
                    duration: const Duration(milliseconds: 300),
                    child: IconButton(
                      iconSize: 18,
                      padding: EdgeInsets.zero,
                      icon: const Icon(Icons.autorenew),
                      tooltip:
                          bankHidden ? 'Show bank details' : 'Hide bank details',
                      onPressed: canRevealBankDetails
                          ? () => setState(() {
                                if (bankHidden) {
                                  _bankDetailsRevealed.add(rowKey);
                                } else {
                                  _bankDetailsRevealed.remove(rowKey);
                                }
                              })
                          : null,
                    ),
                  )
                : const SizedBox.shrink(),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 64,
            child: Center(
              child: Checkbox(
                value: row.isBpay,
                onChanged: (_saving || !canTogglePaymentMethod)
                    ? null
                    : (v) {
                        setState(() {
                          row.isBpay = v ?? false;
                          row.clearInactivePaymentFields();
                        });
                        _markDirty();
                      },
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 128,
            child: Center(
              child: Checkbox(
                value: row.gstRegistered,
                onChanged: (_saving || !isCompany || !canEdit)
                    ? null
                    : (v) {
                        setState(() => row.gstRegistered = v ?? false);
                        _markDirty();
                      },
              ),
            ),
          ),
          SizedBox(
            width: 48,
            child: IconButton(
              icon: Icon(
                Icons.delete_outline,
                color: hasTxns || row.isMember
                    ? Theme.of(context)
                        .colorScheme
                        .onSurface
                        .withValues(alpha: 0.38)
                    : Theme.of(context).colorScheme.error,
              ),
              onPressed: (busy || hasTxns || row.isMember || !canEdit)
                  ? null
                  : () => _deleteRow(row),
              tooltip: row.isMember
                  ? 'Cannot delete: contact is a member'
                  : hasTxns
                      ? 'Cannot delete: contact has transactions'
                      : 'Delete',
            ),
          ),
          SizedBox(
            width: 40,
            child: IconButton(
              icon: Icon(
                Icons.receipt_long_outlined,
                size: 18,
                color: (row.id == null || _isDirty)
                    ? Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.38)
                    : Theme.of(context).colorScheme.primary,
              ),
              onPressed: (row.id == null || _isDirty)
                  ? null
                  : () {
                      final contact = ContactEntry(
                        id: row.id!,
                        name: row.nameController.text,
                        contactType: row.contactType,
                        gstRegistered: row.gstRegistered,
                        abn: row.contactType == ContactType.company
                            ? row.abnController.text.trim()
                            : null,
                      );
                      context.go('/transactions', extra: contact);
                    },
              tooltip: _isDirty
                  ? 'Save or discard changes first'
                  : 'View transactions',
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBankMask(double width, String placeholder) {
    return SizedBox(
      width: width,
      child: InputDecorator(
        decoration: const InputDecoration(
          border: OutlineInputBorder(),
          contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          isDense: true,
        ),
        child: Text(
          placeholder,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.4),
            letterSpacing: 3,
          ),
        ),
      ),
    );
  }

  Widget _buildAbnField(_ContactRow row, bool isCompany) {
    final bool canEdit = context.watch<PermissionService>().canWritePage(PermissionPage.adminContacts);
    Widget? suffixIcon;
    switch (row.abnLookupState) {
      case _AbnLookupState.loading:
        suffixIcon = const Padding(
          padding: EdgeInsets.all(10),
          child: SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        );
      case _AbnLookupState.found:
        suffixIcon = const Icon(Icons.check_circle_outline,
            color: Colors.green, size: 18);
      case _AbnLookupState.notFound:
        suffixIcon = Icon(Icons.cancel_outlined,
            color: Theme.of(context).colorScheme.error, size: 18);
      case _AbnLookupState.error:
        suffixIcon = const Icon(Icons.warning_amber_outlined,
            color: Colors.orange, size: 18);
      case _AbnLookupState.idle:
        suffixIcon = null;
    }

    return SizedBox(
      width: 130,
      child: TextFormField(
        controller: row.abnController,
        readOnly: _saving || !isCompany || !canEdit,
        keyboardType: TextInputType.number,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(11),
        ],
        onChanged: (isCompany && canEdit)
            ? (value) {
                setState(() => row.abnLookupState = _AbnLookupState.idle);
                _markDirty();
                if (value.length == 11) _lookupAbn(row);
              }
            : null,
        decoration: readOnlyDecoration(InputDecoration(
          border: const OutlineInputBorder(),
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          isDense: true,
          hintText: isCompany ? '11 digits' : '—',
          suffixIcon: suffixIcon,
        ), readOnly: _saving || !isCompany || !canEdit),
      ),
    );
  }
}

/// Marks a contact that belongs to a member, inside its name field.
class _MemberBadge extends StatelessWidget {
  const _MemberBadge();

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return Tooltip(
      message: 'A member\'s name is changed on the Membership screen',
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 8),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: cs.secondaryContainer,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          'Member',
          style: Theme.of(context)
              .textTheme
              .labelSmall
              ?.copyWith(color: cs.onSecondaryContainer),
        ),
      ),
    );
  }
}
