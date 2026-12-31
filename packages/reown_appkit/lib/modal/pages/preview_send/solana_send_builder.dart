import 'dart:convert';
import 'dart:typed_data';

import 'package:reown_appkit/modal/services/blockchain_service/models/token_balance.dart';
import 'package:reown_appkit/reown_appkit.dart' show base58;
import 'package:reown_appkit/solana/solana_web3/programs.dart';
import 'package:reown_appkit/solana/solana_web3/solana_web3.dart'
    hide TokenBalance;
import 'package:reown_appkit/solana/solana_web3/src/programs/token_2022/program.dart';

/// Reason why a send can't be prepared. [message] is meant for the user.
class SolanaSendException implements Exception {
  const SolanaSendException(this.message, {this.canRetry = true});

  final String message;

  /// Whether preparing the same send again later could succeed.
  final bool canRetry;

  @override
  String toString() => message;
}

/// The recipient isn't an address that can receive the funds.
class SolanaRecipientException extends SolanaSendException {
  const SolanaRecipientException(super.message) : super(canRetry: false);
}

/// A transaction ready to be sent to the wallet.
class SolanaPreparedSend {
  const SolanaPreparedSend({
    required this.transaction,
    required this.amount,
    required this.decimals,
    required this.networkCost,
    this.createsTokenAccount = false,
  });

  final Transaction transaction;

  /// Amount to send, in base units of the token (lamports for SOL).
  final BigInt amount;
  final int decimals;

  /// Network fee plus the cost of creating the recipient's token account when
  /// it's needed, in lamports.
  final BigInt networkCost;

  /// Whether the transaction creates the recipient's token account.
  final bool createsTokenAccount;

  String get formattedAmount => SolanaSendBuilder.formatUnits(amount, decimals);

  /// The same transaction with another blockhash.
  SolanaPreparedSend withBlockhash(String blockhash) {
    final message = transaction.message;
    return SolanaPreparedSend(
      transaction: Transaction(
        message: Message(
          version: message.version,
          header: message.header,
          accountKeys: message.accountKeys,
          recentBlockhash: blockhash,
          instructions: message.instructions,
          addressTableLookups: message.addressTableLookups,
        ),
      ),
      amount: amount,
      decimals: decimals,
      networkCost: networkCost,
      createsTokenAccount: createsTokenAccount,
    );
  }
}

/// Builds the transactions of the send flow on Solana.
///
/// Everything a transfer depends on is read from the chain. When something
/// can't be read or isn't supported it throws a [SolanaSendException].
class SolanaSendBuilder {
  const SolanaSendBuilder(
    this._connection, {
    this.rpcTimeout = const Duration(seconds: 15),
  });

  final Connection _connection;
  final Duration rpcTimeout;

  static const int solDecimals = 9;

  /// Address used by the balance API to represent SOL. It's not a mint.
  static const String nativeTokenAddress =
      'So11111111111111111111111111111111111111111';

  static final BigInt _baseFee = BigInt.from(5000);
  static final BigInt _priorityFeePerUnit = BigInt.from(100);

  /// Whether [token] is known to be SOL.
  ///
  /// It has either the native address or no address at all. Since the address
  /// may also be missing from a token, in that case the symbol and the decimals
  /// must both be those of SOL. A token that isn't SOL and has no valid address
  /// can't be sent.
  static bool isNativeToken(TokenBalance token) {
    final isSolSymbol = token.symbol?.toUpperCase() == 'SOL';
    final decimals = token.quantity?.decimals;
    final isSolDecimals = decimals == '$solDecimals';

    final address = token.address?.trim() ?? '';
    if (address.isEmpty) return isSolSymbol && isSolDecimals;

    return (address == nativeTokenAddress ||
            address == '${token.chainId}:$nativeTokenAddress') &&
        (token.symbol == null || isSolSymbol) &&
        (decimals == null || isSolDecimals);
  }

  /// Converts a decimal [amount] to base units without losing precision.
  static BigInt parseUnits(String amount, int decimals) {
    final match = RegExp(r'^(\d+)(?:\.(\d+))?$').firstMatch(amount.trim());
    if (match == null) {
      throw const SolanaSendException('Invalid amount', canRetry: false);
    }
    final fraction = (match.group(2) ?? '').replaceFirst(RegExp(r'0+$'), '');
    if (fraction.length > decimals) {
      throw SolanaSendException(
        'Invalid amount: this token has $decimals decimals',
        canRetry: false,
      );
    }
    return BigInt.parse('${match.group(1)}${fraction.padRight(decimals, '0')}');
  }

