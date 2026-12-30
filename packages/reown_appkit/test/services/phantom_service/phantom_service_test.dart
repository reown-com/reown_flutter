import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pinenacl/x25519.dart' as pncl;
import 'package:reown_appkit/modal/services/explorer_service/i_explorer_service.dart';
import 'package:reown_appkit/modal/services/phantom_service/phantom_service.dart';
import 'package:reown_appkit/modal/services/third_party_wallet_service.dart';
import 'package:reown_appkit/reown_appkit.dart';
import 'package:reown_appkit/solana/solana_web3/programs.dart';
import 'package:reown_appkit/solana/solana_web3/solana_web3.dart' as solana;

const _chainId = 'solana:5eykt4UsFv8P8NJdTREpY1vzqKqZKvdp';

// Addresses derived from fixed bytes, not used by anyone.
final _sender = _key(1);
final _recipient = _key(2);
final _other = _key(3);
final _lighthouse = solana.Pubkey.fromBase58(
  'L2TExMFKdjpN9kozasaurPirfHy9P8sbXoAN1qA3S95',
);

solana.Pubkey _key(int byte) =>
    solana.Pubkey.fromUint8List(Uint8List(32)..fillRange(0, 32, byte));

solana.TransactionInstruction _transfer({solana.Pubkey? to, int amount = 5}) =>
    SystemProgram.transfer(
      fromPubkey: _sender,
      toPubkey: to ?? _recipient,
      lamports: BigInt.from(amount),
    );

solana.TransactionInstruction _call(solana.Pubkey program) =>
    solana.TransactionInstruction(
      keys: [solana.AccountMeta(_sender)],
      programId: program,
      data: Uint8List.fromList([1, 2, 3]),
    );

solana.Transaction _transaction(
  List<solana.TransactionInstruction> instructions, {
  solana.Pubkey? payer,
}) => solana.Transaction.v0(
  payer: payer ?? _sender,
  recentBlockhash: _key(9).toBase58(),
  instructions: instructions,
);

Uint8List _bytes(solana.Transaction transaction) => transaction
    .serialize(
      const solana.TransactionSerializableConfig(verifySignatures: false),
    )
    .asUint8List();

/// A v0 transaction whose only instruction uses the accounts [a] and [b] of a
/// lookup table. Written by hand, not to depend on the serializer.
Uint8List _withLookupTable({int a = 4, int b = 5, int fees = 0}) {
  final budget = ComputeBudgetProgram.programId.toBytes();
  // Static accounts: sender, program and, with fees, the compute budget
  final statics = fees == 0 ? 2 : 3;
  return Uint8List.fromList([
    1, ...Uint8List(64), // Signatures
    0x80, 1, 0, statics - 1, // Version and header
    statics, ..._sender.toBytes(), ..._other.toBytes(),
    if (fees > 0) ...budget,
    ..._key(9).toBytes(), // Blockhash
    1 + fees,
    for (var i = 0; i < fees; i++) ...[2, 0, 1, 9],
    1, 3, 0, statics, statics + 1, 2, 1, 2, // Program, accounts and data
    1, ..._key(8).toBytes(), 1, a, 1, b, // Table, writable and readonly
  ]);
}

final _signature = Uint8List(64)..fillRange(0, 64, 7);

class _FakeExplorer extends Fake implements IExplorerService {
  @override
  Future<ReownAppKitModalWalletInfo?> getPhantomWalletObject() async => null;

  @override
  String getWalletIcon(ReownAppKitModalWalletInfo? walletInfo) => '';
}

/// Phantom's side of the deeplinks.
class _FakePhantom {
  final _privateKey = pncl.PrivateKey.generate();
  late pncl.Box _box;

  /// Methods requested, in order.
  final List<String> methods = [];

  /// What Phantom signs instead of the transaction it got.
  solana.Transaction? replacement;

  /// Like [replacement], already encoded.
  Uint8List? replacementBytes;

  /// Whether the user rejects the requests.
  bool rejects = false;
  bool answersWithoutTransaction = false;

  String _encode(Iterable<int> bytes) =>
      base58.encode(Uint8List.fromList(bytes.toList()));

