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

import 'package:excel/excel.dart' hide Border, TextSpan;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';

import '../auth/app_role.dart';
import '../auth/auth_state.dart';
import '../models/contact_gl_filter.dart';
import '../models/equipment_training.dart';
import '../models/member_entry.dart';
import '../models/membership_payment_status.dart';
import '../models/membership_type_entry.dart';
import '../models/permission_action.dart';
import '../models/permission_page.dart';
import '../services/api_client.dart';
import '../services/navigation_guard.dart';
import '../services/permission_service.dart';
import '../services/reference_data_cache.dart';
import '../utils/formatters.dart';
import '../utils/membership_status.dart';
import '../widgets/link_payer_dialog.dart';
import '../widgets/member_contacts_pdf_report.dart';
import '../widgets/pdf_report_components.dart';
import '../widgets/pinned_footer_table.dart';
import '../widgets/rename_mailbox_dialog.dart';

// ── Date format helpers ────────────────────────────────────────────────────

/// Converts ISO date (YYYY-MM-DD) to display format (DD/MM/YYYY).
String _isoToDisplay(String iso) {
  if (iso.isEmpty) return '';
  final parts = iso.split('-');
  if (parts.length == 3) return '${parts[2]}/${parts[1]}/${parts[0]}';
  return iso;
}

/// Converts display format (DD/MM/YYYY) back to ISO (YYYY-MM-DD) for the API.
String _displayToIso(String display) {
  if (display.isEmpty) return '';
  final parts = display.split('/');
  if (parts.length == 3) return '${parts[2]}-${parts[1]}-${parts[0]}';
  return display;
}

String _isoDate(DateTime dt) =>
    '${dt.year.toString().padLeft(4, '0')}-'
    '${dt.month.toString().padLeft(2, '0')}-'
    '${dt.day.toString().padLeft(2, '0')}';

/// A row in the membership table — wraps a [MemberEntry] with editing state.
class _MemberRow {
  final String? id;
  final TextEditingController lastNameCtrl;
  final TextEditingController firstNameCtrl;
  final TextEditingController dateJoinedCtrl;
  final TextEditingController statusCtrl;
  final TextEditingController streetCtrl;
  final TextEditingController poBoxCtrl;
  final TextEditingController emailCtrl;
  final TextEditingController phoneCtrl;
  final TextEditingController dobCtrl;
  final TextEditingController emergencyNameCtrl;
  final TextEditingController emergencyPhoneCtrl;
  final TextEditingController gymWaiverCtrl;
  final FocusNode firstNameFocus;
  final FocusNode lastNameFocus;

  /// Selected membership type id, or null for none (edited by a dropdown,
  /// so a plain field rather than a controller).
  String? membershipTypeId;

  // Read-only/derived — set by the server, not editable here, so plain
  // fields rather than controllers (no dirty-check/toRequestJson/reset).
  final DateTime? o365SyncedAt;
  final DateTime? o365SyncFailedAt;
  final String? o365MailboxUpn;
  final String? suggestedO365Upn;
  final String? shedbooksAppRole;

  /// Saved equipment training (equipment + date), as shown in the table.
  final List<EquipmentTraining> training;

  /// Asset ids ticked as trained in the edit panel. Starts as the saved set;
  /// saved through its own endpoint (not [toRequestJson]).
  final Set<String> trainedAssetIds;

  // Legacy per-shop induction dates (ISO, or null). No longer editable —
  // replaced by per-equipment [training] — but PUT /members/:id replaces
  // every field, so they are passed through unchanged in [toRequestJson].
  final String? woodworkingInduction;
  final String? metalworkingInduction;

  /// Latest fully-paid membership year from Membership (4-2010-90)
  /// payments, or null when none — set after loading, not editable.
  int? paidThroughYear;

  /// Contacts whose Membership payments are matched to this member — set
  /// after loading. Empty when the member has made no such payments.
  List<String> payerContactIds = const [];

  /// The status shown in the table (see [effectiveMembershipStatus]).
  String get effectiveStatus => effectiveMembershipStatus(statusCtrl.text, paidThroughYear);

  /// Whether this member hasn't paid for the current year (see
  /// [isMembershipOverdue]).
  bool isOverdue(DateTime now) => isMembershipOverdue(effectiveStatus, now);

  // Originals for dirty-check
  final String _origLastName;
  final String _origFirstName;
  final String _origDateJoined;
  final String _origStatus;
  final String? _origMembershipTypeId;
  final String _origStreet;
  final String _origPoBox;
  final String _origEmail;
  final String _origPhone;
  final String _origDob;
  final String _origEmergencyName;
  final String _origEmergencyPhone;
  final Set<String> _origTrainedAssetIds;
  final String _origGymWaiver;

  _MemberRow.blank()
      : id = null,
        lastNameCtrl = TextEditingController(),
        firstNameCtrl = TextEditingController(),
        dateJoinedCtrl = TextEditingController(),
        statusCtrl = TextEditingController(),
        streetCtrl = TextEditingController(),
        poBoxCtrl = TextEditingController(),
        emailCtrl = TextEditingController(),
        phoneCtrl = TextEditingController(),
        dobCtrl = TextEditingController(),
        emergencyNameCtrl = TextEditingController(),
        emergencyPhoneCtrl = TextEditingController(),
        gymWaiverCtrl = TextEditingController(),
        firstNameFocus = FocusNode(),
        lastNameFocus = FocusNode(),
        membershipTypeId = null,
        o365SyncedAt = null,
        o365SyncFailedAt = null,
        o365MailboxUpn = null,
        suggestedO365Upn = null,
        shedbooksAppRole = null,
        training = const [],
        trainedAssetIds = {},
        woodworkingInduction = null,
        metalworkingInduction = null,
        _origLastName = '',
        _origFirstName = '',
        _origDateJoined = '',
        _origStatus = '',
        _origMembershipTypeId = null,
        _origStreet = '',
        _origPoBox = '',
        _origEmail = '',
        _origPhone = '',
        _origDob = '',
        _origEmergencyName = '',
        _origEmergencyPhone = '',
        _origTrainedAssetIds = const {},
        _origGymWaiver = '';

  _MemberRow.fromEntry(MemberEntry e)
      : id = e.id,
        lastNameCtrl = TextEditingController(text: e.lastName),
        firstNameCtrl = TextEditingController(text: e.firstName),
        // Date controllers store DD/MM/YYYY for display; toRequestJson converts back.
        dateJoinedCtrl =
            TextEditingController(text: _isoToDisplay(e.dateJoined ?? '')),
        statusCtrl =
            TextEditingController(text: e.membershipStatus ?? ''),
        streetCtrl = TextEditingController(text: e.streetAddress ?? ''),
        poBoxCtrl = TextEditingController(text: e.poBox ?? ''),
        emailCtrl = TextEditingController(text: e.email ?? ''),
        phoneCtrl = TextEditingController(text: e.phone ?? ''),
        dobCtrl =
            TextEditingController(text: _isoToDisplay(e.dateOfBirth ?? '')),
        emergencyNameCtrl =
            TextEditingController(text: e.emergencyContactName ?? ''),
        emergencyPhoneCtrl =
            TextEditingController(text: e.emergencyContactPhone ?? ''),
        gymWaiverCtrl =
            TextEditingController(text: _isoToDisplay(e.gymWaiver ?? '')),
        firstNameFocus = FocusNode(),
        lastNameFocus = FocusNode(),
        membershipTypeId = e.membershipTypeId,
        o365SyncedAt = e.o365SyncedAt,
        o365SyncFailedAt = e.o365SyncFailedAt,
        o365MailboxUpn = e.o365MailboxUpn,
        suggestedO365Upn = e.suggestedO365Upn,
        shedbooksAppRole = e.shedbooksAppRole,
        training = e.equipmentTraining,
        trainedAssetIds =
            e.equipmentTraining.map((t) => t.equipment.assetId).toSet(),
        woodworkingInduction = e.woodworkingInduction,
        metalworkingInduction = e.metalworkingInduction,
        _origLastName = e.lastName,
        _origFirstName = e.firstName,
        _origDateJoined = _isoToDisplay(e.dateJoined ?? ''),
        _origStatus = e.membershipStatus ?? '',
        _origMembershipTypeId = e.membershipTypeId,
        _origStreet = e.streetAddress ?? '',
        _origPoBox = e.poBox ?? '',
        _origEmail = e.email ?? '',
        _origPhone = e.phone ?? '',
        _origDob = _isoToDisplay(e.dateOfBirth ?? ''),
        _origEmergencyName = e.emergencyContactName ?? '',
        _origEmergencyPhone = e.emergencyContactPhone ?? '',
        _origTrainedAssetIds =
            e.equipmentTraining.map((t) => t.equipment.assetId).toSet(),
        _origGymWaiver = _isoToDisplay(e.gymWaiver ?? '');

  /// Whether the first or last name has unsaved changes.
  bool get isNameDirty =>
      lastNameCtrl.text != _origLastName || firstNameCtrl.text != _origFirstName;

  bool get isDirty =>
      lastNameCtrl.text != _origLastName ||
      firstNameCtrl.text != _origFirstName ||
      dateJoinedCtrl.text != _origDateJoined ||
      statusCtrl.text != _origStatus ||
      membershipTypeId != _origMembershipTypeId ||
      streetCtrl.text != _origStreet ||
      poBoxCtrl.text != _origPoBox ||
      emailCtrl.text != _origEmail ||
      phoneCtrl.text != _origPhone ||
      dobCtrl.text != _origDob ||
      emergencyNameCtrl.text != _origEmergencyName ||
      emergencyPhoneCtrl.text != _origEmergencyPhone ||
      isTrainingDirty ||
      gymWaiverCtrl.text != _origGymWaiver;

  /// Whether the ticked equipment differs from what is saved.
  bool get isTrainingDirty =>
      trainedAssetIds.length != _origTrainedAssetIds.length ||
      !trainedAssetIds.containsAll(_origTrainedAssetIds);

