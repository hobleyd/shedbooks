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
import 'package:http/http.dart' as http;
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';

import '../models/balance_sheet.dart';
import '../models/permission_page.dart';
import '../services/api_client.dart';
import '../services/permission_service.dart';
import '../services/reference_data_cache.dart';
import '../utils/formatters.dart';
import '../widgets/balance_sheet_items_dialog.dart';
import '../widgets/balance_sheet_pdf_report.dart';

/// Balance Sheet report: what the entity owns and owes at a month end,
/// beside the same date a year earlier, with a PDF for the auditors.
class BalanceSheetScreen extends StatefulWidget {
  /// Creates the screen.
  const BalanceSheetScreen({super.key});

  @override
  State<BalanceSheetScreen> createState() => _BalanceSheetScreenState();
}

class _BalanceSheetScreenState extends State<BalanceSheetScreen> {
  static const _months = [
    'January', 'February', 'March', 'April', 'May', 'June',
    'July', 'August', 'September', 'October', 'November', 'December', //
  ];

  /// Opens on the last completed 31 December, the entity's year end.
  int _month = 12;
  int _year = DateTime.now().year - 1;

  bool _loading = true;
  String? _loadError;
  BalanceSheetComparison? _comparison;

  /// Guards against an earlier date's slow response replacing a later one's.
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  static String _path(int year, int month) {
    // Day 0 of the next month is the last day of this one.
    final DateTime d = DateTime.utc(year, month + 1, 0);
    return '/balance-sheet/${d.toIso8601String().substring(0, 10)}';
  }

  Future<void> _load() async {
    final int request = ++_request;
    setState(() {
      _loading = true;
      _loadError = null;
    });
    BalanceSheetComparison? comparison;
    String? error;
    try {
      final ApiClient client = context.read<ApiClient>();
      final List<http.Response> responses = await Future.wait([
        client.get(_path(_year, _month)),
        client.get(_path(_year - 1, _month)),
      ]);
      final http.Response? failed = responses.where((r) => r.statusCode != 200).firstOrNull;
      if (failed != null) {
        error = 'Failed to load the balance sheet (${failed.statusCode})';
      } else {
        final List<BalanceSheet> sheets = responses
            .map((r) => BalanceSheet.fromJson(jsonDecode(r.body) as Map<String, dynamic>))
            .toList();
        comparison = BalanceSheetComparison(sheets[0], sheets[1]);
      }
    } catch (e) {
      error = 'Failed to load: $e';
    }
    if (!mounted || request != _request) return;
    setState(() {
      _comparison = comparison;
      _loadError = error;
      _loading = false;
    });
  }

  void _goTo({int? year, int? month}) {
    _year = year ?? _year;
    _month = month ?? _month;
    _load();
  }

