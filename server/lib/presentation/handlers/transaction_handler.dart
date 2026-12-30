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
import 'dart:io';
import 'package:shelf/shelf.dart';
import 'package:uuid/uuid.dart';
import '../request_identity.dart';

import '../../application/contact/get_contact_use_case.dart';
import '../../application/general_ledger/get_general_ledger_use_case.dart';
import '../../application/transaction/bank_match_transactions_use_case.dart';
import '../../application/transaction/confirm_no_gst_use_case.dart';
import '../../application/transaction/create_split_transaction_use_case.dart';
import '../../application/transaction/create_transaction_use_case.dart';
import '../../application/transaction/delete_transaction_use_case.dart';
import '../../application/transaction/get_transaction_use_case.dart';
import '../../application/transaction/list_transactions_use_case.dart';
import '../../application/transaction/stamp_aba_batch_use_case.dart';
import '../../application/transaction/update_split_transaction_use_case.dart';
import '../../application/transaction/update_transaction_use_case.dart';
import '../../domain/entities/transaction.dart';
import '../../domain/exceptions/locked_month_exception.dart';
import '../../domain/exceptions/transaction_exception.dart';
import '../audit_changes.dart';
import '../dto/bank_match_request.dart';
import '../dto/create_transaction_request.dart';
import '../dto/split_transaction_request.dart';
import '../dto/stamp_aba_batch_request.dart';
import '../dto/transaction_response.dart';
import '../dto/update_transaction_request.dart';
import 'handler_diff.dart';

/// Shelf request handlers for the /transactions resource.
class TransactionHandler {
  final CreateTransactionUseCase _create;
  final CreateSplitTransactionUseCase _createSplit;
  final GetTransactionUseCase _get;
  final ListTransactionsUseCase _list;
  final UpdateTransactionUseCase _update;
  final UpdateSplitTransactionUseCase _updateSplit;
  final DeleteTransactionUseCase _delete;
  final BankMatchTransactionsUseCase _bankMatch;
  final StampAbaBatchUseCase _stampAbaBatch;
  final ConfirmNoGstUseCase _confirmNoGst;
  final GetContactUseCase _getContact;
  final GetGeneralLedgerUseCase _getGeneralLedger;

  const TransactionHandler({
    required CreateTransactionUseCase create,
    required CreateSplitTransactionUseCase createSplit,
    required GetTransactionUseCase get,
    required ListTransactionsUseCase list,
    required UpdateTransactionUseCase update,
    required UpdateSplitTransactionUseCase updateSplit,
    required DeleteTransactionUseCase delete,
    required BankMatchTransactionsUseCase bankMatch,
    required StampAbaBatchUseCase stampAbaBatch,
    required ConfirmNoGstUseCase confirmNoGst,
    required GetContactUseCase getContact,
    required GetGeneralLedgerUseCase getGeneralLedger,
  })  : _create = create,
        _createSplit = createSplit,
        _get = get,
        _list = list,
        _update = update,
        _updateSplit = updateSplit,
        _delete = delete,
        _bankMatch = bankMatch,
        _stampAbaBatch = stampAbaBatch,
        _confirmNoGst = confirmNoGst,
        _getContact = getContact,
        _getGeneralLedger = getGeneralLedger;

  /// GET /transactions
  Future<Response> handleList(Request request) async {
    final entityId = _entityId(request);
    if (entityId == null) return _orgRequired();

    final transactions = await _list.execute(entityId: entityId);
    final body = jsonEncode(
      transactions.map((t) => TransactionResponse.fromEntity(t).toJson()).toList(),
    );
    return Response.ok(body, headers: _jsonHeaders);
  }