  Map<String, String> connect(String dappPublicKey) {
    _box = pncl.Box(
      myPrivateKey: _privateKey,
      theirPublicKey: pncl.PublicKey(base58.decode(dappPublicKey)),
    );
    return {
      'phantom_encryption_public_key': _encode(_privateKey.publicKey),
      ..._encrypt({'public_key': _sender.toBase58(), 'session': 'session'}),
    };
  }

  Map<String, String> _encrypt(Map<String, dynamic> data) {
    final nonce = Uint8List(24);
    final encrypted = _box.encrypt(
      Uint8List.fromList(utf8.encode(jsonEncode(data))),
      nonce: nonce,
    );
    return {
      'nonce': base58.encode(nonce),
      'data': _encode(encrypted.cipherText),
    };
  }

  /// The parameters Phantom adds to the redirect link.
  Map<String, String> answer(Uri uri) {
    final method = uri.pathSegments.last;
    methods.add(method);
    if (method == 'signAndSendTransaction') {
      return {
        'errorCode': '-32601',
        'errorMessage': 'This method is not supported',
      };
    }
    if (rejects) {
      return {'errorCode': '4001', 'errorMessage': 'User rejected'};
    }
    if (answersWithoutTransaction) return _encrypt({});

    final payload = jsonDecode(
      utf8.decode(
        _box.decrypt(
          pncl.ByteList(base58.decode(uri.queryParameters['payload']!)),
          nonce: base58.decode(uri.queryParameters['nonce']!),
        ),
      ),
    );
    final replacement = this.replacement;
    final signed = Uint8List.fromList(
      replacementBytes ??
          (replacement != null
              ? _bytes(replacement)
              : base58.decode(payload['transaction'] as String)),
    )..setAll(1, _signature);
    return _encrypt({'transaction': base58.encode(signed)});
  }
}

/// A Solana RPC node that accepts transactions and confirms them.
class _FakeRpc {
  final List<String> requests = [];

  /// Whether the last status was searched in the whole history.
  bool searchedHistory = false;

  /// Transactions received, in base64.
  final List<String> sent = [];

  /// Answers of `sendTransaction`, in order. Then it accepts everything.
  final List<Object> sendErrors = [];

  /// Answers of `getSignatureStatuses`, in order. Then it repeats the last.
  List<Object?> statuses = [_status('confirmed')];

  static Map<String, dynamic> _status(String status, {Object? err}) => {
    'slot': 1,
    'confirmations': status == 'finalized' ? null : 1,
    'err': err,
    'status': err == null ? {'Ok': null} : {'Err': err},
    'confirmationStatus': status,
  };

  late final http.Client client = MockClient((request) async {
    final body = jsonDecode(request.body) as Map<String, dynamic>;
    final method = body['method'] as String;
    requests.add(method);
    Object? result;
    switch (method) {
      case 'sendTransaction':
        sent.add(body['params'][0] as String);
        if (sendErrors.isNotEmpty) {
          final error = sendErrors.removeAt(0);
          if (error is Future) await error;
          if (error is! Map) throw error;
          return _response({'id': body['id'], 'error': error});
        }
        result = base58.encode(_signature);
      case 'getSignatureStatuses':
        expectSync(body['params'][0], [base58.encode(_signature)]);
        searchedHistory = body['params'][1]['searchTransactionHistory'];
        final status = statuses.length > 1
            ? statuses.removeAt(0)
            : statuses.first;
        if (status is Exception) throw status;
        result = {
          'context': {'slot': 1, 'apiVersion': '4.5.2'},
          'value': [status],
        };
      default:
        throw UnimplementedError(method);
    }
    return _response({'id': body['id'], 'result': result});
  });

  http.Response _response(Map<String, dynamic> body) =>
      http.Response(jsonEncode({'jsonrpc': '2.0', ...body}), 200);
}