  /// Saved training for equipment in [sectionName], for the table chips.
  List<EquipmentTraining> trainingIn(String sectionName) => training
      .where((t) => t.equipment.isInSection(sectionName))
      .toList();

  Map<String, dynamic> toRequestJson() => {
        'lastName': lastNameCtrl.text.trim(),
        'firstName': firstNameCtrl.text.trim(),
        'dateJoined': dateJoinedCtrl.text.trim().isEmpty
            ? null
            : _displayToIso(dateJoinedCtrl.text.trim()),
        'membershipStatus': statusCtrl.text.trim().isEmpty
            ? null
            : statusCtrl.text.trim(),
        'membershipTypeId': membershipTypeId,
        'streetAddress':
            streetCtrl.text.trim().isEmpty ? null : streetCtrl.text.trim(),
        'poBox': poBoxCtrl.text.trim().isEmpty ? null : poBoxCtrl.text.trim(),
        'email': emailCtrl.text.trim().isEmpty ? null : emailCtrl.text.trim(),
        'phone': phoneCtrl.text.trim().isEmpty ? null : phoneCtrl.text.trim(),
        'dateOfBirth': dobCtrl.text.trim().isEmpty
            ? null
            : _displayToIso(dobCtrl.text.trim()),
        'emergencyContactName': emergencyNameCtrl.text.trim().isEmpty
            ? null
            : emergencyNameCtrl.text.trim(),
        'emergencyContactPhone': emergencyPhoneCtrl.text.trim().isEmpty
            ? null
            : emergencyPhoneCtrl.text.trim(),
        'woodworkingInduction': woodworkingInduction,
        'metalworkingInduction': metalworkingInduction,
        'gymWaiver': gymWaiverCtrl.text.trim().isEmpty
            ? null
            : _displayToIso(gymWaiverCtrl.text.trim()),
      };

  void reset() {
    lastNameCtrl.text = _origLastName;
    firstNameCtrl.text = _origFirstName;
    dateJoinedCtrl.text = _origDateJoined;
    statusCtrl.text = _origStatus;
    membershipTypeId = _origMembershipTypeId;
    streetCtrl.text = _origStreet;
    poBoxCtrl.text = _origPoBox;
    emailCtrl.text = _origEmail;
    phoneCtrl.text = _origPhone;
    dobCtrl.text = _origDob;
    emergencyNameCtrl.text = _origEmergencyName;
    emergencyPhoneCtrl.text = _origEmergencyPhone;
    trainedAssetIds
      ..clear()
      ..addAll(_origTrainedAssetIds);
    gymWaiverCtrl.text = _origGymWaiver;
  }

  void dispose() {
    lastNameCtrl.dispose();
    firstNameCtrl.dispose();
    dateJoinedCtrl.dispose();
    statusCtrl.dispose();
    streetCtrl.dispose();
    poBoxCtrl.dispose();
    emailCtrl.dispose();
    phoneCtrl.dispose();
    dobCtrl.dispose();
    emergencyNameCtrl.dispose();
    emergencyPhoneCtrl.dispose();
    gymWaiverCtrl.dispose();
    firstNameFocus.dispose();
    lastNameFocus.dispose();
  }
}

/// Membership roster screen with inline table editing and XLSX import.
class MembershipScreen extends StatefulWidget {
  const MembershipScreen({super.key});

  @override
  State<MembershipScreen> createState() => _MembershipScreenState();
}

