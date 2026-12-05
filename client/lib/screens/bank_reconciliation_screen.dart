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

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../models/bank_account_summary.dart';
import '../models/cba_statement_data.dart';
import '../models/invoice_entry.dart';
import '../models/transaction_entry.dart';
import '../services/api_client.dart';
import '../services/reference_data_cache.dart';
import '../utils/bank_row_matching.dart';
import '../utils/cba_receipt_parser.dart';
import '../utils/receipt_format.dart';
import '../widgets/bank_match_widgets.dart';

// ── Data model ────────────────────────────────────────────────────────────────

class _RecRow {
  final CbaTransactionEntry source;

  // Date as YYYY-MM-DD (matches source.date from server parser).
  final String processDate;

  List<String> parsedReceipts;
  BankMatchStatus status = BankMatchStatus.unmatched;
  List<TransactionEntry> matched = const [];

  // Set when this credit row was matched to an unpaid invoice by invoice number.
  InvoiceEntry? invoiceMatch;

  _RecRow({
    required this.source,
    required this.processDate,
    this.parsedReceipts = const [],
  });

  bool get needsAction => status.needsAction;

  bool get isResolved =>
      status == BankMatchStatus.autoMatched ||
      status == BankMatchStatus.manuallyMatched ||
      status == BankMatchStatus.invoiceMatched;
}

// ── Matching logic (pure, unit-tested) ──────────────────────────────────────

/// Result of matching a single bank statement row against the ledger.
/// [invoiceMatch] is only ever set by [matchRecCreditRow].
typedef RecRowMatchResult = ({
  BankMatchStatus status,
  List<TransactionEntry> matched,
  InvoiceEntry? invoiceMatch,
});

/// Matching decision for a debit ("Money-Out") bank statement row. Pulled out
/// as a top-level function (rather than kept as a private [State] method) so
/// it can be unit tested directly with plain Dart values, independent of
/// Flutter widget infrastructure — see
/// `test/utils/bank_reconciliation_matching_test.dart`.
///
/// [alreadyImportedByKey] is precomputed by the caller from its own
/// `_importedRowKeys` set (rows already brought in via a prior CSV import) —
/// whether this exact date/debit/amount combination was seen before.
RecRowMatchResult matchRecDebitRow({
  required List<TransactionEntry> allTransactions,
  required Set<String> reservedIds,
  required String? selectedBankAccountId,
  required List<String> parsedReceipts,
  required String description,
  required int amountCents,
  required String processDate,
  required Map<String, String> contactNames,
  required bool alreadyImportedByKey,
}) {
  final referencedTxns = allTransactions
      .where((t) => referenceMatches(
            parsedReceipts: parsedReceipts,
            description: description,
            transaction: t,
          ))
      .toList();

  if (parsedReceipts.isNotEmpty || referencedTxns.isNotEmpty) {
    final found = referencedTxns
        .where((t) =>
            !t.bankMatched &&
            !reservedIds.contains(t.id) &&
            (t.bankAccountId == null || t.bankAccountId == selectedBankAccountId) &&
            t.transactionType == 'debit')
        .toList();

    if (found.isEmpty) {
      final already = referencedTxns.any((t) =>
          t.bankMatched &&
          (t.bankAccountId == null || t.bankAccountId == selectedBankAccountId) &&
          t.transactionType == 'debit');
      return (
        status: already ? BankMatchStatus.alreadyImported : BankMatchStatus.unmatched,
        matched: [],
        invoiceMatch: null,
      );
    }

    final subset = findMatchingSubset(found, amountCents);
    return (
      status: subset != null ? BankMatchStatus.autoMatched : BankMatchStatus.amountMismatch,
      matched: subset ?? found,
      invoiceMatch: null,
    );
  }

  // Check for ABA batch name (e.g. WMS260620001) before falling back to date+amount.
  final batchName = extractAbaBatchName(description);
  if (batchName != null) {
    final batchFound = allTransactions
        .where((t) =>
            !t.bankMatched &&
            !reservedIds.contains(t.id) &&
            (t.bankAccountId == null || t.bankAccountId == selectedBankAccountId) &&
            t.transactionType == 'debit' &&
            t.abaBatchName == batchName)
        .toList();
    if (batchFound.isNotEmpty) {
      final subset = findMatchingSubset(batchFound, amountCents);
      return (
        status: subset != null ? BankMatchStatus.autoMatched : BankMatchStatus.amountMismatch,
        matched: subset ?? batchFound,
        invoiceMatch: null,
      );
    }
    // Batch transactions already bank-matched (e.g. via CSV import).
    final alreadyByBatch = allTransactions
        .where((t) =>
            t.bankMatched &&
            (t.bankAccountId == null || t.bankAccountId == selectedBankAccountId) &&
            t.transactionType == 'debit' &&
            t.abaBatchName == batchName)
        .toList();
    final batchTotal = alreadyByBatch.fold(0, (int s, t) => s + t.totalAmount);
    if (alreadyByBatch.isNotEmpty && batchTotal == amountCents) {
      return (status: BankMatchStatus.alreadyImported, matched: [], invoiceMatch: null);
    }
  }

  // A split transaction is compared at the total of its lines — it is one
  // amount on the bank statement — and matched as a whole.
  final candidatePayments = paymentsTotalling(
      allTransactions.where((t) =>
          !t.bankMatched &&
          !reservedIds.contains(t.id) &&
          (t.bankAccountId == null || t.bankAccountId == selectedBankAccountId) &&
          t.transactionType == 'debit' &&
          t.transactionDate == processDate),
      amountCents);
  final candidates = [for (final p in candidatePayments) ...p.lines];

  if (candidatePayments.length == 1) {
    return (status: BankMatchStatus.autoMatched, matched: candidates, invoiceMatch: null);
  } else if (candidatePayments.length > 1) {
    final disambiguated = disambiguateByContactName(candidates, description, contactNames);
    return disambiguated != null
        ? (status: BankMatchStatus.autoMatched, matched: disambiguated, invoiceMatch: null)
        : (status: BankMatchStatus.needsSelection, matched: candidates, invoiceMatch: null);
  } else {
    // A single already-matched transaction may not carry the full bank
    // amount on its own — e.g. an invoice with several line items is
    // split into one transaction per line item. Check whether some
    // subset of already-matched transactions on this date sums to it.
    final alreadyMatchedTxns = allTransactions
        .where((t) =>
            t.bankMatched &&
            (t.bankAccountId == null || t.bankAccountId == selectedBankAccountId) &&
            t.transactionType == 'debit' &&
            t.transactionDate == processDate)
        .toList();
    final already =
        findMatchingSubset(alreadyMatchedTxns, amountCents) != null || alreadyImportedByKey;
    return (
      status: already ? BankMatchStatus.alreadyImported : BankMatchStatus.unmatched,
      matched: [],
      invoiceMatch: null,
    );
  }
}