  /// POST /transactions
  ///
  /// A body carrying a `lines` array creates a split transaction (one row per
  /// general ledger line) and responds with the array of created rows.
  Future<Response> handleCreate(Request request) async {
    final entityId = _entityId(request);
    if (entityId == null) return _orgRequired();

    final Map<String, dynamic> json;
    try {
      json = jsonDecode(await request.readAsString()) as Map<String, dynamic>;
    } catch (_) {
      return _badRequest('Request body must be valid JSON');
    }

    if (SplitTransactionRequest.isSplit(json)) {
      return _handleCreateSplit(request, json, entityId);
    }

    final CreateTransactionRequest dto;
    try {
      dto = CreateTransactionRequest.fromJson(json);
    } on FormatException catch (e) {
      return _badRequest(e.message);
    }

    try {
      final transaction = await _create.execute(
        entityId: entityId,
        contactId: dto.contactId,
        generalLedgerId: dto.generalLedgerId,
        amount: dto.amount,
        gstAmount: dto.gstAmount,
        transactionType: dto.transactionType,
        receiptNumber: dto.receiptNumber,
        paymentReference: dto.paymentReference,
        description: dto.description,
        transactionDate: dto.transactionDate,
        isCash: dto.isCash,
        paymentMethod: dto.paymentMethod,
        bankAccountId: dto.bankAccountId,
      );
      final contactLabel = await _contactLabel(transaction.contactId, entityId);
      final glLabel = await _glLabel(transaction.generalLedgerId, entityId);
      _auditChanges(request)?.set(_txSnapshot(transaction, contactLabel, glLabel));
      return Response(
        201,
        body: TransactionResponse.fromEntity(transaction).toJsonString(),
        headers: _jsonHeaders,
      );
    } on MonthIsLockedException catch (e) {
      return _locked(e.message);
    } on TransactionValidationException catch (e) {
      return _badRequest(e.message);
    }
  }

  Future<Response> _handleCreateSplit(
    Request request,
    Map<String, dynamic> json,
    String entityId,
  ) async {
    final SplitTransactionRequest dto;
    try {
      dto = SplitTransactionRequest.fromJson(json);
    } on FormatException catch (e) {
      return _badRequest(e.message);
    }

    try {
      final List<Transaction> transactions = await _createSplit.execute(
        entityId: entityId,
        contactId: dto.contactId,
        transactionType: dto.transactionType,
        receiptNumber: dto.receiptNumber,
        paymentReference: dto.paymentReference,
        transactionDate: dto.transactionDate,
        isCash: dto.isCash ?? false,
        paymentMethod: dto.paymentMethod ?? PaymentMethod.directDebit,
        bankAccountId: dto.bankAccountId,
        lines: dto.lines,
      );
      _auditChanges(request)?.set(await _groupSnapshot(transactions, entityId));
      return Response(201, body: _listBody(transactions), headers: _jsonHeaders);
    } on MonthIsLockedException catch (e) {
      return _locked(e.message);
    } on TransactionValidationException catch (e) {
      return _badRequest(e.message);
    }
  }

  /// GET /transactions/:id
  Future<Response> handleGet(Request request, String id) async {
    final entityId = _entityId(request);
    if (entityId == null) return _orgRequired();

    try {
      final transaction = await _get.execute(id, entityId: entityId);
      return Response.ok(
        TransactionResponse.fromEntity(transaction).toJsonString(),
        headers: _jsonHeaders,
      );
    } on TransactionNotFoundException catch (e) {
      return _notFound(e.message);
    }
  }

