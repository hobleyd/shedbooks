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
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../services/api_client.dart';
import '../utils/sharepoint_paths.dart';
import 'sharepoint_upload_dialog.dart';

/// One file in a month's SharePoint folder.
class SharePointReportFile {
  final String name;
  final String webUrl;
  final int size;
  final DateTime? lastModified;

  const SharePointReportFile({
    required this.name,
    required this.webUrl,
    required this.size,
    this.lastModified,
  });

  factory SharePointReportFile.fromJson(Map<String, dynamic> json) => SharePointReportFile(
        name: json['name'] as String? ?? '',
        webUrl: json['webUrl'] as String? ?? '',
        size: (json['size'] as num?)?.toInt() ?? 0,
        lastModified: DateTime.tryParse(json['lastModified'] as String? ?? '')?.toLocal(),
      );

  /// What the file probably is, from its name.
  String? get kind {
    final String lower = name.toLowerCase();
    if (lower.contains("treasurer's financial report")) return 'Monthly report';
    if (lower.contains('statement')) return 'Bank statement';
    return null;
  }
}

class _Listing {
  final bool exists;
  final String? webUrl;
  final List<SharePointReportFile> files;
  const _Listing(this.exists, this.webUrl, this.files);
}

enum _Status { loading, loaded, notConfigured, failed }

/// Monthly Report panel listing what is filed in SharePoint for one report
/// month (`Treasurer/YYYY/Monthly Financial Reports/YYYY-MM <Month>`), with
/// month and year navigation back through older reports.
///
/// Hidden entirely when SharePoint upload isn't configured. After an upload
/// the screen calls [SharePointReportsPanelState.showUpload] so the panel
/// jumps to that month, refreshes, and marks what was just filed.
class SharePointReportsPanel extends StatefulWidget {
  /// Latest month that can be shown (the month being reported on).
  final int latestYear;
  final int latestMonth;

  /// Opens a SharePoint link in a new tab.
  final void Function(String url) onOpen;

  const SharePointReportsPanel({
    super.key,
    required this.latestYear,
    required this.latestMonth,
    required this.onOpen,
  });

  @override
  State<SharePointReportsPanel> createState() => SharePointReportsPanelState();
}

/// State for [SharePointReportsPanel]; public so the screen can call
/// [showUpload] through a `GlobalKey`.
class SharePointReportsPanelState extends State<SharePointReportsPanel> {
  static const List<String> _months = [
    'January', 'February', 'March', 'April', 'May', 'June',
    'July', 'August', 'September', 'October', 'November', 'December',
  ];

  late int _year = widget.latestYear;
  late int _month = widget.latestMonth;
  final Map<String, _Listing> _cache = {};
  _Status _status = _Status.loading;
  String? _error;

  SharePointUploadOutcome? _upload;
  DateTime? _uploadedAt;

  String get _folder => SharePointPaths.monthlyReportFolder(_year, _month);

  bool get _atLatest =>
      _year > widget.latestYear ||
      (_year == widget.latestYear && _month >= widget.latestMonth);

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// Jumps to [year]/[month], reloads it, and marks [outcome] as just filed.
  void showUpload(int year, int month, SharePointUploadOutcome outcome) {
    setState(() {
      _year = year;
      _month = month;
      _upload = outcome;
      _uploadedAt = DateTime.now();
    });
    _cache.remove(_folder);
    _load();
  }

  void _go(int monthDelta) {
    final DateTime target = DateTime(_year, _month + monthDelta);
    final DateTime latest = DateTime(widget.latestYear, widget.latestMonth);
    final DateTime clamped = target.isAfter(latest) ? latest : target;
    setState(() {
      _year = clamped.year;
      _month = clamped.month;
    });
    _load();
  }

  Future<void> _load({bool force = false}) async {
    final String folder = _folder;
    if (force) _cache.remove(folder);
    if (_cache.containsKey(folder)) {
      setState(() => _status = _Status.loaded);
      return;
    }
    setState(() {
      _status = _Status.loading;
      _error = null;
    });
    try {
      final res = await context
          .read<ApiClient>()
          .get('/sharepoint/folder?path=${Uri.encodeQueryComponent(folder)}');
      if (!mounted || folder != _folder) return; // navigated away meanwhile
      if (res.statusCode == 409) {
        setState(() => _status = _Status.notConfigured);
        return;
      }
      final Object? body = jsonDecode(res.body);
      final Map<String, dynamic> json = body is Map<String, dynamic> ? body : const {};
      if (res.statusCode != 200) {
        setState(() {
          _status = _Status.failed;
          _error = json['error'] as String? ?? 'Could not load (${res.statusCode})';
        });
        return;
      }
      final List<SharePointReportFile> files = ((json['files'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(SharePointReportFile.fromJson)
          .toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      _cache[folder] = _Listing(json['exists'] as bool? ?? false, json['webUrl'] as String?, files);
      setState(() => _status = _Status.loaded);
    } catch (e) {
      if (!mounted || folder != _folder) return;
      setState(() {
        _status = _Status.failed;
        _error = 'Could not load: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_status == _Status.notConfigured) return const SizedBox.shrink();
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final _Listing? listing = _cache[_folder];

    return Card(
      elevation: 0,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.cloud_outlined, color: scheme.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text('Filed in SharePoint',
                      style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                ),
                IconButton(
                  tooltip: 'Refresh',
                  icon: const Icon(Icons.refresh, size: 20),
                  onPressed: _status == _Status.loading ? null : () => _load(force: true),
                ),
              ],
            ),
            const SizedBox(height: 8),
            _monthNavigator(theme),
            const SizedBox(height: 12),
            _folderPath(context),
            const SizedBox(height: 12),
            if (_justUploadedHere) _uploadBanner(theme),
            ..._body(theme, listing),
          ],
        ),
      ),
    );
  }

  bool get _justUploadedHere =>
      _upload != null && SharePointPaths.normaliseFolder(_upload!.folder) == _folder;

  Widget _monthNavigator(ThemeData theme) {
    final bool busy = _status == _Status.loading;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton(
          tooltip: 'Previous year',
          icon: const Icon(Icons.keyboard_double_arrow_left),
          onPressed: busy ? null : () => _go(-12),
        ),
        IconButton(
          tooltip: 'Previous month',
          icon: const Icon(Icons.chevron_left),
          onPressed: busy ? null : () => _go(-1),
        ),
        SizedBox(
          width: 170,
          child: Text('${_months[_month - 1]} $_year',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
        ),
        IconButton(
          tooltip: 'Next month',
          icon: const Icon(Icons.chevron_right),
          onPressed: busy || _atLatest ? null : () => _go(1),
        ),
        IconButton(
          tooltip: 'Next year',
          icon: const Icon(Icons.keyboard_double_arrow_right),
          onPressed: busy || _atLatest ? null : () => _go(12),
        ),
      ],
    );
  }

