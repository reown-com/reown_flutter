import 'dart:async';
import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:reown_appkit/modal/services/third_party_wallet_service.dart';
import 'package:reown_appkit/reown_appkit.dart' show IReownCore, base58;
import 'package:reown_appkit/solana/solana_web3/programs.dart';
import 'package:reown_appkit/solana/solana_web3/solana_web3.dart';

/// Sends the transactions signed by Phantom, whose deeplinks can only sign.
class PhantomTransactionSender {
  PhantomTransactionSender(this._connection, this._core);

  final Connection _connection;
  final IReownCore _core;

  /// Programs of the instructions that Phantom may add before signing: the
  /// priority fee and the safety checks (Lighthouse).
  static final _addedPrograms = {
    ComputeBudgetProgram.programId.toBase58(),
    'L2TExMFKdjpN9kozasaurPirfHy9P8sbXoAN1qA3S95',
  };

  /// Errors of a node that checked the transaction and refused it.
  static final _rejectionCodes = {
    JsonRpcExceptionCode.serverErrorSendTransactionPreflightFailure,
    JsonRpcExceptionCode.serverErrorTransactionSignatureVerifcationFailure,
    JsonRpcExceptionCode.serverErrorTransactionSignatureLenMismatch,
    JsonRpcExceptionCode.serverErrorUnsupportedTransactionVersion,
    JsonRpcExceptionCode.invalidParams,
  };

  /// Errors of a node that didn't take the transaction, but could later.
  static final _busyCodes = {
    JsonRpcExceptionCode.serverErrorNodeUnhealthy,
    JsonRpcExceptionCode.serverErrorMinContextSlotNotReached,
    403,
    429,
  };

  static const _requestLimit = Duration(seconds: 10);
  static const _retryDelay = Duration(seconds: 2);

  /// A transaction can't be processed after its blockhash expires, which
  /// takes about a minute.
  static const _confirmationLimit = Duration(seconds: 90);

  /// Nodes that can be behind the one that gave the blockhash, before the
  /// transaction is considered too old.
  static const _maxUnknownBlockhashes = 3;

  /// Statuses that can't be read once the time is up.
  static const _maxFailedReads = 5;

  /// Decodes a [transaction] in base64.
  static Transaction parse(dynamic transaction) {
    try {
      final parsed = Transaction.fromBase64(transaction as String);
      _instructions(parsed.message);
      return parsed;
    } catch (e, s) {
      throw ThirdPartyWalletException('Invalid transaction', e, s);
    }
  }

  /// Sends [signed] (base58) if it does the same as [requested], and returns
  /// its signature once the network confirms it.
  Future<String> send({
    required Transaction requested,
    required String signed,
  }) async {
    final String encoded;
    final String signature;
    try {
      final bytes = base58.decode(signed);
      final transaction = Transaction.deserialize(bytes);
      if (!_isSameTransaction(requested, transaction)) {
        throw const FormatException('Different instructions');
      }
      encoded = base64.encode(bytes);
      signature = base58.encode(transaction.signature!);
    } catch (e, s) {
      throw ThirdPartyWalletException(
        'The wallet signed a different transaction. It wasn\'t sent',
        e,
        s,
      );
    }
    return _sendAndConfirm(encoded, signature);
  }

  static bool _isSameTransaction(Transaction requested, Transaction signed) =>
      requested.message.accountKeys.first == signed.message.accountKeys.first &&
      const DeepCollectionEquality().equals(
        _instructions(requested.message),
        _instructions(signed.message),
      );

  /// The instructions of [message] with their accounts instead of indexes,
  /// which change when instructions are added.
  static List<List<String>> _instructions(Message message) {
    final lookups = message.addressTableLookups;
    final accounts = [
      for (final key in message.accountKeys) key.toBase58(),
      for (final table in lookups)
        for (final index in table.writableIndexes) '${table.accountKey}:$index',
      for (final table in lookups)
        for (final index in table.readonlyIndexes) '${table.accountKey}:$index',
    ];
    return [
      for (final instruction in message.instructions)
        if (!_addedPrograms.contains(accounts[instruction.programIdIndex]))
          [
            accounts[instruction.programIdIndex],
            for (final index in instruction.accounts) accounts[index],
            instruction.data,
          ],
    ];
  }

  /// The network processes a signed transaction only once, so it's safe to
  /// send it again when a node didn't answer.
  Future<String> _sendAndConfirm(String encoded, String signature) async {
    var isAccepted = false;
    var mayHaveBeenSent = false;
    var unknownBlockhashes = 0;
    var failedReads = 0;
    var isExpired = false;
    final timer = Timer(_confirmationLimit, () => isExpired = true);
    try {
      while (true) {
        if (!isAccepted && !isExpired) {
          try {
            await _connection
                .sendSignedTransaction(encoded)
                .timeout(_requestLimit);
            isAccepted = true;
          } catch (e) {
            _core.logger.d('[$runtimeType] sendTransaction error $e');
            if (e is! JsonRpcException) {
              // No answer, but the node may have received it
              mayHaveBeenSent = true;
            } else if (e.message.contains('already been processed')) {
              isAccepted = true;
            } else if (_rejectionCodes.contains(e.code)) {
              final isUnknownBlockhash = e.message.contains(
                'Blockhash not found',
              );
              if (!mayHaveBeenSent &&
                  (!isUnknownBlockhash ||
                      ++unknownBlockhashes >= _maxUnknownBlockhashes)) {
                throw ThirdPartyWalletException(
                  isUnknownBlockhash
                      ? 'The transaction expired before it was sent. Try again'
                      : e.message,
                  e,
                );
              }
            } else if (!_busyCodes.contains(e.code)) {
              mayHaveBeenSent = true;
            }
          }
        }

        final isLastCheck = isExpired;
        final (:isRead, :status) = await _status(
          signature,
          searchHistory: isLastCheck,
        );
        // Before that, the network can still change the result
        if (status?.confirmationStatus == Commitment.confirmed ||
            status?.confirmationStatus == Commitment.finalized) {
          if (status!.err == null) return signature;
          throw ThirdPartyWalletException(
            'The transaction failed on the network',
            {'signature': signature, 'error': status.err},
          );
        }
        if (isLastCheck && (isRead || ++failedReads >= _maxFailedReads)) {
          throw isAccepted || mayHaveBeenSent
              ? ThirdPartyWalletException(
                  'Couldn\'t confirm the transaction. '
                  'Check your wallet before sending it again',
                  {'signature': signature},
                )
              : ThirdPartyWalletException(
                  'The network didn\'t accept the transaction. '
                  'It wasn\'t sent',
                );
        }
        await Future.delayed(_retryDelay);
      }
    } finally {
      timer.cancel();
    }
  }

  /// `status` is `null` if the network doesn't know the transaction.
  Future<({bool isRead, SignatureStatus? status})> _status(
    String signature, {
    required bool searchHistory,
  }) async {
    try {
      final status = await _connection
          .getSignatureStatus(
            signature,
            config: GetSignatureStatusesConfig(
              searchTransactionHistory: searchHistory,
            ),
          )
          .timeout(_requestLimit);
      return (isRead: true, status: status);
    } catch (e) {
      _core.logger.d('[$runtimeType] getSignatureStatuses error $e');
      return (isRead: false, status: null);
    }
  }
}