  /// PUT /transactions/:id
  ///
  /// A body carrying a `lines` array replaces the transaction — and, when it
  /// is one line of a split, every line of that split — with those lines, and
  /// responds with the array of resulting rows.
  Future<Response> handleUpdate(Request request, String id) async {
    final entityId = _entityId(request);
    if (entityId == null) return _orgRequired();

    final Map<String, dynamic> json;
    try {
      json = jsonDecode(await request.readAsString()) as Map<String, dynamic>;
    } catch (_) {
      return _badRequest('Request body must be valid JSON');
    }

    if (SplitTransactionRequest.isSplit(json)) {
      return _handleUpdateSplit(request, id, json, entityId);
    }

    final UpdateTransactionRequest dto;
    try {
      dto = UpdateTransactionRequest.fromJson(json);
    } on FormatException catch (e) {
      return _badRequest(e.message);
    }

    Transaction? before;
    try {
      before = await _get.execute(id, entityId: entityId);
    } catch (_) {}

    try {
      final transaction = await _update.execute(
        id: id,
        entityId: entityId,
        contactId: dto.contactId,
        generalLedgerId: dto.generalLedgerId,
        amount: dto.amount,
        gstAmount: dto.gstAmount,
        transactionType: dto.transactionType,
        receiptNumber: dto.receiptNumber,
        paymentReference: dto.paymentReference,
        description: dto.description,
        transactionDate: dto.transactionDate,
        isCash: dto.isCash,
        paymentMethod: dto.paymentMethod,
        bankAccountId: dto.bankAccountId,
      );
      if (before != null) {
        final beforeContactLabel = await _contactLabel(before.contactId, entityId);
        final afterContactLabel = await _contactLabel(transaction.contactId, entityId);
        final beforeGlLabel = await _glLabel(before.generalLedgerId, entityId);
        final afterGlLabel = await _glLabel(transaction.generalLedgerId, entityId);
        final diff = diffMaps(
          _txSnapshot(before, beforeContactLabel, beforeGlLabel),
          _txSnapshot(transaction, afterContactLabel, afterGlLabel),
        );
        if (diff.isNotEmpty) _auditChanges(request)?.set(diff);
      }
      return Response.ok(
        TransactionResponse.fromEntity(transaction).toJsonString(),
        headers: _jsonHeaders,
      );
    } on MonthIsLockedException catch (e) {
      return _locked(e.message);
    } on TransactionNotFoundException catch (e) {
      return _notFound(e.message);
    } on TransactionValidationException catch (e) {
      return _badRequest(e.message);
    }
  }

  Future<Response> _handleUpdateSplit(
    Request request,
    String id,
    Map<String, dynamic> json,
    String entityId,
  ) async {
    final SplitTransactionRequest dto;
    try {
      dto = SplitTransactionRequest.fromJson(json);
    } on FormatException catch (e) {
      return _badRequest(e.message);
    }

    try {
      final SplitUpdateResult result = await _updateSplit.execute(
        id: id,
        entityId: entityId,
        contactId: dto.contactId,
        transactionType: dto.transactionType,
        receiptNumber: dto.receiptNumber,
        paymentReference: dto.paymentReference,
        transactionDate: dto.transactionDate,
        isCash: dto.isCash,
        paymentMethod: dto.paymentMethod,
        bankAccountId: dto.bankAccountId,
        lines: dto.lines,
      );
      final diff = diffMaps(
        await _groupSnapshot(result.before, entityId),
        await _groupSnapshot(result.after, entityId),
      );
      if (diff.isNotEmpty) _auditChanges(request)?.set(diff);
      return Response.ok(_listBody(result.after), headers: _jsonHeaders);
    } on MonthIsLockedException catch (e) {
      return _locked(e.message);
    } on TransactionNotFoundException catch (e) {
      return _notFound(e.message);
    } on TransactionValidationException catch (e) {
      return _badRequest(e.message);
    }
  }

  /// DELETE /transactions/:id
  ///
  /// Deleting one line of a split deletes every line of that split.
  Future<Response> handleDelete(Request request, String id) async {
    final entityId = _entityId(request);
    if (entityId == null) return _orgRequired();

    try {
      final List<Transaction> deleted =
          await _delete.execute(id, entityId: entityId);
      if (deleted.length > 1) {
        _auditChanges(request)?.set(await _groupSnapshot(deleted, entityId));
      } else if (deleted.isNotEmpty) {
        final Transaction before = deleted.first;
        final contactLabel = await _contactLabel(before.contactId, entityId);
        final glLabel = await _glLabel(before.generalLedgerId, entityId);
        _auditChanges(request)?.set(_txSnapshot(before, contactLabel, glLabel));
      }
      return Response(204);
    } on MonthIsLockedException catch (e) {
      return _locked(e.message);
    } on TransactionNotFoundException catch (e) {
      return _notFound(e.message);
    }
  }

