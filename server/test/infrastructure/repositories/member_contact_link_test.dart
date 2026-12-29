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


// Integration test — runs against a real PostgreSQL database and is skipped
// unless TEST_DB_HOST is set. See
// postgres_transaction_repository_split_test.dart for how to start a
// throwaway container.
//
// Never point it at a database holding real data: it applies every migration
// and writes rows it does not clean up.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:postgres/postgres.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';
import 'package:uuid/uuid.dart';

import 'package:shedbooks_server/application/contact/merge_contacts_use_case.dart';
import 'package:shedbooks_server/domain/entities/contact.dart';
import 'package:shedbooks_server/domain/entities/member.dart';
import 'package:shedbooks_server/domain/exceptions/contact_exception.dart';
import 'package:shedbooks_server/domain/repositories/i_member_repository.dart';
import 'package:shedbooks_server/infrastructure/database/database_migrator.dart';
import 'package:shedbooks_server/infrastructure/encryption/backup_crypto.dart';
import 'package:shedbooks_server/infrastructure/encryption/field_encryptor.dart';
import 'package:shedbooks_server/infrastructure/repositories/postgres_contact_repository.dart';
import 'package:shedbooks_server/infrastructure/repositories/postgres_invoice_repository.dart';
import 'package:shedbooks_server/infrastructure/repositories/postgres_member_repository.dart';
import 'package:shedbooks_server/presentation/handlers/backup_handler.dart';