/// Matching decision for a credit ("Money-In") bank statement row. See
/// [matchRecDebitRow] for why this is a top-level function and what
/// [alreadyImportedByKey] means.
RecRowMatchResult matchRecCreditRow({
  required List<TransactionEntry> allTransactions,
  required Set<String> reservedIds,
  required String? selectedBankAccountId,
  required List<String> parsedReceipts,
  required String description,
  required int amountCents,
  required String processDate,
  required Map<String, String> contactNames,
  required List<InvoiceEntry> unpaidInvoices,
  required bool alreadyImportedByKey,
}) {
  if (parsedReceipts.isNotEmpty) {
    final found = allTransactions
        .where((t) =>
            !t.bankMatched &&
            !reservedIds.contains(t.id) &&
            (t.bankAccountId == null || t.bankAccountId == selectedBankAccountId) &&
            t.transactionType == 'credit' &&
            parsedReceipts.contains(t.receiptNumber))
        .toList();

    if (found.isNotEmpty) {
      final subset = findMatchingSubset(found, amountCents);
      return (
        status: subset != null ? BankMatchStatus.autoMatched : BankMatchStatus.amountMismatch,
        matched: subset ?? found,
        invoiceMatch: null,
      );
    }

    final alreadyByReceipt = allTransactions.any((t) =>
        t.bankMatched &&
        (t.bankAccountId == null || t.bankAccountId == selectedBankAccountId) &&
        t.transactionType == 'credit' &&
        parsedReceipts.contains(t.receiptNumber));
    if (alreadyByReceipt) {
      return (status: BankMatchStatus.alreadyImported, matched: [], invoiceMatch: null);
    }

    // Check unpaid invoices by invoice number.
    final matchedInvoice =
        unpaidInvoices.where((inv) => parsedReceipts.contains(inv.invoiceNumber)).firstOrNull;
    if (matchedInvoice != null) {
      return (
        status: BankMatchStatus.invoiceMatched,
        matched: [],
        invoiceMatch: matchedInvoice,
      );
    }
  }

  // A split transaction is compared at the total of its lines — it is one
  // amount on the bank statement — and matched as a whole.
  final candidatePayments = paymentsTotalling(
      allTransactions.where((t) =>
          !t.bankMatched &&
          !reservedIds.contains(t.id) &&
          (t.bankAccountId == null || t.bankAccountId == selectedBankAccountId) &&
          t.transactionType == 'credit' &&
          t.transactionDate == processDate),
      amountCents);
  final candidates = [for (final p in candidatePayments) ...p.lines];

  if (candidatePayments.length == 1) {
    return (status: BankMatchStatus.autoMatched, matched: candidates, invoiceMatch: null);
  } else if (candidatePayments.length > 1) {
    final disambiguated = disambiguateByContactName(candidates, description, contactNames);
    return disambiguated != null
        ? (status: BankMatchStatus.autoMatched, matched: disambiguated, invoiceMatch: null)
        : (status: BankMatchStatus.needsSelection, matched: candidates, invoiceMatch: null);
  } else {
    // A single already-matched transaction may not carry the full bank
    // amount on its own — e.g. an invoice with several line items is
    // split into one transaction per line item. Check whether some
    // subset of already-matched transactions on this date sums to it.
    final alreadyMatchedTxns = allTransactions
        .where((t) =>
            t.bankMatched &&
            (t.bankAccountId == null || t.bankAccountId == selectedBankAccountId) &&
            t.transactionType == 'credit' &&
            t.transactionDate == processDate)
        .toList();
    final already =
        findMatchingSubset(alreadyMatchedTxns, amountCents) != null || alreadyImportedByKey;
    return (
      status: already ? BankMatchStatus.alreadyImported : BankMatchStatus.unmatched,
      matched: [],
      invoiceMatch: null,
    );
  }
}

// ── Screen ────────────────────────────────────────────────────────────────────

enum _Phase { upload, results, matching }

class BankReconciliationScreen extends StatefulWidget {
  /// Account to pre-select, e.g. when linked from the Monthly Report's
  /// unlocked-accounts check.
  final String? initialBankAccountId;

  const BankReconciliationScreen({super.key, this.initialBankAccountId});

  @override
  State<BankReconciliationScreen> createState() =>
      _BankReconciliationScreenState();
}

class _BankReconciliationScreenState extends State<BankReconciliationScreen> {
  // Loaded reference data.
  bool _loading = true;
  String? _loadError;
  List<TransactionEntry> _allTransactions = [];
  List<InvoiceEntry> _unpaidInvoices = [];
  Set<String> _lockedMonths = {};

  // Contacts, entity details and bank accounts are shared via the cache.
  Map<String, String> get _contactNames =>
      {for (final c in context.read<ReferenceDataCache>().contacts) c.id: c.name};
  ReceiptFormat get _moneyInFormat =>
      ReceiptFormat(context.read<ReferenceDataCache>().entityDetails?.moneyInReceiptFormat ?? '');
  ReceiptFormat get _moneyOutFormat =>
      ReceiptFormat(context.read<ReferenceDataCache>().entityDetails?.moneyOutReceiptFormat ?? '');
  List<BankAccountSummary> get _bankAccounts =>
      context.read<ReferenceDataCache>().bankAccountSummaries;

  // Previously-imported bank rows (from CSV import sessions).
  // Used as a fallback "already imported" signal when a PDF row cannot be
  // matched to any ledger transaction — e.g. WMS batch payments whose
  // aba_batch_name was never stamped because the ABA was generated externally.
  Set<String> _importedRowKeys = {};

  // Bank account selection.
  String? _selectedBankAccountId;

  // PDF parse result.
  _Phase _phase = _Phase.upload;
  bool _parsing = false;
  String? _parseError;
  CbaStatementData? _statement;

  // Editable balance overrides (in cents, null = use parsed value).
  final _openingCtrl = TextEditingController();
  final _closingCtrl = TextEditingController();

  // Matching phase.
  List<_RecRow> _rows = [];
  final Set<String> _reservedIds = {};
  // IDs reserved by partial (amount-mismatched) manual matches — still shown in other rows' dropdowns.
  final Set<String> _partialMatchIds = {};

  bool _savingMatches = false;
  bool _locking = false;

  // ── Lifecycle ────────────────────────────────────────────────────────────────