class _MembershipScreenState extends State<MembershipScreen> {
  List<_MemberRow> _rows = [];
  List<TrainingEquipment> _equipment = [];
  List<MembershipTypeEntry> _membershipTypes = [];
  MembershipPaymentStatus _payments = MembershipPaymentStatus.empty;
  String? _paymentsError;
  bool _loading = true;
  String? _error;
  bool _saving = false;
  bool _syncingO365 = false;
  _MemberRow? _pendingNewRow;
  int? _sortColumn;
  bool _sortAscending = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final row in _rows) {
      row.dispose();
    }
    _pendingNewRow?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final client = context.read<ApiClient>();
      // Started together, not one after another: this also runs after every
      // save, and the user waits for all of them. These three never throw.
      final equipmentRequest = _loadEquipment(client);
      final membershipTypesRequest = _loadMembershipTypes(client);
      final paymentsRequest = _loadPayments(client);
      final res = await client.get('/members');
      if (res.statusCode == 200) {
        final List<dynamic> data = jsonDecode(res.body);
        final entries =
            data.map((e) => MemberEntry.fromJson(e as Map<String, dynamic>)).toList();
        final newRows = entries.map(_MemberRow.fromEntry).toList();
        final equipment = await equipmentRequest;
        final List<MembershipTypeEntry> membershipTypes = await membershipTypesRequest;
        final (MembershipPaymentStatus payments, String? paymentsError) =
            await paymentsRequest;
        for (final _MemberRow r in newRows) {
          r.paidThroughYear = payments.paidThroughByMemberId[r.id];
          r.payerContactIds = payments.payerContactIdsByMemberId[r.id] ?? const [];
        }
        if (mounted) {
          setState(() {
            _equipment = equipment;
            _membershipTypes = membershipTypes;
            _payments = payments;
            _paymentsError = paymentsError;
            for (final r in _rows) {
              r.dispose();
            }
            _rows = newRows;
            _applySort();
            _loading = false;
          });
        }
      } else {
        setState(() {
          _error = 'Failed to load members (${res.statusCode})';
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Error loading members: $e';
          _loading = false;
        });
      }
    }
  }

  /// Loads each member's paid-through year and the unmatched payers. A
  /// failure only falls back to the typed statuses (with a notice) — it must
  /// not take down the whole roster.
  Future<(MembershipPaymentStatus, String?)> _loadPayments(ApiClient client) async {
    try {
      final res = await client.get('/members/membership-payments');
      if (res.statusCode != 200) {
        return (MembershipPaymentStatus.empty, 'error ${res.statusCode}');
      }
      return (
        MembershipPaymentStatus.fromJson(jsonDecode(res.body) as Map<String, dynamic>),
        null,
      );
    } catch (e) {
      return (MembershipPaymentStatus.empty, '$e');
    }
  }

  /// Loads the Wood Shop / Metal Shop equipment for the training
  /// dropdowns. A failure only empties the dropdowns — it must not take
  /// the whole Members page down with it.
  Future<List<TrainingEquipment>> _loadEquipment(ApiClient client) async {
    try {
      final res = await client.get('/members/training-equipment');
      if (res.statusCode != 200) return _equipment;
      final List<dynamic> data = jsonDecode(res.body);
      return data
          .map((e) => TrainingEquipment.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return _equipment;
    }
  }

  /// Loads the membership types for the Type column and picker. A failure
  /// only empties the picker — it must not take the roster down.
  Future<List<MembershipTypeEntry>> _loadMembershipTypes(ApiClient client) async {
    try {
      final res = await client.get('/members/membership-types');
      if (res.statusCode != 200) return _membershipTypes;
      final List<dynamic> data = jsonDecode(res.body);
      return data
          .map((e) => MembershipTypeEntry.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return _membershipTypes;
    }
  }

  /// Saves [row]'s ticked equipment for [memberId]. Newly ticked items are
  /// dated today (the user's local date). Returns an error message, or null
  /// on success.
  Future<String?> _saveTraining(
      ApiClient client, String memberId, _MemberRow row) async {
    final res = await client.put(
      '/members/$memberId/equipment-training',
      jsonEncode({
        'assetIds': row.trainedAssetIds.toList(),
        'trainedOn': _isoDate(DateTime.now()),
      }),
    );
    if (res.statusCode == 200) return null;
    String? error;
    try {
      error = (jsonDecode(res.body) as Map<String, dynamic>)['error'] as String?;
    } catch (_) {}
    return 'Member saved, but equipment training was not: '
        '${error ?? 'error ${res.statusCode}'}';
  }

  void _addRow() {
    setState(() => _pendingNewRow = _MemberRow.blank());
    _updateDirty();
  }

  void _cancelNew() {
    setState(() {
      _pendingNewRow?.dispose();
      _pendingNewRow = null;
    });
    _updateDirty();
  }

  Future<void> _saveNewMember(_MemberRow row) async {
    if (row.lastNameCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Last name must not be empty')),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      final client = context.read<ApiClient>();
      final res =
          await client.post('/members', jsonEncode(row.toRequestJson()));
      if (res.statusCode == 201) {
        String? trainingError;
        if (row.isTrainingDirty) {
          final String newId =
              (jsonDecode(res.body) as Map<String, dynamic>)['id'] as String;
          trainingError = await _saveTraining(client, newId, row);
        }
        _pendingNewRow?.dispose();
        setState(() => _pendingNewRow = null);
        await _load();
        _updateDirty();
        if (trainingError != null && mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(trainingError)));
        }
      } else {
        final msg =
            (jsonDecode(res.body) as Map<String, dynamic>)['error'] as String? ??
                'Save failed';
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(msg)));
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Error saving: $e')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _saveRow(_MemberRow row) async {
    if (row.lastNameCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Last name must not be empty')),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      final client = context.read<ApiClient>();
      final body = jsonEncode(row.toRequestJson());
      final res = row.id == null
          ? await client.post('/members', body)
          : await client.put('/members/${row.id}', body);
      if (res.statusCode == 200 || res.statusCode == 201) {
        final bool renamed = row.isNameDirty;
        String? trainingError;
        if (row.isTrainingDirty) {
          final String memberId = row.id ??
              (jsonDecode(res.body) as Map<String, dynamic>)['id'] as String;
          trainingError = await _saveTraining(client, memberId, row);
        }
        await _load();
        _updateDirty();
        if (trainingError != null && mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(trainingError)));
        }
        if (renamed && row.id != null) _offerMailboxRename(row.id!);
      } else {
        final msg =
            (jsonDecode(res.body) as Map<String, dynamic>)['error'] as String? ??
                'Save failed';
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(msg)));
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Error saving: $e')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// After a name change, points out that the member's O365 address still
  /// has the old name.
  void _offerMailboxRename(String memberId) {
    if (!mounted ||
        !context.read<PermissionService>().canPerform(PermissionAction.membersCreateMailbox)) {
      return;
    }
    _MemberRow? find() => _rows.where((r) => r.id == memberId).firstOrNull;
    final _MemberRow? row = find();
    if (row?.o365MailboxUpn == null ||
        row!.suggestedO365Upn == null ||
        row.suggestedO365Upn == row.o365MailboxUpn!.toLowerCase()) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('Their O365 address is still ${row.o365MailboxUpn}.'),
      duration: const Duration(seconds: 10),
      persist: false,
      action: SnackBarAction(
        label: 'Rename',
        onPressed: () {
          // The list may have been reloaded since.
          final _MemberRow? current = mounted ? find() : null;
          if (current != null) _renameMailbox(current);
        },
      ),
    ));
  }

  /// Changes the name and address of [row]'s O365 account to follow their
  /// saved name.
  Future<void> _renameMailbox(_MemberRow row) async {
    if (_rows.any((r) => r.isDirty) || _pendingNewRow != null) {
      // The list is reloaded afterwards, which would lose them.
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Save or cancel your changes first')),
      );
      return;
    }
    final ApiClient client = context.read<ApiClient>();
    final String oldUpn = row.o365MailboxUpn!;
    final String memberEmail = row.emailCtrl.text.trim();
    final String? localPart = await showDialog<String>(
      context: context,
      builder: (_) => RenameMailboxDialog(
        name: '${row.firstNameCtrl.text} ${row.lastNameCtrl.text}'.trim(),
        currentUpn: oldUpn,
        suggestedUpn: row.suggestedO365Upn,
      ),
    );
    if (localPart == null || !mounted) return;

    setState(() => _saving = true);
    try {
      final res = await client.post(
        '/members/${row.id}/rename-mailbox',
        jsonEncode({'localPart': localPart}),
      );
      if (!mounted) return;
      if (res.statusCode != 200) {
        String message = 'Renaming failed (${res.statusCode})';
        try {
          message =
              (jsonDecode(res.body) as Map<String, dynamic>)['error'] as String? ?? message;
        } catch (_) {}
        _showErrorDialog('Mailbox rename failed', message);
        return;
      }
      final String upn = (jsonDecode(res.body) as Map<String, dynamic>)['upn'] as String;
      await _load();
      if (!mounted) return;
      final bool emailIsOld =
          upn != oldUpn.toLowerCase() && memberEmail.toLowerCase() == oldUpn.toLowerCase();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('The O365 address is now $upn.'
            '${emailIsOld ? ' Their Email field still has the old one.' : ''}'),
        duration: const Duration(seconds: 8),
      ));
    } catch (e) {
      if (mounted) _showErrorDialog('Mailbox rename failed', 'Error: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _deleteRow(_MemberRow row) async {
    if (row.id == null) {
      // Not yet persisted — just remove from UI.
      setState(() {
        _rows.remove(row);
        row.dispose();
        _updateDirty();
      });
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete member'),
        content: Text('Remove ${row.firstNameCtrl.text} ${row.lastNameCtrl.text}? This cannot be undone.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: Theme.of(ctx).colorScheme.error),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _saving = true);
    try {
      final client = context.read<ApiClient>();
      final res = await client.delete('/members/${row.id}');
      if (res.statusCode == 204) {
        await _load();
        _updateDirty();
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Delete failed (${res.statusCode})')),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Error deleting: $e')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Asks which member [payer] is and links the two, so the payments count
  /// towards that member.
  Future<void> _linkPayer(UnmatchedMembershipPayer payer) async {
    void showMessage(String message) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    }

    // Linking reloads the roster, which would drop unsaved edits.
    if (_pendingNewRow != null || _rows.any((r) => r.isDirty)) {
      showMessage('Save or cancel your changes first');
      return;
    }
    final List<({String id, String name})> members = [
      for (final _MemberRow r in _rows)
        if (r.id != null)
          (id: r.id!, name: '${r.firstNameCtrl.text} ${r.lastNameCtrl.text}'.trim()),
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final String? memberId = await showDialog<String>(
      context: context,
      builder: (_) => LinkPayerDialog(contactName: payer.contactName, members: members),
    );
    if (memberId == null || !mounted) return;

    setState(() => _saving = true);
    try {
      final res = await context
          .read<ApiClient>()
          .put('/contacts/${payer.contactId}/member', jsonEncode({'memberId': memberId}));
      if (res.statusCode == 200) {
        await _load();
      } else {
        String message = 'Linking failed (${res.statusCode})';
        try {
          message = (jsonDecode(res.body) as Map<String, dynamic>)['error'] as String? ?? message;
        } catch (_) {}
        showMessage(message);
      }
    } catch (e) {
      showMessage('Linking failed: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Imports members from an XLSX file selected by the user.
  ///
  /// Reads the first sheet that contains a "Name" header column and maps all
  /// recognised columns to the [MemberEntry] fields.  The imported records are
  /// sent to `POST /members/import` in a single request.
  Future<void> _importFromXlsx() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['xlsx'],
      withData: true,
    );
    if (result == null || result.files.isEmpty) return;

    final bytes = result.files.first.bytes;
    if (bytes == null) return;

    final excel = Excel.decodeBytes(bytes);
    Sheet? sheet;
    // Prefer "Membership List 2025" if present.
    sheet = excel.tables['Membership List 2025'] ??
        excel.tables.values.firstOrNull;
    if (sheet == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No sheet found in workbook')),
        );
      }
      return;
    }

    // Find header row
    final rows = sheet.rows;
    if (rows.isEmpty) return;
    final headers = rows.first
        .map((c) => (c?.value?.toString() ?? '').toLowerCase().trim())
        .toList();

    int col(String name) => headers.indexOf(name);
    final nameCol = col('name');
    final dateJoinedCol = col('date joined');
    final statusCol = col('status');
    final streetCol = col('street address');
    final poBoxCol = col('po box');
    final emailCol = col('email');
    final phoneCol = col('phone');
    final dobCol = col('d.o.b');
    final emergencyCol = col('emergency contact');

    if (nameCol < 0) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not find "Name" column')),
        );
      }
      return;
    }

    String? _cell(List<Data?> row, int col) {
      if (col < 0 || col >= row.length) return null;
      final v = row[col]?.value;
      if (v == null) return null;
      final str = v.toString().trim();
      return str.isEmpty ? null : str;
    }

    String? _dateCell(List<Data?> row, int col) {
      if (col < 0 || col >= row.length) return null;
      final v = row[col]?.value;
      if (v == null) return null;
      if (v is DateCellValue) {
        final dt = v.asDateTimeLocal();
        return '${dt.year.toString().padLeft(4, '0')}-'
            '${dt.month.toString().padLeft(2, '0')}-'
            '${dt.day.toString().padLeft(2, '0')}';
      }
      // Try parse as string
      final str = v.toString().trim();
      try {
        final dt = DateTime.parse(str);
        return '${dt.year.toString().padLeft(4, '0')}-'
            '${dt.month.toString().padLeft(2, '0')}-'
            '${dt.day.toString().padLeft(2, '0')}';
      } catch (_) {
        return null;
      }
    }

    String? _statusCell(List<Data?> row, int col) {
      if (col < 0 || col >= row.length) return null;
      final v = row[col]?.value;
      if (v == null) return null;
      // Year values come as IntCellValue or DoubleCellValue.
      if (v is IntCellValue) return v.value.toString();
      if (v is DoubleCellValue) return v.value.toInt().toString();
      final str = v.toString().trim();
      return str.isEmpty ? null : str;
    }

    final members = <Map<String, dynamic>>[];
    for (int i = 1; i < rows.length; i++) {
      final row = rows[i];
      final name = _cell(row, nameCol);
      if (name == null || name.isEmpty) continue;
      members.add({
        'name': name,
        'dateJoined': _dateCell(row, dateJoinedCol),
        'membershipStatus': _statusCell(row, statusCol),
        'streetAddress': _cell(row, streetCol),
        'poBox': _cell(row, poBoxCol),
        'email': _cell(row, emailCol),
        'phone': _cell(row, phoneCol),
        'dateOfBirth': _dateCell(row, dobCol),
        'emergencyContact': _cell(row, emergencyCol),
      });
    }

    if (members.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No member rows found in file')),
        );
      }
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Import members'),
        content: Text(
          'Import ${members.length} member(s) from the selected file?\n\n'
          'This will add new records — existing records are not modified.',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Import')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _saving = true);
    try {
      final client = context.read<ApiClient>();
      final res = await client.post('/members/import', jsonEncode(members));
      if (res.statusCode == 201) {
        final imported = (jsonDecode(res.body) as List<dynamic>).length;
        await _load();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Imported $imported member(s)')),
          );
        }
      } else {
        final msg =
            (jsonDecode(res.body) as Map<String, dynamic>)['error'] as String? ??
                'Import failed';
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(msg)));
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Error importing: $e')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Pushes members pending an O365 push. Each call to /members/sync-o365
  /// processes one batch server-side, so this loops until the backlog is
  /// drained or a run makes no further progress (e.g. rate-limited).
  Future<void> _syncToO365() async {
    setState(() => _syncingO365 = true);
    var totalSynced = 0;
    var totalFailed = 0;
    var remaining = 0;
    var unsyncableEmail = 0;
    String? errorMsg;
    try {
      for (var i = 0; i < 20; i++) {
        final res =
            await context.read<ApiClient>().post('/members/sync-o365', '');
        if (res.statusCode != 200) {
          try {
            errorMsg = (jsonDecode(res.body) as Map)['error'] as String?;
          } catch (_) {}
          errorMsg ??= 'Sync failed (${res.statusCode})';
          break;
        }
        final json = jsonDecode(res.body) as Map<String, dynamic>;
        final synced = json['synced'] as int;
        final failed = json['failed'] as int;
        remaining = json['remaining'] as int;
        // A snapshot count, not a per-pass delta — members with no
        // syncable (valid-looking) email address are excluded from every
        // batch (see server-side findPendingO365Sync), so this is always
        // the current total, not something to accumulate across passes.
        unsyncableEmail = json['unsyncableEmail'] as int? ?? 0;
        totalSynced += synced;
        totalFailed += failed;
        // Stop once a pass makes no forward progress, so a run that hits a
        // batch of genuine per-member failures doesn't keep opening fresh
        // Exchange sessions for up to 20 passes without ever reaching
        // remaining == 0.
        if (remaining == 0 || synced == 0) break;
      }
    } catch (e) {
      errorMsg = 'Sync failed: $e';
    } finally {
      if (mounted) setState(() => _syncingO365 = false);
    }
    if (!mounted) return;

    if (errorMsg != null) {
      // A SnackBar auto-dismisses, which is useless for an error the admin
      // needs to actually read or copy (e.g. to paste into a support
      // request) — show it in a dialog that stays until dismissed instead.
      _showSyncErrorDialog(errorMsg);
      return;
    }

    final message = [
      'Synced $totalSynced member(s) to O365',
      if (totalFailed > 0) '$totalFailed failed',
      if (remaining > 0) '$remaining still pending — click Sync again',
      if (unsyncableEmail > 0)
        '$unsyncableEmail can\'t sync — missing or invalid email address',
    ].join(', ');
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  void _showSyncErrorDialog(String message) =>
      _showErrorDialog('O365 sync failed', message);

  void _showErrorDialog(String title, String message) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: SingleChildScrollView(
            child: SelectableText(message),
          ),
        ),
        actions: [
          TextButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: message));
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Copied to clipboard'),
                    behavior: SnackBarBehavior.floating,
                  ),
                );
              }
            },
            icon: const Icon(Icons.copy, size: 16),
            label: const Text('Copy'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  /// Creates a tenant sign-in account for [row] via the "Create O365
  /// mailbox" action: confirms with the admin (this is a real, billed
  /// account), resolves which license to assign (auto-picking the only
  /// option, or prompting when the tenant has more than one with spare
  /// seats), then shows the one-time temporary password. The password is
  /// never requested again after this dialog closes — it isn't persisted
  /// server-side.
  Future<void> _createMailbox(_MemberRow row) async {
    final name = '${row.firstNameCtrl.text} ${row.lastNameCtrl.text}'.trim();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Create O365 mailbox'),
        content: Text(
          'Create a tenant sign-in account for $name?\n\n'
          'This creates a real Microsoft 365 mailbox '
          '(firstname.surname@your tenant domain) and consumes one license '
          'seat. The temporary password is shown once — you\'ll need to '
          'pass it on to the member yourself.',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Create')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _saving = true);
    try {
      final client = context.read<ApiClient>();

      final licensesRes = await client.get('/members/available-licenses');
      if (!mounted) return;
      if (licensesRes.statusCode != 200) {
        String msg = 'Failed to check available licenses';
        try {
          msg = (jsonDecode(licensesRes.body) as Map<String, dynamic>)['error']
                  as String? ??
              msg;
        } catch (_) {}
        _showErrorDialog('Mailbox creation failed', msg);
        return;
      }

      final licenses =
          ((jsonDecode(licensesRes.body) as Map<String, dynamic>)['licenses']
                  as List<dynamic>)
              .cast<Map<String, dynamic>>();

      if (licenses.isEmpty) {
        _showErrorDialog(
          'No licenses available',
          'There are no Microsoft 365 licenses with a spare seat in your '
              'tenant. Free up a seat or purchase one, then try again.',
        );
        return;
      }

      String skuId;
      if (licenses.length == 1) {
        skuId = licenses.first['skuId'] as String;
      } else {
        final chosen = await _pickLicense(licenses);
        if (chosen == null || !mounted) return;
        skuId = chosen;
      }

      final createRes = await client.post(
        '/members/${row.id}/create-mailbox',
        jsonEncode({'licenseSkuId': skuId}),
      );
      if (!mounted) return;
      if (createRes.statusCode != 200) {
        String msg = 'Mailbox creation failed (${createRes.statusCode})';
        try {
          msg = (jsonDecode(createRes.body) as Map<String, dynamic>)['error']
                  as String? ??
              msg;
        } catch (_) {}
        _showErrorDialog('Mailbox creation failed', msg);
        return;
      }

      final result = jsonDecode(createRes.body) as Map<String, dynamic>;
      await _load();
      if (!mounted) return;
      _showMailboxCreatedDialog(
        name: name,
        upn: result['upn'] as String,
        password: result['temporaryPassword'] as String,
        warning: result['licenseWarning'] as String?,
      );
    } catch (e) {
      if (mounted) {
        _showErrorDialog('Mailbox creation failed', 'Error: $e');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<String?> _pickLicense(List<Map<String, dynamic>> licenses) {
    return showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Choose a license'),
        children: [
          for (final l in licenses)
            SimpleDialogOption(
              onPressed: () => Navigator.of(ctx).pop(l['skuId'] as String),
              child: Text(
                  '${l['skuPartNumber']} (${l['availableUnits']} available)'),
            ),
          const Divider(height: 1),
          SimpleDialogOption(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
  }

  void _showMailboxCreatedDialog({
    required String name,
    required String upn,
    required String password,
    String? warning,
  }) {
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('Mailbox created'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('$name can now sign in with:'),
              const SizedBox(height: 8),
              SelectableText(upn, style: Theme.of(ctx).textTheme.titleMedium),
              const SizedBox(height: 16),
              const Text('Temporary password (shown once — copy it now):'),
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: SelectableText(
                      password,
                      style: Theme.of(ctx)
                          .textTheme
                          .titleMedium
                          ?.copyWith(fontFamily: 'monospace'),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.copy, size: 18),
                    tooltip: 'Copy password',
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: password));
                      if (ctx.mounted) {
                        ScaffoldMessenger.of(ctx).showSnackBar(
                          const SnackBar(
                            content: Text('Password copied to clipboard'),
                            behavior: SnackBarBehavior.floating,
                          ),
                        );
                      }
                    },
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'The member will be required to change it on first sign-in.',
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
              if (warning != null) ...[
                const SizedBox(height: 16),
                Text(warning,
                    style: TextStyle(color: Theme.of(ctx).colorScheme.error)),
              ],
            ],
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  Future<void> _setAppRole(_MemberRow row, AppRole? role) async {
    setState(() => _saving = true);
    try {
      final client = context.read<ApiClient>();
      final res = await client.put(
        '/members/${row.id}/app-role',
        jsonEncode({'role': role?.name}),
      );
      if (!mounted) return;
      if (res.statusCode != 200) {
        String msg = 'Failed to update access (${res.statusCode})';
        try {
          msg = (jsonDecode(res.body) as Map<String, dynamic>)['error']
                  as String? ??
              msg;
        } catch (_) {}
        _showErrorDialog('Access update failed', msg);
        return;
      }
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(role == null
            ? 'Access removed. Takes effect next time they sign in.'
            : 'Granted ${role.name} access. Takes effect next time they sign in.'),
        behavior: SnackBarBehavior.floating,
      ));
    } catch (e) {
      if (mounted) _showErrorDialog('Access update failed', 'Error: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Sorts the Training column by how many items the member is trained on.
  static String _trainingSortKey(_MemberRow r) {
    final int n = r.training.length;
    return n == 0 ? '' : n.toString().padLeft(4, '0');
  }

  void _applySort() {
    if (_sortColumn == null) return;
    _rows.sort((a, b) {
      String valueOf(_MemberRow r) {
        return switch (_sortColumn) {
          0 => r.firstNameCtrl.text,
          1 => r.lastNameCtrl.text,
          2 => r.dateJoinedCtrl.text,
          3 => r.effectiveStatus,
          4 => r.streetCtrl.text,
          5 => r.poBoxCtrl.text,
          6 => r.emailCtrl.text,
          7 => r.phoneCtrl.text,
          8 => r.dobCtrl.text,
          9 => r.emergencyNameCtrl.text,
          10 => _trainingSortKey(r),
          14 => MembershipTypeEntry.nameOf(_membershipTypes, r.membershipTypeId) ?? '',
          12 => r.gymWaiverCtrl.text,
          13 => r.o365SyncFailedAt != null
              ? _isoDate(r.o365SyncFailedAt!.toLocal())
              : r.o365SyncedAt != null
                  ? _isoDate(r.o365SyncedAt!.toLocal())
                  : '',
          _ => '',
        };
      }

      final av = valueOf(a).toLowerCase();
      final bv = valueOf(b).toLowerCase();
      if (av.isEmpty && bv.isEmpty) return 0;
      if (av.isEmpty) return 1;
      if (bv.isEmpty) return -1;
      final cmp = av.compareTo(bv);
      return _sortAscending ? cmp : -cmp;
    });
  }

  void _onSort(int col) {
    setState(() {
      if (_sortColumn == col) {
        _sortAscending = !_sortAscending;
      } else {
        _sortColumn = col;
        _sortAscending = true;
      }
      _applySort();
    });
  }

  // ── PDF generation ─────────────────────────────────────────────────────────

  /// Opens the browser print dialog with a contact list of every saved
  /// member (names, phone and emergency contact). Uses saved values, not
  /// unsaved edits in progress.
  /// Copies the email addresses of everybody shown as overdue, separated by
  /// semicolons so they can be pasted into an email's Bcc field.
  Future<void> _copyUnpaidEmails() async {
    final DateTime now = DateTime.now();
    final (:List<String> addresses, :List<String> withoutEmail) = collectEmails([
      for (final _MemberRow r in _rows)
        if (r.id != null && r.isOverdue(now))
          (
            name: '${r.firstNameCtrl.text} ${r.lastNameCtrl.text}'.trim(),
            email: r.emailCtrl.text,
          ),
    ]);

    final List<String> message = [];
    if (addresses.isEmpty && withoutEmail.isEmpty) {
      message.add('Everybody has paid for ${now.year}.');
    } else if (addresses.isEmpty) {
      message.add('Nothing copied.');
    } else {
      try {
        await Clipboard.setData(ClipboardData(text: addresses.join('; ')));
        message.add('Copied ${addresses.length} email '
            'address${addresses.length == 1 ? '' : 'es'}.');
      } catch (e) {
        message.add('Copying failed: $e');
      }
    }
    if (withoutEmail.isNotEmpty) {
      final int more = withoutEmail.length - 5;
      message.add('Unpaid with no email address: ${withoutEmail.take(5).join(', ')}'
          '${more > 0 ? ' and $more more' : ''}.');
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(message.join(' ')),
      duration: Duration(seconds: withoutEmail.isEmpty ? 4 : 10),
    ));
  }

  Future<void> _generateContactsPdf() async {
    final ReferenceDataCache cache = context.read<ReferenceDataCache>();
    await cache.refreshEntityDetails();
    final entity = cache.entityDetails;
    final String generated = Formatters.formatDateShort(DateTime.now());
    final List<MemberContact> contacts = _rows
        .map((r) => MemberContact(
              firstName: r._origFirstName,
              lastName: r._origLastName,
              phone: r._origPhone,
              emergencyContactName: r._origEmergencyName,
              emergencyContactPhone: r._origEmergencyPhone,
            ))
        .toList();

    final pw.Document doc = pw.Document(title: 'Member Contacts');
    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.symmetric(horizontal: 50, vertical: 50),
      header: (ctx) {
        if (ctx.pageNumber == 1) return pw.SizedBox(height: 0);
        return pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              '${entity?.name ?? ''} - Member Contacts (continued)',
              style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600),
            ),
            pw.Divider(color: PdfColors.grey400),
            pw.SizedBox(height: 4),
          ],
        );
      },
      footer: (ctx) => PdfReportComponents.pageFooter(ctx, generated),
      build: (ctx) => [
        PdfReportComponents.entityHeader(entity),
        ...MemberContactsPdfReport.build(contacts: contacts, asOf: generated),
      ],
    ));

    await Printing.layoutPdf(onLayout: (_) async => doc.save());
  }

  void _updateDirty() {
    final hasDirty = _pendingNewRow != null || _rows.any((r) => r.isDirty);
    context.read<NavigationGuard>().setDirty(hasDirty);
  }

  @override
  Widget build(BuildContext context) {
    final authState = context.watch<AuthState>();
    final permissions = context.watch<PermissionService>();
    final canEdit = permissions.canWritePage(PermissionPage.members);

    return Scaffold(
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Toolbar(
            onImport: canEdit ? _importFromXlsx : null,
            onRefresh: _loading ? null : _load,
            onPdf: _loading || _error != null ? null : _generateContactsPdf,
            // Without the payments, people who have paid would be included.
            onCopyUnpaidEmails: _loading || _error != null || _paymentsError != null
                ? null
                : _copyUnpaidEmails,
            showSyncO365: permissions.canPerform(PermissionAction.membersSyncO365),
            onSyncO365: _syncingO365 ? null : _syncToO365,
            syncingO365: _syncingO365,
          ),
          const Divider(height: 1),
          if (_loading)
            const Expanded(
                child: Center(child: CircularProgressIndicator()))
          else if (_error != null)
            Expanded(
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_error!,
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.error)),
                    const SizedBox(height: 8),
                    ElevatedButton(
                        onPressed: _load, child: const Text('Retry')),
                  ],
                ),
              ),
            )
          else ...[
            if (_paymentsError != null)
              _PaymentsNotice(
                message: 'Membership payments could not be loaded ($_paymentsError) — '
                    'Status shows the typed values only.',
              ),
            if (_payments.unmatchedPayers.isNotEmpty)
              _UnmatchedPayersBanner(
                payers: _payments.unmatchedPayers,
                onLink: permissions.canWritePage(PermissionPage.adminContacts) && !_saving
                    ? _linkPayer
                    : null,
              ),
            Expanded(
              child: _saving
                  ? const Center(child: CircularProgressIndicator())
                  : _MemberTable(
                        rows: _rows,
                        equipment: _equipment,
                        membershipTypes: _membershipTypes,
                        canEdit: canEdit,
                        canCreateMailbox:
                            permissions.canPerform(PermissionAction.membersCreateMailbox),
                        canSetRole: permissions.canPerform(PermissionAction.membersSetRole),
                        onSave: _saveRow,
                        onDelete: _deleteRow,
                        onCreateMailbox: _createMailbox,
                        onRenameMailbox: _renameMailbox,
                        onSetAppRole: _setAppRole,
                        currentUserEmail: authState.user?.email,
                        onChanged: _updateDirty,
                        sortColumn: _sortColumn,
                        sortAscending: _sortAscending,
                        onSort: _onSort,
                        pendingRow: _pendingNewRow,
                        onAddNew: _addRow,
                        onSaveNew: _saveNewMember,
                        onCancelNew: _cancelNew,
                      ),
            ),
          ],
        ],
      ),
    );
  }
}

