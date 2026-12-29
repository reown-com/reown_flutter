import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:reown_appkit/reown_appkit.dart' show base58;
import 'package:reown_appkit/solana/solana_web3/solana_web3.dart'
    show Transaction;

const solanaChainId = 'solana:5eykt4UsFv8P8NJdTREpY1vzqKqZKvdp';
const systemProgram = '11111111111111111111111111111111';
const tokenProgram = 'TokenkegQfeZyiNwAJbNbGKPFXCWuBvf9Ss623VQ5DA';
const token2022Program = 'TokenzQdBNbLqP5VEhdkAS6EPFLC1PHnBqCXEpPxuEb';
const associatedTokenProgram = 'ATokenGPvbdGVxr1b2hvZbsiqW5xWH25efTNsLJA8knL';

const usdcMint = 'EPjFWdd5AufqSSqeM2qN1xzybapC8G4wEGGkZwyTDt1v';
const token2022Mint = '2b1kV6DkPAnxd5ixfnxCpjxmKwqjjaYmCZfHsFu24GXo';

// Addresses derived from hashes, not used by anyone. The associated token
// accounts were computed with an independent implementation.
const sender = '7yvwzjW1aHxK2khDZEBgr9ZfWsYScdXPR96JFejQAQac';
const senderUsdc = '8TGM8DCLCr3wb4QHTisQL37tjueL2N5XTsSXHUftqJqC';
const senderToken2022 = 'Hoi12J6Kf9K5WAGAfLiZVUM57UADbdcCAsGHTrLqmftA';
const recipient = 'Eg4ssDZmFvYZLWQrY1GDjz6wMFXg4m3D8VqGfEWNZpuB';
const recipientUsdc = 'Es6ovweR443w5NAEVdzzSpuUBwusoy31wxPPahsKZQHC';
const recipientToken2022 = 'DSRJeUcWRQd3WA6BS2RWJ3SN6b1V7gzV3vY9mr4dfBKs';
const offCurveRecipient = 'AuVjXkm6q3YHGMLpWfMgrmpVEuYNPcgAvh6vKMZauNtd';
const offCurveRecipientUsdc = 'BksThxYBH84A6SxmwPKyZobwoZrJSxUuEHsn7zR9zUjy';

const fakeFee = 5000;

class FakeAccount {
  FakeAccount({
    required this.owner,
    required this.data,
    this.lamports = 2039280,
    this.executable = false,
  });

  /// An account of a wallet.
  FakeAccount.wallet({this.lamports = 1000000000})
    : owner = systemProgram,
      data = Uint8List(0),
      executable = false;

  final String owner;
  final Uint8List data;
  final int lamports;
  final bool executable;
}

Uint8List _u64(int value) =>
    Uint8List(8)..buffer.asByteData().setUint64(0, value, Endian.little);

/// Encodes extensions the way Token-2022 does.
Uint8List _withExtensions(
  Uint8List base,
  int accountType,
  Map<int, List<int>> extensions,
) {
  if (extensions.isEmpty) return base;
  final bytes = BytesBuilder()
    ..add(base)
    ..add(Uint8List(165 - base.length))
    ..addByte(accountType);
  extensions.forEach((type, value) {
    bytes
      ..add([type & 0xff, type >> 8, value.length & 0xff, value.length >> 8])
      ..add(value);
  });
  return bytes.toBytes();
}

FakeAccount fakeMint({
  int decimals = 6,
  String program = tokenProgram,
  Map<int, List<int>> extensions = const {},
}) {
  final data = Uint8List(82);
  data[44] = decimals;
  data[45] = 1;
  return FakeAccount(
    owner: program,
    data: _withExtensions(data, 1, extensions),
  );
}

FakeAccount fakeTokenAccount({
  required String mint,
  required String owner,
  int amount = 0,
  int state = 1,
  String program = tokenProgram,
  Map<int, List<int>> extensions = const {},
}) {
  final data = Uint8List(165)
    ..setAll(0, base58.decode(mint))
    ..setAll(32, base58.decode(owner))
    ..setAll(64, _u64(amount));
  data[108] = state;
  return FakeAccount(
    owner: program,
    data: _withExtensions(data, 2, extensions),
  );
}

/// A Solana RPC node that only knows the accounts of [accounts].
class FakeSolanaRpc {
  FakeSolanaRpc(this.accounts);

  /// A sender with 1 SOL and 100 USDC, and a recipient with a USDC account.
  factory FakeSolanaRpc.usdc({bool recipientHasAccount = true}) =>
      FakeSolanaRpc({
        sender: FakeAccount.wallet(),
        recipient: FakeAccount.wallet(),
        usdcMint: fakeMint(),
        senderUsdc: fakeTokenAccount(
          mint: usdcMint,
          owner: sender,
          amount: 100000000,
        ),
        if (recipientHasAccount)
          recipientUsdc: fakeTokenAccount(mint: usdcMint, owner: recipient),
      });

  final Map<String, FakeAccount> accounts;