  Widget _folderPath(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final TextStyle? base = Theme.of(context).textTheme.bodySmall;
    final List<String> parts = _folder.split('/');
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.folder_outlined, size: 18, color: Colors.amber.shade800),
          const SizedBox(width: 8),
          Expanded(
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (int i = 0; i < parts.length; i++) ...[
                  Text(parts[i],
                      style: i == parts.length - 1
                          ? base?.copyWith(fontWeight: FontWeight.w600)
                          : base?.copyWith(color: scheme.onSurfaceVariant)),
                  if (i < parts.length - 1)
                    Icon(Icons.chevron_right, size: 16, color: scheme.onSurfaceVariant),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _uploadBanner(ThemeData theme) {
    final int n = _upload!.fileCount;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.green.shade50,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.green.shade200),
      ),
      child: Row(
        children: [
          Icon(Icons.cloud_done_outlined, size: 18, color: Colors.green.shade700),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Uploaded $n file${n == 1 ? '' : 's'} at '
              '${DateFormat('h:mm a').format(_uploadedAt!)}',
              style: theme.textTheme.bodySmall?.copyWith(color: Colors.green.shade900),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _body(ThemeData theme, _Listing? listing) {
    final ColorScheme scheme = theme.colorScheme;
    final TextStyle? muted = theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant);
    switch (_status) {
      case _Status.loading:
        return const [
          Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))),
          ),
        ];
      case _Status.failed:
        return [
          Text(_error ?? 'Could not load', style: muted?.copyWith(color: scheme.error)),
          const SizedBox(height: 8),
          OutlinedButton(onPressed: () => _load(force: true), child: const Text('Retry')),
        ];
      case _Status.notConfigured:
        return const [];
      case _Status.loaded:
        if (listing == null || !listing.exists || listing.files.isEmpty) {
          return [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text('Nothing filed for ${_months[_month - 1]} $_year yet.', style: muted),
            ),
          ];
        }
        final Set<String> justUploaded = _justUploadedHere
            ? {for (final f in _upload!.files) f.name.toLowerCase()}
            : const {};
        return [
          Text(
            '${listing.files.length} file${listing.files.length == 1 ? '' : 's'}',
            style: theme.textTheme.labelMedium?.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 4),
          for (final f in listing.files)
            _fileRow(theme, f, isNew: justUploaded.contains(f.name.toLowerCase())),
          if ((listing.webUrl ?? '').isNotEmpty) ...[
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.tonalIcon(
                onPressed: () => widget.onOpen(listing.webUrl!),
                icon: const Icon(Icons.open_in_new, size: 18),
                label: const Text('Open folder in SharePoint'),
              ),
            ),
          ],
        ];
    }
  }

  Widget _fileRow(ThemeData theme, SharePointReportFile f, {required bool isNew}) {
    final ColorScheme scheme = theme.colorScheme;
    final String details = [
      if (f.lastModified != null) DateFormat('d MMM yyyy').format(f.lastModified!),
      _size(f.size),
    ].join(' · ');
    final String? kind = f.kind;
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: f.webUrl.isEmpty ? null : () => widget.onOpen(f.webUrl),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
        child: Row(
          children: [
            Icon(
              f.name.toLowerCase().endsWith('.pdf')
                  ? Icons.picture_as_pdf_outlined
                  : Icons.insert_drive_file_outlined,
              size: 22,
              color: Colors.red.shade700,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(f.name, style: theme.textTheme.bodyMedium, overflow: TextOverflow.ellipsis),
                  Text(details,
                      style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                ],
              ),
            ),
            if (isNew) _chip(theme, 'New', Colors.green.shade50, Colors.green.shade800),
            if (kind != null) ...[
              const SizedBox(width: 6),
              _chip(theme, kind, scheme.secondaryContainer, scheme.onSecondaryContainer),
            ],
          ],
        ),
      ),
    );
  }

  static Widget _chip(ThemeData theme, String text, Color background, Color foreground) =>
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(999)),
        child: Text(text, style: theme.textTheme.labelSmall?.copyWith(color: foreground)),
      );

  static String _size(int bytes) => bytes >= 1024 * 1024
      ? '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB'
      : '${(bytes / 1024).ceil()} KB';
}