  /// POST /transactions/bank-match
  Future<Response> handleBankMatch(Request request) async {
    final entityId = _entityId(request);
    if (entityId == null) return _orgRequired();

    final Map<String, dynamic> json;
    try {
      json = jsonDecode(await request.readAsString()) as Map<String, dynamic>;
    } catch (_) {
      return _badRequest('Request body must be valid JSON');
    }

    final BankMatchRequest dto;
    try {
      dto = BankMatchRequest.fromJson(json);
    } on FormatException catch (e) {
      return _badRequest(e.message);
    }

    try {
      await _bankMatch.execute(
        ids: dto.transactionIds,
        entityId: entityId,
        bankAccountId: dto.bankAccountId,
        transactionDate: dto.transactionDate,
      );
    } on MonthIsLockedException catch (e) {
      return _locked(e.message);
    } catch (e) {
      return _serverError('Failed to save bank matches: $e');
    }

    final matched = <Map<String, dynamic>>[];
    for (final id in dto.transactionIds) {
      try {
        final tx = await _get.execute(id, entityId: entityId);
        matched.add({
          'receiptNumber': tx.receiptNumber,
          'description': tx.description,
          'date': tx.transactionDate.toIso8601String().substring(0, 10),
          'amountCents': tx.totalAmount,
        });
      } catch (_) {}
    }
    if (matched.isNotEmpty) {
      _auditChanges(request)?.set({'matched': matched});
    }

    return Response(204);
  }

  /// POST /transactions/aba-batch
  Future<Response> handleStampAbaBatch(Request request) async {
    final entityId = _entityId(request);
    if (entityId == null) return _orgRequired();

    final Map<String, dynamic> json;
    try {
      json = jsonDecode(await request.readAsString()) as Map<String, dynamic>;
    } catch (_) {
      return _badRequest('Request body must be valid JSON');
    }

    final StampAbaBatchRequest dto;
    try {
      dto = StampAbaBatchRequest.fromJson(json);
    } on FormatException catch (e) {
      return _badRequest(e.message);
    }

    try {
      await _stampAbaBatch.execute(
        ids: dto.transactionIds,
        batchName: dto.batchName,
        entityId: entityId,
      );
    } catch (e) {
      return _serverError('Failed to stamp ABA batch: $e');
    }

    _auditChanges(request)?.set({
      'abaBatch': dto.batchName,
      'transactionCount': dto.transactionIds.length,
    });

    return Response(204);
  }

  /// PUT /transactions/gst-confirmation
  ///
  /// Body: `{ "transactionIds": ["<uuid>", ...], "confirmed": true }`
  ///
  /// Records that purchases with no GST are right (or, with false, takes it
  /// back), so the BAS Report stops querying them.
  Future<Response> handleConfirmNoGst(Request request) async {
    final String? entityId = _entityId(request);
    if (entityId == null) return _orgRequired();

    final Object? ids;
    final Object? confirmed;
    try {
      final Map<String, dynamic> json =
          jsonDecode(await request.readAsString()) as Map<String, dynamic>;
      ids = json['transactionIds'];
      confirmed = json['confirmed'];
    } catch (_) {
      return _badRequest('Request body must be valid JSON');
    }
    if (ids is! List ||
        ids.isEmpty ||
        !ids.every((id) => id is String && Uuid.isValidUUID(fromString: id))) {
      return _badRequest('transactionIds must be a non-empty list of UUIDs');
    }
    if (confirmed is! bool) return _badRequest('confirmed must be true or false');

    try {
      final List<Transaction> updated = await _confirmNoGst.execute(
        ids: ids.cast<String>(),
        confirmed: confirmed,
        entityId: entityId,
      );
      _auditChanges(request)?.set({
        'gstConfirmed': confirmed,
        'transactions': [
          for (final Transaction t in updated)
            {
              'id': t.id,
              'receiptNumber': t.receiptNumber,
              'date': t.transactionDate.toIso8601String().substring(0, 10),
              'amountCents': t.totalAmount,
            },
        ],
      });
      return Response(204);
    } on TransactionValidationException catch (e) {
      return Response(409, body: jsonEncode({'error': e.message}), headers: _jsonHeaders);
    }
  }