void main() {
  late _FakePhantom phantom;
  late _FakeRpc rpc;
  late PhantomService service;

  setUp(() {
    phantom = _FakePhantom();
    rpc = _FakeRpc();
    GetIt.I.registerSingleton<IExplorerService>(_FakeExplorer());
  });

  tearDown(() => GetIt.I.reset());

  String callback(Uri uri, Map<String, String> params) {
    final redirect = Uri.parse(uri.queryParameters['redirect_link']!);
    return redirect
        .replace(queryParameters: {...redirect.queryParameters, ...params})
        .toString();
  }

  void testService(
    String description,
    Future<void> Function(WidgetTester tester) body,
  ) => testWidgets(description, (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/url_launcher'),
      (call) async {
        final uri = Uri.parse(call.arguments['url'] as String);
        final params = uri.path.endsWith('/connect')
            ? phantom.connect(
                uri.queryParameters['dapp_encryption_public_key']!,
              )
            : phantom.answer(uri);
        // Phantom opens the app again after the link was opened
        Timer.run(
          () => service.completePhantomRequest(url: callback(uri, params)),
        );
        return true;
      },
    );
    await http.runWithClient(() async {
      service = PhantomService(
        metadata: const PairingMetadata(
          name: 'dApp',
          description: '',
          url: 'https://dapp.test',
          icons: [],
          redirect: Redirect(native: 'dapp://'),
        ),
        core: ReownCore(
          projectId: 'abcdef01234567890abcdef012345678',
          memoryStore: true,
          logLevel: LogLevel.nothing,
        ),
      );
      await service.init();
      await service.connect(chainId: _chainId);
      await tester.pump(const Duration(milliseconds: 10));
      await body(tester);
    }, () => rpc.client);
  });

  /// The result of the request, or its error, after [wait].
  Future<Object?> request(
    WidgetTester tester, {
    Uint8List? transaction,
    String method = 'solana_signAndSendTransaction',
    String chainId = _chainId,
    Duration wait = const Duration(seconds: 10),
  }) async {
    Object? result = 'pending';
    unawaited(
      service
          .request(
            chainId: chainId,
            request: SessionRequestParams(
              method: method,
              params: {
                'transaction': base64.encode(
                  transaction ?? _bytes(_transaction([_transfer()])),
                ),
              },
            ),
          )
          .then<void>((r) => result = r, onError: (Object e) => result = e),
    );
    final steps = wait.inMilliseconds ~/ 500;
    for (var i = 0; i < steps; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    return result;
  }

  final succeeds = {'signature': base58.encode(_signature)};
  Matcher failsWith(String text) => isA<ThirdPartyWalletException>().having(
    (e) => e.message,
    'message',
    contains(text),
  );

  testService('asks Phantom to sign, then sends it once', (tester) async {
    expect(await request(tester), succeeds);

    expect(phantom.methods, ['signTransaction']);
    final expected = _transaction([_transfer()])..signatures[0] = _signature;
    expect(rpc.sent, [base64.encode(_bytes(expected))]);
  });

  testService('still only signs with solana_signTransaction', (tester) async {
    final result = await request(tester, method: 'solana_signTransaction');

    expect(result, contains('transaction'));
    expect(rpc.requests, isEmpty);
  });

  testService('returns the rejection of the user', (tester) async {
    phantom.rejects = true;

    expect(await request(tester), {
      'errorCode': '4001',
      'errorMessage': 'User rejected',
    });
    expect(rpc.requests, isEmpty);
  });

  testService('fails if Phantom answers without a transaction', (tester) async {
    phantom.answersWithoutTransaction = true;

    expect(await request(tester), failsWith('didn\'t return'));
    expect(rpc.requests, isEmpty);
  });

  testService('doesn\'t ask to sign for an unknown network', (tester) async {
    final result = await request(tester, chainId: 'solana:unknown');

    expect(result, isA<ThirdPartyWalletException>());
    expect(phantom.methods, isEmpty);
  });

  testService('doesn\'t ask to sign what it can\'t read', (tester) async {
    final result = await request(tester, transaction: Uint8List(3));

    expect(result, failsWith('Invalid transaction'));
    expect(phantom.methods, isEmpty);
  });

  testService('fails if it can\'t read what Phantom signed', (tester) async {
    phantom.replacementBytes = Uint8List(65)..[0] = 1;

    expect(await request(tester), failsWith('different transaction'));
    expect(rpc.requests, isEmpty);
  });

  testService('sends a legacy transaction', (tester) async {
    final legacy = solana.Transaction.legacy(
      payer: _sender,
      recentBlockhash: _key(9).toBase58(),
      instructions: [_transfer()],
    );

    expect(await request(tester, transaction: _bytes(legacy)), succeeds);
  });

  testService('sends a transaction with a lookup table', (tester) async {
    final signed = _withLookupTable()..setAll(1, _signature);

    expect(await request(tester, transaction: _withLookupTable()), succeeds);
    expect(rpc.sent, [base64.encode(signed)]);
  });

  testService('accepts fees with a lookup table', (tester) async {
    phantom.replacementBytes = _withLookupTable(fees: 2);

    expect(await request(tester, transaction: _withLookupTable()), succeeds);
  });

  testService('refuses other accounts of the lookup table', (tester) async {
    phantom.replacementBytes = _withLookupTable(b: 6);

    expect(
      await request(tester, transaction: _withLookupTable()),
      failsWith('different transaction'),
    );
    expect(rpc.requests, isEmpty);
  });

  group('the signed transaction', () {
    testService('can have fee and safety instructions', (tester) async {
      phantom.replacement = _transaction([
        _call(ComputeBudgetProgram.programId),
        _call(ComputeBudgetProgram.programId),
        _transfer(),
        _call(_lighthouse),
      ]);

      expect(await request(tester), succeeds);
      final sent = phantom.replacement!..signatures[0] = _signature;
      expect(rpc.sent, [base64.encode(_bytes(sent))]);
    });

    final changes = {
      'another recipient': _transaction([_transfer(to: _other)]),
      'another amount': _transaction([_transfer(amount: 6)]),
      'an extra transfer': _transaction([_transfer(), _transfer(to: _other)]),
      'a call to another program': _transaction([_transfer(), _call(_other)]),
      'a missing instruction': _transaction([_call(_lighthouse)]),
      'another payer': _transaction([_transfer()], payer: _other),
    };
    for (final MapEntry(key: name, value: changed) in changes.entries) {
      testService('is not sent with $name', (tester) async {
        phantom.replacement = changed;

        expect(await request(tester), failsWith('different transaction'));
        expect(rpc.requests, isEmpty);
      });
    }
  });

  group('sending', () {
    testService('waits for the confirmation', (tester) async {
      rpc.statuses = [
        null,
        Exception('No network'),
        _FakeRpc._status('processed'),
        _FakeRpc._status('finalized'),
      ];
      final result = await request(tester, wait: const Duration(seconds: 3));
      expect(result, 'pending');
      expect(rpc.statuses, isNot(hasLength(1)));

      await tester.pump(const Duration(seconds: 10));
      rpc
        ..statuses = [null, _FakeRpc._status('processed')]
        ..statuses.add(_FakeRpc._status('finalized'))
        ..sent.clear();
      expect(await request(tester), succeeds);
      expect(rpc.sent, hasLength(1));
    });

    testService('fails if the transaction failed on chain', (tester) async {
      rpc.statuses = [
        _FakeRpc._status(
          'confirmed',
          err: {
            'InstructionError': [0, 'InvalidArgument'],
          },
        ),
      ];

      expect(await request(tester), failsWith('failed'));
      expect(rpc.sent, hasLength(1));
    });

    testService('fails at once if the network rejects it', (tester) async {
      rpc.statuses = [null];
      rpc.sendErrors.add({'code': -32002, 'message': 'Simulation failed'});

      expect(await request(tester), failsWith('Simulation failed'));
      expect(rpc.sent, hasLength(1));
    });

    testService('tries again with the same transaction', (tester) async {
      rpc.statuses = [null, null, _FakeRpc._status('confirmed')];
      rpc.sendErrors.addAll([
        http.ClientException('Connection closed'),
        {'code': -32005, 'message': 'Node is unhealthy'},
      ]);

      expect(await request(tester), succeeds);
      expect(rpc.sent, hasLength(3));
      expect(rpc.sent.toSet(), hasLength(1));
      expect(phantom.methods, ['signTransaction']);
    });

    testService('finds a transaction whose answer was lost', (tester) async {
      rpc.statuses = [null, _FakeRpc._status('confirmed')];
      rpc.sendErrors.addAll([
        http.ClientException('Connection closed'),
        {'code': -32002, 'message': 'Blockhash not found'},
      ]);

      expect(await request(tester), succeeds);
    });

    testService('accepts one that was already processed', (tester) async {
      rpc.sendErrors.add({
        'code': -32002,
        'message':
            'Transaction simulation failed: '
            'This transaction has already been processed',
      });

      expect(await request(tester), succeeds);
    });

    testService('finds it after an unclear error', (tester) async {
      rpc.statuses = [null, _FakeRpc._status('confirmed')];
      rpc.sendErrors.addAll([
        {'code': -32603, 'message': 'upstream timeout'},
        {'code': -32002, 'message': 'Blockhash not found'},
      ]);

      expect(await request(tester), succeeds);
    });

    testService('doesn\'t say it wasn\'t sent if unclear', (tester) async {
      rpc.statuses = [null];
      rpc.sendErrors.addAll(
        List.filled(100, {'code': -32603, 'message': 'upstream timeout'}),
      );

      final result = await request(tester, wait: const Duration(minutes: 3));
      expect(result, failsWith('Check your wallet'));
    });

    testService('says it wasn\'t sent if nodes never took it', (tester) async {
      rpc.statuses = [null];
      rpc.sendErrors.addAll(
        List.filled(100, {'code': 429, 'message': 'Too many requests'}),
      );

      final result = await request(tester, wait: const Duration(minutes: 3));
      expect(result, failsWith('It wasn\'t sent'));
    });

    testService('retries when a node is behind', (tester) async {
      rpc.statuses = [null, _FakeRpc._status('confirmed')];
      rpc.sendErrors.add({'code': -32002, 'message': 'Blockhash not found'});

      expect(await request(tester), succeeds);
      expect(rpc.sent, hasLength(2));
    });

    testService('fails soon if it expired before sending', (tester) async {
      rpc.statuses = [null];
      rpc.sendErrors.addAll(
        List.filled(100, {'code': -32002, 'message': 'Blockhash not found'}),
      );

      expect(await request(tester), failsWith('expired'));
    });

    testService('ignores an error that isn\'t confirmed', (tester) async {
      final err = {
        'InstructionError': [0, 'InvalidArgument'],
      };
      rpc.statuses = [
        _FakeRpc._status('processed', err: err),
        _FakeRpc._status('confirmed'),
      ];

      expect(await request(tester), succeeds);
    });

    testService('reads errors that are a text', (tester) async {
      rpc.statuses = [_FakeRpc._status('confirmed', err: 'AccountNotFound')];

      expect(await request(tester), failsWith('failed'));
    });

    testService('doesn\'t wait forever for an answer', (tester) async {
      rpc.statuses = [null, _FakeRpc._status('confirmed')];
      rpc.sendErrors.add(Completer<void>().future);

      final result = await request(tester, wait: const Duration(seconds: 20));
      expect(result, succeeds);
      expect(rpc.sent, hasLength(2));
    });

    testService('checks again if offline when time is up', (tester) async {
      rpc.statuses = [null];
      final result = request(tester, wait: const Duration(seconds: 100));
      Timer(const Duration(seconds: 87), () {
        rpc.statuses = [
          for (var i = 0; i < 3; i++) Exception('No network'),
          _FakeRpc._status('finalized'),
        ];
      });

      expect(await result, succeeds);
      expect(rpc.searchedHistory, isTrue);
    });

    testService('says to check when it can\'t be confirmed', (tester) async {
      rpc.statuses = [null];

      final result = await request(tester, wait: const Duration(minutes: 3));
      expect(result, failsWith('Check your wallet'));
      expect((result as ThirdPartyWalletException).error, succeeds);
      expect(rpc.sent, hasLength(1));
    });
  });
}
