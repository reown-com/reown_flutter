import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:http/http.dart' as http;
import 'package:logger/logger.dart';
import 'package:reown_appkit/modal/constants/key_constants.dart';
import 'package:reown_appkit/modal/models/send_data.dart';
import 'package:reown_appkit/modal/pages/preview_send/preview_send_page.dart';
import 'package:reown_appkit/modal/pages/send_page.dart';
import 'package:reown_appkit/modal/services/analytics_service/i_analytics_service.dart';
import 'package:reown_appkit/modal/services/blockchain_service/i_blockchain_service.dart';
import 'package:reown_appkit/modal/services/blockchain_service/models/blockchain_identity.dart';
import 'package:reown_appkit/modal/services/blockchain_service/models/gas_price.dart';
import 'package:reown_appkit/modal/services/blockchain_service/models/token_balance.dart';
import 'package:reown_appkit/modal/services/explorer_service/i_explorer_service.dart';
import 'package:reown_appkit/modal/services/toast_service/i_toast_service.dart';
import 'package:reown_appkit/modal/services/toast_service/models/toast_message.dart';
import 'package:reown_appkit/modal/widgets/buttons/network_button.dart';
import 'package:reown_appkit/modal/widgets/modal_provider.dart';
import 'package:reown_appkit/modal/widgets/navigation/navbar_action_button.dart';
import 'package:reown_appkit/modal/widgets/widget_stack/i_widget_stack.dart';
import 'package:reown_appkit/reown_appkit.dart' hide Transaction;
import 'package:reown_appkit/solana/solana_web3/solana_web3.dart'
    show Transaction;
import 'package:reown_core/events/models/basic_event.dart';

import 'fake_solana_rpc.dart';

const _evmChainId = 'eip155:1';
const _evmSender = '0x1111111111111111111111111111111111111111';
const _evmRecipient = '0x2222222222222222222222222222222222222222';

class _FakeCore extends Fake implements IReownCore {
  @override
  final Logger logger = Logger(level: Level.off);
}

class _FakeAppKit extends Fake implements IReownAppKit {
  @override
  final IReownCore core = _FakeCore();
}

final _session = ReownAppKitModalSession(
  sessionData: SessionData(
    topic: 'topic',
    pairingTopic: 'pairingTopic',
    relay: Relay('irn'),
    expiry: 0,
    acknowledged: true,
    controller: '',
    namespaces: const {
      'solana': Namespace(
        accounts: ['$solanaChainId:$sender'],
        methods: [],
        events: [],
      ),
      'eip155': Namespace(
        accounts: ['$_evmChainId:$_evmSender'],
        methods: [],
        events: [],
      ),
    },
    self: const ConnectionMetadata(publicKey: '', metadata: _metadata),
    peer: const ConnectionMetadata(publicKey: '', metadata: _metadata),
  ),
);

const _metadata = PairingMetadata(
  name: '',
  description: '',
  url: '',
  icons: [],
);

class _FakeModal extends IReownAppKitModal {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');

  _FakeModal(this.selectedChain);

  @override
  final ReownAppKitModalNetworkInfo selectedChain;

  @override
  final IReownAppKit appKit = _FakeAppKit();

  @override
  final ReownAppKitModalSession session = _session;

  @override
  // ignore: must_call_super
  Future<void> dispose() async {}

  @override
  ReownAppKitModalStatus get status => ReownAppKitModalStatus.initialized;

  @override
  BlockchainIdentity? get blockchainIdentity => null;

  /// Requests received by the wallet, answered with [answer].
  final List<SessionRequestParams> requests = [];
  Completer<dynamic> answer = Completer();

  @override
  Future<dynamic> request({
    required String? topic,
    required String chainId,
    required SessionRequestParams request,
    String? switchToChainId,
  }) {
    requests.add(request);
    return answer.future;
  }
}

class _FakeToasts extends Fake implements IToastService {
  final List<ToastMessage> shown = [];

  Iterable<String> texts(ToastType type) =>
      shown.where((toast) => toast.type == type).map((toast) => toast.text);

  @override
  void show(ToastMessage message) => shown.add(message);
}

class _FakeAnalytics extends Fake implements IAnalyticsService {
  final List<String> events = [];

  @override
  Future<void> sendEvent(BasicCoreEvent event) async => events.add(event.event);
}

class _FakeExplorer extends Fake implements IExplorerService {
  @override
  String get projectId => '';

  @override
  String getChainIcon(ReownAppKitModalNetworkInfo? chainInfo) => '';
}

