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

import 'dart:io';
import 'package:logging/logging.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;

import '../lib/infrastructure/database/database_connection.dart';
import '../lib/infrastructure/database/database_migrator.dart';
import '../lib/infrastructure/encryption/backup_crypto.dart';
import '../lib/infrastructure/encryption/field_encryptor.dart';
import '../lib/presentation/router.dart';

void main() async {
  Logger.root.level = Level.ALL;
  Logger.root.onRecord.listen((record) {
    // ignore: avoid_print
    print('${record.level.name} [${record.loggerName}] ${record.message}'
        '${record.error != null ? '\n${record.error}' : ''}'
        '${record.stackTrace != null ? '\n${record.stackTrace}' : ''}');
  });

  final log = Logger('Server');

  try {
    await DatabaseMigrator(DatabaseConnection.pool).migrate();
  } catch (e, st) {
    log.severe('Migration failed — aborting startup', e, st);
    exit(1);
  }

  final corsOrigin = Platform.environment['CORS_ORIGIN'] ?? '*';
  final port = int.parse(Platform.environment['PORT'] ?? '8080');
  final abrGuid = Platform.environment['ABR_GUID'] ?? '';
  final encryptionKey = _require('ENCRYPTION_KEY');
  final fieldEncryptor = FieldEncryptor(encryptionKey);
  final backupCrypto = _backupCrypto();
  final entraTenantId = _require('ENTRA_TENANT_ID');
  final entraClientId = _require('ENTRA_CLIENT_ID');
  final entraLoginServicePrincipalId = _require('ENTRA_LOGIN_SP_OBJECT_ID');

  final handler = buildRouter(
    entraTenantId: entraTenantId,
    entraClientId: entraClientId,
    entraLoginServicePrincipalId: entraLoginServicePrincipalId,
    corsOrigin: corsOrigin,
    fieldEncryptor: fieldEncryptor,
    backupCrypto: backupCrypto,
    abrGuid: abrGuid,
  );

  final server = await shelf_io.serve(handler, InternetAddress.anyIPv4, port);
  log.info('Server listening on port ${server.port}');
}

/// Backups are encrypted with `BACKUP_KEY` (required, and never the public
/// legacy default). Restores also accept `BACKUP_KEY_PREVIOUS` (set it to
/// the outgoing key when rotating) and the legacy default, which every
/// backup taken before `BACKUP_KEY` was deployed used.
BackupCrypto _backupCrypto() {
  final String key = _require('BACKUP_KEY');
  if (key == BackupCrypto.legacyDefaultSecret || key.length < 32) {
    throw StateError(
        'BACKUP_KEY must be 32+ random characters, not the built-in default');
  }
  final String? previous = Platform.environment['BACKUP_KEY_PREVIOUS'];
  return BackupCrypto(key, previousSecrets: [
    if (previous != null && previous.isNotEmpty) previous,
    BackupCrypto.legacyDefaultSecret,
  ]);
}

String _require(String key) {
  final value = Platform.environment[key];
  if (value == null || value.isEmpty) {
    throw StateError('Required environment variable $key is not set');
  }
  return value;
}