// ── Membership payment banners ────────────────────────────────────────────

/// One-line warning shown above the roster.
class _PaymentsNotice extends StatelessWidget {
  final String message;

  const _PaymentsNotice({required this.message});

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return Container(
      color: cs.errorContainer,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Text(message, style: TextStyle(color: cs.onErrorContainer)),
    );
  }
}

/// Lists contacts with Membership (4-2010-90) payments that belong to no
/// member, so each can be linked to the member it really is.
/// Collapsible so a long list doesn't push the roster off screen.
class _UnmatchedPayersBanner extends StatelessWidget {
  final List<UnmatchedMembershipPayer> payers;

  /// Starts linking a payer to a member; null when the user may not.
  final void Function(UnmatchedMembershipPayer payer)? onLink;

  const _UnmatchedPayersBanner({required this.payers, required this.onLink});

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final TextStyle? body =
        Theme.of(context).textTheme.bodySmall?.copyWith(color: cs.onErrorContainer);
    final int n = payers.length;
    return Material(
      color: cs.errorContainer,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          dense: true,
          tilePadding: const EdgeInsets.symmetric(horizontal: 16),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          iconColor: cs.onErrorContainer,
          collapsedIconColor: cs.onErrorContainer,
          leading: Icon(Icons.person_search_outlined, color: cs.onErrorContainer),
          title: Text(
            '$n ${n == 1 ? 'contact has' : 'contacts have'} membership payments '
            'but match no member',
            style: Theme.of(context)
                .textTheme
                .titleSmall
                ?.copyWith(color: cs.onErrorContainer),
          ),
          subtitle: Text(
            'Their payments count towards nobody\'s status. If one is a member '
            'under another name, link them.',
            style: body,
          ),
          children: [
            for (final UnmatchedMembershipPayer p in payers)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        '${p.contactName} — ${p.paymentCount} '
                        '${p.paymentCount == 1 ? 'payment' : 'payments'}, '
                        '${Formatters.formatCents(p.totalCents)}, '
                        'last ${Formatters.formatDateShort(p.lastPaymentDate)}',
                        style: body,
                      ),
                    ),
                    if (onLink != null) ...[
                      const SizedBox(width: 8),
                      TextButton(
                        style: TextButton.styleFrom(
                          foregroundColor: cs.onErrorContainer,
                          visualDensity: VisualDensity.compact,
                          textStyle: const TextStyle(decoration: TextDecoration.underline),
                        ),
                        onPressed: () => onLink!(p),
                        child: const Text('Link to member'),
                      ),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ── Toolbar ────────────────────────────────────────────────────────────────

class _Toolbar extends StatelessWidget {
  final VoidCallback? onImport;
  final VoidCallback? onRefresh;
  final VoidCallback? onPdf;
  final VoidCallback? onCopyUnpaidEmails;
  final bool showSyncO365;
  final VoidCallback? onSyncO365;
  final bool syncingO365;

  const _Toolbar({
    this.onImport,
    this.onRefresh,
    this.onPdf,
    this.onCopyUnpaidEmails,
    this.showSyncO365 = false,
    this.onSyncO365,
    this.syncingO365 = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          Text('Members',
              style: Theme.of(context).textTheme.titleLarge),
          const Spacer(),
          if (onRefresh != null)
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: 'Refresh',
              onPressed: onRefresh,
            ),
          const SizedBox(width: 8),
          Tooltip(
            message: 'Copy the email addresses of members who haven\'t paid for '
                '${DateTime.now().year}',
            child: OutlinedButton.icon(
              icon: const Icon(Icons.copy_outlined),
              label: const Text('Unpaid emails'),
              onPressed: onCopyUnpaidEmails,
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton.icon(
            icon: const Icon(Icons.picture_as_pdf_outlined),
            label: const Text('PDF'),
            onPressed: onPdf,
          ),
          if (onImport != null) ...[
            const SizedBox(width: 8),
            OutlinedButton.icon(
              icon: const Icon(Icons.upload_file_outlined),
              label: const Text('Import XLSX'),
              onPressed: onImport,
            ),
          ],
          if (showSyncO365) ...[
            const SizedBox(width: 8),
            OutlinedButton.icon(
              icon: syncingO365
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.sync_outlined),
              label: Text(syncingO365 ? 'Syncing…' : 'Sync to O365'),
              onPressed: onSyncO365,
            ),
          ],
        ],
      ),
    );
  }
}