  static String? _entityId(Request request) => resolveEntityId(request);

  static AuditChanges? _auditChanges(Request request) =>
      request.context['audit.changes'] as AuditChanges?;

  Future<String> _contactLabel(String contactId, String entityId) async {
    try {
      final contact = await _getContact.execute(contactId, entityId: entityId);
      return '${contact.name} ($contactId)';
    } catch (_) {
      return contactId;
    }
  }

  Future<String> _glLabel(String generalLedgerId, String entityId) async {
    try {
      final gl = await _getGeneralLedger.execute(generalLedgerId, entityId: entityId);
      return '${gl.label} ($generalLedgerId)';
    } catch (_) {
      return generalLedgerId;
    }
  }

  static Map<String, dynamic> _txSnapshot(
    Transaction t,
    String contactLabel,
    String glLabel,
  ) => {
        'contact': contactLabel,
        'generalLedger': glLabel,
        'amount': t.amount,
        'gstAmount': t.gstAmount,
        'transactionType': t.transactionType.name,
        'receiptNumber': t.receiptNumber,
        'paymentReference': t.paymentReference,
        'paymentMethod': t.paymentMethod.name,
        'description': t.description,
        'transactionDate': t.transactionDate.toIso8601String(),
      };

  /// Audit snapshot of a set of rows saved together — the fields they share,
  /// plus one entry per general ledger line. A single row yields one line, so
  /// the before/after of a split conversion diff cleanly against each other.
  Future<Map<String, dynamic>> _groupSnapshot(
    List<Transaction> transactions,
    String entityId,
  ) async {
    if (transactions.isEmpty) return {};
    final Transaction first = transactions.first;
    final List<Map<String, dynamic>> lines = [];
    for (final Transaction t in transactions) {
      lines.add({
        'generalLedger': await _glLabel(t.generalLedgerId, entityId),
        'amount': t.amount,
        'gstAmount': t.gstAmount,
        'description': t.description,
      });
    }
    return {
      'contact': await _contactLabel(first.contactId, entityId),
      'transactionType': first.transactionType.name,
      'receiptNumber': first.receiptNumber,
      'paymentReference': first.paymentReference,
      'paymentMethod': first.paymentMethod.name,
      'transactionDate': first.transactionDate.toIso8601String(),
      'totalAmount':
          transactions.fold<int>(0, (int sum, Transaction t) => sum + t.totalAmount),
      'lines': lines,
    };
  }

  static String _listBody(List<Transaction> transactions) => jsonEncode(
        transactions.map((t) => TransactionResponse.fromEntity(t).toJson()).toList(),
      );

  static Response _orgRequired() => Response.unauthorized(
        jsonEncode({'error': 'Organization authentication required'}),
        headers: _jsonHeaders,
      );

  static const Map<String, String> _jsonHeaders = {
    HttpHeaders.contentTypeHeader: 'application/json',
  };

  static Response _badRequest(String message) => Response(
        400,
        body: jsonEncode({'error': message}),
        headers: _jsonHeaders,
      );

  static Response _notFound(String message) => Response.notFound(
        jsonEncode({'error': message}),
        headers: _jsonHeaders,
      );

  static Response _locked(String message) => Response(
        422,
        body: jsonEncode({'error': message}),
        headers: _jsonHeaders,
      );

  static Response _serverError(String message) => Response(
        500,
        body: jsonEncode({'error': message}),
        headers: _jsonHeaders,
      );
}
