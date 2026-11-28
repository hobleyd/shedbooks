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

/// Thrown when a SharePoint folder path, file name, site URL or upload
/// payload fails validation. Maps to HTTP 400.
class SharePointValidationException implements Exception {
  final String message;
  const SharePointValidationException(this.message);

  @override
  String toString() => 'SharePointValidationException: $message';
}

/// Thrown when SharePoint upload is requested but the entity has no O365
/// settings or no SharePoint site URL saved. Maps to HTTP 409 so the client
/// can tell "not set up" apart from a failure.
class SharePointNotConfiguredException implements Exception {
  final String message;
  const SharePointNotConfiguredException(
      [this.message = 'SharePoint upload is not configured — set the '
          'SharePoint Site URL on the O365 Sync admin page.']);

  @override
  String toString() => 'SharePointNotConfiguredException: $message';
}

/// Thrown when the Microsoft Graph session fails (couldn't connect,
/// certificate rejected, site not found, access denied, PowerShell
/// unavailable). Maps to HTTP 502.
class SharePointServiceException implements Exception {
  final String message;
  const SharePointServiceException(this.message);

  @override
  String toString() => 'SharePointServiceException: $message';
}