// ── Table ──────────────────────────────────────────────────────────────────

// Fixed widths for always-visible primary columns.
const double _kExpandW = 32;
const double _kFirstNameW = 96;
const double _kLastNameW = 110;
const double _kDateJoinedW = 82;
const double _kStatusW = 60;
const double _kTypeW = 100;
const double _kPhoneW = 100;
const double _kGymWaiverW = 82;
const double _kO365W = 40;
const double _kActionsW = 148;

// The Training column (Wood Shop and Metal Shop combined) takes whatever
// width is left after the fixed columns, between these bounds, so the table
// fits the screen without horizontal scrolling wherever the viewport allows.
const double _kTrainingMinW = 170;
const double _kTrainingMaxW = 320;

const double _kFixedColumnsW = _kExpandW +
    _kFirstNameW +
    _kLastNameW +
    _kDateJoinedW +
    _kStatusW +
    _kTypeW +
    _kPhoneW +
    _kGymWaiverW +
    _kO365W +
    _kActionsW; // 850

class _MemberTable extends StatefulWidget {
  final List<_MemberRow> rows;

  /// Wood Shop / Metal Shop equipment offered in the training dropdowns.
  final List<TrainingEquipment> equipment;

  /// Membership types offered in the edit panel's picker.
  final List<MembershipTypeEntry> membershipTypes;
  final bool canEdit;
  final bool canCreateMailbox;
  final bool canSetRole;
  final Future<void> Function(_MemberRow) onSave;
  final Future<void> Function(_MemberRow) onDelete;
  final Future<void> Function(_MemberRow)? onCreateMailbox;
  final Future<void> Function(_MemberRow)? onRenameMailbox;
  final Future<void> Function(_MemberRow, AppRole?)? onSetAppRole;
  final String? currentUserEmail;
  final VoidCallback onChanged;
  final int? sortColumn;
  final bool sortAscending;
  final void Function(int col) onSort;
  final _MemberRow? pendingRow;
  final VoidCallback? onAddNew;
  final Future<void> Function(_MemberRow)? onSaveNew;
  final VoidCallback? onCancelNew;