  Future<void> _editItems(BalanceSheet sheet) async {
    final ApiClient client = context.read<ApiClient>();
    final String path = _path(sheet.date.year, sheet.date.month);
    final bool? saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => BalanceSheetItemsDialog(
        sheet: sheet,
        onSave: (items) async {
          try {
            final http.Response res = await client.put(
                path, jsonEncode({'items': items.map((i) => i.toJson()).toList()}));
            if (res.statusCode == 200) return null;
            try {
              return (jsonDecode(res.body) as Map<String, dynamic>)['error'] as String;
            } catch (_) {
              return 'Failed to save (${res.statusCode})';
            }
          } catch (e) {
            return 'Failed to save: $e';
          }
        },
      ),
    );
    if (saved == true && mounted) await _load();
  }

  Future<void> _generatePdf(BalanceSheetComparison comparison) async {
    final ReferenceDataCache cache = context.read<ReferenceDataCache>();
    await cache.refreshEntityDetails();
    final doc = BalanceSheetPdfReport.build(
      comparison: comparison,
      entity: cache.entityDetails,
      generated: Formatters.formatDateShort(DateTime.now()),
    );
    await Printing.layoutPdf(onLayout: (_) async => doc.save());
  }

  @override
  Widget build(BuildContext context) {
    final BalanceSheetComparison? comparison = _comparison;
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildHeader(),
          const SizedBox(height: 24),
          if (_loading)
            const Center(child: CircularProgressIndicator())
          else if (comparison == null)
            Center(
              child: Column(children: [
                Text(_loadError ?? '',
                    style: TextStyle(color: Theme.of(context).colorScheme.error)),
                const SizedBox(height: 16),
                FilledButton(onPressed: _load, child: const Text('Retry')),
              ]),
            )
          else
            Expanded(child: SingleChildScrollView(child: _buildReport(comparison))),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    final BalanceSheetComparison? comparison = _loading ? null : _comparison;
    final bool canWrite = context
        .watch<PermissionService>()
        .canWritePage(PermissionPage.reportsBalanceSheet);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text('Balance Sheet', style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(width: 16),
        IconButton(
          icon: const Icon(Icons.chevron_left),
          tooltip: 'Previous year',
          onPressed: () => _goTo(year: _year - 1),
        ),
        DropdownButton<int>(
          value: _month,
          items: [
            for (int m = 1; m <= 12; m++)
              DropdownMenuItem(
                  value: m, child: Text('${DateTime(_year, m + 1, 0).day} ${_months[m - 1]}')),
          ],
          onChanged: (m) => _goTo(month: m),
        ),
        Text('$_year', style: Theme.of(context).textTheme.titleMedium),
        IconButton(
          icon: const Icon(Icons.chevron_right),
          tooltip: 'Next year',
          onPressed: _year < DateTime.now().year ? () => _goTo(year: _year + 1) : null,
        ),
        if (comparison != null) ...[
          if (canWrite)
            OutlinedButton.icon(
              onPressed: () => _editItems(comparison.current),
              icon: const Icon(Icons.edit_outlined, size: 18),
              label: const Text('Enter figures'),
            ),
          OutlinedButton.icon(
            onPressed: () => _generatePdf(comparison),
            icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
            label: const Text('PDF'),
          ),
          IconButton(icon: const Icon(Icons.refresh), tooltip: 'Refresh', onPressed: _load),
        ],
      ],
    );
  }

  Widget _buildReport(BalanceSheetComparison c) {
    final BalanceSheet now = c.current;
    final BalanceSheet? prior = c.prior;
    final TextTheme text = Theme.of(context).textTheme;

    Widget row(String label, String amount, String before,
            {bool bold = false, double indent = 0, bool shaded = false}) =>
        Container(
          color: shaded ? Theme.of(context).colorScheme.surfaceContainerHighest : null,
          padding: EdgeInsets.fromLTRB(8 + indent, 7, 8, 7),
          child: DefaultTextStyle.merge(
            style: TextStyle(fontSize: 13, fontWeight: bold ? FontWeight.bold : null),
            child: Row(children: [
              Expanded(child: Text(label)),
              SizedBox(width: 130, child: Text(amount, textAlign: TextAlign.right)),
              if (prior != null)
                SizedBox(width: 130, child: Text(before, textAlign: TextAlign.right)),
            ]),
          ),
        );
    String money(int? cents) => cents == null ? '–' : Formatters.formatCents(cents);
    Widget total(String label, int amount, int? before, {bool shaded = false}) =>
        row(label, money(amount), money(before), bold: true, shaded: shaded);
    Widget heading(String label) => Padding(
        padding: const EdgeInsets.fromLTRB(8, 20, 8, 4),
        child: Text(label, style: text.titleMedium));
    List<Widget> section(BalanceSheetSection s) {
      final List<BalanceSheetRow> rows = c.rows(s);
      if (rows.isEmpty) return const [];
      return [
        Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 2),
            child: Text(s.label, style: text.labelLarge)),
        for (final BalanceSheetRow r in rows)
          row(r.label, money(r.current), money(r.prior), indent: 16),
        const Divider(height: 1),
        total('Total ${s.label.toLowerCase()}', now.sectionTotal(s), prior?.sectionTotal(s)),
      ];
    }

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 760),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (c.notes.isNotEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Points to note (also printed on the PDF)', style: text.titleSmall),
                    for (final String n in c.notes)
                      Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text('• $n', style: text.bodySmall)),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 8),
          row('', Formatters.formatDateShort(now.date),
              prior == null ? '' : Formatters.formatDateShort(prior.date),
              bold: true),
          const Divider(height: 1, thickness: 1),
          heading('Assets'),
          ...section(BalanceSheetSection.currentAssets),
          ...section(BalanceSheetSection.nonCurrentAssets),
          total('Total assets', now.totalAssets, prior?.totalAssets),
          heading('Liabilities'),
          ...section(BalanceSheetSection.currentLiabilities),
          ...section(BalanceSheetSection.nonCurrentLiabilities),
          total('Total liabilities', now.totalLiabilities, prior?.totalLiabilities),
          const SizedBox(height: 12),
          total('Net assets', now.netAssets, prior?.netAssets, shaded: true),
          heading("Members' funds"),
          if (prior != null) ...[
            row("Members' funds a year earlier", money(prior.netAssets), '', indent: 16),
            row('Change during the year', money(now.netAssets - prior.netAssets), '',
                indent: 16),
            const Divider(height: 1),
          ],
          total("Total members' funds", now.netAssets, prior?.netAssets),
          const SizedBox(height: 20),
          Text('Basis of preparation', style: text.titleSmall),
          for (final String b in BalanceSheetComparison.basis)
            Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('• $b', style: text.bodySmall)),
        ],
      ),
    );
  }
}