  /// Methods that answer with an error.
  final Set<String> failingMethods = {};

  /// Called before answering each request.
  Future<void> Function(String method)? onRequest;

  /// Methods requested, in order.
  final List<String> requests = [];

  /// Transactions simulated, in order.
  final List<Transaction> simulated = [];

  dynamic simulationError;

  /// Whether SOL transfers are simulated with the balances of [accounts].
  bool checksBalances = false;
  int unitsConsumed = 150;
  int _blockhashes = 0;

  String get lastBlockhash => _blockhash(_blockhashes);

  static String _blockhash(int n) =>
      base58.encode(Uint8List(32)..fillRange(0, 32, n));

  static int rentFor(int size) => (size + 128) * 6960;

  late final http.Client client = MockClient((request) async {
    final body = jsonDecode(request.body) as Map<String, dynamic>;
    final method = body['method'] as String;
    requests.add(method);
    await onRequest?.call(method);
    final failed = failingMethods.contains(method);
    final response = {
      'jsonrpc': '2.0',
      'id': body['id'],
      if (failed)
        'error': {'code': -32005, 'message': 'Node is unhealthy'}
      else
        'result': _result(method, (body['params'] as List?) ?? const []),
    };
    // Rent exempt accounts are sent with the max u64 as rent epoch, which
    // can't be encoded from an int.
    return http.Response(
      jsonEncode(response).replaceAll('"MAX_U64"', '18446744073709551615'),
      200,
    );
  });

  dynamic _withContext(dynamic value) => {
    'context': {'slot': 1, 'apiVersion': '2.0.0'},
    'value': value,
  };

  dynamic _account(String pubkey) {
    final account = accounts[pubkey];
    if (account == null) return null;
    return {
      'data': [base64.encode(account.data), 'base64'],
      'executable': account.executable,
      'lamports': account.lamports,
      'owner': account.owner,
      'rentEpoch': 'MAX_U64',
      'space': account.data.length,
    };
  }

  dynamic _result(String method, List params) => switch (method) {
    'getLatestBlockhash' => _withContext({
      'blockhash': _blockhash(++_blockhashes),
      'lastValidBlockHeight': 1000,
    }),
    'getMultipleAccounts' => _withContext(
      (params[0] as List).cast<String>().map(_account).toList(),
    ),
    'getAccountInfo' => _withContext(_account(params[0])),
    'getMinimumBalanceForRentExemption' => rentFor(params[0]),
    'getFeeForMessage' => _withContext(fakeFee),
    'simulateTransaction' => _simulate(params[0]),
    _ => throw UnimplementedError(method),
  };

  /// The error of a SOL transfer: the network rejects accounts left with some
  /// SOL but less than the rent exempt minimum.
  dynamic _balanceError(Transaction transaction) {
    final amount = readU64(decodeInstructions(transaction).single.data, 4);
    final [from, to, ...] = transaction.message.accountKeys
        .map((key) => BigInt.from(accounts[key.toBase58()]?.lamports ?? 0))
        .toList();
    final left = from - BigInt.from(fakeFee) - amount;
    final minimum = BigInt.from(rentFor(0));
    if (left.isNegative) {
      return {
        'InstructionError': [
          0,
          {'Custom': 1},
        ],
      };
    }
    for (final (index, balance) in [left, to + amount].indexed) {
      if (balance > BigInt.zero && balance < minimum) {
        return {
          'InsufficientFundsForRent': {'account_index': index},
        };
      }
    }
    return null;
  }

  dynamic _simulate(String encoded) {
    final transaction = Transaction.fromBase64(encoded);
    simulated.add(transaction);
    return _withContext({
      'err':
          simulationError ??
          (checksBalances ? _balanceError(transaction) : null),
      'logs': <String>[],
      'accounts': null,
      'unitsConsumed': unitsConsumed,
    });
  }
}

/// An instruction of a decoded transaction.
class DecodedInstruction {
  DecodedInstruction(this.program, this.accounts, this.data);

  final String program;

  /// Accounts in order. `w` and `s` mark writable and signer accounts.
  final List<String> accounts;
  final Uint8List data;
}

/// Decodes the instructions of [transaction] from its message.
List<DecodedInstruction> decodeInstructions(Transaction transaction) {
  final message = transaction.message;
  String describe(int index) {
    final flags = [
      if (message.isAccountWritable(index)) 'w',
      if (message.isAccountSigner(index)) 's',
    ].join();
    return '${message.accountKeys[index]}${flags.isEmpty ? '' : ' $flags'}';
  }

  return [
    for (final instruction in message.instructions)
      DecodedInstruction(
        message.accountKeys[instruction.programIdIndex].toBase58(),
        instruction.accounts.map(describe).toList(),
        base58.decode(instruction.data),
      ),
  ];
}

BigInt readU64(List<int> data, int offset) => data
    .sublist(offset, offset + 8)
    .reversed
    .fold(BigInt.zero, (sum, b) => (sum << 8) | BigInt.from(b));
