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

import '../exceptions/sharepoint_exception.dart';

/// Validation and normalisation for the SharePoint site URL, folder paths
/// and file names Shedbooks sends to Microsoft Graph.
///
/// Folder paths and file names reach Graph as path segments of
/// `/drives/{id}/root:/{path}:` — rejecting `..`, separators and the
/// characters SharePoint forbids here keeps a caller from addressing
/// anything other than a plain folder under the site's default library.
class SharePointPaths {
  SharePointPaths._();

  /// Characters SharePoint Online rejects in file/folder names, plus `#`
  /// and `%`, which it allows but which break Graph path addressing.
  static final RegExp _illegalChars = RegExp(r'["*:<>?/\\|#%\x00-\x1F]');

  static final RegExp _siteUrlPattern = RegExp(
      r'^https://[a-z0-9-]+\.sharepoint\.com/(sites|teams)/[A-Za-z0-9._-]+$',
      caseSensitive: false);

  /// Longest segment SharePoint accepts.
  static const int maxSegmentLength = 255;

  /// Longest folder path accepted (SharePoint's limit on the full decoded
  /// path is 400 characters, including the file name and library).
  static const int maxFolderPathLength = 300;

  /// Returns [url] trimmed with any trailing `/` removed.
  ///
  /// Throws [SharePointValidationException] unless it is an
  /// `https://<tenant>.sharepoint.com/sites/<name>` (or `/teams/<name>`)
  /// URL.
  static String normaliseSiteUrl(String url) {
    String trimmed = url.trim();
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    if (!_siteUrlPattern.hasMatch(trimmed)) {
      throw const SharePointValidationException(
          'SharePoint Site URL must look like '
          'https://yourclub.sharepoint.com/sites/YourSite');
    }
    return trimmed;
  }

  /// Returns [path] with each segment trimmed and empty segments (from
  /// leading, trailing or doubled `/`) dropped, joined by `/`.
  ///
  /// Throws [SharePointValidationException] when the path is empty, too
  /// long, or has a segment that is `.`/`..`, contains a forbidden
  /// character, or ends with a `.`.
  static String normaliseFolderPath(String path) {
    final List<String> segments = path
        .replaceAll('\\', '/')
        .split('/')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    if (segments.isEmpty) {
      throw const SharePointValidationException('Folder must not be empty');
    }
    for (final String segment in segments) {
      _validateSegment(segment, 'Folder name');
    }
    final String joined = segments.join('/');
    if (joined.length > maxFolderPathLength) {
      throw const SharePointValidationException(
          'Folder path must be at most $maxFolderPathLength characters');
    }
    return joined;
  }

  /// Returns [name] trimmed.
  ///
  /// Throws [SharePointValidationException] when it is empty, contains a
  /// forbidden character (including `/`), ends with a `.`, or does not end
  /// in `.pdf`.
  static String normalisePdfFileName(String name) {
    final String trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw const SharePointValidationException('File name must not be empty');
    }
    _validateSegment(trimmed, 'File name');
    if (!trimmed.toLowerCase().endsWith('.pdf') || trimmed.length <= 4) {
      throw SharePointValidationException(
          'File name "$trimmed" must end with .pdf');
    }
    return trimmed;
  }

  static void _validateSegment(String segment, String what) {
    if (segment == '.' || segment == '..') {
      throw SharePointValidationException('$what must not be "$segment"');
    }
    if (_illegalChars.hasMatch(segment)) {
      throw SharePointValidationException(
          '$what "$segment" must not contain any of " * : < > ? / \\ | # %');
    }
    if (segment.endsWith('.')) {
      throw SharePointValidationException(
          '$what "$segment" must not end with a full stop');
    }
    if (segment.length > maxSegmentLength) {
      throw SharePointValidationException(
          '$what must be at most $maxSegmentLength characters');
    }
  }
}
