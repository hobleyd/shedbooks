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

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../models/bank_account_entry.dart';
import '../models/closing_bank_balance_entry.dart';
import '../models/general_ledger_entry.dart';
import '../models/gl_pair_filter.dart';
import '../models/locked_month_entry.dart';
import '../models/transaction_entry.dart';
import '../models/permission_page.dart';
import '../services/api_client.dart';
import '../services/permission_service.dart';
import '../services/reference_data_cache.dart';

class _MonthSummary {
  final int month;
  int incomeCents = 0;
  int outgoingsCents = 0;

  _MonthSummary(this.month);

  int get netCents => incomeCents - outgoingsCents;
}

class _GlPair {
  final String incomeId;
  final String expenseId;

  const _GlPair({required this.incomeId, required this.expenseId});
}

class _GlSummary {
  /// The paired accounts, each rolled up with its sub-accounts.
  final GlPairFilter filter;
  int incomeCents = 0;
  int expensesCents = 0;

  _GlSummary(this.filter);

  GeneralLedgerEntry get incomeGl => filter.incomeGl;

  int get netCents => incomeCents - expensesCents;
}

/// Dashboard showing income, outgoings and net by month, plus a
/// configurable paired GL account breakdown — both navigable by year.
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  bool _loading = true;
  String? _loadError;
  List<TransactionEntry> _allTransactions = [];
  List<_MonthSummary> _months = [];
  List<ClosingBankBalanceEntry> _closingBalances = [];

  // GL accounts, bank accounts and locked months are shared via the cache.
  List<GeneralLedgerEntry> get _glEntries => context.read<ReferenceDataCache>().glEntries;
  List<BankAccountEntry> get _bankAccounts => context.read<ReferenceDataCache>().bankAccounts;
  List<LockedMonthEntry> get _lockedMonths => context.read<ReferenceDataCache>().lockedMonths;

  int _viewYear = DateTime.now().year;
  final List<_GlPair> _selectedPairs = [];
  bool _prefSaving = false;

  String? _pickerIncomeId;
  String? _pickerExpenseId;

  static const _monthNames = [
    '', 'January', 'February', 'March', 'April', 'May', 'June',
    'July', 'August', 'September', 'October', 'November', 'December',
  ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final client = context.read<ApiClient>();
      final cache = context.read<ReferenceDataCache>();
      final results = await Future.wait([
        client.get('/dashboard-preferences'),
        client.get('/closing-bank-balances'),
      ]);
      // GL accounts, transactions and locked months are required; bank
      // accounts are admin-only and may legitimately fail to load for other
      // roles.
      await Future.wait(
          [cache.refreshGl(), cache.refreshTransactions(), cache.refreshLockedMonths()]);
      unawaited(cache.refreshBankAccounts());
      if (!mounted) return;

      if (results.any((r) => r.statusCode != 200) ||
          cache.glStatus == LoadStatus.error ||
          cache.transactionsStatus == LoadStatus.error ||
          cache.lockedMonthsStatus == LoadStatus.error) {
        String message;
        final badRes =
            results.where((r) => r.statusCode != 200).firstOrNull;
        if (badRes != null) {
          message = 'Failed to load (${badRes.statusCode})';
        } else if (cache.transactionsStatus == LoadStatus.error) {
          message = cache.transactionsError ?? 'Failed to load transactions';
        } else if (cache.glStatus == LoadStatus.error) {
          message = cache.glError ?? 'Failed to load general ledger';
        } else {
          message = cache.lockedMonthsError ?? 'Failed to load locked months';
        }
        setState(() {
          _loadError = message;
          _loading = false;
        });
        return;
      }

      final transactions = cache.transactions;
      final glEntries = cache.glEntries;

      final prefJson = jsonDecode(results[0].body) as Map<String, dynamic>;
      final rawPairs = (prefJson['selectedAccountPairs'] as List?) ?? [];
      final savedPairs = rawPairs
          .whereType<Map<String, dynamic>>()
          .map((m) => _GlPair(
                incomeId: m['incomeGlId'] as String,
                expenseId: m['expenseGlId'] as String,
              ))
          .where((p) =>
              glEntries.any((g) => g.id == p.incomeId) &&
              glEntries.any((g) => g.id == p.expenseId))
          .toList();

      final closingBalances = (jsonDecode(results[1].body) as List)
          .map((e) =>
              ClosingBankBalanceEntry.fromJson(e as Map<String, dynamic>))
          .toList();

      setState(() {
        _allTransactions = transactions;
        _closingBalances = closingBalances;
        _selectedPairs
          ..clear()
          ..addAll(savedPairs);
        _months = _buildMonthSummaries(transactions, _viewYear);
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _loadError = 'Failed to load: $e';
          _loading = false;
        });
      }
    }
  }

  List<_MonthSummary> _buildMonthSummaries(
      List<TransactionEntry> transactions, int year) {
    final now = DateTime.now();
    final maxMonth = year == now.year ? now.month : 12;

    final summaries = {
      for (var m = 1; m <= maxMonth; m++) m: _MonthSummary(m),
    };

    for (final t in transactions) {
      final parts = t.transactionDate.split('-');
      if (parts.length < 2) continue;
      final tYear = int.tryParse(parts[0]);
      final month = int.tryParse(parts[1]);
      if (tYear != year || month == null || !summaries.containsKey(month)) {
        continue;
      }
      if (t.isCredit) {
        summaries[month]!.incomeCents += t.totalAmount;
      } else {
        summaries[month]!.outgoingsCents += t.totalAmount;
      }
    }

    return summaries.values.toList();
  }

  List<_GlSummary> _buildGlSummaries() {
    return _selectedPairs.map((pair) {
      final incomeGl = _glEntries.firstWhere((g) => g.id == pair.incomeId);
      final expenseGl = _glEntries.firstWhere((g) => g.id == pair.expenseId);
      // Sub-accounts roll up into their parent's single line.
      final summary = _GlSummary(GlPairFilter.rollUp(
          incomeGl: incomeGl, expenseGl: expenseGl, all: _glEntries));
      for (final t in _allTransactions) {
        final parts = t.transactionDate.split('-');
        if (parts.isEmpty || int.tryParse(parts[0]) != _viewYear) continue;
        if (summary.filter.incomeGlIds.contains(t.generalLedgerId) && t.isCredit) {
          summary.incomeCents += t.totalAmount;
        }
        if (summary.filter.expenseGlIds.contains(t.generalLedgerId) && !t.isCredit) {
          summary.expensesCents += t.totalAmount;
        }
      }
      return summary;
    }).toList();
  }

  Future<void> _savePreference() async {
    if (_prefSaving) return;
    setState(() => _prefSaving = true);
    try {
      await context.read<ApiClient>().put(
            '/dashboard-preferences',
            jsonEncode({
              'selectedAccountPairs': _selectedPairs
                  .map((p) =>
                      {'incomeGlId': p.incomeId, 'expenseGlId': p.expenseId})
                  .toList(),
            }),
          );
    } finally {
      if (mounted) setState(() => _prefSaving = false);
    }
  }

  void _addPair() {
    final incomeId = _pickerIncomeId;
    final expenseId = _pickerExpenseId;
    if (incomeId == null || expenseId == null) return;
    setState(() {
      _selectedPairs.add(_GlPair(incomeId: incomeId, expenseId: expenseId));
      _pickerIncomeId = null;
      _pickerExpenseId = null;
    });
    _savePreference();
  }

  void _removePair(int index) {
    setState(() => _selectedPairs.removeAt(index));
    _savePreference();
  }

  bool _isMonthLocked(_MonthSummary m) {
    final key = '$_viewYear-${m.month.toString().padLeft(2, '0')}';
    return _lockedMonths.any((l) => l.monthYear == key);
  }

  /// Returns a map of bankAccountId -> balanceCents for [month] in [_viewYear].
  ///
  /// Cash-type accounts use a running balance computed from all cash-flagged
  /// transactions (income adds, expenses subtract), since Cash accounts skip
  /// the bank reconciliation process and have no closing_bank_balances entries.
  Map<String, int> _monthEndBalances(int month) {
    final yearMonth = '$_viewYear-${month.toString().padLeft(2, '0')}';
    final result = <String, int>{
      for (final b in _closingBalances.where((b) => b.balanceDate.startsWith(yearMonth)))
        b.bankAccountId: b.balanceCents,
    };

    // For Cash-type accounts, compute running balance from all cash-flagged
    // transactions up to this month (income adds, expenses subtract).
    for (final account in _bankAccounts.where((a) => a.accountType == BankAccountType.cash)) {
      if (result.containsKey(account.id)) continue;
      bool hasCash = false;
      int balance = 0;
      for (final t in _allTransactions) {
        if (!t.isCash) continue;
        final txYearMonth = t.transactionDate.length >= 7 ? t.transactionDate.substring(0, 7) : '';
        if (txYearMonth.compareTo(yearMonth) <= 0) {
          hasCash = true;
          balance += t.isCredit ? t.totalAmount : -t.totalAmount;
        }
      }
      if (hasCash) result[account.id] = balance;
    }

    return result;
  }

  /// For non-cash accounts that have no closing balance in [month], returns the
  /// immediately prior month's closing balance as an opening-balance carry-over.
  Map<String, int> _monthCarriedBalances(int month, Map<String, int> closingBalances) {
    final result = <String, int>{};
    final String prevYearMonth;
    if (month > 1) {
      prevYearMonth = '$_viewYear-${(month - 1).toString().padLeft(2, '0')}';
    } else {
      prevYearMonth = '${_viewYear - 1}-12';
    }
    for (final account in _bankAccounts.where((a) => a.accountType != BankAccountType.cash)) {
      if (closingBalances.containsKey(account.id)) continue;
      final prevBalance = _closingBalances
          .where((b) => b.bankAccountId == account.id && b.balanceDate.startsWith(prevYearMonth))
          .firstOrNull;
      if (prevBalance != null) result[account.id] = prevBalance.balanceCents;
    }
    return result;
  }

  bool get _canGoForwardYear => _viewYear < DateTime.now().year;

  void _prevYear() => setState(() {
        _viewYear--;
        _months = _buildMonthSummaries(_allTransactions, _viewYear);
      });

  void _nextYear() {
    if (_canGoForwardYear) {
      setState(() {
        _viewYear++;
        _months = _buildMonthSummaries(_allTransactions, _viewYear);
      });
    }
  }

  String _formatAmount(int cents) {
    final dollars = cents / 100;
    final parts = dollars.toStringAsFixed(2).split('.');
    final intPart = parts[0];
    final decPart = parts[1];

    final buffer = StringBuffer();
    int count = 0;
    for (int i = intPart.length - 1; i >= 0; i--) {
      if (count > 0 && count % 3 == 0) buffer.write(',');
      buffer.write(intPart[i]);
      count++;
    }
    return '\$${buffer.toString().split('').reversed.join()}.$decPart';
  }

  // ── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    context.watch<ReferenceDataCache>();
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildHeader(),
          const SizedBox(height: 24),
          Expanded(child: _buildBody()),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    return Row(
      children: [
        Text('Dashboard', style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(width: 16),
        IconButton(
          icon: const Icon(Icons.chevron_left),
          onPressed: _loading ? null : _prevYear,
          tooltip: 'Previous year',
        ),
        Text('$_viewYear', style: Theme.of(context).textTheme.titleLarge),
        IconButton(
          icon: const Icon(Icons.chevron_right),
          onPressed: (!_loading && _canGoForwardYear) ? _nextYear : null,
          tooltip: 'Next year',
        ),
        const Spacer(),
        if (!_loading) ...[
          if (context.watch<PermissionService>().canReadPage(PermissionPage.reportsMonthly))
            IconButton(
              icon: const Icon(Icons.assignment_outlined),
              onPressed: () => context.go('/reports/monthly'),
              tooltip: 'Generate Monthly Report',
            ),
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _load,
            tooltip: 'Refresh',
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
            Text(_loadError!,
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
            const SizedBox(height: 16),
            FilledButton(onPressed: _load, child: const Text('Retry')),
          ],
        ),
      );
    }
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildMonthTable(),
          const SizedBox(height: 40),
          const Divider(),
          const SizedBox(height: 24),
          _buildGlBreakdownSection(),
          const SizedBox(height: 32),
        ],
      ),
    );
  }

  // ── Monthly summary table ──────────────────────────────────────────────────

  Widget _buildMonthTable() {
    final totalIncome = _months.fold(0, (s, m) => s + m.incomeCents);
    final totalOutgoings = _months.fold(0, (s, m) => s + m.outgoingsCents);
    final totalNet = totalIncome - totalOutgoings;

    final headerStyle = Theme.of(context).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.bold);
    const monthWidth = 80.0;
    const colWidth = 120.0;
    const totalColWidth = 140.0;

    double accountColWidth(BankAccountEntry a) =>
        a.accountType == BankAccountType.cash ? 90.0 : 150.0;
    final accountWidths = {
      for (final a in _bankAccounts) a.id: accountColWidth(a),
    };

    // Pre-compute balances for every displayed month once.
    final allMonthBalances = <int, Map<String, int>>{
      for (final m in _months) m.month: _monthEndBalances(m.month),
    };
    final allMonthCarriedBalances = <int, Map<String, int>>{
      for (final m in _months) m.month: _monthCarriedBalances(m.month, allMonthBalances[m.month]!),
    };

    // x = row-padding(4) + month(80) + 3×col(360) + half-gap(8) = 452
    const double _separatorX = 452;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Stack(
        children: [
          Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
            child: Row(
              children: [
                const SizedBox(width: monthWidth),
                SizedBox(
                    width: colWidth,
                    child: Text('Income',
                        style: headerStyle, textAlign: TextAlign.right)),
                SizedBox(
                    width: colWidth,
                    child: Text('Outgoings',
                        style: headerStyle, textAlign: TextAlign.right)),
                SizedBox(
                    width: colWidth,
                    child: Text('Net',
                        style: headerStyle, textAlign: TextAlign.right)),
                const SizedBox(width: 17),
                ..._bankAccounts.map((a) => SizedBox(
                      width: accountColWidth(a),
                      child: Text(a.accountName,
                          style: headerStyle,
                          textAlign: TextAlign.right,
                          overflow: TextOverflow.ellipsis),
                    )),
                SizedBox(
                    width: totalColWidth,
                    child: Text('Total Balance',
                        style: headerStyle, textAlign: TextAlign.right)),
              ],
            ),
          ),
          const Divider(height: 1),
          ..._months.map((m) => _buildMonthRow(
              m, colWidth, accountWidths, totalColWidth,
              allMonthBalances[m.month]!,
              allMonthCarriedBalances[m.month]!)),
          const Divider(height: 1, thickness: 2),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
            child: Row(
              children: [
                SizedBox(
                  width: monthWidth,
                  child: Text(
                    'Total',
                    style: Theme.of(context)
                        .textTheme
                        .bodyMedium
                        ?.copyWith(fontWeight: FontWeight.bold),
                  ),
                ),
                SizedBox(
                    width: colWidth,
                    child: _amountText(totalIncome, isIncome: true, bold: true)),
                SizedBox(
                    width: colWidth,
                    child: _amountText(totalOutgoings, isIncome: false, bold: true)),
                SizedBox(width: colWidth, child: _netText(totalNet, bold: true)),
                const SizedBox(width: 17),
                ..._bankAccounts.map((a) => SizedBox(width: accountColWidth(a))),
                const SizedBox(width: totalColWidth),
              ],
            ),
          ),
          ],
          ),
          Positioned(
            left: _separatorX,
            top: 0,
            bottom: 0,
            child: Container(width: 1, color: Colors.black26),
          ),
        ],
      ),
    );
  }

  Widget _buildMonthRow(
    _MonthSummary m,
    double colWidth,
    Map<String, double> accountWidths,
    double totalColWidth,
    Map<String, int> balances,
    Map<String, int> carriedBalances,
  ) {
    final displayBalances = {...carriedBalances, ...balances};
    // When all account balances are carried from the prior month (no closing balance recorded),
    // project the running total by adding this month's net income/outgoings.
    final carriedNet = balances.isEmpty && carriedBalances.isNotEmpty ? m.netCents : 0;
    final totalBalance = displayBalances.values.fold<int>(0, (sum, val) => sum + val) + carriedNet;
    final isLocked = _isMonthLocked(m);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          child: Row(
            children: [
              SizedBox(
                width: 80,
                child: Text(_monthNames[m.month],
                    style: Theme.of(context).textTheme.bodyMedium),
              ),
              SizedBox(
                  width: colWidth,
                  child: _amountText(m.incomeCents, isIncome: true)),
              SizedBox(
                  width: colWidth,
                  child: _amountText(m.outgoingsCents, isIncome: false)),
              SizedBox(width: colWidth, child: _netText(m.netCents)),
              const SizedBox(width: 17),
              ..._bankAccounts.map((account) {
                final balance = balances[account.id];
                final carried = carriedBalances[account.id];
                final showLock = isLocked && balance != null;
                final width = accountWidths[account.id] ?? 150.0;

                // All balance cells reserve the same 18px on the right for the
                // lock icon so balance numbers align across all rows in the column.
                Widget iconSlot = showLock
                    ? Tooltip(
                        message: 'Month is locked',
                        child: Padding(
                          padding: const EdgeInsets.only(left: 4),
                          child: Icon(Icons.lock_outlined,
                              size: 14, color: Colors.orange.shade700),
                        ),
                      )
                    : const SizedBox(width: 18);

                if (balance == null && carried == null) {
                  return SizedBox(
                    width: width,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Flexible(
                          child: Text('—',
                              style: const TextStyle(color: Colors.black38),
                              textAlign: TextAlign.right),
                        ),
                        iconSlot,
                      ],
                    ),
                  );
                }

                if (balance != null) {
                  return SizedBox(
                    width: width,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Flexible(child: _netText(balance)),
                        iconSlot,
                      ],
                    ),
                  );
                }

                // Carried-over opening balance from prior month closing balance.
                return SizedBox(
                  width: width,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Flexible(
                        child: Tooltip(
                          message: 'Opening balance (carried from prior month)',
                          child: Text(
                            _formatAmount(carried!),
                            style: const TextStyle(
                              color: Colors.black38,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                            textAlign: TextAlign.right,
                          ),
                        ),
                      ),
                      iconSlot,
                    ],
                  ),
                );
              }),
              SizedBox(
                width: totalColWidth,
                child: displayBalances.isEmpty
                    ? Text('—',
                        style: const TextStyle(color: Colors.black38),
                        textAlign: TextAlign.right)
                    : _netText(totalBalance, bold: true),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
      ],
    );
  }

  // ── GL breakdown table ─────────────────────────────────────────────────────

  Widget _buildGlBreakdownSection() {
    final summaries = _buildGlSummaries();
    const colWidth = 160.0;
    const labelWidth = 280.0;
    final headerStyle = Theme.of(context).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.bold);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Special Initiatives', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 4),
        Text(
          'Each row pairs an income account with an expense account. '
          'The label shows the income account; Net = Income − Expense. '
          'Sub-accounts are included in their parent account\'s totals.',
          style: Theme.of(context)
              .textTheme
              .bodySmall
              ?.copyWith(color: Colors.black54),
        ),
        const SizedBox(height: 16),
        if (summaries.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
            child: Row(
              children: [
                const SizedBox(width: 36),
                SizedBox(
                    width: labelWidth,
                    child: Text('Account', style: headerStyle)),
                SizedBox(
                    width: colWidth,
                    child: Text('Income',
                        style: headerStyle, textAlign: TextAlign.right)),
                SizedBox(
                    width: colWidth,
                    child: Text('Expenses',
                        style: headerStyle, textAlign: TextAlign.right)),
                SizedBox(
                    width: colWidth,
                    child: Text('Net',
                        style: headerStyle, textAlign: TextAlign.right)),
              ],
            ),
          ),
          const Divider(height: 1),
          ...(summaries.asMap().entries.toList()
                ..sort((a, b) => b.value.netCents.compareTo(a.value.netCents)))
              .map((e) => _buildGlRow(e.value, e.key, colWidth, labelWidth)),
          const SizedBox(height: 16),
        ],
        _buildGlPicker(),
      ],
    );
  }

  Widget _buildGlRow(
      _GlSummary s, int index, double colWidth, double labelWidth) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          child: Row(
            children: [
              SizedBox(
                width: 36,
                child: IconButton(
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  icon: const Icon(Icons.remove_circle_outline, size: 18),
                  color: Colors.red.shade400,
                  tooltip: 'Remove',
                  onPressed: _prefSaving ? null : () => _removePair(index),
                ),
              ),
              SizedBox(
                width: labelWidth,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.arrow_circle_down_outlined,
                            size: 14, color: Colors.green.shade700),
                        const SizedBox(width: 4),
                        Expanded(
                          child: InkWell(
                            mouseCursor: SystemMouseCursors.click,
                            borderRadius: BorderRadius.circular(4),
                            onTap: () => context.go('/transactions',
                                extra: s.filter),
                            child: Text(
                              s.incomeGl.description,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                color: Theme.of(context).colorScheme.primary,
                                decoration: TextDecoration.underline,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              SizedBox(
                  width: colWidth,
                  child: _amountText(s.incomeCents, isIncome: true)),
              SizedBox(
                  width: colWidth,
                  child: _amountText(s.expensesCents, isIncome: false)),
              SizedBox(width: colWidth, child: _netText(s.netCents)),
            ],
          ),
        ),
        const Divider(height: 1),
      ],
    );
  }

  Widget _buildGlPicker() {
    // The pickers show names without labels, so they are listed by name.
    List<GeneralLedgerEntry> byName(GlDirection direction) =>
        _glEntries.where((g) => g.direction == direction).toList()
          ..sort((a, b) => a.description.compareTo(b.description));
    final List<GeneralLedgerEntry> incomeGls = byName(GlDirection.moneyIn);
    final List<GeneralLedgerEntry> expenseGls = byName(GlDirection.moneyOut);
    final canAdd = _pickerIncomeId != null && _pickerExpenseId != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Add row',
            style: Theme.of(context)
                .textTheme
                .labelMedium
                ?.copyWith(color: Colors.black54)),
        const SizedBox(height: 8),
        Row(
          children: [
            _buildAccountDropdown(
              hint: 'Income account…',
              value: _pickerIncomeId,
              entries: incomeGls,
              color: Colors.green.shade700,
              icon: Icons.arrow_circle_down_outlined,
              onChanged: (v) => setState(() => _pickerIncomeId = v),
            ),
            const SizedBox(width: 12),
            _buildAccountDropdown(
              hint: 'Expense account…',
              value: _pickerExpenseId,
              entries: expenseGls,
              color: Colors.red.shade700,
              icon: Icons.arrow_circle_up_outlined,
              onChanged: (v) => setState(() => _pickerExpenseId = v),
            ),
            const SizedBox(width: 16),
            FilledButton.icon(
              onPressed: (canAdd && !_prefSaving) ? _addPair : null,
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Add'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildAccountDropdown({
    required String hint,
    required String? value,
    required List<GeneralLedgerEntry> entries,
    required Color color,
    required IconData icon,
    required void Function(String?) onChanged,
  }) {
    return SizedBox(
      width: 220,
      child: InputDecorator(
        decoration: const InputDecoration(
          border: OutlineInputBorder(),
          isDense: true,
          contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        ),
        child: DropdownButton<String>(
          hint: Text(hint, style: const TextStyle(fontSize: 13)),
          value: value,
          isExpanded: true,
          underline: const SizedBox(),
          isDense: true,
        items: entries
            .map((g) => DropdownMenuItem(
                  value: g.id,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icon, size: 14, color: color),
                      const SizedBox(width: 6),
                      Text(g.description, style: const TextStyle(fontSize: 13)),
                    ],
                  ),
                ))
            .toList(),
        onChanged: _prefSaving ? null : onChanged,
      ),
    ),
    );
  }

  // ── Shared text widgets ────────────────────────────────────────────────────

  Widget _amountText(int cents, {required bool isIncome, bool bold = false}) {
    final style = TextStyle(
      color: isIncome ? Colors.black87 : Colors.red.shade700,
      fontWeight: bold ? FontWeight.bold : FontWeight.normal,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final text = cents == 0
        ? '—'
        : isIncome
            ? _formatAmount(cents)
            : '(${_formatAmount(cents)})';
    return Text(text, style: style, textAlign: TextAlign.right);
  }

  Widget _netText(int netCents, {bool bold = false, double? fontSize}) {
    final isNegative = netCents < 0;
    final style = TextStyle(
      color: isNegative ? Colors.red.shade700 : Colors.black87,
      fontWeight: bold ? FontWeight.bold : FontWeight.normal,
      fontSize: fontSize,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final text = netCents == 0
        ? '—'
        : isNegative
            ? '(${_formatAmount(netCents.abs())})'
            : _formatAmount(netCents);
    return Text(text, style: style, textAlign: TextAlign.right);
  }
}