  /// Converts base units to a decimal string without losing precision.
  static String formatUnits(BigInt units, int decimals) {
    if (decimals == 0) return units.toString();
    final digits = units.toString().padLeft(decimals + 1, '0');
    final split = digits.length - decimals;
    final fraction = digits.substring(split).replaceFirst(RegExp(r'0+$'), '');
    final integer = digits.substring(0, split);
    return fraction.isEmpty ? integer : '$integer.$fraction';
  }

  /// Whether [amount] is the whole [balance].
  static bool isMaxAmount(String amount, String? balance, int decimals) {
    try {
      return parseUnits(amount, decimals) ==
          parseUnits(balance ?? '', decimals);
    } on SolanaSendException {
      return false;
    }
  }

  /// The balance that [owner] can send, in base units: SOL, or the token of
  /// [tokenAddress] in the associated token account.
  Future<BigInt> getBalance({
    required String chainId,
    required String owner,
    String? tokenAddress,
  }) async {
    final pubkey = _parseAddress(owner, 'sender address');
    if (tokenAddress == null) {
      return BigInt.from((await _accounts([pubkey])).single?.lamports ?? 0);
    }
    final account = await _tokenAccount(
      mint: _parseMint(tokenAddress, chainId),
      owner: pubkey,
    );
    return account?.amount ?? BigInt.zero;
  }

  /// Throws a [SolanaRecipientException] if [recipient] can't receive SOL, or
  /// the token of [tokenAddress].
  Future<void> checkRecipient({
    required String chainId,
    required String recipient,
    String? tokenAddress,
  }) async {
    final to = _parseAddress(recipient, 'recipient address');
    _checkRecipient((await _accounts([to])).single);
    if (tokenAddress == null || Pubkey.isOnCurve(to.toBytes())) return;
    final account = await _tokenAccount(
      mint: _parseMint(tokenAddress, chainId),
      owner: to,
    );
    if (account == null) throw _notWallet;
  }

  /// The associated token account of [owner], or `null` if it doesn't exist.
  Future<_TokenAccount?> _tokenAccount({
    required Pubkey mint,
    required Pubkey owner,
  }) async {
    final program = _Mint.parse((await _accounts([mint])).single).tokenProgram;
    final account = Pubkey.findAssociatedTokenAddress(
      owner,
      mint,
      tokenProgramId: program,
    ).pubkey;
    return _TokenAccount.parse((await _accounts([account])).single, program);
  }

  static const _notWallet = SolanaRecipientException(
    'The recipient is not a wallet address',
  );

  /// Prepares a SOL transfer. With [isMaxSend], the estimated network cost and
  /// the minimum balance of the sender's account are subtracted from [amount].
  Future<SolanaPreparedSend> prepareNative({
    required String sender,
    required String recipient,
    required String amount,
    required bool isMaxSend,
  }) async {
    final from = _parseAddress(sender, 'sender address');
    final to = _parseAddress(recipient, 'recipient address');
    final lamports = parseUnits(amount, solDecimals);
    _checkRecipient((await _accounts([to])).single);

    final blockhash = await _latestBlockhash();
    Transaction build(BigInt value) => _transfer(from, to, value, blockhash);

    var status = await _rpc(
      () => _connection.simulateTransaction(build(lamports)),
    );
    final networkCost = _transferCost(status.unitsConsumed);

    var value = lamports;
    if (isMaxSend) value -= await _maxCost(networkCost);
    if (value <= BigInt.zero) {
      throw const SolanaSendException('Insufficient funds');
    }

    final transaction = build(value);
    if (isMaxSend) {
      // The first simulation was of the whole balance, which can't be sent
      status = await _rpc(() => _connection.simulateTransaction(transaction));
    }
    if (status.err != null) throw await _nativeError(status.err);

    return SolanaPreparedSend(
      transaction: transaction,
      amount: value,
      decimals: solDecimals,
      networkCost: networkCost,
    );
  }