  const _MemberTable({
    required this.rows,
    required this.equipment,
    required this.membershipTypes,
    required this.canEdit,
    this.canCreateMailbox = false,
    this.canSetRole = false,
    required this.onSave,
    required this.onDelete,
    this.onCreateMailbox,
    this.onRenameMailbox,
    this.onSetAppRole,
    this.currentUserEmail,
    required this.onChanged,
    required this.sortColumn,
    required this.sortAscending,
    required this.onSort,
    this.pendingRow,
    this.onAddNew,
    this.onSaveNew,
    this.onCancelNew,
  });

  @override
  State<_MemberTable> createState() => _MemberTableState();
}

class _MemberTableState extends State<_MemberTable> {
  final Set<String> _expanded = {};
  final Set<String> _editing = {};
  final ScrollController _scrollController = ScrollController();

  /// Width of each training column, set from the viewport in [build].
  double _trainingW = _kTrainingMinW;

  /// Total width of the table's columns.
  double get _tableW => _kFixedColumnsW + _trainingW;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(_MemberTable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pendingRow == null && widget.pendingRow != null) {
      final row = widget.pendingRow!;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_scrollController.hasClients) {
          _scrollController.animateTo(
            _scrollController.position.maxScrollExtent,
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
          );
        }
        row.firstNameFocus.requestFocus();
      });
    }
  }

  void _toggleExpand(String key) {
    setState(() {
      if (_expanded.contains(key)) {
        _expanded.remove(key);
      } else {
        _expanded.add(key);
      }
    });
  }

  void _startEdit(String key) {
    setState(() => _editing.add(key));
  }

  void _cancelEdit(_MemberRow row, String key) {
    row.reset();
    widget.onChanged();
    setState(() => _editing.remove(key));
  }

  Future<void> _saveEdit(_MemberRow row, String key) async {
    await widget.onSave(row);
    if (mounted) setState(() => _editing.remove(key));
  }

  // ── Shared cell helpers ────────────────────────────────────────────────────

  /// The member's membership type name, or "—" when none is chosen.
  Widget _typeCell(BuildContext context, _MemberRow row, double width) {
    final String? name =
        MembershipTypeEntry.nameOf(widget.membershipTypes, row.membershipTypeId);
    return SizedBox(
      width: width,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Text(
          name ?? '—',
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
    );
  }

  /// Picker for [_MemberRow.membershipTypeId]; "None" clears it.
  Widget _buildMembershipTypeField(
      BuildContext context, _MemberRow row, InputDecoration baseDec) {
    final List<MembershipTypeEntry> types = widget.membershipTypes;
    // DropdownButton asserts its value is one of the items.
    final String? value =
        types.any((t) => t.id == row.membershipTypeId) ? row.membershipTypeId : null;
    return InputDecorator(
      decoration: baseDec.copyWith(labelText: 'Membership Type'),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String?>(
          value: value,
          isDense: true,
          isExpanded: true,
          hint: const Text('None'),
          items: [
            const DropdownMenuItem<String?>(value: null, child: Text('None')),
            for (final MembershipTypeEntry t in types)
              DropdownMenuItem<String?>(
                value: t.id,
                child: Text(t.name, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (String? id) {
            setState(() => row.membershipTypeId = id);
            widget.onChanged();
          },
        ),
      ),
    );
  }

  /// Filter for the Transactions screen showing [row]'s Membership
  /// payments, or null when they have none, no Membership account exists or
  /// the user can't open Transactions.
  ContactGlFilter? _membershipPaymentsFilter(BuildContext context, _MemberRow row, DateTime now) {
    if (row.payerContactIds.isEmpty) return null;
    if (!context.read<PermissionService>().canReadPage(PermissionPage.transactions)) return null;
    final Set<String> glIds = ContactGlFilter.glIdsUnder(
        kMembershipGlLabel, context.read<ReferenceDataCache>().glEntries);
    if (glIds.isEmpty) return null;
    final String name =
        '${row.firstNameCtrl.text.trim()} ${row.lastNameCtrl.text.trim()}'.trim();
    return ContactGlFilter(
      contactIds: row.payerContactIds.toSet(),
      glIds: glIds,
      title: '$name — Membership',
      year: membershipTransactionsYear(row.paidThroughYear, now),
    );
  }

  /// The Status cell: the effective status (see [_MemberRow.effectiveStatus]),
  /// in the error colour when the member hasn't paid for the current year.
  /// When the member has Membership payments it links to them on the
  /// Transactions screen.
  Widget _statusCell(BuildContext context, _MemberRow row, double width) {
    final DateTime now = DateTime.now();
    final ContactGlFilter? paymentsFilter = _membershipPaymentsFilter(context, row, now);
    final String status = row.effectiveStatus;
    final bool overdue = row.isOverdue(now);
    final String source = status == kLifeMemberStatus
        ? 'Life member'
        : row.paidThroughYear != null
            ? 'Paid through ${row.paidThroughYear} (from membership payments)'
            : status.isEmpty
                ? 'No membership payments and no typed status'
                : 'No fully-paid year from membership payments — typed status';
    final ColorScheme cs = Theme.of(context).colorScheme;
    final Text statusText = Text(
      status.isEmpty ? '—' : status,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: overdue ? cs.error : paymentsFilter != null ? cs.primary : null,
            fontWeight: overdue ? FontWeight.bold : null,
            decoration: paymentsFilter != null ? TextDecoration.underline : null,
            decorationColor: overdue ? cs.error : cs.primary,
          ),
    );
    return SizedBox(
      width: width,
      child: Tooltip(
        message: [
          source,
          if (overdue) 'Not paid for ${now.year}',
          if (paymentsFilter != null) 'Click to view membership payments',
        ].join('\n'),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: paymentsFilter == null
              ? statusText
              : InkWell(
                  onTap: () => context.go('/transactions', extra: paymentsFilter),
                  child: statusText,
                ),
        ),
      ),
    );
  }

  Widget _readCell(BuildContext context, TextEditingController ctrl, double width) {
    return SizedBox(
      width: width,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Text(
          ctrl.text.isEmpty ? '—' : ctrl.text,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
    );
  }

  /// Splits a phone field into at most two numbers for stacked display.
  ///
  /// Strategy: split on 2+ spaces first; if that yields two parts, done.
  /// Otherwise count digits — ≤ 11 means a single number (spaces within it);
  /// > 11 means two numbers, so split the space-delimited tokens in half.
  static List<String> _splitPhone(String value) {
    if (value.isEmpty) return [value];
    final byDoubleSpace = value.split(RegExp(r'\s{2,}'));
    if (byDoubleSpace.length == 2) return byDoubleSpace;
    final digitCount = value.replaceAll(RegExp(r'\D'), '').length;
    if (digitCount <= 11) return [value];
    final tokens = value.split(' ');
    final mid = tokens.length ~/ 2;
    return [tokens.sublist(0, mid).join(' '), tokens.sublist(mid).join(' ')];
  }

  Widget _readPhoneCell(BuildContext context, TextEditingController ctrl, double width) {
    if (ctrl.text.isEmpty) return _readCell(context, ctrl, width);
    final numbers = _splitPhone(ctrl.text);
    if (numbers.length == 1) return _readCell(context, ctrl, width);
    return SizedBox(
      width: width,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: numbers
              .map((n) => Text(
                    n,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ))
              .toList(),
        ),
      ),
    );
  }

  Widget _subLabel(BuildContext context, String label, double width) {
    return SizedBox(
      width: width,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Text(
          label,
          style: Theme.of(context)
              .textTheme
              .labelSmall
              ?.copyWith(fontWeight: FontWeight.bold),
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
  }

  // ── Date cell helpers ──────────────────────────────────────────────────────

  // Date controllers hold DD/MM/YYYY; _isoToDisplay / _displayToIso (top-level)
  // handle conversion to/from ISO at load and save time.

  Future<void> _pickDate(TextEditingController ctrl) async {
    DateTime? initial;
    if (ctrl.text.isNotEmpty) {
      try {
        final parts = ctrl.text.split('/');
        if (parts.length == 3) {
          initial = DateTime(
              int.parse(parts[2]), int.parse(parts[1]), int.parse(parts[0]));
        }
      } catch (_) {}
    }
    final picked = await showDatePicker(
      context: context,
      initialDate: initial ?? DateTime.now(),
      firstDate: DateTime(1930),
      lastDate: DateTime(2060),
    );
    if (picked != null && mounted) {
      ctrl.text = _isoToDisplay(_isoDate(picked));
      widget.onChanged();
      setState(() {});
    }
  }

  void _clearDate(TextEditingController ctrl) {
    ctrl.text = '';
    widget.onChanged();
    setState(() {});
  }

  Widget _readDateCell(
      BuildContext context, TextEditingController ctrl, double width) {
    return SizedBox(
      width: width,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Text(
          ctrl.text.isEmpty ? '—' : ctrl.text,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
    );
  }

  /// The Wood Shop then Metal Shop equipment a member is trained on, one
  /// pill per item showing the equipment and the date trained. Display only
  /// — not tappable. The legacy per-shop induction dates are shown as
  /// outlined pills so dates recorded before per-equipment training stay
  /// visible.
  Widget _trainingCell(BuildContext context, _MemberRow row, double width) {
    final List<EquipmentTraining> training = [
      ...row.trainingIn(kWoodShopSection),
      ...row.trainingIn(kMetalShopSection),
    ];
    final List<(String, String)> inductions = [
      for (final (String label, String? date) in [
        ('Wood induction', row.woodworkingInduction),
        ('Metal induction', row.metalworkingInduction),
      ])
        if (date != null && date.isNotEmpty) (label, date),
    ];
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final TextStyle? style = Theme.of(context).textTheme.bodySmall;

    Widget pill(String label, String date, {required bool filled}) {
      final Color fg =
          filled ? scheme.onSecondaryContainer : scheme.onSurfaceVariant;
      return Tooltip(
        message: '$label — $date',
        child: Container(
          constraints: BoxConstraints(maxWidth: width - 8),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: ShapeDecoration(
            color: filled ? scheme.secondaryContainer : null,
            shape: StadiumBorder(
              side: filled
                  ? BorderSide.none
                  : BorderSide(color: scheme.outlineVariant),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(label,
                    overflow: TextOverflow.ellipsis,
                    style: style?.copyWith(
                        color: fg, fontWeight: FontWeight.w600)),
              ),
              const SizedBox(width: 6),
              Text(date, style: style?.copyWith(color: fg)),
            ],
          ),
        ),
      );
    }

    if (training.isEmpty && inductions.isEmpty) {
      return SizedBox(
        width: width,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text('—', style: style),
        ),
      );
    }
    return SizedBox(
      width: width,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        child: Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            for (final EquipmentTraining t in training)
              pill(t.equipment.label, _isoToDisplay(t.trainedOn), filled: true),
            for (final (String label, String date) in inductions)
              pill(label, _isoToDisplay(date), filled: false),
          ],
        ),
      ),
    );
  }

  /// Blank if this member has never been synced to O365; a green check if
  /// the most recent attempt succeeded; a red cross if it failed.
  /// [_MemberRow.o365SyncFailedAt] is always cleared server-side on the
  /// next success, so a non-null value here always reflects the *most
  /// recent* attempt's outcome, not just "has ever failed".
  Widget _o365StatusCell(BuildContext context, _MemberRow row, double width) {
    Widget? icon;
    String? tooltip;
    if (row.o365SyncFailedAt != null) {
      icon = Icon(Icons.cancel_outlined,
          color: Theme.of(context).colorScheme.error, size: 18);
      tooltip =
          'O365 sync failed ${_isoToDisplay(_isoDate(row.o365SyncFailedAt!.toLocal()))}';
    } else if (row.o365SyncedAt != null) {
      icon = const Icon(Icons.check_circle_outline, color: Colors.green, size: 18);
      tooltip =
          'Synced to O365 ${_isoToDisplay(_isoDate(row.o365SyncedAt!.toLocal()))}';
    }
    return SizedBox(
      width: width,
      child: Center(
        child: icon == null
            ? const SizedBox.shrink()
            : Tooltip(message: tooltip!, child: icon),
      ),
    );
  }

  /// Icon + dropdown for granting/changing/revoking a member's Shedbooks
  /// app role. Only shown for admins once the member has an O365 mailbox
  /// (app role assignment needs a real Entra ID user object).
  Widget _appRoleAction(BuildContext context, _MemberRow row) {
    final roleName = row.shedbooksAppRole;
    final isSelf = widget.currentUserEmail != null &&
        row.o365MailboxUpn != null &&
        widget.currentUserEmail!.toLowerCase() ==
            row.o365MailboxUpn!.toLowerCase();
    final hasAccess = roleName != null;

    return SizedBox(
      width: 32,
      height: 32,
      child: PopupMenuButton<AppRole?>(
        tooltip: isSelf
            ? 'You cannot change your own access here'
            : hasAccess
                ? 'Shedbooks access: $roleName'
                : 'Grant Shedbooks access',
        enabled: !isSelf && widget.onSetAppRole != null,
        padding: EdgeInsets.zero,
        style: IconButton.styleFrom(
          minimumSize: Size.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        icon: Icon(
          hasAccess
              ? Icons.admin_panel_settings
              : Icons.admin_panel_settings_outlined,
          size: 18,
          color: hasAccess
              ? Theme.of(context).colorScheme.primary
              : Theme.of(context).colorScheme.onSurfaceVariant,
        ),
        onSelected: (role) => widget.onSetAppRole?.call(row, role),
        itemBuilder: (ctx) => [
          for (final role in AppRole.values)
            PopupMenuItem<AppRole?>(
              value: role,
              enabled: roleName != role.name,
              child: Text(
                '${role.name[0].toUpperCase()}${role.name.substring(1)}',
                style: roleName == role.name
                    ? const TextStyle(fontWeight: FontWeight.bold)
                    : null,
              ),
            ),
          if (hasAccess) ...[
            const PopupMenuDivider(),
            const PopupMenuItem<AppRole?>(
              value: null,
              child: Text('Remove access'),
            ),
          ],
        ],
      ),
    );
  }

  // ── Edit panel ─────────────────────────────────────────────────────────────

  Widget _buildDateField(BuildContext context, String label,
      TextEditingController ctrl, InputDecoration baseDec) {
    final hasValue = ctrl.text.isNotEmpty;
    return InkWell(
      onTap: () => _pickDate(ctrl),
      child: InputDecorator(
        isEmpty: !hasValue,
        decoration: baseDec.copyWith(labelText: label),
        child: Row(
          children: [
            Expanded(
              child: Text(
                ctrl.text,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodyLarge,
              ),
            ),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: hasValue ? () => _clearDate(ctrl) : null,
              child: Padding(
                padding: const EdgeInsets.only(left: 4, right: 6),
                child: Icon(
                  hasValue ? Icons.clear : Icons.calendar_today_outlined,
                  size: 16,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// A dropdown listing the [sectionName] equipment from the Asset
  /// register, each with a "trained" checkbox. Ticks are held on
  /// [_MemberRow.trainedAssetIds] and written when the member is saved.
  Widget _buildTrainingField(BuildContext context, String label,
      String sectionName, _MemberRow row, InputDecoration baseDec) {
    final List<TrainingEquipment> items = widget.equipment
        .where((e) => e.isInSection(sectionName))
        .toList();
    final Map<String, String> savedDates = {
      for (final EquipmentTraining t in row.training)
        t.equipment.assetId: t.trainedOn,
    };
    final int trainedCount =
        items.where((e) => row.trainedAssetIds.contains(e.assetId)).length;
    final TextTheme text = Theme.of(context).textTheme;
    final Color muted = Theme.of(context).colorScheme.onSurfaceVariant;

    return MenuAnchor(
      style: const MenuStyle(
        maximumSize: WidgetStatePropertyAll(Size(460, 360)),
      ),
      menuChildren: [
        if (items.isEmpty)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text('No $sectionName equipment in the Asset register',
                style: text.bodySmall),
          ),
        for (final TrainingEquipment e in items)
          CheckboxMenuButton(
            value: row.trainedAssetIds.contains(e.assetId),
            closeOnActivate: false,
            onChanged: (bool? trained) {
              setState(() {
                if (trained ?? false) {
                  row.trainedAssetIds.add(e.assetId);
                } else {
                  row.trainedAssetIds.remove(e.assetId);
                }
              });
              widget.onChanged();
            },
            child: Text.rich(
              TextSpan(
                text: e.label,
                children: [
                  TextSpan(
                    text: savedDates.containsKey(e.assetId)
                        ? '  ${e.assetNo} · trained '
                            '${_isoToDisplay(savedDates[e.assetId]!)}'
                        : '  ${e.assetNo}',
                    style: text.bodySmall?.copyWith(color: muted),
                  ),
                ],
              ),
            ),
          ),
      ],
      builder: (BuildContext context, MenuController menu, Widget? _) {
        return InkWell(
          onTap: () => menu.isOpen ? menu.close() : menu.open(),
          child: InputDecorator(
            decoration: baseDec.copyWith(labelText: '$label — trained on'),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    trainedCount == 0
                        ? 'Select equipment'
                        : '$trainedCount of ${items.length} trained',
                    overflow: TextOverflow.ellipsis,
                    style: text.bodyLarge?.copyWith(
                        color: trainedCount == 0 ? muted : null),
                  ),
                ),
                Icon(Icons.arrow_drop_down, size: 20, color: muted),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildEditPanel(BuildContext context, _MemberRow row,
      {required String key, bool isPending = false}) {
    final baseDec = InputDecoration(
      border: const OutlineInputBorder(),
      isDense: true,
      contentPadding:
          const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      floatingLabelBehavior: FloatingLabelBehavior.always,
      filled: true,
      fillColor: Theme.of(context).colorScheme.surface,
    );

    Widget tf(String label, TextEditingController ctrl,
        {FocusNode? focusNode, String? helperText}) =>
        TextFormField(
          controller: ctrl,
          focusNode: focusNode,
          decoration: baseDec.copyWith(labelText: label, helperText: helperText),
          onChanged: (_) => widget.onChanged(),
        );

    Widget df(String label, TextEditingController ctrl) =>
        _buildDateField(context, label, ctrl, baseDec);

    // Minimum inner width so the panel spans the full table (32px = L+R padding).
    final double innerW = _tableW - 32;

    return Container(
      constraints: BoxConstraints(minWidth: _tableW),
      color: Theme.of(context).colorScheme.surfaceContainerLowest,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top-aligned: the Status field's "Paid YYYY" helper makes it taller.
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(
                width: 128,
                child: tf('First Name', row.firstNameCtrl,
                    focusNode: row.firstNameFocus)),
            const SizedBox(width: 8),
            SizedBox(
                width: 138,
                child: tf('Last Name', row.lastNameCtrl,
                    focusNode: row.lastNameFocus)),
            const SizedBox(width: 8),
            // 140px minimum so "DD/MM/YYYY" + icon never wraps.
            SizedBox(width: 140, child: df('Date Joined', row.dateJoinedCtrl)),
            const SizedBox(width: 8),
            // Payments override the typed status (except FLM); say so here.
            SizedBox(
                width: 88,
                child: tf('Status', row.statusCtrl,
                    helperText: row.paidThroughYear == null
                        ? null
                        : 'Paid ${row.paidThroughYear}')),
            const SizedBox(width: 8),
            SizedBox(width: 128, child: tf('Phone', row.phoneCtrl)),
            const SizedBox(width: 8),
            SizedBox(width: 140, child: df('Date of Birth', row.dobCtrl)),
          ]),
          const SizedBox(height: 8),
          // Email takes whatever of innerW the street and PO box leave.
          Row(children: [
            SizedBox(width: 300, child: tf('Street Address', row.streetCtrl)),
            const SizedBox(width: 8),
            SizedBox(width: 90, child: tf('PO Box', row.poBoxCtrl)),
            const SizedBox(width: 8),
            SizedBox(
                width: innerW - 300 - 90 - 16,
                child: tf('Email', row.emailCtrl)),
          ]),
          const SizedBox(height: 8),
          // 180 + 8 + 180 = 368 (name and phone side by side).
          Row(children: [
            SizedBox(
                width: 180,
                child: tf('Emergency Contact Name', row.emergencyNameCtrl)),
            const SizedBox(width: 8),
            SizedBox(
                width: 180,
                child: tf('Emergency Contact Phone', row.emergencyPhoneCtrl)),
            const SizedBox(width: 8),
            SizedBox(
                width: 200,
                child: _buildMembershipTypeField(context, row, baseDec)),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            SizedBox(
                width: 300,
                child: _buildTrainingField(
                    context, 'Woodworking', kWoodShopSection, row, baseDec)),
            const SizedBox(width: 8),
            SizedBox(
                width: 300,
                child: _buildTrainingField(
                    context, 'Metalworking', kMetalShopSection, row, baseDec)),
            const SizedBox(width: 8),
            SizedBox(width: 140, child: df('Gym Waiver', row.gymWaiverCtrl)),
          ]),
          const SizedBox(height: 12),
          // Bounded SizedBox so Spacer works inside an unbounded horizontal scroll.
          SizedBox(
            width: innerW,
            child: Row(
              children: [
                FilledButton(
                  onPressed: isPending
                      ? () => widget.onSaveNew?.call(row)
                      : () => _saveEdit(row, key),
                  child: const Text('Save'),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: isPending
                      ? widget.onCancelNew
                      : () => _cancelEdit(row, key),
                  child: const Text('Cancel'),
                ),
                if (!isPending) ...[
                  const Spacer(),
                  TextButton.icon(
                    icon: Icon(Icons.delete_outline,
                        size: 16,
                        color: Theme.of(context).colorScheme.error),
                    label: Text('Delete',
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.error)),
                    onPressed: () => widget.onDelete(row),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ── Header ─────────────────────────────────────────────────────────────────

  Widget _headerCell(
      BuildContext context, String label, int sortIndex, double width) {
    final isActive = widget.sortColumn == sortIndex;
    return SizedBox(
      width: width,
      child: InkWell(
        onTap: () => widget.onSort(sortIndex),
        borderRadius: BorderRadius.circular(4),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  label,
                  style: Theme.of(context)
                      .textTheme
                      .labelSmall
                      ?.copyWith(fontWeight: FontWeight.bold),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (isActive) ...[
                const SizedBox(width: 2),
                Icon(
                  widget.sortAscending
                      ? Icons.arrow_upward_rounded
                      : Icons.arrow_downward_rounded,
                  size: 10,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    return Row(
      children: [
        const SizedBox(width: _kExpandW),
        _headerCell(context, 'First Name', 0, _kFirstNameW),
        _headerCell(context, 'Last Name', 1, _kLastNameW),
        _headerCell(context, 'Date Joined', 2, _kDateJoinedW),
        _headerCell(context, 'Status', 3, _kStatusW),
        _headerCell(context, 'Type', 14, _kTypeW),
        _headerCell(context, 'Phone', 7, _kPhoneW),
        _headerCell(context, 'Training', 10, _trainingW),
        _headerCell(context, 'Gym Waiver', 12, _kGymWaiverW),
        _headerCell(context, 'O365', 13, _kO365W),
        const SizedBox(width: _kActionsW),
      ],
    );
  }

  // ── Rows ───────────────────────────────────────────────────────────────────

  Widget _buildRow(BuildContext context, _MemberRow row,
      {bool isPending = false}) {
    final key = row.id ?? '__new__';
    final isEditing = isPending || (_editing.contains(key) && widget.canEdit);

    if (isEditing) {
      return _buildEditPanel(context, row, key: key, isPending: isPending);
    }

    final isExpanded = _expanded.contains(key);
    final isDirty = row.isDirty;
    final bool isOverdue = row.id != null && row.isOverdue(DateTime.now());

    return Container(
      decoration: BoxDecoration(
        color: isDirty
            ? Theme.of(context).colorScheme.tertiaryContainer.withAlpha(60)
            : isOverdue
                ? Theme.of(context).colorScheme.errorContainer.withAlpha(70)
                : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // At least 48 high; grows when the training chips wrap.
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                GestureDetector(
                  onTap: () => _toggleExpand(key),
                  child: SizedBox(
                    width: _kExpandW,
                    height: 48,
                    child: Center(
                      child: Icon(
                        isExpanded
                            ? Icons.keyboard_arrow_down_rounded
                            : Icons.keyboard_arrow_right_rounded,
                        size: 18,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
                _readCell(context, row.firstNameCtrl, _kFirstNameW),
                _readCell(context, row.lastNameCtrl, _kLastNameW),
                _readCell(context, row.dateJoinedCtrl, _kDateJoinedW),
                _statusCell(context, row, _kStatusW),
                _typeCell(context, row, _kTypeW),
                _readPhoneCell(context, row.phoneCtrl, _kPhoneW),
                _trainingCell(context, row, _trainingW),
                _readDateCell(context, row.gymWaiverCtrl, _kGymWaiverW),
                _o365StatusCell(context, row, _kO365W),
                SizedBox(
                  width: _kActionsW,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (widget.canEdit)
                        IconButton(
                          icon: Icon(Icons.edit_outlined,
                              size: 18,
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant),
                          tooltip: 'Edit',
                          onPressed: () => _startEdit(key),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                              minWidth: 32, minHeight: 32),
                        ),
                      if (widget.canEdit)
                        IconButton(
                          icon: Icon(Icons.delete_outline,
                              size: 18,
                              color: Theme.of(context).colorScheme.error),
                          tooltip: 'Delete',
                          onPressed: () => widget.onDelete(row),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                              minWidth: 32, minHeight: 32),
                        ),
                      if (widget.canCreateMailbox && row.o365MailboxUpn == null)
                        IconButton(
                          icon: Icon(Icons.mail_outline,
                              size: 18,
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant),
                          tooltip: 'Create O365 mailbox',
                          onPressed: widget.onCreateMailbox == null
                              ? null
                              : () => widget.onCreateMailbox!(row),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                              minWidth: 32, minHeight: 32),
                        )
                      else if (widget.canCreateMailbox && row.o365MailboxUpn != null)
                        SizedBox(
                          width: 32,
                          height: 32,
                          child: IconButton(
                            icon: Icon(Icons.mail,
                                size: 18,
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant
                                    .withAlpha(150)),
                            tooltip: 'O365 mailbox: ${row.o365MailboxUpn}\nClick to rename',
                            onPressed: widget.onRenameMailbox == null
                                ? null
                                : () => widget.onRenameMailbox!(row),
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                                minWidth: 32, minHeight: 32),
                          ),
                        ),
                      if (widget.canSetRole && row.o365MailboxUpn != null)
                        _appRoleAction(context, row),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (isExpanded)
            Container(
              color: Theme.of(context).colorScheme.surfaceContainerLowest,
              padding: const EdgeInsets.fromLTRB(_kExpandW, 6, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      _subLabel(context, 'Street Address', 200),
                      const SizedBox(width: 12),
                      _subLabel(context, 'PO Box', 90),
                      const SizedBox(width: 12),
                      _subLabel(context, 'Email', 200),
                      const SizedBox(width: 12),
                      _subLabel(context, 'Date of Birth', 110),
                      const SizedBox(width: 12),
                      _subLabel(context, 'Emergency Contact', 180),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      _readCell(context, row.streetCtrl, 200),
                      const SizedBox(width: 12),
                      _readCell(context, row.poBoxCtrl, 90),
                      const SizedBox(width: 12),
                      _readCell(context, row.emailCtrl, 200),
                      const SizedBox(width: 12),
                      _readDateCell(context, row.dobCtrl, 110),
                      const SizedBox(width: 12),
                      SizedBox(
                        width: 180,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                row.emergencyNameCtrl.text.isEmpty
                                    ? '—'
                                    : row.emergencyNameCtrl.text,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                              if (row.emergencyPhoneCtrl.text.isNotEmpty)
                                Text(
                                  row.emergencyPhoneCtrl.text,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        _trainingW = (constraints.maxWidth - _kFixedColumnsW)
            .clamp(_kTrainingMinW, _kTrainingMaxW)
            .floorToDouble();
        return _buildTable(context);
      },
    );
  }

  Widget _buildTable(BuildContext context) {
    final _MemberRow? pending = widget.pendingRow;
    return PinnedFooterTable(
      minWidth: _tableW,
      controller: _scrollController,
      header: _buildHeader(context),
      itemCount: widget.rows.length,
      itemBuilder: (BuildContext context, int i) =>
          _buildRow(context, widget.rows[i]),
      emptyMessage: pending == null
          ? 'No members yet. Use "Add member" to create one.'
          : null,
      footer: pending != null
          ? _buildRow(context, pending, isPending: true)
          : TableAddButton(
              label: 'Add member',
              onPressed: widget.canEdit ? widget.onAddNew : null,
            ),
    );
  }
}
