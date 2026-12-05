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

import 'package:flutter/material.dart';

import '../models/bank_account_entry.dart';
import '../services/month_lock_service.dart';
import '../utils/month_lock_status.dart';
import 'term_deposit_balance_choice.dart';

/// Shown when a report needs a month locked on every account but some
/// aren't. Each unlocked account offers its own way to lock:
/// bank accounts link to Bank Reconciliation, term deposits ask the
/// standard carry-over / manual-balance question, and cash just locks.
class UnlockedAccountsDialog extends StatefulWidget {
  /// The month to lock, `YYYY-MM`.
  final String monthYear;

  /// Human label for [monthYear], e.g. "November 2026".
  final String monthLabel;

  /// The accounts not yet locked for [monthYear].
  final List<BankAccountEntry> unlockedAccounts;

  /// Locks an account; null when the user may not lock months, in which
  /// case only the Bank Reconciliation links are offered.
  final MonthLockService? lockService;

  /// Called (after the dialog closes) to open Bank Reconciliation for an
  /// account.
  final ValueChanged<String> onOpenBankReconciliation;

  /// Creates the dialog.
  const UnlockedAccountsDialog({
    super.key,
    required this.monthYear,
    required this.monthLabel,
    required this.unlockedAccounts,
    required this.lockService,
    required this.onOpenBankReconciliation,
  });

  /// Shows the dialog. Completes with true once every account is locked and
  /// the user chose to carry on generating; false or null otherwise.
  static Future<bool?> show(
    BuildContext context, {
    required String monthYear,
    required String monthLabel,
    required List<BankAccountEntry> unlockedAccounts,
    required MonthLockService? lockService,
    required ValueChanged<String> onOpenBankReconciliation,
  }) =>
      showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => UnlockedAccountsDialog(
          monthYear: monthYear,
          monthLabel: monthLabel,
          unlockedAccounts: unlockedAccounts,
          lockService: lockService,
          onOpenBankReconciliation: onOpenBankReconciliation,
        ),
      );

  @override
  State<UnlockedAccountsDialog> createState() => _UnlockedAccountsDialogState();
}

class _UnlockedAccountsDialogState extends State<UnlockedAccountsDialog> {
  final Set<String> _lockedIds = {};
  String? _lockingId;
  final Map<String, String> _errors = {};
  final Map<String, TermDepositBalanceMode> _tdModes = {};
  final Map<String, TextEditingController> _tdControllers = {};

  bool get _allLocked =>
      widget.unlockedAccounts.every((a) => _lockedIds.contains(a.id));

  @override
  void dispose() {
    for (final TextEditingController c in _tdControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _tdController(String id) =>
      _tdControllers.putIfAbsent(id, TextEditingController.new);

  Future<void> _lock(BankAccountEntry account) async {
    final bool isTd = lockRouteFor(account.accountType) == MonthLockRoute.termDeposit;
    int? manualCents;
    if (isTd && _tdModes[account.id] == TermDepositBalanceMode.manualEntry) {
      manualCents = TermDepositBalanceChoice.parseCents(_tdController(account.id).text);
      if (manualCents == null) {
        setState(() => _errors[account.id] = 'Enter a valid closing balance.');
        return;
      }
    }

    setState(() {
      _lockingId = account.id;
      _errors.remove(account.id);
    });
    try {
      await widget.lockService!.lockMonth(
        monthYear: widget.monthYear,
        bankAccountId: account.id,
        isTermDeposit: isTd,
        manualClosingCents: manualCents,
      );
      if (mounted) setState(() => _lockedIds.add(account.id));
    } catch (e) {
      if (mounted) setState(() => _errors[account.id] = 'Failed to lock: $e');
    } finally {
      if (mounted) setState(() => _lockingId = null);
    }
  }

  void _openBankRec(String accountId) {
    Navigator.of(context).pop(false);
    widget.onOpenBankReconciliation(accountId);
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      icon: Icon(
        _allLocked ? Icons.lock_outlined : Icons.error_outline,
        color: _allLocked ? Colors.green : scheme.error,
      ),
      title: Text(_allLocked
          ? '${widget.monthLabel} is locked'
          : 'Accounts not locked for ${widget.monthLabel}'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_allLocked
                  ? 'Every account is now locked. You can generate the report.'
                  : 'The monthly report can\'t be generated until every '
                      'account is locked for ${widget.monthLabel}.'),
              const SizedBox(height: 16),
              for (final BankAccountEntry a in widget.unlockedAccounts) ...[
                _buildAccountRow(a),
                const Divider(),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _lockingId != null ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _allLocked && _lockingId == null
              ? () => Navigator.of(context).pop(true)
              : null,
          child: const Text('Generate report'),
        ),
      ],
    );
  }

  Widget _buildAccountRow(BankAccountEntry account) {
    final bool locked = _lockedIds.contains(account.id);
    final bool busy = _lockingId == account.id;
    final MonthLockRoute route = lockRouteFor(account.accountType);
    final bool canLock = widget.lockService != null;
    final String? error = _errors[account.id];

    final String hint = switch (route) {
      MonthLockRoute.bankReconciliation =>
        'Complete the bank reconciliation to lock this account.',
      MonthLockRoute.termDeposit => canLock
          ? ''
          : 'Ask an administrator to lock this account.',
      MonthLockRoute.cash => canLock
          ? 'Nothing to reconcile — just lock it.'
          : 'Ask an administrator to lock this account.',
    };

    final Widget trailing;
    if (locked) {
      trailing = const Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.check_circle, color: Colors.green, size: 18),
        SizedBox(width: 4),
        Text('Locked'),
      ]);
    } else if (route == MonthLockRoute.bankReconciliation) {
      trailing = OutlinedButton.icon(
        onPressed: _lockingId != null ? null : () => _openBankRec(account.id),
        icon: const Icon(Icons.account_balance_outlined, size: 16),
        label: const Text('Bank Reconciliation'),
      );
    } else if (canLock) {
      trailing = FilledButton.icon(
        onPressed: _lockingId != null ? null : () => _lock(account),
        icon: busy
            ? const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
            : const Icon(Icons.lock_outlined, size: 16),
        label: const Text('Lock'),
      );
    } else {
      trailing = const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(account.accountName,
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                    Text(account.accountTypeLabel,
                        style: const TextStyle(fontSize: 12, color: Colors.black54)),
                  ],
                ),
              ),
              trailing,
            ],
          ),
          if (!locked && hint.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(hint,
                  style: const TextStyle(fontSize: 12, color: Colors.black54)),
            ),
          if (!locked && route == MonthLockRoute.termDeposit && canLock)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: TermDepositBalanceChoice(
                mode: _tdModes[account.id] ?? TermDepositBalanceMode.carryOver,
                onModeChanged: (m) => setState(() => _tdModes[account.id] = m),
                manualBalanceController: _tdController(account.id),
                enabled: _lockingId == null,
              ),
            ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(error,
                  style: TextStyle(
                      fontSize: 12, color: Theme.of(context).colorScheme.error)),
            ),
        ],
      ),
    );
  }
}