  /// What is subtracted from the balance of [sender] to send the maximum SOL,
  /// in lamports.
  Future<BigInt> getMaxCost({required String sender}) async {
    final from = _parseAddress(sender, 'sender address');
    final blockhash = await _latestBlockhash();
    // The cost doesn't depend on the recipient nor on the amount
    final transaction = _transfer(from, from, BigInt.one, blockhash);
    final status = await _rpc(
      () => _connection.simulateTransaction(transaction),
    );
    return _maxCost(_transferCost(status.unitsConsumed));
  }

  static Transaction _transfer(
    Pubkey from,
    Pubkey to,
    BigInt lamports,
    String blockhash,
  ) => Transaction.v0(
    payer: from,
    recentBlockhash: blockhash,
    instructions: [
      SystemProgram.transfer(
        fromPubkey: from,
        toPubkey: to,
        lamports: lamports,
      ),
    ],
  );

  static BigInt _transferCost(int? units) =>
      _baseFee + BigInt.from(units ?? 1) * _priorityFeePerUnit;

  /// The network rejects a transfer that leaves less than the minimum balance.
  Future<BigInt> _maxCost(BigInt networkCost) async =>
      networkCost + await _minimumBalance();

  /// The minimum balance of an account without data, in lamports.
  Future<BigInt> _minimumBalance() async => BigInt.from(
    await _rpc(() => _connection.getMinimumBalanceForRentExemption(0)),
  );

  /// The reason of the simulation [error] of a SOL transfer.
  Future<SolanaSendException> _nativeError(dynamic error) async {
    if (error case {'InsufficientFundsForRent': {'account_index': int index}}) {
      final minimum = formatUnits(await _minimumBalance(), solDecimals);
      return SolanaSendException(
        index == 0
            ? 'Your account must keep at least $minimum SOL'
            : 'The recipient must have at least $minimum SOL after the '
                  'transfer. Send a larger amount',
      );
    }
    // Error of the system program when the sender doesn't have the amount
    if (error case {'InstructionError': [_, {'Custom': 1}]}) {
      return const SolanaSendException('Insufficient funds');
    }
    if (error.toString().contains('InsufficientFundsFor')) {
      return const SolanaSendException(
        'Not enough SOL to pay the network cost',
      );
    }
    return _rejectedBySimulation;
  }

  static const _rejectedBySimulation = SolanaSendException(
    'The network rejected a test of this transfer. Nothing was sent',
  );