  @override
  void initState() {
    super.initState();
    _selectedBankAccountId = widget.initialBankAccountId;
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void didUpdateWidget(BankReconciliationScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The screen is kept alive in the shell, so a later link with a
    // different account arrives here rather than in initState. Only switch
    // on the upload step, never mid-reconciliation.
    final String? id = widget.initialBankAccountId;
    if (id != null &&
        id != oldWidget.initialBankAccountId &&
        _phase == _Phase.upload) {
      setState(() => _selectedBankAccountId = id);
    }
  }

  @override
  void dispose() {
    _openingCtrl.dispose();
    _closingCtrl.dispose();
    super.dispose();
  }

  // ── Data loading ─────────────────────────────────────────────────────────────

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final client = context.read<ApiClient>();
      final cache = context.read<ReferenceDataCache>();
      final biFuture = client.get('/bank-imports');
      await Future.wait([
        cache.refreshTransactions(),
        cache.refreshInvoices(),
        cache.refreshLockedMonths(),
        cache.refreshEntityDetails(),
        cache.refreshContacts(),
        cache.refreshBankAccountSummaries(),
      ]);
      final biRes = await biFuture;

      if (cache.transactionsStatus == LoadStatus.error) {
        throw Exception('Failed to load transactions');
      }
      _allTransactions = cache.transactions.toList();

      _lockedMonths = cache.lockedMonths
          .map((e) => '${e.monthYear}:${e.bankAccountId}')
          .toSet();

      // Pre-select if only one bank account exists.
      if (cache.bankAccountSummaries.length == 1 &&
          _selectedBankAccountId == null) {
        _selectedBankAccountId = cache.bankAccountSummaries.first.id;
      }

      if (cache.invoicesStatus != LoadStatus.error) {
        _unpaidInvoices =
            cache.invoices.where((i) => !i.isPaid).toList();
      }

      if (biRes.statusCode == 200) {
        final list = jsonDecode(biRes.body) as List<dynamic>;
        _importedRowKeys = {
          for (final j in list)
            _bankImportKey(
              j['processDate'] as String,
              j['isDebit'] as bool,
              j['amountCents'] as int,
            ),
        };
      }
    } catch (e) {
      if (mounted) setState(() => _loadError = e.toString());
      return;
    }
    if (mounted) setState(() => _loading = false);
  }

  // ── PDF upload & parse ───────────────────────────────────────────────────────

  Future<void> _pickPdf() async {
    if (_selectedBankAccountId == null) return;

    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf'],
      withData: true,
    );
    if (result == null || result.files.isEmpty) return;
    final file = result.files.first;
    final bytes = file.bytes;
    if (bytes == null) return;

    setState(() {
      _parsing = true;
      _parseError = null;
    });

    try {
      final client = context.read<ApiClient>();
      final res = await client.postBytes(
        '/bank-reconciliation/parse-statement',
        bytes,
        headers: {'X-File-Name': file.name},
      );

      if (res.statusCode == 200) {
        final json = jsonDecode(res.body) as Map<String, dynamic>;
        final stmt = CbaStatementData.fromJson(json);
        _statement = stmt;
        _openingCtrl.text = _centsToDisplay(stmt.openingBalanceCents);
        _closingCtrl.text = _centsToDisplay(stmt.closingBalanceCents);
        _phase = _Phase.results;
        _parseError = null;
        _buildAndMatchRows();
      } else {
        final msg = (jsonDecode(res.body) as Map?)?['error']?.toString() ??
            'Parse failed (${res.statusCode})';
        _parseError = msg;
      }
    } catch (e) {
      _parseError = e.toString();
    } finally {
      if (mounted) setState(() => _parsing = false);
    }
  }

  // ── Balance check & lock ─────────────────────────────────────────────────────

  String? _statementMonthYear() {
    final stmt = _statement;
    if (stmt == null) return null;
    final parts = stmt.statementPeriod.split(' - ');
    if (parts.isEmpty) return null;
    return _parsePeriodMonthYear(parts.last.trim());
  }

  String? _statementEndDate() {
    final stmt = _statement;
    if (stmt == null) return null;
    final parts = stmt.statementPeriod.split(' - ');
    if (parts.length < 2) return null;
    return _parsePeriodIsoDate(parts.last.trim());
  }

  String? _parsePeriodMonthYear(String dateStr) {
    // "30 Apr 2026" → "2026-04"
    const months = {
      'Jan': '01', 'Feb': '02', 'Mar': '03', 'Apr': '04',
      'May': '05', 'Jun': '06', 'Jul': '07', 'Aug': '08',
      'Sep': '09', 'Oct': '10', 'Nov': '11', 'Dec': '12',
    };
    final parts = dateStr.trim().split(' ');
    if (parts.length < 3) return null;
    final m = months[parts[1]];
    if (m == null) return null;
    return '${parts[2]}-$m';
  }

  String? _parsePeriodIsoDate(String dateStr) {
    // "30 Apr 2026" → "2026-04-30"
    const months = {
      'Jan': '01', 'Feb': '02', 'Mar': '03', 'Apr': '04',
      'May': '05', 'Jun': '06', 'Jul': '07', 'Aug': '08',
      'Sep': '09', 'Oct': '10', 'Nov': '11', 'Dec': '12',
    };
    final parts = dateStr.trim().split(' ');
    if (parts.length < 3) return null;
    final m = months[parts[1]];
    if (m == null) return null;
    return '${parts[2]}-$m-${parts[0].padLeft(2, '0')}';
  }

  bool get _monthAlreadyLocked {
    final my = _statementMonthYear();
    final accountId = _selectedBankAccountId;
    return my != null &&
        accountId != null &&
        _lockedMonths.contains('$my:$accountId');
  }

  int get _openingCents =>
      _parseCentsFromDisplay(_openingCtrl.text) ??
      (_statement?.openingBalanceCents ?? 0);

  int get _closingCents =>
      _parseCentsFromDisplay(_closingCtrl.text) ??
      (_statement?.closingBalanceCents ?? 0);

  List<TransactionEntry> _monthTransactions() {
    final my = _statementMonthYear();
    if (my == null) return [];
    // Transactions already bank-matched to a *different* account are excluded —
    // they belong to another reconciliation. Unmatched transactions (bankAccountId
    // still null) stay in scope since they haven't been attributed to an account yet.
    return _allTransactions
        .where((t) =>
            t.transactionDate.startsWith(my) &&
            (t.bankAccountId == null ||
                t.bankAccountId == _selectedBankAccountId))
        .toList();
  }

  bool get _allMonthTransactionsMatched {
    final txs = _monthTransactions();
    return txs.isNotEmpty && txs.every((t) => t.bankMatched);
  }

  int _computedClosingCents() {
    // Use bank row amounts (not ledger amounts) to avoid double-counting a
    // ledger transaction that is split across multiple bank rows (e.g. a
    // single P-26013 $5.23 matched to both a $0.55 and a $4.68 bank row).
    // Unresolved rows (unmatched / needsSelection) are excluded so an
    // incomplete reconciliation surfaces as a balance difference.
    int balance = _openingCents;
    for (final row in _rows) {
      final isResolved = row.matched.isNotEmpty ||
          row.status == BankMatchStatus.skipped ||
          row.status == BankMatchStatus.alreadyImported ||
          row.status == BankMatchStatus.invoiceMatched;
      if (!isResolved) continue;
      if (row.source.isDebit) {
        balance -= row.source.amountCents;
      } else {
        balance += row.source.amountCents;
      }
    }
    return balance;
  }

  bool get _balancesMatch => _computedClosingCents() == _closingCents;

  String? get _selectedAccountName {
    if (_selectedBankAccountId == null) return null;
    try {
      return _bankAccounts
          .firstWhere((a) => a.id == _selectedBankAccountId)
          .accountName;
    } catch (_) {
      return null;
    }
  }

  Future<void> _saveMatchesAndReview() async {
    setState(() => _savingMatches = true);
    final client = context.read<ApiClient>();

    try {
      // 1. Bank-match transaction-matched rows. Manually matched rows are
      // grouped by the bank row's clearing date and sent with that date, so
      // the transaction's date gets stamped to it — otherwise a manual match
      // against a mismatched reference keeps its original date and is
      // invisible to date-based re-detection on the next import/
      // reconciliation. Auto-matched rows (matched by receipt, which already
      // carries no date requirement) are sent without a date so their
      // existing, correct date is left untouched.
      final manualIdsByDate = <String, List<String>>{};
      final autoIds = <String>[];
      for (final row in _rows.where((r) =>
          r.status == BankMatchStatus.autoMatched ||
          r.status == BankMatchStatus.manuallyMatched)) {
        for (final t in row.matched) {
          if (row.status == BankMatchStatus.manuallyMatched) {
            manualIdsByDate.putIfAbsent(row.processDate, () => []).add(t.id);
          } else {
            autoIds.add(t.id);
          }
        }
      }

      Future<bool> postMatch(List<String> ids, {String? transactionDate}) async {
        if (ids.isEmpty) return true;
        final body = <String, dynamic>{
          'transactionIds': ids,
          'bankAccountId': _selectedBankAccountId,
        };
        if (transactionDate != null) body['transactionDate'] = transactionDate;
        final res = await client.post('/transactions/bank-match', jsonEncode(body));
        if (res.statusCode != 204) {
          final msg = (jsonDecode(res.body) as Map?)?['error']?.toString() ??
              'Save failed (${res.statusCode})';
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating),
            );
          }
          return false;
        }
        final idSet = ids.toSet();
        _allTransactions = _allTransactions
            .map((t) => idSet.contains(t.id)
                ? t.copyWith(
                    bankMatched: true,
                    bankAccountId: _selectedBankAccountId,
                    transactionDate: transactionDate,
                  )
                : t)
            .toList();
        return true;
      }

      if (!await postMatch(autoIds)) return;
      for (final entry in manualIdsByDate.entries) {
        if (!await postMatch(entry.value, transactionDate: entry.key)) return;
      }

      // 2. Mark invoice-matched rows as paid.
      final invoiceRows = _rows
          .where((r) => r.status == BankMatchStatus.invoiceMatched &&
              r.invoiceMatch != null)
          .toList();

      for (final row in invoiceRows) {
        final invoice = row.invoiceMatch!;
        final res = await client.post(
          '/invoices/${invoice.id}/mark-paid',
          jsonEncode({'transactionDate': row.processDate}),
        );
        if (res.statusCode != 200) {
          final msg =
              (jsonDecode(res.body) as Map?)?['error']?.toString() ??
                  'Failed to mark invoice ${invoice.invoiceNumber} as paid';
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                  content: Text(msg), behavior: SnackBarBehavior.floating),
            );
          }
          return;
        }
        // Remove from unpaid list so it won't be re-matched on re-entry.
        _unpaidInvoices =
            _unpaidInvoices.where((inv) => inv.id != invoice.id).toList();
      }

      // Push to the shared cache once for the whole batch (not per-row) so
      // other screens retained off-screen (transactions, invoices, monthly
      // report) pick up these bank-match/mark-paid writes.
      if (mounted) {
        final cache = context.read<ReferenceDataCache>();
        unawaited(cache.refreshTransactions());
        unawaited(cache.refreshInvoices());
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('Failed to save matches: $e'),
              behavior: SnackBarBehavior.floating),
        );
      }
      return;
    } finally {
      if (mounted) setState(() => _savingMatches = false);
    }

    if (mounted) setState(() => _phase = _Phase.results);
  }

  Future<void> _lockMonth() async {
    final my = _statementMonthYear();
    final endDate = _statementEndDate();
    if (my == null || endDate == null) return;

    if (_selectedBankAccountId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Select a bank account before locking the month.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Lock month?'),
        content: Text(
          'Lock $my? No further transactions will be editable in this period.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Lock'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _locking = true);
    try {
      final client = context.read<ApiClient>();

      // Save closing balance and lock month concurrently.
      final results = await Future.wait([
        client.post(
          '/closing-bank-balances',
          jsonEncode({
            'bankAccountId': _selectedBankAccountId,
            'balanceDate': endDate,
            'balanceCents': _closingCents,
            'statementPeriod': _statement!.statementPeriod,
          }),
        ),
        client.post('/locked-months', jsonEncode({
          'monthYear': my,
          'bankAccountId': _selectedBankAccountId,
        })),
      ]);

      final balanceRes = results[0];
      if (balanceRes.statusCode != 201) {
        final msg =
            (jsonDecode(balanceRes.body) as Map?)?['error'] ?? balanceRes.statusCode;
        throw Exception('Failed to save closing balance: $msg');
      }

      final lockRes = results[1];
      if (lockRes.statusCode != 204) {
        final msg =
            (jsonDecode(lockRes.body) as Map?)?['error'] ?? lockRes.statusCode;
        throw Exception('Failed to lock month: $msg');
      }

      _lockedMonths = {..._lockedMonths, '$my:$_selectedBankAccountId'};
      if (mounted) context.read<ReferenceDataCache>().refreshLockedMonths();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('$my has been locked.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
        // The screen is kept alive in an IndexedStack, so reset it now —
        // otherwise returning to this tab later shows the just-finished
        // results screen instead of prompting for a bank account.
        setState(() {
          _phase = _Phase.upload;
          _statement = null;
          _parseError = null;
          _rows = [];
          _reservedIds.clear();
          _partialMatchIds.clear();
          _selectedBankAccountId = null;
          _openingCtrl.clear();
          _closingCtrl.clear();
        });
        context.go('/transactions');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to lock: $e'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _locking = false);
    }
  }

  // ── Matching phase ────────────────────────────────────────────────────────────

  // Builds `_rows` from the parsed statement and runs auto-matching against
  // ledger transactions. Called both right after a PDF is parsed (so the
  // results screen shows an accurate computed closing balance immediately)
  // and when entering the matching phase.
  void _buildAndMatchRows() {
    final stmt = _statement;
    if (stmt == null) return;

    final now = DateTime.now();
    _rows = stmt.transactions.map((tx) {
      final date = tx.date;
      final desc = tx.description;
      final List<String> receipts;
      if (tx.isDebit) {
        receipts = parseCbaReceiptNumbers(desc, _moneyOutFormat, at: now);
      } else {
        receipts = parseCbaReceiptNumbers(desc, _moneyInFormat, at: now);
      }
      return _RecRow(
        source: tx,
        processDate: date,
        parsedReceipts: receipts,
      );
    }).toList();

    _reservedIds.clear();
    _partialMatchIds.clear();
    for (final row in _rows) {
      _matchRow(row);
    }
  }

  void _enterMatchingPhase() {
    if (_statement == null) return;
    _buildAndMatchRows();
    setState(() => _phase = _Phase.matching);
  }

  void _matchRow(_RecRow row) {
    if (row.source.isDebit) {
      _matchDebitRow(row);
    } else {
      _matchCreditRow(row);
    }
    for (final t in row.matched) _reservedIds.add(t.id);
  }

  static String _bankImportKey(String date, bool isDebit, int amountCents) =>
      '$date|${isDebit ? 'd' : 'c'}|$amountCents';

  void _matchDebitRow(_RecRow row) {
    final result = matchRecDebitRow(
      allTransactions: _allTransactions,
      reservedIds: _reservedIds,
      selectedBankAccountId: _selectedBankAccountId,
      parsedReceipts: row.parsedReceipts,
      description: row.source.description,
      amountCents: row.source.amountCents,
      processDate: row.processDate,
      contactNames: _contactNames,
      alreadyImportedByKey: _importedRowKeys.contains(
          _bankImportKey(row.processDate, true, row.source.amountCents)),
    );
    row.status = result.status;
    row.matched = result.matched;
  }

  void _matchCreditRow(_RecRow row) {
    final result = matchRecCreditRow(
      allTransactions: _allTransactions,
      reservedIds: _reservedIds,
      selectedBankAccountId: _selectedBankAccountId,
      parsedReceipts: row.parsedReceipts,
      description: row.source.description,
      amountCents: row.source.amountCents,
      processDate: row.processDate,
      contactNames: _contactNames,
      unpaidInvoices: _unpaidInvoices,
      alreadyImportedByKey: _importedRowKeys.contains(
          _bankImportKey(row.processDate, false, row.source.amountCents)),
    );
    row.status = result.status;
    row.matched = result.matched;
    row.invoiceMatch = result.invoiceMatch;
  }

  void _recomputeFrom(int index) {
    for (int i = index; i < _rows.length; i++) {
      if (!_isUserResolved(_rows[i].status)) {
        for (final t in _rows[i].matched) _reservedIds.remove(t.id);
      }
    }
    for (int i = index; i < _rows.length; i++) {
      if (!_isUserResolved(_rows[i].status)) {
        _matchRow(_rows[i]);
      }
    }
  }

  static bool _isUserResolved(BankMatchStatus s) =>
      s == BankMatchStatus.manuallyMatched ||
      s == BankMatchStatus.skipped ||
      s == BankMatchStatus.alreadyImported ||
      s == BankMatchStatus.invoiceMatched;

  void _toggleSkip(_RecRow row) {
    final idx = _rows.indexOf(row);
    if (idx < 0) return;
    setState(() {
      if (row.status == BankMatchStatus.skipped) {
        row.status = BankMatchStatus.unmatched;
        row.matched = [];
        _recomputeFrom(idx);
      } else {
        for (final t in row.matched) {
          _reservedIds.remove(t.id);
          _partialMatchIds.remove(t.id);
        }
        row.matched = [];
        row.invoiceMatch = null;
        row.status = BankMatchStatus.skipped;
        _recomputeFrom(idx + 1);
      }
    });
  }

  Future<void> _openManualMatch(_RecRow row) async {
    final rowIndex = _rows.indexOf(row);
    if (rowIndex < 0) return;

    // Release this row's current matches so they appear as selectable.
    for (final t in row.matched) {
      _reservedIds.remove(t.id);
      _partialMatchIds.remove(t.id);
    }

    final type = row.source.isDebit ? 'debit' : 'credit';
    final month = _yearMonth(row.processDate);
    final candidates = _allTransactions
        .where((t) =>
            (!_reservedIds.contains(t.id) || _partialMatchIds.contains(t.id)) &&
            (t.bankAccountId == null ||
                t.bankAccountId == _selectedBankAccountId) &&
            t.transactionType == type &&
            _yearMonth(t.transactionDate) == month)
        .toList()
      ..sort((a, b) {
        // Unmatched transactions first, then by date descending.
        if (a.bankMatched != b.bankMatched) {
          return a.bankMatched ? 1 : -1;
        }
        return b.transactionDate.compareTo(a.transactionDate);
      });

    // For credit rows, offer unpaid invoices that match the exact bank amount.
    final invoiceCandidates = !row.source.isDebit
        ? _unpaidInvoices
            .where((inv) => inv.totalWithGstCents == row.source.amountCents)
            .toList()
        : <InvoiceEntry>[];

    if (!mounted) return;
    final result = await showDialog<ManualMatchResult>(
      context: context,
      builder: (ctx) => ManualMatchDialog(
        description: row.source.description,
        processDate: row.processDate,
        bankAmountCents: row.source.amountCents,
        candidates: candidates,
        contactNames: _contactNames,
        initialSelection: Set<String>.from(row.matched.map((t) => t.id)),
        invoiceMatches: invoiceCandidates,
        initialInvoice: row.invoiceMatch,
      ),
    );

    if (result == null) {
      // Cancelled — restore previous transaction matches.
      final prevTotal =
          row.matched.fold(0, (s, t) => s + t.totalAmount);
      final prevIsPartial =
          row.matched.isNotEmpty && prevTotal != row.source.amountCents;
      for (final t in row.matched) {
        _reservedIds.add(t.id);
        if (prevIsPartial) _partialMatchIds.add(t.id);
      }
      return;
    }

    setState(() {
      switch (result) {
        case InvoiceMatchResult(:final invoice):
          row.invoiceMatch = invoice;
          row.matched = [];
          row.status = BankMatchStatus.invoiceMatched;
          _recomputeFrom(rowIndex + 1);
        case TransactionMatchResult(:final transactions):
          row.invoiceMatch = null;
          final matchedTotal =
              transactions.fold(0, (s, t) => s + t.totalAmount);
          final isPartial =
              transactions.isNotEmpty && matchedTotal != row.source.amountCents;
          for (final t in transactions) {
            _reservedIds.add(t.id);
            if (isPartial) _partialMatchIds.add(t.id);
          }
          row.matched = transactions;
          row.status = transactions.isEmpty
              ? BankMatchStatus.unmatched
              : BankMatchStatus.manuallyMatched;
          _recomputeFrom(rowIndex + 1);
      }
    });
  }

  bool get _allRowsResolved => _rows.every((r) => !r.needsAction);

  /// Returns true when ALL transactions on [row] are partially shared across
  /// multiple rows and the combined bank amounts of those rows exactly equal
  /// each transaction's total — meaning the split is fully accounted for.
  bool _suppressMismatch(_RecRow row) {
    if (row.matched.isEmpty) return false;
    for (final t in row.matched) {
      if (!_partialMatchIds.contains(t.id)) return false;
      final sharingTotal = _rows
          .where((r) => r.matched.any((m) => m.id == t.id))
          .fold(0, (s, r) => s + r.source.amountCents);
      if (sharingTotal != t.totalAmount) return false;
    }
    return true;
  }

  // ── Build ─────────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    context.watch<ReferenceDataCache>();
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_loadError != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_loadError!,
                style:
                    TextStyle(color: Theme.of(context).colorScheme.error)),
            const SizedBox(height: 16),
            FilledButton(onPressed: _load, child: const Text('Retry')),
          ],
        ),
      );
    }

    // The matching phase fills the viewport without outer padding.
    if (_phase == _Phase.matching) {
      return _buildMatching();
    }

    return Padding(
      padding: const EdgeInsets.all(24),
      child: _phase == _Phase.upload ? _buildUpload() : _buildResults(),
    );
  }

  // ── Upload phase ──────────────────────────────────────────────────────────────

  Widget _buildUpload() {
    final noBankAccounts = _bankAccounts.isEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Bank Reconciliation',
            style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height: 8),
        const Text(
          'Upload a CBA bank statement PDF to reconcile transactions for the month.',
          style: TextStyle(color: Colors.black54),
        ),
        const SizedBox(height: 32),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('Select bank account',
                        style: Theme.of(context).textTheme.labelMedium),
                    const SizedBox(height: 8),
                    if (noBankAccounts)
                      Text(
                        'No bank accounts configured. Add one in Admin → Bank Accounts.',
                        style: TextStyle(
                            fontSize: 13,
                            color: Theme.of(context).colorScheme.error),
                      )
                    else
                      _buildBankAccountDropdown(),
                    const SizedBox(height: 24),
                    const Divider(),
                    const SizedBox(height: 24),
                    Center(
                      child: Icon(
                        Icons.picture_as_pdf_outlined,
                        size: 48,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Center(
                      child: Text('Select a CBA bank statement PDF',
                          style: TextStyle(fontSize: 16)),
                    ),
                    const SizedBox(height: 24),
                    if (_parseError != null) ...[
                      Text(
                        _parseError!,
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                            fontSize: 13),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 16),
                    ],
                    Center(
                      child: FilledButton.icon(
                        onPressed: (_parsing ||
                                noBankAccounts ||
                                _selectedBankAccountId == null)
                            ? null
                            : _pickPdf,
                        icon: _parsing
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.upload_file_outlined),
                        label: Text(_parsing ? 'Parsing…' : 'Choose PDF'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBankAccountDropdown() {
    // A linked-in id may not be among the accounts (yet, or at all) —
    // DropdownButton asserts its value is one of the items.
    final String? selected =
        _bankAccounts.any((a) => a.id == _selectedBankAccountId)
            ? _selectedBankAccountId
            : null;
    return DropdownButton<String>(
      value: selected,
      isExpanded: true,
      hint: const Text('Select account…'),
      items: _bankAccounts
          .map((a) => DropdownMenuItem(value: a.id, child: Text(a.accountName)))
          .toList(),
      onChanged: (id) => setState(() => _selectedBankAccountId = id),
    );
  }

  // ── Results phase ─────────────────────────────────────────────────────────────

  Widget _buildResults() {
    final stmt = _statement!;
    final monthYear = _statementMonthYear();
    final allMatched = _allMonthTransactionsMatched;
    final balanced = _balancesMatch;
    final alreadyLocked = _monthAlreadyLocked;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text('Bank Reconciliation',
                style: Theme.of(context).textTheme.headlineMedium),
            const Spacer(),
            TextButton.icon(
              onPressed: () => setState(() {
                _phase = _Phase.upload;
                _statement = null;
                _parseError = null;
                _rows = [];
                _reservedIds.clear();
                _partialMatchIds.clear();
              }),
              icon: const Icon(Icons.arrow_back, size: 16),
              label: const Text('Choose different file'),
            ),
          ],
        ),
        const SizedBox(height: 20),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Statement Details',
                      style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 12),
                  _detailRow('Account', stmt.accountNumber),
                  _detailRow('Period', stmt.statementPeriod),
                  _bankAccountRow(),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: _balanceField(
                          label: 'Opening Balance',
                          controller: _openingCtrl,
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: _balanceField(
                          label: 'Closing Balance',
                          controller: _closingCtrl,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 20),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: _buildReconcileStatus(
            monthYear: monthYear,
            allMatched: allMatched,
            balanced: balanced,
            alreadyLocked: alreadyLocked,
          ),
        ),
      ],
    );
  }

  Widget _bankAccountRow() {
    final name = _selectedAccountName;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          const SizedBox(
            width: 100,
            child: Text('Bank Account',
                style: TextStyle(fontSize: 13, color: Colors.black54)),
          ),
          if (name != null)
            Text(name, style: const TextStyle(fontSize: 13))
          else
            Text('Not selected',
                style: TextStyle(
                    fontSize: 13,
                    color: Theme.of(context).colorScheme.error,
                    fontStyle: FontStyle.italic)),
        ],
      ),
    );
  }

  Widget _detailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          SizedBox(
            width: 100,
            child: Text(label,
                style: const TextStyle(fontSize: 13, color: Colors.black54)),
          ),
          Text(value, style: const TextStyle(fontSize: 13)),
        ],
      ),
    );
  }

  Widget _balanceField({
    required String label,
    required TextEditingController controller,
  }) {
    return TextField(
      controller: controller,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
        prefixText: '\$ ',
        isDense: true,
      ),
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      onChanged: (_) => setState(() {}),
    );
  }

  Widget _buildReconcileStatus({
    required String? monthYear,
    required bool allMatched,
    required bool balanced,
    required bool alreadyLocked,
  }) {
    final txs = _monthTransactions();

    if (alreadyLocked) {
      return _statusCard(
        icon: Icons.lock,
        color: Colors.orange,
        title: 'Month already locked',
        message: '$monthYear is already locked. No further action required.',
      );
    }

    final unmatchedCount = txs.where((t) => !t.bankMatched).length;

    // Balances agreeing takes priority: any unmatched transactions must belong
    // to a different bank account, so locking is safe.
    if (balanced) {
      final noBankAccount = _selectedBankAccountId == null;
      final hasUnmatched = unmatchedCount > 0;
      final unmatchedTxs = txs.where((t) => !t.bankMatched).toList()
        ..sort((a, b) => a.transactionDate.compareTo(b.transactionDate));
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Card(
            color: noBankAccount ? Colors.orange.shade50 : Colors.green.shade50,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: BorderSide(
                    color: noBankAccount
                        ? Colors.orange.shade200
                        : Colors.green.shade200)),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Row(
                children: [
                  Icon(
                      noBankAccount
                          ? Icons.warning_amber_outlined
                          : Icons.check_circle_outlined,
                      color: noBankAccount
                          ? Colors.orange.shade700
                          : Colors.green.shade700,
                      size: 32),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                            noBankAccount
                                ? 'Select a bank account to lock'
                                : 'Reconciliation complete',
                            style: TextStyle(
                                fontWeight: FontWeight.w600,
                                color: noBankAccount
                                    ? Colors.orange.shade800
                                    : Colors.green.shade800)),
                        const SizedBox(height: 4),
                        Text(
                          noBankAccount
                              ? 'Balances agree. Select a bank account above to record the closing balance.'
                              : hasUnmatched
                                  ? 'Closing balance matches. '
                                      '$unmatchedCount unmatched transaction${unmatchedCount == 1 ? '' : 's'} '
                                      'belong to another bank account.'
                                  : _rows.isEmpty
                                      ? 'No transactions on this statement. Closing balance matches.'
                                      : 'All ${_rows.length} statement transaction${_rows.length == 1 ? '' : 's'} '
                                          'are matched and the closing balance matches.',
                          style: TextStyle(
                              fontSize: 13,
                              color: noBankAccount
                                  ? Colors.orange.shade700
                                  : Colors.green.shade700),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 16),
                  FilledButton.icon(
                    onPressed: (_locking || noBankAccount) ? null : _lockMonth,
                    style: FilledButton.styleFrom(
                        backgroundColor: Colors.green.shade700),
                    icon: _locking
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: Colors.white))
                        : const Icon(Icons.lock_outlined, size: 16),
                    label: const Text('Lock month'),
                  ),
                ],
              ),
            ),
          ),
          if (hasUnmatched) ...[
            const SizedBox(height: 12),
            _buildUnmatchedTable(unmatchedTxs),
          ],
        ],
      );
    }

    // Balances don't match — show the most actionable error first.
    if (!allMatched) {
      final unmatchedTxs = txs.where((t) => !t.bankMatched).toList()
        ..sort((a, b) => a.transactionDate.compareTo(b.transactionDate));
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _statusCard(
            icon: Icons.warning_amber_outlined,
            color: Colors.orange,
            title:
                '$unmatchedCount transaction${unmatchedCount == 1 ? '' : 's'} not bank-matched',
            message: 'Not all transactions for $monthYear have been bank-matched. '
                'Match them using the PDF statement data below.',
            trailing: FilledButton.icon(
              onPressed: _enterMatchingPhase,
              icon: const Icon(Icons.compare_arrows_outlined, size: 16),
              label: const Text('Match transactions'),
            ),
          ),
          const SizedBox(height: 12),
          _buildUnmatchedTable(unmatchedTxs),
        ],
      );
    }

    final computed = _computedClosingCents();
    return _statusCard(
      icon: Icons.error_outline,
      color: Colors.red,
      title: 'Balance mismatch',
      message: 'All transactions are matched, but the computed closing balance '
          '(${_centsToDisplay(computed)}) does not match the stated closing '
          'balance (${_centsToDisplay(_closingCents)}).\n\n'
          'Check the opening/closing balance figures or match transactions from the PDF.',
      trailing: TextButton.icon(
        onPressed: _enterMatchingPhase,
        icon: const Icon(Icons.compare_arrows_outlined, size: 16),
        label: const Text('Review PDF transactions'),
      ),
    );
  }

  Widget _buildUnmatchedTable(List<TransactionEntry> txs) {
    return Table(
      columnWidths: const {
        0: IntrinsicColumnWidth(),
        1: IntrinsicColumnWidth(),
        2: FlexColumnWidth(),
        3: IntrinsicColumnWidth(),
        4: IntrinsicColumnWidth(),
      },
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        TableRow(
          decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: Colors.grey.shade300))),
          children: const [
            Padding(
              padding: EdgeInsets.fromLTRB(0, 4, 16, 8),
              child: Text('Date',
                  style:
                      TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(0, 4, 16, 8),
              child: Text('Receipt',
                  style:
                      TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(0, 4, 16, 8),
              child: Text('Description',
                  style:
                      TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(0, 4, 16, 8),
              child: Text('Type',
                  style:
                      TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(0, 4, 0, 8),
              child: Text('Amount',
                  textAlign: TextAlign.right,
                  style:
                      TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
            ),
          ],
        ),
        for (final t in txs)
          TableRow(
            decoration: BoxDecoration(
                border: Border(
                    bottom: BorderSide(color: Colors.grey.shade200))),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(0, 6, 16, 6),
                child: Text(t.transactionDate,
                    style: const TextStyle(
                        fontSize: 12, fontFamily: 'monospace')),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(0, 6, 16, 6),
                child: Text(t.receiptNumber,
                    style: const TextStyle(fontSize: 12)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(0, 6, 16, 6),
                child: Text(t.description,
                    style: const TextStyle(fontSize: 12)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(0, 6, 16, 6),
                child: Text(
                    t.transactionType == 'debit' ? 'Debit' : 'Credit',
                    style: const TextStyle(fontSize: 12)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(0, 6, 0, 6),
                child: Text(formatAmount(t.totalAmount),
                    textAlign: TextAlign.right,
                    style: const TextStyle(
                        fontSize: 12, fontFamily: 'monospace')),
              ),
            ],
          ),
      ],
    );
  }

  Widget _statusCard({
    required IconData icon,
    required Color color,
    required String title,
    required String message,
    Widget? trailing,
  }) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: color, size: 24),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(title,
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(message,
                style: const TextStyle(fontSize: 13, color: Colors.black54)),
            if (trailing != null) ...[
              const SizedBox(height: 12),
              Align(alignment: Alignment.centerRight, child: trailing),
            ],
          ],
        ),
      ),
    );
  }

  // ── Matching phase UI ─────────────────────────────────────────────────────────

  Widget _buildMatching() {
    final unmatchedRows = _rows
        .where((r) => r.needsAction)
        .toList()
      ..sort((a, b) => b.processDate.compareTo(a.processDate));
    final matchedRows = _rows
        .where((r) =>
            r.isResolved || r.status == BankMatchStatus.skipped)
        .toList()
      ..sort((a, b) => b.processDate.compareTo(a.processDate));

    const tableColumns = [
      DataColumn(label: Text('Date')),
      DataColumn(label: Text('Description')),
      DataColumn(label: Text('Amount'), numeric: true),
      DataColumn(label: Text('Status')),
      DataColumn(label: Text('Matched To')),
      DataColumn(label: Text('')),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSummaryBar(),
        Expanded(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (unmatchedRows.isNotEmpty) ...[
                  const Padding(
                    padding: EdgeInsets.fromLTRB(24, 16, 24, 4),
                    child: Text('Unmatched',
                        style: TextStyle(
                            fontWeight: FontWeight.w600, fontSize: 13)),
                  ),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: DataTable(
                      columnSpacing: 16,
                      headingRowHeight: 40,
                      dataRowMinHeight: 48,
                      dataRowMaxHeight: 72,
                      columns: tableColumns,
                      rows: unmatchedRows.map(_buildDataRow).toList(),
                    ),
                  ),
                ],
                if (matchedRows.isNotEmpty) ...[
                  const Padding(
                    padding: EdgeInsets.fromLTRB(24, 16, 24, 4),
                    child: Text('Matched',
                        style: TextStyle(
                            fontWeight: FontWeight.w600, fontSize: 13)),
                  ),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: DataTable(
                      columnSpacing: 16,
                      headingRowHeight: 40,
                      dataRowMinHeight: 48,
                      dataRowMaxHeight: 72,
                      columns: tableColumns,
                      rows: matchedRows.map(_buildDataRow).toList(),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
              ],
            ),
          ),
        ),
        if (_allRowsResolved) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
            child: Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                onPressed: _savingMatches ? null : _saveMatchesAndReview,
                icon: _savingMatches
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(Icons.check_outlined, size: 16),
                label: const Text('Review & lock'),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildSummaryBar() {
    final stmt = _statement!;
    final matchedCount = _rows.where((r) => r.isResolved).length;
    final needsActionCount = _rows.where((r) => r.needsAction).length;
    final theme = Theme.of(context);
    return Container(
      color: theme.colorScheme.surfaceContainerHighest,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
      child: Row(
        children: [
          const Icon(Icons.picture_as_pdf_outlined, size: 16),
          const SizedBox(width: 6),
          Text(stmt.statementPeriod,
              style: theme.textTheme.bodySmall
                  ?.copyWith(fontWeight: FontWeight.bold)),
          const SizedBox(width: 24),
          SummaryIndicator(
            icon: Icons.check_circle_outline,
            label: '$matchedCount matched',
            color: Colors.green,
          ),
          const SizedBox(width: 12),
          if (needsActionCount > 0)
            SummaryIndicator(
              icon: Icons.warning_amber_outlined,
              label: '$needsActionCount need attention',
              color: Colors.orange,
            ),
          const Spacer(),
          TextButton(
            onPressed: () => setState(() => _phase = _Phase.results),
            child: const Text('Back to results'),
          ),
        ],
      ),
    );
  }

  DataRow _buildDataRow(_RecRow row) {
    final isDebit = row.source.isDebit;
    final color = isDebit ? Colors.red.shade700 : Colors.green.shade700;
    final amtText = isDebit
        ? '-${formatAmount(row.source.amountCents)}'
        : formatAmount(row.source.amountCents);

    return DataRow(cells: [
      DataCell(Text(row.processDate,
          style: const TextStyle(fontFamily: 'monospace', fontSize: 13))),
      DataCell(ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Text(row.source.description,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13)),
      )),
      DataCell(Text(amtText,
          style: TextStyle(
              fontFamily: 'monospace',
              fontSize: 13,
              color: color,
              fontWeight: FontWeight.w500))),
      DataCell(MatchStatusBadge(status: row.status)),
      DataCell(ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 260),
        child: row.status == BankMatchStatus.invoiceMatched &&
                row.invoiceMatch != null
            ? Text(
                row.invoiceMatch!.invoiceNumber,
                style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: Colors.teal),
              )
            : MatchedToCell(
                receipts: row.matched.map((t) => t.receiptNumber).toList(),
                matchedTotal:
                    row.matched.fold(0, (int s, t) => s + t.totalAmount),
                bankAmount: row.source.amountCents,
                parsedReceipts: row.parsedReceipts,
                suppressMismatch: _suppressMismatch(row),
              ),
      )),
      DataCell(_actionCell(row)),
    ]);
  }

  Widget _actionCell(_RecRow row) {
    if (row.status == BankMatchStatus.alreadyImported) {
      return const SizedBox.shrink();
    }

    if (row.status == BankMatchStatus.skipped) {
      return TextButton(
        onPressed: () => _toggleSkip(row),
        child: const Text('Unskip'),
      );
    }

    if (row.status == BankMatchStatus.invoiceMatched) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextButton(
            onPressed: () => _openManualMatch(row),
            child: const Text('Change...'),
          ),
          IconButton(
            icon: const Icon(Icons.not_interested_outlined, size: 18),
            tooltip: 'Skip',
            onPressed: () => _toggleSkip(row),
            color: Colors.grey,
          ),
        ],
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextButton(
          onPressed: () => _openManualMatch(row),
          child: Text(row.matched.isEmpty ? 'Select...' : 'Change...'),
        ),
        IconButton(
          icon: const Icon(Icons.not_interested_outlined, size: 18),
          tooltip: 'Skip',
          onPressed: () => _toggleSkip(row),
          color: Colors.grey,
        ),
      ],
    );
  }

  // ── Helpers ───────────────────────────────────────────────────────────────────

  static String _yearMonth(String date) =>
      date.length >= 7 ? date.substring(0, 7) : date;

  static String _centsToDisplay(int cents) {
    final dollars = cents ~/ 100;
    final remaining = cents.abs() % 100;
    return '$dollars.${remaining.toString().padLeft(2, '0')}';
  }

  static int? _parseCentsFromDisplay(String s) {
    final cleaned = s.replaceAll(',', '').replaceAll('\$', '').trim();
    final d = double.tryParse(cleaned);
    if (d == null) return null;
    return (d * 100).round();
  }
}