class _FakeWidgetStack extends Fake
    with ChangeNotifier
    implements IWidgetStack {
  final List<Key> poppedUntil = [];
  final List<Widget> pushed = [];

  @override
  final ValueNotifier<bool> onRenderScreen = ValueNotifier(true);

  @override
  bool canPop() => true;

  @override
  bool containsKey(Key key) => key == KeyConstants.walletFeaturesPage;

  int pops = 0;

  @override
  void pop() => pops++;

  @override
  void popUntil(Key key) => poppedUntil.add(key);

  @override
  void push(
    Widget widget, {
    bool renderScreen = false,
    bool replace = false,
    BasicCoreEvent? event,
  }) => pushed.add(widget);
}

class _FakeBlockchain extends Fake implements IBlockChainService {
  int estimates = 0;

  /// The last transaction estimated.
  Map<String, dynamic>? estimated;
  BigInt gas = BigInt.from(21000);
  Completer<void>? estimateBlocker;

  @override
  List<TokenBalance>? tokensList;

  @override
  TokenBalance? selectedSendToken;

  @override
  Future<GasPrice> gasPrice({required String caip2Chain}) async =>
      GasPrice(standard: BigInt.from(1000000000));

  @override
  Future<BigInt> estimateGas({
    required Map<String, dynamic> transaction,
    required String caip2Chain,
  }) async {
    estimates++;
    estimated = transaction;
    await estimateBlocker?.future;
    return gas;
  }
}

TokenBalance _token(
  String symbol, {
  String? address,
  String chainId = solanaChainId,
  String decimals = '6',
  String numeric = '100',
  double price = 1,
}) => TokenBalance(
  name: symbol,
  symbol: symbol,
  chainId: chainId,
  address: address,
  value: 100,
  price: price,
  quantity: Quantity(decimals: decimals, numeric: numeric),
  iconUrl: '',
);

const _missingAddress = 'This token can\'t be sent: its address is missing';

final _sol = _token('SOL', decimals: '9', numeric: '1.5', price: 200);
final _usdc = _token('USDC', address: '$solanaChainId:$usdcMint');