  /// Prepares a transfer of an SPL token, creating the recipient's associated
  /// token account when it doesn't exist.
  ///
  /// [tokenAddress] is the mint, either plain or CAIP-10. [tokenDecimals] are
  /// the decimals used to show the token, which must match the mint's.
  Future<SolanaPreparedSend> prepareToken({
    required String chainId,
    required String sender,
    required String recipient,
    required String tokenAddress,
    required String amount,
    int? tokenDecimals,
  }) async {
    final owner = _parseAddress(sender, 'sender address');
    final to = _parseAddress(recipient, 'recipient address');
    final mint = _parseMint(tokenAddress, chainId);
    if (owner == to) {
      throw const SolanaSendException(
        'You can\'t send tokens to your own address',
        canRetry: false,
      );
    }

    final accounts = await _accounts([mint, to, owner]);
    final mintInfo = _Mint.parse(accounts[0]);
    final tokenProgram = mintInfo.tokenProgram;
    _checkRecipient(accounts[1]);
    final solBalance = BigInt.from(accounts[2]?.lamports ?? 0);

    final decimals = mintInfo.decimals;
    if (tokenDecimals != null && tokenDecimals != decimals) {
      throw const SolanaSendException(
        'The token information doesn\'t match the network. Can\'t send safely',
        canRetry: false,
      );
    }
    final units = parseUnits(amount, decimals);
    if (units <= BigInt.zero) {
      throw const SolanaSendException('Invalid amount', canRetry: false);
    }

    final source = Pubkey.findAssociatedTokenAddress(
      owner,
      mint,
      tokenProgramId: tokenProgram,
    ).pubkey;
    final destination = Pubkey.findAssociatedTokenAddress(
      to,
      mint,
      tokenProgramId: tokenProgram,
    ).pubkey;
    final tokenAccounts = await _accounts([source, destination]);

    final sourceInfo = _TokenAccount.parse(tokenAccounts[0], tokenProgram);
    if (sourceInfo == null) {
      throw const SolanaSendException(
        'Insufficient funds in your main account for this token',
      );
    }
    sourceInfo.check(mint: mint, owner: owner, label: 'Your');
    if (sourceInfo.amount < units) {
      throw const SolanaSendException(
        'Insufficient funds in your main account for this token',
      );
    }

    final destinationInfo = _TokenAccount.parse(tokenAccounts[1], tokenProgram);
    final createsAccount = destinationInfo == null;
    var rent = BigInt.zero;
    if (createsAccount) {
      if (!Pubkey.isOnCurve(to.toBytes())) {
        // Nobody may be able to move the tokens out of a new account owned by
        // a program address.
        throw _notWallet;
      }
      if (mintInfo.freezesNewAccounts) {
        throw const SolanaSendException(
          'The recipient needs an approved account for this token',
        );
      }
      final required = BigInt.from(
        await _rpc(
          () => _connection.getMinimumBalanceForRentExemption(
            mintInfo.accountSize,
          ),
        ),
      );
      // The address may already hold lamports without being a token account.
      final missing = required - BigInt.from(tokenAccounts[1]?.lamports ?? 0);
      if (missing > BigInt.zero) rent = missing;
    } else {
      destinationInfo.check(mint: mint, owner: to, label: 'The recipient\'s');
      if (destinationInfo.requiresMemo) {
        throw const SolanaSendException(
          'The recipient only accepts transfers with a memo, '
          'which is not supported',
        );
      }
    }

    final transaction = Transaction.v0(
      payer: owner,
      recentBlockhash: await _latestBlockhash(),
      instructions: [
        if (createsAccount)
          AssociatedTokenProgram.createIdempotent(
            fundingAccount: owner,
            associatedTokenAccount: destination,
            associatedTokenAccountOwner: to,
            tokenMint: mint,
            tokenProgramId: tokenProgram,
          ),
        TokenProgram.transferChecked(
          source: source,
          mint: mint,
          destination: destination,
          owner: owner,
          amount: units,
          decimals: decimals,
          tokenProgramId: tokenProgram,
        ),
      ],
    );

    final fee = await _rpc(
      () => _connection.getFeeForMessage(transaction.message),
    );
    final networkCost = BigInt.from(fee) + rent;
    if (solBalance < networkCost) {
      throw SolanaSendException(_insufficientSol(networkCost, createsAccount));
    }

    final status = await _rpc(
      () => _connection.simulateTransaction(transaction),
    );
    final error = status.err;
    if (error != null) {
      if (error.toString().contains('InsufficientFundsFor')) {
        throw const SolanaSendException(
          'Not enough SOL to pay the network cost',
        );
      }
      throw _rejectedBySimulation;
    }

    return SolanaPreparedSend(
      transaction: transaction,
      amount: units,
      decimals: decimals,
      networkCost: networkCost,
      createsTokenAccount: createsAccount,
    );
  }

  /// Returns [prepared] with a new blockhash, so that the user has as much
  /// time as possible to approve it.
  Future<SolanaPreparedSend> refresh(SolanaPreparedSend prepared) async =>
      prepared.withBlockhash(await _latestBlockhash());

  static String _insufficientSol(BigInt lamports, bool createsAccount) {
    final cost = '${formatUnits(lamports, solDecimals)} SOL';
    return createsAccount
        ? 'Not enough SOL: $cost needed for the network fee and to create the '
              'recipient\'s token account'
        : 'Not enough SOL: $cost needed for the network fee';
  }

  static bool isValidAddress(String address) {
    try {
      _parseAddress(address, 'address');
      return true;
    } on SolanaSendException {
      return false;
    }
  }

  static Pubkey _parseAddress(String address, String label) {
    try {
      final bytes = base58.decode(address.trim());
      if (bytes.length == 32) return Pubkey.fromUint8List(bytes);
    } catch (_) {
      // Reported below.
    }
    throw SolanaSendException('Invalid $label', canRetry: false);
  }

  static Pubkey _parseMint(String address, String chainId) {
    if (address.trim().isEmpty) {
      throw const SolanaSendException(
        'This token can\'t be sent: its address is missing',
        canRetry: false,
      );
    }
    final parts = address.split(':');
    final isCaip10 = parts.length == 3 && '${parts[0]}:${parts[1]}' == chainId;
    if (parts.last == nativeTokenAddress || (parts.length != 1 && !isCaip10)) {
      throw const SolanaSendException('Invalid token address', canRetry: false);
    }
    return _parseAddress(parts.last, 'token address');
  }

