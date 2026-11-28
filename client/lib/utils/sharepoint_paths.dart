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

/// Default SharePoint locations/names for the Monthly Report upload, and
/// client-side name checks mirroring the server's `SharePointPaths` so the
/// upload dialog can flag a bad name before anything is sent.
class SharePointPaths {
  SharePointPaths._();

  static const List<String> _monthNames = [
    'January', 'February', 'March', 'April', 'May', 'June',
    'July', 'August', 'September', 'October', 'November', 'December',
  ];

  static final RegExp _illegalChars = RegExp(r'["*:<>?/\\|#%\x00-\x1F]');

  static String _yearMonth(int year, int month) =>
      '$year-${month.toString().padLeft(2, '0')}';

  /// `Treasurer/YYYY/Monthly Financial Reports/YYYY-MM <Month>` for the
  /// report month.
  static String monthlyReportFolder(int year, int month) =>
      'Treasurer/$year/Monthly Financial Reports/'
      '${_yearMonth(year, month)} ${_monthNames[month - 1]}';

  /// `YYYY-MM Treasurer's Financial Report.pdf` for the report month.
  static String monthlyReportFileName(int year, int month) =>
      "${_yearMonth(year, month)} Treasurer's Financial Report.pdf";

  /// Returns why [folder] can't be used, or null when it's fine.
  static String? folderError(String folder) {
    final List<String> segments = folder
        .split('/')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    if (segments.isEmpty) return 'Enter a folder';
    for (final String segment in segments) {
      final String? error = _segmentError(segment);
      if (error != null) return error;
    }
    return null;
  }

  /// Returns why [name] can't be used as a PDF file name, or null.
  static String? pdfFileNameError(String name) {
    final String trimmed = name.trim();
    if (trimmed.isEmpty) return 'Enter a file name';
    final String? error = _segmentError(trimmed);
    if (error != null) return error;
    if (!trimmed.toLowerCase().endsWith('.pdf') || trimmed.length <= 4) {
      return 'Must end with .pdf';
    }
    return null;
  }

  /// Folder path with segments trimmed and empty ones dropped — the form
  /// the server stores and lists, used to compare against a checked folder.
  static String normaliseFolder(String folder) => folder
      .split('/')
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .join('/');

  static String? _segmentError(String segment) {
    if (segment == '.' || segment == '..') return '"$segment" is not allowed';
    if (_illegalChars.hasMatch(segment)) {
      return 'Must not contain " * : < > ? / \\ | # %';
    }
    if (segment.endsWith('.')) return 'Must not end with a full stop';
    if (segment.length > 255) return 'Too long (255 characters max)';
    return null;
  }
}
