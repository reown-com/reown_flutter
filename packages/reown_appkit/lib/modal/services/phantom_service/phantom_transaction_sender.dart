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

  /// Errors of a node that checked the transaction and didn't forward it.
  static final _rejectionCodes = {
    JsonRpcExceptionCode.serverErrorSendTransactionPreflightFailure,
    JsonRpcExceptionCode.serverErrorTransactionSignatureVerifcationFailure,
    JsonRpcExceptionCode.serverErrorTransactionSignatureLenMismatch,
    JsonRpcExceptionCode.serverErrorUnsupportedTransactionVersion,
    JsonRpcExceptionCode.invalidParams,
  };

  static const _requestLimit = Duration(seconds: 10);
  static const _retryDelay = Duration(seconds: 2);

  /// A transaction can't be processed after its blockhash expires, which
  /// takes about a minute.
  static const _confirmationLimit = Duration(seconds: 90);

  /// Sends [signed] (base58) if it does the same as [requested] (base64), and
  /// returns its signature once the network confirms it.
  Future<String> send({
    required String requested,
    required String signed,
  }) async {
    final bytes = base58.decode(signed);
    final transaction = Transaction.deserialize(bytes);
    if (!_isSameTransaction(Transaction.fromBase64(requested), transaction)) {
      throw ThirdPartyWalletException(
        'The wallet signed a different transaction. It wasn\'t sent',
      );
    }
    return _sendAndConfirm(
      base64.encode(bytes),
      base58.encode(transaction.signature!),
    );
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
    var isExpired = false;
    final timer = Timer(_confirmationLimit, () => isExpired = true);
    try {
      while (true) {
        if (!isAccepted) {
          try {
            await _connection
                .sendSignedTransaction(encoded)
                .timeout(_requestLimit);
            isAccepted = true;
          } on JsonRpcException catch (e) {
            _core.logger.d('[$runtimeType] sendTransaction error $e');
            if (e.message.contains('already been processed')) {
              isAccepted = true;
            } else if (!mayHaveBeenSent && _rejectionCodes.contains(e.code)) {
              throw ThirdPartyWalletException(e.message, e);
            }
          } catch (e) {
            // No answer, but the node may have received it
            _core.logger.d('[$runtimeType] sendTransaction error $e');
            mayHaveBeenSent = true;
          }
        }

        final status = await _status(signature);
        if (status?.err != null) {
          throw ThirdPartyWalletException(
            'The transaction failed on the network',
            status!.err,
          );
        }
        if (status?.confirmationStatus == Commitment.confirmed ||
            status?.confirmationStatus == Commitment.finalized) {
          return signature;
        }
        if (isExpired) {
          throw ThirdPartyWalletException(
            isAccepted || mayHaveBeenSent
                ? 'Couldn\'t confirm the transaction. '
                      'Check your wallet before sending it again'
                : 'The network didn\'t accept the transaction. '
                      'It wasn\'t sent',
          );
        }
        await Future.delayed(_retryDelay);
      }
    } finally {
      timer.cancel();
    }
  }

  /// `null` if the network doesn't know the transaction or can't be read.
  Future<SignatureStatus?> _status(String signature) async {
    try {
      return await _connection
          .getSignatureStatus(signature)
          .timeout(_requestLimit);
    } catch (e) {
      _core.logger.d('[$runtimeType] getSignatureStatuses error $e');
      return null;
    }
  }
}