  static void _checkRecipient(AccountInfo? recipient) {
    if (recipient == null) return;
    if (_isTokenProgram(recipient.owner)) {
      throw const SolanaRecipientException(
        'The recipient is a token or a token account. '
        'Use a wallet address instead',
      );
    }
    if (recipient.executable) throw _notWallet;
  }

  static bool _isTokenProgram(String owner) =>
      owner == TokenProgram.programId.toBase58() ||
      owner == TokenProgram2022.programId.toBase58();

  Future<String> _latestBlockhash() async =>
      (await _rpc(_connection.getLatestBlockhash)).blockhash;

  Future<List<AccountInfo?>> _accounts(List<Pubkey> pubkeys) async {
    final accounts = await _rpc(() => _connection.getMultipleAccounts(pubkeys));
    if (accounts.length != pubkeys.length) throw _networkError;
    return accounts;
  }

  static const _networkError = SolanaSendException(
    'Couldn\'t read the data from the network. Please try again',
  );

  Future<T> _rpc<T>(Future<T> Function() call) async {
    try {
      return await call().timeout(rpcTimeout);
    } catch (_) {
      throw _networkError;
    }
  }
}

/// Token-2022 extension types, as defined by the program.
class _Extension {
  static const int transferFeeConfig = 1;
  static const int mintCloseAuthority = 3;
  static const int confidentialTransferMint = 4;
  static const int defaultAccountState = 6;
  static const int memoTransfer = 8;
  static const int nonTransferable = 9;
  static const int permanentDelegate = 12;
  static const int transferHook = 14;
  static const int confidentialTransferFeeConfig = 16;
  static const int metadataPointer = 18;
  static const int tokenMetadata = 19;
  static const int groupPointer = 20;
  static const int tokenGroup = 21;
  static const int groupMemberPointer = 22;
  static const int tokenGroupMember = 23;
  static const int pausable = 26;

  /// Extensions that don't change what a plain transfer does.
  static const Set<int> harmless = {
    mintCloseAuthority,
    confidentialTransferMint,
    permanentDelegate,
    confidentialTransferFeeConfig,
    metadataPointer,
    tokenMetadata,
    groupPointer,
    tokenGroup,
    groupMemberPointer,
    tokenGroupMember,
  };
}

const int _mintSize = 82;
const int _tokenAccountSize = 165;
const int _frozenState = 2;

Uint8List _decodeData(AccountInfo account) {
  final raw = account.rawData;
  if (raw is! List || raw.length != 2 || raw[1] != 'base64') {
    throw SolanaSendBuilder._networkError;
  }
  try {
    return base64.decode(raw[0] as String);
  } catch (_) {
    throw SolanaSendBuilder._networkError;
  }
}

/// Reads the extensions of a Token-2022 mint or token account. Returns `null`
/// if the data is malformed or isn't of the expected [accountType].
Map<int, Uint8List>? _readExtensions(Uint8List data, int accountType) {
  if (data.length <= _tokenAccountSize) return const {};
  if (data[_tokenAccountSize] != accountType) return null;
  final view = ByteData.sublistView(data);
  final extensions = <int, Uint8List>{};
  var offset = _tokenAccountSize + 1;
  while (offset + 4 <= data.length) {
    final type = view.getUint16(offset, Endian.little);
    if (type == 0) break;
    final start = offset + 4;
    final end = start + view.getUint16(offset + 2, Endian.little);
    if (end > data.length) return null;
    extensions[type] = Uint8List.sublistView(data, start, end);
    offset = end;
  }
  return extensions;
}

class _Mint {
  const _Mint({
    required this.tokenProgram,
    required this.decimals,
    required this.accountSize,
    required this.freezesNewAccounts,
  });

  final Pubkey tokenProgram;
  final int decimals;

  /// Size of a new associated token account for this mint.
  final int accountSize;

  /// Whether new token accounts are created frozen.
  final bool freezesNewAccounts;

  static SolanaSendException _unsupported(String reason) =>
      SolanaSendException('Can\'t send this token: $reason', canRetry: false);

