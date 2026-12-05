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
import 'package:intl/intl.dart';

import 'sharepoint_upload_dialog.dart';

/// Card shown under the Monthly Report's Generate button after a successful
/// SharePoint upload: where the files went, what each one is, when, and a
/// button that opens the folder in SharePoint.
class SharePointUploadSummary extends StatelessWidget {
  /// What was uploaded.
  final SharePointUploadOutcome outcome;

  /// When the upload finished.
  final DateTime uploadedAt;

  /// Opens [SharePointUploadOutcome.folderWebUrl]; injected so the screen
  /// owns the browser call and tests can observe it.
  final void Function(String url) onOpenFolder;

  const SharePointUploadSummary({
    super.key,
    required this.outcome,
    required this.uploadedAt,
    required this.onOpenFolder,
  });

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final List<String> folderParts =
        outcome.folder.split('/').where((p) => p.isNotEmpty).toList();
    final int reports =
        outcome.files.where((f) => f.description == 'Generated report').length;
    final int statements = outcome.fileCount - reports;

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
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                  radius: 22,
                  backgroundColor: Colors.green.shade50,
                  child: Icon(Icons.cloud_done_outlined, color: Colors.green.shade700),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Filed in SharePoint',
                          style: theme.textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w600)),
                      const SizedBox(height: 2),
                      Text(
                        _describe(reports, statements),
                        style: theme.textTheme.bodyMedium
                            ?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                      Text(
                        'Uploaded ${DateFormat('h:mm a, EEE d MMM').format(uploadedAt)}',
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _folderPath(context, folderParts),
            const SizedBox(height: 12),
            for (final f in outcome.files) _fileRow(context, f.name, f.description),
            if (outcome.folderWebUrl.isNotEmpty) ...[
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.tonalIcon(
                  onPressed: () => onOpenFolder(outcome.folderWebUrl),
                  icon: const Icon(Icons.open_in_new, size: 18),
                  label: const Text('Open folder in SharePoint'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  static String _describe(int reports, int statements) {
    final List<String> parts = [
      if (reports > 0) reports == 1 ? 'the monthly report' : '$reports reports',
      if (statements > 0) '$statements bank statement${statements == 1 ? '' : 's'}',
    ];
    if (parts.isEmpty) return 'No files';
    final String what = parts.join(' and ');
    return '${what[0].toUpperCase()}${what.substring(1)}';
  }

  Widget _folderPath(BuildContext context, List<String> parts) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final TextStyle? base = Theme.of(context).textTheme.bodySmall;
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

  Widget _fileRow(BuildContext context, String name, String description) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(Icons.picture_as_pdf_outlined, size: 20, color: Colors.red.shade700),
          const SizedBox(width: 10),
          Expanded(
            child: Text(name,
                style: theme.textTheme.bodyMedium, overflow: TextOverflow.ellipsis),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: theme.colorScheme.secondaryContainer,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(description,
                style: theme.textTheme.labelSmall
                    ?.copyWith(color: theme.colorScheme.onSecondaryContainer)),
          ),
        ],
      ),
    );
  }
}