void main() {
  final String? host = Platform.environment['TEST_DB_HOST'];
  final String mainDb = Platform.environment['TEST_DB_NAME'] ?? 'shedbooks_test';

  Pool openPool(String database) => Pool.withEndpoints(
        [
          Endpoint(
            host: host!,
            port: int.parse(Platform.environment['TEST_DB_PORT'] ?? '5432'),
            database: database,
            username: Platform.environment['TEST_DB_USER'] ?? 'shedbooks',
            password: Platform.environment['TEST_DB_PASSWORD'],
          ),
        ],
        settings: const PoolSettings(maxConnectionCount: 4, sslMode: SslMode.disable),
      );

  group('Members linked to contacts', () {
    late Pool pool;
    late PostgresContactRepository contacts;
    late PostgresMemberRepository members;
    late String e;

    setUpAll(() async {
      pool = openPool(mainDb);
      await DatabaseMigrator(pool).migrate();
      final FieldEncryptor enc = FieldEncryptor(base64.encode(List<int>.filled(32, 7)));
      contacts = PostgresContactRepository(pool, enc);
      members = PostgresMemberRepository(pool, enc);
    });

    tearDownAll(() => pool.close());

    // A fresh entity per test — the test database is not cleaned.
    setUp(() => e = 'link-test-${const Uuid().v4()}');

    Future<Contact> person(String name, {String? bsb, String? account}) => contacts.create(
        entityId: e,
        name: name,
        contactType: ContactType.person,
        gstRegistered: false,
        bsb: bsb,
        accountNumber: account);

    Future<Member> rename(Member m, String first, String last) =>
        members.update(id: m.id, entityId: e, firstName: first, lastName: last);

    Future<String> invoiceFor(String contactId) async {
      final Result r = await pool.execute(
        Sql.named('''
          INSERT INTO invoices (entity_id, invoice_number, invoice_date, contact_id,
                                total_amount_cents, total_gst_cents)
          VALUES (@e, @n, '2026-01-01', @c::uuid, 100, 0) RETURNING id
        '''),
        parameters: {'e': e, 'n': const Uuid().v4().substring(0, 8), 'c': contactId},
      );
      return r.first.toColumnMap()['id'].toString();
    }

    Future<Object?> contactOf(String table, String id) async {
      final Result r = await pool.execute(
          Sql.named('SELECT contact_id::text AS c FROM $table WHERE id = @id::uuid'),
          parameters: {'id': id});
      return r.first.toColumnMap()['c'];
    }

    test('a new member gets a contact, which follows a rename', () async {
      // Act
      final Member m = await members.create(entityId: e, firstName: 'Ada', lastName: 'Lovelace');
      final Contact created = (await contacts.findAll(entityId: e)).single;
      final Member renamed = await rename(m, 'Ada', 'King');

      // Assert
      expect(m.contactId, created.id);
      expect((created.name, created.memberId), ('Ada Lovelace', m.id));
      expect(renamed.contactId, created.id);
      expect((await contacts.findAll(entityId: e)).single.name, 'Ada King');
    });

    test('a new member takes over the existing contact of that name', () async {
      // Arrange
      final Contact c = await person('ada  LOVELACE', bsb: '062000', account: '12345678');

      // Act
      final Member m = await members.create(entityId: e, firstName: 'Ada', lastName: 'Lovelace');

      // Assert
      final Contact linked = (await contacts.findAll(entityId: e)).single;
      expect(m.contactId, c.id);
      expect((linked.id, linked.name, linked.bsb), (c.id, 'Ada Lovelace', '062000'));
    });

    test('imported members sharing a name each get their own contact, in order', () async {
      // Act
      final List<Member> all = await members.importMany(entityId: e, members: const [
        MemberImportData(firstName: 'John', lastName: 'Smith', phone: '1'),
        MemberImportData(firstName: 'Zoe', lastName: 'Abel'),
        MemberImportData(firstName: 'John', lastName: 'Smith', phone: '2'),
      ]);

      // Assert
      expect(all.map((m) => m.phone), ['1', null, '2']);
      expect(all.map((m) => m.contactId).toSet(), hasLength(3));
      expect(all.map((m) => m.contactId), everyElement(isNotNull));
    });

    test('entities do not affect each other', () async {
      // Arrange
      await contacts.create(
          entityId: '$e-other',
          name: 'Ada Lovelace',
          contactType: ContactType.person,
          gstRegistered: false);

      // Act
      await members.create(entityId: e, firstName: 'Ada', lastName: 'Lovelace');

      // Assert
      expect((await contacts.findAll(entityId: '$e-other')).single.memberId, isNull);
      expect(await contacts.findAll(entityId: e), hasLength(1));
    });

    test('merging duplicates links the member they were ambiguous for, and '
        'keeps the bank details, invoices and address', () async {
      // Arrange
      final Contact bare = await person('Ada Lovelace');
      final Contact banked = await person('Ada Lovelace', bsb: '062000', account: '12345678');
      final Member m = await members.create(entityId: e, firstName: 'Ada', lastName: 'Lovelace');
      expect(m.contactId, isNull, reason: 'two contacts share the name');
      final String invoice = await invoiceFor(banked.id);

      // Act
      final result = await MergeContactsUseCase(contacts)
          .execute(keepId: bare.id, mergeIds: [banked.id], entityId: e);

      // Assert
      expect((result.kept.bsb, result.kept.accountNumber), ('062000', '12345678'));
      expect(result.kept.memberId, m.id);
      expect(await contactOf('invoices', invoice), bare.id);
      expect(await contacts.findAll(entityId: e), hasLength(1));
      expect(await PostgresInvoiceRepository(pool).hasInvoicesForContact(bare.id, entityId: e),
          isTrue);
    });

    test("merging a member's contact away moves the link and the name", () async {
      // Arrange
      final Contact other = await person('A. Lovelace', bsb: '062000', account: '12345678');
      final Member m = await members.create(entityId: e, firstName: 'Ada', lastName: 'Lovelace');

      // Act
      final result = await MergeContactsUseCase(contacts)
          .execute(keepId: other.id, mergeIds: [m.contactId!], entityId: e);

      // Assert
      expect((result.kept.name, result.kept.memberId), ('Ada Lovelace', m.id));
      expect(await contactOf('members', m.id), other.id);
    });

    test('a merge that fails part way changes nothing', () async {
      // Arrange
      final Contact a = await person('A A');
      final Contact b = await person('B B');

      // Act / Assert
      await expectLater(
        () => contacts.merge(entityId: e, kept: a, mergeIds: [b.id, const Uuid().v4()]),
        throwsA(isA<ContactNotFoundException>()),
      );
      expect(await contacts.findAll(entityId: e), hasLength(2));
    });

    test('linkToMember gives the contact the member and their name', () async {
      // Arrange — two contacts of the same name leave the member unlinked.
      await person('Ada Lovelace');
      await person('Ada Lovelace');
      final Contact payer = await person('A Lovelace');
      final Member m = await members.create(entityId: e, firstName: 'Ada', lastName: 'Lovelace');

      // Act
      final Contact linked =
          await contacts.linkToMember(entityId: e, contactId: payer.id, memberId: m.id);

      // Assert
      expect((linked.id, linked.name, linked.memberId), (payer.id, 'Ada Lovelace', m.id));
      await expectLater(
        () => contacts.linkToMember(entityId: e, contactId: payer.id, memberId: m.id),
        throwsA(isA<ContactMemberConflictException>()),
      );
    });

    test('deleting a member leaves an ordinary contact', () async {
      // Arrange
      final Member m = await members.create(entityId: e, firstName: 'Ada', lastName: 'Lovelace');

      // Act
      await members.delete(m.id, entityId: e);

      // Assert
      final Contact c = (await contacts.findAll(entityId: e)).single;
      expect((c.name, c.memberId), ('Ada Lovelace', null));
    });

    test('members can be created at the same time', () async {
      // Act
      final List<Member> all = await Future.wait([
        for (int i = 0; i < 6; i++)
          members.create(entityId: e, firstName: 'Same', lastName: 'Name'),
      ]);

      // Assert
      expect(all.map((m) => m.contactId).toSet(), hasLength(6));
      expect(await contacts.findAll(entityId: e), hasLength(6));
    });

    group('backup', () {
      late BackupHandler backups;
      final BackupCrypto crypto = BackupCrypto('test-backup-key-0123456789abcdef');

      Request request(String method, String path, [Object? body]) => Request(
            method,
            Uri.parse('http://localhost$path'),
            body: body,
            context: {
              'auth.claims': <String, dynamic>{
                'https://shedbooks.com/entity_id': e,
                'sub': 'user-1',
                'email': 'admin@example.org',
              },
            },
          );

      Future<Map<String, dynamic>> backup() async {
        final Response res = await backups.handleBackup(request('GET', '/admin/backup'));
        final Uint8List bytes =
            Uint8List.fromList(await res.read().expand((List<int> c) => c).toList());
        return jsonDecode(utf8.decode(crypto.decryptAndDecompress(bytes)))
            as Map<String, dynamic>;
      }

      Future<void> restore(Map<String, dynamic> data) async {
        final Response res = await backups
            .handleRestore(request('POST', '/admin/restore', utf8.encode(jsonEncode(data))));
        expect(res.statusCode, 200, reason: await res.readAsString());
      }

      setUp(() => backups = BackupHandler(pool: pool, crypto: crypto));

      test('a restore keeps each link', () async {
        // Arrange
        final Member m = await members.create(entityId: e, firstName: 'Ada', lastName: 'Lovelace');

        // Act
        await restore(await backup());

        // Assert
        expect((await contacts.findAll(entityId: e)).single.memberId, m.id);
      });

      test('a backup from before the link existed is linked on restore', () async {
        // Arrange
        await members.create(entityId: e, firstName: 'Ada', lastName: 'Lovelace');
        await members.create(entityId: e, firstName: 'Bob', lastName: 'Moss');
        final Map<String, dynamic> data = await backup();
        for (final dynamic m in data['members'] as List<dynamic>) {
          (m as Map<String, dynamic>).remove('contact_id');
        }
        (data['contacts'] as List<dynamic>)
            .removeWhere((dynamic c) => (c as Map<String, dynamic>)['name'] == 'Bob Moss');

        // Act
        await restore(data);

        // Assert
        final List<Contact> all = await contacts.findAll(entityId: e);
        expect(all.map((c) => c.name), ['Ada Lovelace', 'Bob Moss']);
        expect(all.map((c) => c.memberId), everyElement(isNotNull));
      });
    });
  }, skip: host == null ? 'TEST_DB_HOST not set — needs a real PostgreSQL database' : null);

  group('Migrations 074 and 075', () {
    late Pool admin;
    late Pool pool;
    late Directory before;
    late String database;

    // Its own database, migrated to 073, so the data predates both.
    setUp(() async {
      admin = openPool(mainDb);
      database = 'migrate_${DateTime.now().microsecondsSinceEpoch}';
      await admin.execute('CREATE DATABASE $database');
      pool = openPool(database);
      before = Directory.systemTemp.createTempSync('migrations');
      for (final File f in Directory('lib/infrastructure/database/migrations')
          .listSync()
          .whereType<File>()) {
        final String name = f.uri.pathSegments.last;
        if (name.compareTo('074') < 0) f.copySync('${before.path}/$name');
      }
      await DatabaseMigrator(pool, migrationsDir: before.path).migrate();
    });

    tearDown(() async {
      await pool.close();
      await admin.execute('DROP DATABASE $database');
      await admin.close();
      before.deleteSync(recursive: true);
    });

    Future<String> insert(String sql) async =>
        (await pool.execute('$sql RETURNING id::text AS id')).first.toColumnMap()['id'] as String;

    Future<List<List<Object?>>> rows(String sql) async =>
        (await pool.execute(sql)).map((r) => r.toList()).toList();

    test('backfill links unique names, creates missing contacts and leaves '
        'ambiguous members alone', () async {
      // Arrange
      Future<String> contact(String name, {String entity = 'e1', String type = 'person'}) =>
          insert("INSERT INTO contacts (entity_id, name, contact_type) "
              "VALUES ('$entity', '$name', '$type')");
      Future<String> member(String first, String last, {String deleted = 'NULL'}) =>
          insert("INSERT INTO members (entity_id, first_name, last_name, deleted_at) "
              "VALUES ('e1', '$first', '$last', $deleted)");
      final String ada = await contact('ada  lovelace');
      await contact('Bob Moss', entity: 'e2');
      await contact('Bob Moss', type: 'company');
      await contact('Cat Dup');
      await contact('Cat Dup');
      await contact('Twin Two');
      await member('Ada', 'Lovelace');
      await member('Bob', 'Moss');
      await member('Cat', 'Dup');
      await member('Twin', 'Two');
      await member('Twin', 'Two');
      await member('Gone', 'Away', deleted: 'NOW()');

      // Act
      await DatabaseMigrator(pool).migrate();

      // Assert
      expect(
        await rows('SELECT m.first_name, c.name, c.entity_id, c.contact_type::text '
            'FROM members m LEFT JOIN contacts c ON c.id = m.contact_id ORDER BY m.first_name'),
        [
          ['Ada', 'Ada Lovelace', 'e1', 'person'],
          ['Bob', 'Bob Moss', 'e1', 'person'],
          ['Cat', null, null, null],
          ['Gone', null, null, null],
          ['Twin', null, null, null],
          ['Twin', null, null, null],
        ],
      );
      expect(await rows("SELECT contact_id::text FROM members WHERE first_name = 'Ada'"), [
        [ada]
      ]);
      expect(await rows('SELECT COUNT(*)::int FROM contacts'), [
        [7]
      ]);
    });

    test('invoices follow an earlier merge, unless the survivor is unclear', () async {
      // Arrange
      Future<String> contact(String name, {String deleted = 'NULL'}) =>
          insert("INSERT INTO contacts (entity_id, name, contact_type, deleted_at) "
              "VALUES ('e1', '$name', 'person', $deleted)");
      Future<String> invoice(String number, String contactId) =>
          insert("INSERT INTO invoices (entity_id, invoice_number, invoice_date, contact_id, "
              "total_amount_cents, total_gst_cents) "
              "VALUES ('e1', '$number', '2026-01-01', '$contactId', 100, 0)");
      Future<void> merged(String keptName, String mergedName) async => insert(
          "INSERT INTO audit_log (entity_id, method, path, action, table_name, status_code, changes) "
          "VALUES ('e1', 'POST', '/contacts/merge', 'MERGE', 'contacts', 200, "
          "'{\"kept\": \"$keptName\", \"merged\": [\"$mergedName\"]}'::jsonb)");
      final String kept = await contact('David H');
      final String gone = await contact('Dave H', deleted: 'NOW()');
      await contact('Twin');
      await contact('Twin');
      final String unclear = await contact('Twin Old', deleted: 'NOW()');
      await merged('David H', 'Dave H');
      await merged('Twin', 'Twin Old');
      await invoice('1', gone);
      await invoice('2', unclear);

      // Act
      await DatabaseMigrator(pool).migrate();

      // Assert
      expect(await rows('SELECT contact_id::text FROM invoices ORDER BY invoice_number'), [
        [kept],
        [unclear],
      ]);
    });
  }, skip: host == null ? 'TEST_DB_HOST not set — needs a real PostgreSQL database' : null);
}