  factory _Mint.parse(AccountInfo? account) {
    if (account == null || !SolanaSendBuilder._isTokenProgram(account.owner)) {
      throw _unsupported('it isn\'t a supported Solana token');
    }
    final data = _decodeData(account);
    final isToken2022 = account.owner == TokenProgram2022.programId.toBase58();
    final validSize =
        data.length == _mintSize ||
        (isToken2022 && data.length > _tokenAccountSize);
    if (!validSize || data[45] != 1) {
      throw _unsupported('it isn\'t a supported Solana token');
    }

    var accountSize = _tokenAccountSize;
    var freezesNewAccounts = false;
    if (isToken2022) {
      final extensions = _readExtensions(data, 1);
      if (extensions == null) throw _unsupported('unknown token format');
      // Account type byte plus the immutable owner extension, which every
      // associated token account has.
      accountSize += 1 + 4;
      for (final MapEntry(key: type, value: value) in extensions.entries) {
        switch (type) {
          case _Extension.transferFeeConfig:
            if (value.length != 108) throw _unsupported('unknown token format');
            final view = ByteData.sublistView(value);
            // Current and upcoming fees, in basis points.
            if (view.getUint16(88, Endian.little) != 0 ||
                view.getUint16(106, Endian.little) != 0) {
              throw _unsupported(
                'it charges a transfer fee, so the recipient would get less',
              );
            }
            accountSize += 4 + 8;
          case _Extension.transferHook:
            if (value.length != 64) throw _unsupported('unknown token format');
            if (value.skip(32).any((byte) => byte != 0)) {
              throw _unsupported('its transfers run a custom program');
            }
            accountSize += 4 + 1;
          case _Extension.nonTransferable:
            throw _unsupported('it\'s not transferable');
          case _Extension.pausable:
            if (value.length != 33) throw _unsupported('unknown token format');
            if (value[32] != 0) throw _unsupported('its transfers are paused');
            accountSize += 4;
          case _Extension.defaultAccountState:
            if (value.length != 1) throw _unsupported('unknown token format');
            freezesNewAccounts = value[0] == _frozenState;
          default:
            // Includes interest bearing and scaled amounts, where the amount
            // shown to the user isn't the amount transferred.
            if (!_Extension.harmless.contains(type)) {
              throw _unsupported('it uses a feature that isn\'t supported');
            }
        }
      }
    }

    return _Mint(
      tokenProgram: Pubkey.fromBase58(account.owner),
      decimals: data[44],
      accountSize: accountSize,
      freezesNewAccounts: freezesNewAccounts,
    );
  }
}

class _TokenAccount {
  const _TokenAccount({
    required this.mint,
    required this.owner,
    required this.amount,
    required this.state,
    required this.requiresMemo,
  });

  final Pubkey mint;
  final Pubkey owner;
  final BigInt amount;
  final int state;
  final bool requiresMemo;

  static const _unexpected = SolanaSendException(
    'Unexpected token account. Can\'t send safely',
    canRetry: false,
  );

  /// Returns `null` if the token account hasn't been created.
  static _TokenAccount? parse(AccountInfo? account, Pubkey tokenProgram) {
    if (account == null) return null;
    final data = _decodeData(account);
    if (account.owner == SystemProgram.programId.toBase58() && data.isEmpty) {
      return null;
    }
    final extensions = data.length >= _tokenAccountSize
        ? _readExtensions(data, 2)
        : null;
    if (account.owner != tokenProgram.toBase58() || extensions == null) {
      throw _unexpected;
    }
    return _TokenAccount(
      mint: Pubkey.fromUint8List(data.sublist(0, 32)),
      owner: Pubkey.fromUint8List(data.sublist(32, 64)),
      amount: data
          .sublist(64, 72)
          .reversed
          .fold(BigInt.zero, (sum, b) => (sum << 8) | BigInt.from(b)),
      state: data[108],
      requiresMemo: extensions[_Extension.memoTransfer]?.firstOrNull == 1,
    );
  }

  /// Checks that the account belongs to [owner] and can be used.
  void check({
    required Pubkey mint,
    required Pubkey owner,
    required String label,
  }) {
    if (this.mint != mint || this.owner != owner) throw _unexpected;
    if (state == _frozenState) {
      throw SolanaSendException('$label account for this token is frozen');
    }
    if (state != 1) throw _unexpected;
  }
}