void main() {
  late _FakeModal modal;
  late _FakeToasts toasts;
  late _FakeAnalytics analytics;
  late _FakeWidgetStack stack;
  late _FakeBlockchain blockchain;

  setUp(() {
    toasts = _FakeToasts();
    analytics = _FakeAnalytics();
    stack = _FakeWidgetStack();
    blockchain = _FakeBlockchain();
    GetIt.I
      ..registerSingleton<IToastService>(toasts)
      ..registerSingleton<IAnalyticsService>(analytics)
      ..registerSingleton<IExplorerService>(_FakeExplorer())
      ..registerSingleton<IWidgetStack>(stack)
      ..registerSingleton<IBlockChainService>(blockchain);
  });

  tearDown(() => GetIt.I.reset());

  Future<void> pumpPage(WidgetTester tester, Widget page, String chainId) {
    modal = _FakeModal(
      ReownAppKitModalNetworkInfo(
        name: 'Network',
        chainId: chainId,
        currency: 'COIN',
        rpcUrl: 'https://rpc.test',
        explorerUrl: 'https://explorer.test',
        extraRpcUrls: const ['https://rpc.test'],
      ),
    );
    return tester.pumpWidget(
      MaterialApp(
        home: ReownAppKitModalTheme(
          child: ModalProvider(
            instance: modal,
            child: Scaffold(body: SingleChildScrollView(child: page)),
          ),
        ),
      ),
    );
  }

  // Doesn't use pumpAndSettle, which could run the periodic estimation.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
  }

  PrimaryButton sendButton(WidgetTester tester) =>
      tester.widget<PrimaryButton>(find.byType(PrimaryButton));

  bool canSend(WidgetTester tester) => sendButton(tester).onTap != null;

  /// Leaves the page, so that its timer is cancelled.
  Future<void> close(WidgetTester tester) =>
      tester.pumpWidget(const SizedBox());

  group('Solana', () {
    void testPage(
      String description,
      FakeSolanaRpc Function() createRpc,
      Future<void> Function(WidgetTester tester, FakeSolanaRpc rpc) body,
    ) => testWidgets(description, (tester) async {
      final rpc = createRpc();
      await http.runWithClient(() async {
        await body(tester, rpc);
        await close(tester);
      }, () => rpc.client);
    });

    Future<void> review(
      WidgetTester tester, {
      required TokenBalance token,
      required String amount,
      TokenBalance? networkToken,
    }) async {
      await pumpPage(
        tester,
        PreviewSendPage(
          sendData: SendData(amount: amount, address: recipient),
          sendTokenData: token,
          networkTokenData: networkToken ?? _sol,
        ),
        solanaChainId,
      );
      await settle(tester);
    }

    Future<void> tapSend(WidgetTester tester) async {
      await tester.tap(find.byType(PrimaryButton));
      await settle(tester);
    }

    List<DecodedInstruction> requested([int index = 0]) {
      final params = modal.requests[index].params as Map<String, dynamic>;
      return decodeInstructions(
        Transaction.fromBase64(params['transaction'] as String),
      );
    }

    void expectTransferChecked(
      DecodedInstruction instruction, {
      required int amount,
      List<String> accounts = const [
        '$senderUsdc w',
        usdcMint,
        '$recipientUsdc w',
        '$sender ws',
      ],
      String program = tokenProgram,
    }) {
      expect(instruction.program, program);
      expect(instruction.accounts, accounts);
      expect(instruction.data[0], 12);
      expect(readU64(instruction.data, 1), BigInt.from(amount));
      expect(instruction.data[9], 6);
    }

    testPage('sends 5 USDC as a token transfer', FakeSolanaRpc.usdc, (
      tester,
      rpc,
    ) async {
      await review(tester, token: _usdc, amount: '5');
      await tapSend(tester);
      expectTransferChecked(requested().single, amount: 5000000);
      final params = modal.requests.single.params as Map<String, dynamic>;
      expect(modal.requests.single.method, 'solana_signAndSendTransaction');
      expect(params['pubkey'], sender);
      expect(params['feePayer'], sender);
      // The blockhash is requested when the user taps Send
      expect(params['recentBlockhash'], rpc.lastBlockhash);
      expect(rpc.requests.last, 'getLatestBlockhash');
    });

    testPage('sends 0.01 USDC as 10,000 base units', FakeSolanaRpc.usdc, (
      tester,
      rpc,
    ) async {
      await review(tester, token: _usdc, amount: '0.01');
      await tapSend(tester);
      expectTransferChecked(requested().single, amount: 10000);
      expect(find.text('0.01 USDC '), findsOneWidget);
    });

    testPage(
      'creates the token account of the recipient',
      () => FakeSolanaRpc.usdc(recipientHasAccount: false),
      (tester, rpc) async {
        await review(tester, token: _usdc, amount: '5');
        await tapSend(tester);
        final instructions = requested();
        expect(instructions, hasLength(2));
        expect(instructions[0].program, associatedTokenProgram);
        expect(instructions[0].data, [1]);
        expectTransferChecked(instructions[1], amount: 5000000);
      },
    );

    testPage('sends the full token balance with max', FakeSolanaRpc.usdc, (
      tester,
      rpc,
    ) async {
      final balance = 1999999;
      rpc.accounts[senderUsdc] = fakeTokenAccount(
        mint: usdcMint,
        owner: sender,
        amount: balance,
      );
      await review(
        tester,
        token: _token(
          'USDC',
          address: '$solanaChainId:$usdcMint',
          numeric: '1.999999',
        ),
        amount: '1.999999',
      );
      await tapSend(tester);
      expectTransferChecked(requested().single, amount: balance);
      expect(find.text('1.999999 USDC '), findsOneWidget);
    });

    testPage(
      'sends Token-2022 tokens with their program',
      () => FakeSolanaRpc({
        sender: FakeAccount.wallet(),
        token2022Mint: fakeMint(program: token2022Program),
        senderToken2022: fakeTokenAccount(
          mint: token2022Mint,
          owner: sender,
          amount: 100000000,
          program: token2022Program,
        ),
        recipientToken2022: fakeTokenAccount(
          mint: token2022Mint,
          owner: recipient,
          program: token2022Program,
        ),
      }),
      (tester, rpc) async {
        await review(
          tester,
          token: _token('TKN', address: '$solanaChainId:$token2022Mint'),
          amount: '5',
        );
        await tapSend(tester);
        expectTransferChecked(
          requested().single,
          amount: 5000000,
          program: token2022Program,
          accounts: [
            '$senderToken2022 w',
            token2022Mint,
            '$recipientToken2022 w',
            '$sender ws',
          ],
        );
      },
    );

    for (final address in [
      null,
      '$solanaChainId:So11111111111111111111111111111111111111111',
    ]) {
      testPage(
        'sends SOL as a system transfer, address: $address',
        () => FakeSolanaRpc({}),
        (tester, rpc) async {
          final sol = _token(
            'SOL',
            address: address,
            decimals: '9',
            numeric: '1.5',
          );
          await review(tester, token: sol, amount: '0.01', networkToken: sol);
          await tapSend(tester);

          final instruction = requested().single;
          expect(instruction.program, systemProgram);
          expect(instruction.accounts, ['$sender ws', '$recipient w']);
          expect(instruction.data.sublist(0, 4), [2, 0, 0, 0]);
          expect(readU64(instruction.data, 4), BigInt.from(10000000));
        },
      );
    }

    for (final (name, token) in [
      ('USDC with a null address', _token('USDC')),
      ('USDC with an empty address', _token('USDC', address: '')),
      ('USDC with 9 decimals', _token('USDC', decimals: '9')),
      ('SOL with other decimals', _token('SOL', decimals: '6')),
      (
        'SOL without decimals',
        TokenBalance(symbol: 'SOL', chainId: solanaChainId, price: 1),
      ),
    ]) {
      testPage('blocks $name', FakeSolanaRpc.usdc, (tester, rpc) async {
        await review(tester, token: token, amount: '0.01');
        await tester.tap(find.byType(PrimaryButton), warnIfMissed: false);
        await settle(tester);
        expect(modal.requests, isEmpty);
        expect(canSend(tester), isFalse);
        expect(toasts.texts(ToastType.error), [_missingAddress]);
        expect(
          find.textContaining(_missingAddress, findRichText: true),
          findsOneWidget,
        );
      });
    }

    testPage(
      'fees are not priced with a token without address',
      () {
        return FakeSolanaRpc.usdc();
      },
      (tester, rpc) async {
        await review(
          tester,
          token: _usdc,
          amount: '5',
          networkToken: _token('USDC'),
        );
        expect(find.text('0.00000500 SOL'), findsOneWidget);
      },
    );

    testPage('the send page finds the SOL entry', FakeSolanaRpc.usdc, (
      tester,
      rpc,
    ) async {
      blockchain
        ..tokensList = [_token('USDT'), _token('USDT', address: ''), _sol]
        ..selectedSendToken = _usdc;
      await pumpPage(tester, const SendPage(), solanaChainId);
      await tester.enterText(find.byType(TextFormField).first, '5');
      await tester.enterText(find.byType(TextFormField).last, recipient);
      await settle(tester);
      await tester.tap(find.byType(PrimaryButton));
      final page = stack.pushed.single as PreviewSendPage;
      expect(page.networkTokenData?.symbol, 'SOL');
    });

    for (final amount in ['5.', '.5', '.']) {
      testPage('the send page does not accept $amount', FakeSolanaRpc.usdc, (
        tester,
        rpc,
      ) async {
        blockchain
          ..tokensList = [_sol]
          ..selectedSendToken = _sol;
        await pumpPage(tester, const SendPage(), solanaChainId);
        await tester.enterText(find.byType(TextFormField).first, amount);
        await tester.enterText(find.byType(TextFormField).last, recipient);
        await settle(tester);
        expect(tester.takeException(), isNull);
        expect(find.text(amount), findsOneWidget);
        expect(find.byType(PrimaryButton), findsNothing);
      });
    }

    Future<void> openSend(WidgetTester tester) async {
      blockchain
        ..tokensList = [_sol]
        ..selectedSendToken = _sol;
      await pumpPage(tester, const SendPage(), solanaChainId);
      await settle(tester);
    }

    testPage('the send page checks the address', FakeSolanaRpc.usdc, (
      tester,
      rpc,
    ) async {
      await openSend(tester);
      await tester.enterText(find.byType(TextFormField).first, '0.01');
      for (final address in ['epj', _evmRecipient, '${recipient}1', '0OIl']) {
        await tester.enterText(find.byType(TextFormField).last, address);
        await settle(tester);
        expect(find.text('Invalid address'), findsOneWidget);
        expect(find.byType(PrimaryButton), findsNothing);
      }
      await tester.enterText(find.byType(TextFormField).last, ' $recipient\n');
      await settle(tester);
      await tester.tap(find.byType(PrimaryButton));
      final page = stack.pushed.single as PreviewSendPage;
      expect(page.sendData.address, recipient);
    });

    testPage(
      'the send page accepts a comma as decimal separator',
      () {
        return FakeSolanaRpc.usdc();
      },
      (tester, rpc) async {
        await openSend(tester);
        final amount = find.byType(TextFormField).first;
        expect(
          tester
              .widget<EditableText>(
                find.descendant(
                  of: amount,
                  matching: find.byType(EditableText),
                ),
              )
              .keyboardType,
          const TextInputType.numberWithOptions(decimal: true),
        );
        await tester.enterText(amount, '0,01');
        expect(find.text('0.01'), findsOneWidget);
        // Never changed to another amount
        for (final text in ['1,234.56', '1.234,56', '1,234,567', '-1', '1e5']) {
          await tester.enterText(amount, text);
          expect(find.text('0.01'), findsOneWidget, reason: text);
        }
      },
    );

    testPage('the amount is aligned with the token', FakeSolanaRpc.usdc, (
      tester,
      rpc,
    ) async {
      await openSend(tester);
      final amount = tester.getRect(find.byType(EditableText).first);
      final value = tester.getRect(find.textContaining('\$'));
      expect(
        amount.center.dy,
        closeTo(tester.getCenter(find.byType(NetworkButton)).dy, 1),
      );
      expect(amount.left, closeTo(value.left, 1));
      expect(
        value.center.dy,
        closeTo(tester.getCenter(find.text(' Max ')).dy, 1),
      );
    });

    testPage('subtracts the fee with max SOL', () => FakeSolanaRpc({}), (
      tester,
      rpc,
    ) async {
      await review(tester, token: _sol, amount: '1.5');
      await tapSend(tester);
      expect(
        readU64(requested().single.data, 4),
        BigInt.from(1500000000 - 5000 - 150 * 100 - FakeSolanaRpc.rentFor(0)),
      );
    });

    testPage(
      'SOL that the network would reject can not be sent',
      () => FakeSolanaRpc.usdc()..checksBalances = true,
      (tester, rpc) async {
        await review(tester, token: _sol, amount: '1.2');
        expect(canSend(tester), isFalse);
        expect(toasts.texts(ToastType.error), ['Insufficient funds']);
        await tapSend(tester);
        expect(modal.requests, isEmpty);
      },
    );

    testPage('shows the network cost in SOL', FakeSolanaRpc.usdc, (
      tester,
      rpc,
    ) async {
      // The send page may pass the token itself
      await review(tester, token: _usdc, amount: '5', networkToken: _usdc);
      expect(find.text('0.00000500 SOL'), findsOneWidget);
    });

    testPage('blocks tokens that can not be sent', FakeSolanaRpc.usdc, (
      tester,
      rpc,
    ) async {
      rpc.accounts[usdcMint] = fakeMint(
        program: token2022Program,
        extensions: {9: []},
      );
      await review(tester, token: _usdc, amount: '5');
      expect(canSend(tester), isFalse);
      expect(
        toasts.texts(ToastType.error).single,
        contains('not transferable'),
      );
      expect(
        find.textContaining('not transferable', findRichText: true),
        findsOneWidget,
      );
      await tapSend(tester);
      expect(modal.requests, isEmpty);
    });

    testPage(
      'blocks the send while accounts can not be read',
      () {
        return FakeSolanaRpc.usdc()..failingMethods.add('getMultipleAccounts');
      },
      (tester, rpc) async {
        await review(tester, token: _usdc, amount: '5');
        expect(canSend(tester), isFalse);

        // The same error isn't shown again
        await tester.pump(const Duration(seconds: 10));
        await settle(tester);
        expect(toasts.texts(ToastType.error), hasLength(1));

        rpc.failingMethods.clear();
        await tester.pump(const Duration(seconds: 10));
        await settle(tester);
        expect(canSend(tester), isTrue);
      },
    );

    testPage('a failed update keeps the send ready', FakeSolanaRpc.usdc, (
      tester,
      rpc,
    ) async {
      await review(tester, token: _usdc, amount: '5');
      for (final method in ['getMultipleAccounts', 'simulateTransaction']) {
        // Two failures in a row, then one that works
        rpc.failingMethods.add(method);
        for (var i = 0; i < 2; i++) {
          final requests = rpc.requests.length;
          await tester.pump(const Duration(seconds: 10));
          await settle(tester);
          expect(rpc.requests.length, greaterThan(requests));
          expect(canSend(tester), isTrue);
        }
        rpc.failingMethods.clear();
        await tester.pump(const Duration(seconds: 10));
        await settle(tester);
      }
      expect(toasts.shown, isEmpty);

      rpc.failingMethods.add('getMultipleAccounts');
      await tester.pump(const Duration(seconds: 10));
      await settle(tester);
      await tapSend(tester);
      expectTransferChecked(requested().single, amount: 5000000);
    });

    testPage('blocks the send after 3 failed updates', FakeSolanaRpc.usdc, (
      tester,
      rpc,
    ) async {
      await review(tester, token: _usdc, amount: '5');
      rpc.failingMethods.add('getMultipleAccounts');
      for (var i = 0; i < 3; i++) {
        expect(canSend(tester), isTrue);
        await tester.pump(const Duration(seconds: 10));
        await settle(tester);
      }
      expect(canSend(tester), isFalse);
      expect(toasts.texts(ToastType.error), hasLength(1));

      rpc.failingMethods.clear();
      await tester.pump(const Duration(seconds: 10));
      await settle(tester);
      expect(canSend(tester), isTrue);
    });

    testPage(
      'an update that finds a problem blocks the send at once',
      FakeSolanaRpc.usdc,
      (tester, rpc) async {
        await review(tester, token: _usdc, amount: '5');
        rpc.accounts[senderUsdc] = fakeTokenAccount(
          mint: usdcMint,
          owner: sender,
          amount: 1,
        );
        await tester.pump(const Duration(seconds: 10));
        await settle(tester);
        expect(canSend(tester), isFalse);
        expect(toasts.texts(ToastType.error), hasLength(1));
      },
    );

    testPage('two taps make one request', FakeSolanaRpc.usdc, (
      tester,
      rpc,
    ) async {
      await review(tester, token: _usdc, amount: '5');
      // Both taps happen before the button is rebuilt
      final onTap = sendButton(tester).onTap!;
      onTap();
      onTap();
      await settle(tester);
      expect(modal.requests, hasLength(1));
      expect(canSend(tester), isFalse);

      await tester.tap(find.byType(PrimaryButton), warnIfMissed: false);
      await settle(tester);
      expect(modal.requests, hasLength(1));
    });

    testPage('estimations wait for the request', FakeSolanaRpc.usdc, (
      tester,
      rpc,
    ) async {
      await review(tester, token: _usdc, amount: '5');

      // An estimation is in progress when the user taps Send
      final blocker = Completer<void>();
      rpc.onRequest = (method) async {
        if (method == 'simulateTransaction') await blocker.future;
      };
      await tester.pump(const Duration(seconds: 10));
      await settle(tester);
      await tapSend(tester);
      expect(modal.requests, hasLength(1));

      blocker.complete();
      await settle(tester);
      expect(canSend(tester), isFalse);

      final requests = rpc.requests.length;
      await tester.pump(const Duration(seconds: 30));
      await settle(tester);
      expect(canSend(tester), isFalse);
      expect(rpc.requests, hasLength(requests));
      expect(modal.requests, hasLength(1));
    });

    testPage('a rejection enables Send again', FakeSolanaRpc.usdc, (
      tester,
      rpc,
    ) async {
      await review(tester, token: _usdc, amount: '5');
      await tapSend(tester);
      expect(canSend(tester), isFalse);

      modal.answer.completeError(
        const JsonRpcError(code: 5000, message: 'User rejected'),
      );
      await settle(tester);
      expect(toasts.texts(ToastType.error), ['User rejected']);
      expect(toasts.texts(ToastType.success), isEmpty);
      expect(stack.poppedUntil, isEmpty);
      expect(analytics.events.last, 'SEND_ERROR');
      expect(canSend(tester), isTrue);

      modal.answer = Completer();
      await tapSend(tester);
      expect(modal.requests, hasLength(2));
      expectTransferChecked(requested(1).single, amount: 5000000);
    });

    for (final (name, response, error) in [
      ('no result', null, 'didn\'t confirm'),
      (
        'an error',
        {'errorCode': '4001', 'errorMessage': 'User rejected'},
        'User rejected',
      ),
      (
        'a nested error',
        {
          'error': {'code': 1, 'message': 'Blockhash not found'},
        },
        'Blockhash not found',
      ),
      ('an empty object', <String, dynamic>{}, 'didn\'t confirm'),
      ('an empty signature', {'signature': null}, 'didn\'t confirm'),
      ('an unknown message', {'message': 'User rejected'}, 'didn\'t confirm'),
      ('a text', 'User rejected', 'didn\'t confirm'),
      ('a boolean', false, 'didn\'t confirm'),
    ]) {
      testPage('$name from the wallet is a failure', FakeSolanaRpc.usdc, (
        tester,
        rpc,
      ) async {
        await review(tester, token: _usdc, amount: '5');
        await tapSend(tester);
        modal.answer.complete(response);
        await settle(tester);
        expect(toasts.texts(ToastType.error).single, contains(error));
        expect(toasts.texts(ToastType.success), isEmpty);
        expect(stack.poppedUntil, isEmpty);
        expect(canSend(tester), isTrue);
      });
    }

    testPage('shows that it\'s sending', FakeSolanaRpc.usdc, (
      tester,
      rpc,
    ) async {
      await review(tester, token: _usdc, amount: '5');
      expect(sendButton(tester).title, 'Send');
      await tapSend(tester);
      expect(sendButton(tester).title, 'Sending...');

      modal.answer.complete(null);
      await settle(tester);
      expect(sendButton(tester).title, 'Send');
    });

    for (final leaveButton in [' Close ', 'back']) {
      testPage(
        '$leaveButton doesn\'t look like a cancellation while it\'s '
        'sending',
        FakeSolanaRpc.usdc,
        (tester, rpc) async {
          await review(tester, token: _usdc, amount: '5');
          expect(find.text(' Cancel '), findsOneWidget);
          await tapSend(tester);
          expect(find.text(' Cancel '), findsNothing);

          await tester.tap(
            leaveButton == 'back'
                ? find.byType(NavbarActionButton).first
                : find.text(leaveButton),
          );
          await settle(tester);
          expect(stack.pops, 1);
          expect(toasts.texts(ToastType.info).single, contains('Check your'));
        },
      );
    }

    testPage('Cancel leaves without a warning', FakeSolanaRpc.usdc, (
      tester,
      rpc,
    ) async {
      await review(tester, token: _usdc, amount: '5');
      await tester.tap(find.text(' Cancel '));
      await settle(tester);
      expect(stack.pops, 1);
      expect(toasts.shown, isEmpty);
    });

    testPage(
      'doesn\'t close other screens if the user left',
      FakeSolanaRpc.usdc,
      (tester, rpc) async {
        await review(tester, token: _usdc, amount: '5');
        await tapSend(tester);
        await close(tester);

        modal.answer.complete({'signature': 'signature'});
        await settle(tester);
        expect(toasts.texts(ToastType.success), ['Send success']);
        expect(stack.poppedUntil, isEmpty);
      },
    );

    testPage('no request is made without a new blockhash', FakeSolanaRpc.usdc, (
      tester,
      rpc,
    ) async {
      await review(tester, token: _usdc, amount: '5');
      rpc.failingMethods.add('getLatestBlockhash');
      await tapSend(tester);
      expect(modal.requests, isEmpty);
      expect(toasts.texts(ToastType.error), hasLength(1));
      expect(canSend(tester), isTrue);
    });

    testPage('success is shown and closes the screen', FakeSolanaRpc.usdc, (
      tester,
      rpc,
    ) async {
      await review(tester, token: _usdc, amount: '5');
      await tapSend(tester);
      modal.answer.complete({'signature': 'signature'});
      await settle(tester);
      expect(toasts.texts(ToastType.success), ['Send success']);
      expect(stack.poppedUntil, [KeyConstants.walletFeaturesPage]);
      expect(analytics.events, ['SEND_INITIATED', 'SEND_SUCCESS']);
      expect(canSend(tester), isFalse);
    });

    for (final (name, response) in [
      (
        'a nested signature',
        {
          'result': {'signature': 'signature'},
        },
      ),
      ('a plain signature', base58.encode(Uint8List(64)..fillRange(0, 64, 7))),
    ]) {
      testPage('$name from the wallet is a success', FakeSolanaRpc.usdc, (
        tester,
        rpc,
      ) async {
        await review(tester, token: _usdc, amount: '5');
        await tapSend(tester);
        modal.answer.complete(response);
        await settle(tester);
        expect(toasts.texts(ToastType.success), ['Send success']);
        expect(toasts.texts(ToastType.error), isEmpty);
      });
    }

    testPage('the send page passes the amount as entered', FakeSolanaRpc.usdc, (
      tester,
      rpc,
    ) async {
      final usdc = _token(
        'USDC',
        address: '$solanaChainId:$usdcMint',
        numeric: '1.999999',
      );
      blockchain
        ..tokensList = [usdc, _sol]
        ..selectedSendToken = usdc;
      await pumpPage(tester, const SendPage(), solanaChainId);
      await tester.tap(find.text(' Max '));
      await tester.enterText(find.byType(TextFormField).last, recipient);
      await settle(tester);
      await tester.tap(find.byType(PrimaryButton));

      final page = stack.pushed.single as PreviewSendPage;
      expect(page.sendData.amount, '1.999999');
      expect(page.networkTokenData?.symbol, 'SOL');
    });
  });

  group('EVM', () {
    final eth = _token(
      'ETH',
      chainId: _evmChainId,
      decimals: '18',
      numeric: '2',
    );

    Future<void> review(WidgetTester tester, {String amount = '1'}) async {
      await pumpPage(
        tester,
        PreviewSendPage(
          sendData: SendData(amount: amount, address: _evmRecipient),
          sendTokenData: eth,
          networkTokenData: eth,
        ),
        _evmChainId,
      );
      await settle(tester);
    }

    testWidgets('sends a token with a transfer of its contract', (
      tester,
    ) async {
      const contract = '0x833589fCD6eDb6E08f4c7C32D4f71b54bdA02913';
      await pumpPage(
        tester,
        PreviewSendPage(
          sendData: SendData(amount: '0.01', address: _evmRecipient),
          sendTokenData: _token(
            'USDC',
            chainId: _evmChainId,
            address: '$_evmChainId:$contract',
          ),
          networkTokenData: eth,
        ),
        _evmChainId,
      );
      await settle(tester);
      // transfer(address,uint256) with 10,000 base units
      final data =
          '0xa9059cbb'
          '${_evmRecipient.substring(2).padLeft(64, '0')}'
          '${'2710'.padLeft(64, '0')}';
      expect(blockchain.estimated, containsPair('data', data));

      sendButton(tester).onTap!();
      await settle(tester);
      final transaction = modal.requests.single.params.single as Map;
      expect(transaction['to'], contract);
      expect(transaction['data'], data);
      expect(transaction['value'], anyOf(isNull, '0x0'));
      await close(tester);
    });

    testWidgets('two taps make one request', (tester) async {
      await review(tester);
      final onTap = sendButton(tester).onTap!;
      onTap();
      onTap();
      await settle(tester);
      expect(modal.requests, hasLength(1));
      expect(canSend(tester), isFalse);
      await close(tester);
    });

    testWidgets('estimations wait for the request', (tester) async {
      // With max the transaction depends on the estimation
      await review(tester, amount: '2');
      final blocker = blockchain.estimateBlocker = Completer();
      await tester.pump(const Duration(seconds: 10));
      await settle(tester);
      sendButton(tester).onTap!();
      await settle(tester);
      expect(modal.requests, hasLength(1));

      blockchain.gas = BigInt.from(50000);
      blocker.complete();
      await settle(tester);
      expect(canSend(tester), isFalse);

      final estimates = blockchain.estimates;
      await tester.pump(const Duration(seconds: 30));
      await settle(tester);
      expect(blockchain.estimates, estimates);
      expect(canSend(tester), isFalse);

      // The transaction didn't change meanwhile
      modal.answer.completeError(
        const JsonRpcError(code: 5000, message: 'User rejected'),
      );
      await settle(tester);
      modal.answer = Completer();
      sendButton(tester).onTap!();
      await settle(tester);
      expect(modal.requests[1].params, modal.requests[0].params);
      await close(tester);
    });

    testWidgets('a failed estimation is ignored during a request', (
      tester,
    ) async {
      await review(tester);
      final blocker = blockchain.estimateBlocker = Completer();
      await tester.pump(const Duration(seconds: 10));
      await settle(tester);
      sendButton(tester).onTap!();
      await settle(tester);

      blocker.completeError(
        const JsonRpcError(code: 1, message: 'Estimation failed'),
      );
      await settle(tester);
      expect(modal.requests, hasLength(1));
      expect(toasts.shown, isEmpty);
      expect(canSend(tester), isFalse);

      blockchain.estimateBlocker = null;
      modal.answer.completeError(
        const JsonRpcError(code: 5000, message: 'User rejected'),
      );
      await settle(tester);
      expect(toasts.texts(ToastType.error), ['User rejected']);
      expect(canSend(tester), isTrue);

      // Estimations continue
      final estimates = blockchain.estimates;
      await tester.pump(const Duration(seconds: 10));
      await settle(tester);
      expect(blockchain.estimates, estimates + 1);
      await close(tester);
    });

    testWidgets('a rejection enables Send again', (tester) async {
      await review(tester);
      sendButton(tester).onTap!();
      await settle(tester);
      expect(canSend(tester), isFalse);
      modal.answer.completeError(
        const JsonRpcError(code: 5000, message: 'User rejected'),
      );
      await settle(tester);
      expect(toasts.texts(ToastType.error), ['User rejected']);
      expect(canSend(tester), isTrue);
      await close(tester);
    });

    testWidgets('no result from the wallet is a failure', (tester) async {
      await review(tester);
      sendButton(tester).onTap!();
      await settle(tester);
      modal.answer.complete(null);
      await settle(tester);
      expect(
        toasts.texts(ToastType.error).single,
        contains('Check your wallet before trying again'),
      );
      expect(toasts.texts(ToastType.success), isEmpty);
      expect(stack.poppedUntil, isEmpty);
      expect(canSend(tester), isTrue);
      await close(tester);
    });

    testWidgets('success is shown and closes the screen', (tester) async {
      await review(tester);
      sendButton(tester).onTap!();
      await settle(tester);
      modal.answer.complete('0xhash');
      await settle(tester);
      expect(toasts.texts(ToastType.success), ['Send success']);
      expect(stack.poppedUntil, [KeyConstants.walletFeaturesPage]);
      expect(canSend(tester), isFalse);
      await close(tester);
    });
  });
}
