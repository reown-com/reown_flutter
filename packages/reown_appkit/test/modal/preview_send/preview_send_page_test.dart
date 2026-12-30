import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logger/logger.dart';
import 'package:reown_appkit/modal/constants/key_constants.dart';
import 'package:reown_appkit/modal/models/send_data.dart';
import 'package:reown_appkit/modal/pages/preview_send/preview_send_page.dart';
import 'package:reown_appkit/modal/pages/preview_send/solana_send_builder.dart';
import 'package:reown_appkit/modal/pages/select_token_page.dart';
import 'package:reown_appkit/modal/pages/send_page.dart';
import 'package:reown_appkit/modal/pages/wallet_features_page.dart';
import 'package:reown_appkit/modal/services/analytics_service/i_analytics_service.dart';
import 'package:reown_appkit/modal/services/blockchain_service/blockchain_service.dart';
import 'package:reown_appkit/modal/services/blockchain_service/i_blockchain_service.dart';
import 'package:reown_appkit/modal/services/blockchain_service/models/blockchain_identity.dart';
import 'package:reown_appkit/modal/services/blockchain_service/models/gas_price.dart';
import 'package:reown_appkit/modal/services/blockchain_service/models/token_balance.dart';
import 'package:reown_appkit/modal/services/blockchain_service/models/wallet_activity.dart'
    show Activity;
import 'package:reown_appkit/modal/services/explorer_service/i_explorer_service.dart';
import 'package:reown_appkit/modal/services/magic_service/i_magic_service.dart';
import 'package:reown_appkit/modal/services/toast_service/i_toast_service.dart';
import 'package:reown_appkit/modal/services/toast_service/models/toast_message.dart';
import 'package:reown_appkit/modal/widgets/buttons/network_button.dart';
import 'package:reown_appkit/modal/widgets/lists/activity_item.dart';
import 'package:reown_appkit/modal/widgets/modal_provider.dart';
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
  String get projectId => '';

  @override
  final Logger logger = Logger(level: Level.off);
}

class _FakeAppKit extends Fake implements IReownAppKit {
  @override
  final IReownCore core = _FakeCore();

  @override
  final PairingMetadata metadata = _metadata;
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

ReownAppKitModalNetworkInfo _network(String chainId) =>
    ReownAppKitModalNetworkInfo(
      name: 'Network',
      chainId: chainId,
      currency: 'COIN',
      rpcUrl: 'https://rpc.test',
      explorerUrl: 'https://explorer.test',
      extraRpcUrls: const ['https://rpc.test'],
    );

class _FakeModal extends IReownAppKitModal {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');

  _FakeModal(this.selectedChain);

  @override
  ReownAppKitModalNetworkInfo selectedChain;

  /// As when the app, the user or the wallet changes the network.
  void selectNetwork(String chainId) {
    selectedChain = _network(chainId);
    notifyListeners();
  }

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
  final List<String> requestedNetworks = [];
  Completer<dynamic> answer = Completer();

  @override
  Future<dynamic> request({
    required String? topic,
    required String chainId,
    required SessionRequestParams request,
    String? switchToChainId,
  }) {
    requests.add(request);
    requestedNetworks.add(chainId);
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
  final List<String?> amounts = [];

  @override
  Future<void> sendEvent(BasicCoreEvent event) async {
    events.add(event.event);
    amounts.add(event.properties?.amount);
  }
}

class _FakeExplorer extends Fake implements IExplorerService {
  @override
  Set<String>? get includedWalletIds => null;

  @override
  Set<String>? get excludedWalletIds => null;

  @override
  String get projectId => '';

  @override
  String getChainIcon(ReownAppKitModalNetworkInfo? chainInfo) => '';
}

class _FakeWidgetStack extends Fake
    with ChangeNotifier
    implements IWidgetStack {
  final List<Key> poppedUntil = [];
  bool isClosed = false;
  final List<Widget> pushed = [];

  @override
  final ValueNotifier<bool> onRenderScreen = ValueNotifier(true);

  @override
  bool canPop() => true;

  @override
  bool containsKey(Key key) =>
      !isClosed && key == KeyConstants.walletFeaturesPage;

  @override
  void popUntil(Key key) {
    if (isClosed) throw Exception('The stack is empty. No widget to pop.');
    poppedUntil.add(key);
  }

  @override
  void push(
    Widget widget, {
    bool renderScreen = false,
    bool replace = false,
    BasicCoreEvent? event,
  }) => pushed.add(widget);
}

class _FakeMagic extends Fake implements IMagicService {}

class _FakeBlockchain extends Fake implements IBlockChainService {
  int estimates = 0;

  @override
  Future<List<TokenBalance>> getTokenBalance({
    required String address,
    String? caip2Chain,
  }) => loadedTokens[caip2Chain] ?? Future.value(tokensList!);

  /// The answers for each network, if they aren't [tokensList].
  final Map<String, Future<List<TokenBalance>>> loadedTokens = {};

  /// The last transaction estimated.
  Map<String, dynamic>? estimated;
  BigInt gas = BigInt.from(21000);
  BigInt? price = BigInt.from(1000000000);
  Completer<void>? estimateBlocker;

  /// The balance of the account in the network, or `null` if it can't be read.
  BigInt? nativeBalance = BigInt.from(10).pow(22);

  Completer<void>? balanceBlocker;

  /// The balance of any token, or `null` if it can't be read.
  BigInt? tokenBalance;

  /// The gas of the transactions to each address, if it's not [gas].
  final Map<String, Future<BigInt>> gasTo = {};

  /// Thrown by the estimations.
  Object? estimateError;

  @override
  List<TokenBalance>? tokensList;

  @override
  TokenBalance? selectedSendToken;

  @override
  void selectSendToken(TokenBalance? token) => selectedSendToken = token;

  /// The only network of the EVM requests.
  String evmChainId = _evmChainId;

  @override
  Future<GasPrice> gasPrice({required String caip2Chain}) async =>
      GasPrice(standard: price);

  @override
  Future<BigInt> estimateGas({
    required Map<String, dynamic> transaction,
    required String caip2Chain,
  }) async {
    estimates++;
    estimated = transaction;
    await estimateBlocker?.future;
    if (estimateError case final error?) throw error;
    if (gasTo[transaction['to']] case final gas?) return gas;
    // As a node does, with the error of the service
    final value = BigInt.parse(transaction['value'] as String? ?? '0');
    if (nativeBalance case final balance? when value > balance) {
      throw const JsonRpcError(code: 0, message: 'Failed to estimate gas');
    }
    return gas;
  }

  @override
  Future<JsonRpcResponse> rawCall({
    required String chainId,
    required String method,
    required List<dynamic> params,
  }) async {
    expect(chainId, evmChainId);
    final isToken = method == 'eth_call';
    if (isToken) {
      expect(params, [
        {
          'to': _evmRecipient,
          'data': '0x70a08231${'0' * 24}${_evmSender.substring(2)}',
        },
        'latest',
      ]);
    } else {
      expect(method, 'eth_getBalance');
      expect(params, [_evmSender, 'latest']);
    }
    await balanceBlocker?.future;
    final balance = isToken ? tokenBalance : nativeBalance;
    if (balance == null) throw Exception('No connection');
    return JsonRpcResponse(id: 1, result: '0x${balance.toRadixString(16)}');
  }
}

TokenBalance _token(
  String symbol, {
  String? address,
  String chainId = solanaChainId,
  String decimals = '6',
  String numeric = '100',
  double price = 1,
  double? value = 100,
}) => TokenBalance(
  name: symbol,
  symbol: symbol,
  chainId: chainId,
  address: address,
  value: value,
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
    modal = _FakeModal(_network(chainId));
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

  Color? messageColor(WidgetTester tester, String message) {
    final text = tester.widget<Text>(find.textContaining(message));
    return text.style?.color;
  }

  void expectHighlighted(WidgetTester tester, String message) {
    final context = tester.element(find.byType(PrimaryButton));
    final colors = ReownAppKitModalTheme.colorsOf(context);
    expect(messageColor(tester, message), colors.error100);
  }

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
        expectHighlighted(tester, _missingAddress);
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
        expect(find.text('0.000005 SOL'), findsOneWidget);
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
      await close(tester);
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
        await close(tester);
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
      await close(tester);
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
      expect(find.text('1.49908912 SOL '), findsOneWidget);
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
      expect(find.text('0.000005 SOL'), findsOneWidget);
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
      expectHighlighted(tester, 'not transferable');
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
      rpc.accounts[senderUsdc] = fakeTokenAccount(
        mint: usdcMint,
        owner: sender,
        amount: 1999999,
      );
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
      expect(find.text('1.99'), findsOneWidget);
      expect(page.networkTokenData?.symbol, 'SOL');
      await close(tester);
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
      expect(find.text('0.01 USDC '), findsOneWidget);
      expect(find.text(r'$0.01'), findsOneWidget);
      await close(tester);
    });

    for (final (amount, wei, displayed) in [
      ('1', 1000000000000000000, '1 ETH '),
      ('0.0002805', 280500000000000, '0.0002805 ETH '),
      // With max, the gas and its margin are subtracted
      ('2', 1999976900000000000, '1.9999769 ETH '),
    ]) {
      testWidgets('sends and shows $amount ETH', (tester) async {
        await review(tester, amount: amount);
        expect(find.text(displayed), findsOneWidget);
        sendButton(tester).onTap!();
        await settle(tester);
        final transaction = modal.requests.single.params.single as Map;
        expect(BigInt.parse(transaction['value'] as String), BigInt.from(wei));
        await close(tester);
      });
    }

    /// Reviews [amount] of [token] and taps Send.
    Future<void> send(
      WidgetTester tester, {
      required TokenBalance token,
      required String amount,
    }) async {
      await pumpPage(
        tester,
        PreviewSendPage(
          sendData: SendData(amount: amount, address: _evmRecipient),
          sendTokenData: token,
          networkTokenData: eth,
        ),
        _evmChainId,
      );
      await settle(tester);
      sendButton(tester).onTap!();
      await settle(tester);
    }

    BigInt units(Map<dynamic, dynamic> transaction, {required bool isToken}) {
      if (!isToken) return BigInt.parse(transaction['value'] as String);
      final data = transaction['data'] as String;
      expect(data, hasLength(2 + 8 + 64 + 64));
      return BigInt.parse(data.substring(2 + 8 + 64), radix: 16);
    }

    for (final (name, decimals, balance, amount, sent, displayed) in [
      ('all the decimals', '6', '5', '1.999999', '1999999', '1.999999'),
      ('no rounding', '6', '5000', '4269.11', '4269110000', '4,269.11'),
      ('the maximum', '6', '5', '5', '5000000', '5'),
      ('the maximum, as 5.000000', '6', '5.000000', '5', '5000000', '5'),
      ('almost the maximum', '6', '2', '1.999999', '1999999', '1.999999'),
      (
        '18 decimals',
        '18',
        '5000',
        '1234.123456789012345678',
        '1234123456789012345678',
        '1,234.123456789012345678',
      ),
      (
        'the maximum with 18 decimals',
        '18',
        '1234.123456789012345678',
        '1234.123456789012345678',
        '1234123456789012345678',
        '1,234.123456789012345678',
      ),
      ('no decimals', '0', '10', '7', '7', '7'),
    ]) {
      testWidgets('sends exactly the amount of a token: $name', (tester) async {
        await send(
          tester,
          token: _token(
            'TKN',
            chainId: _evmChainId,
            address: '$_evmChainId:$_evmRecipient',
            decimals: decimals,
            numeric: balance,
          ),
          amount: amount,
        );
        final transaction = modal.requests.single.params.single as Map;
        expect(units(transaction, isToken: true), BigInt.parse(sent));
        expect(units(blockchain.estimated!, isToken: true), BigInt.parse(sent));
        expect(find.text('$displayed TKN '), findsOneWidget);
        await close(tester);
      });
    }

    for (final (name, amount, sent, displayed) in [
      (
        '18 decimals',
        '1.123456789012345678',
        '1123456789012345678',
        '1.123456789012345678',
      ),
      ('one wei', '0.000000000000000001', '1', '0.000000000000000001'),
      // 21000 gas at 1 gwei and its margin of 10% are subtracted
      (
        'the maximum',
        '2.123456789012345678',
        '2123433689012345678',
        '2.123433689012345678',
      ),
    ]) {
      testWidgets('sends exactly the native amount: $name', (tester) async {
        await send(
          tester,
          token: _token(
            'ETH',
            chainId: _evmChainId,
            decimals: '18',
            numeric: '2.123456789012345678',
          ),
          amount: amount,
        );
        final transaction = modal.requests.single.params.single as Map;
        expect(units(transaction, isToken: false), BigInt.parse(sent));
        // The gas is estimated with the amount entered
        final entered = BigInt.parse(amount.replaceFirst('.', ''));
        expect(units(blockchain.estimated!, isToken: false), entered);
        expect(find.text('$displayed ETH '), findsOneWidget);
        await close(tester);
      });
    }

    testWidgets('the maximum can not be sent when the gas costs more', (
      tester,
    ) async {
      await pumpPage(
        tester,
        PreviewSendPage(
          sendData: SendData(amount: '0.00001', address: _evmRecipient),
          sendTokenData: _token(
            'ETH',
            chainId: _evmChainId,
            decimals: '18',
            numeric: '0.00001',
          ),
          networkTokenData: eth,
        ),
        _evmChainId,
      );
      await settle(tester);
      expect(canSend(tester), isFalse);
      expect(toasts.texts(ToastType.error), ['Insufficient funds']);
      expect(find.text('0 ETH '), findsOneWidget);
      await close(tester);
    });

    group('the gas', () {
      const noGas = 'Not enough ETH to pay the network cost';

      BigInt wei(String ether) => SolanaSendBuilder.parseUnits(ether, 18);

      final usdc = _token(
        'USDC',
        chainId: _evmChainId,
        address: '$_evmChainId:$_evmRecipient',
      );

      Future<void> reviewWith(
        WidgetTester tester, {
        required TokenBalance token,
        required TokenBalance? networkToken,
        required String amount,
      }) async {
        await pumpPage(
          tester,
          PreviewSendPage(
            sendData: SendData(amount: amount, address: _evmRecipient),
            sendTokenData: token,
            networkTokenData: networkToken,
          ),
          _evmChainId,
        );
        await settle(tester);
      }

      void expectBlocked(WidgetTester tester, String error) {
        expect(canSend(tester), isFalse);
        expect(toasts.texts(ToastType.error), [error]);
        expectHighlighted(tester, error);
      }

      // Another account may pay the gas of a token
      void expectWarned(WidgetTester tester, String warning) {
        expect(canSend(tester), isTrue);
        expect(toasts.shown, isEmpty);
        expectHighlighted(tester, warning);
      }

      // The gas costs 0.000021 ETH, without the margin
      for (final (amount, error) in [
        ('1.999979', null),
        ('1.999979000000000001', noGas),
        // One wei less than the balance isn't the maximum
        ('1.999999999999999999', noGas),
        ('2.1', 'Insufficient funds'),
      ]) {
        testWidgets('is checked when sending $amount of 2 ETH', (tester) async {
          blockchain.nativeBalance = wei('2');
          // The list of tokens has an outdated balance
          final token = _token(
            'ETH',
            chainId: _evmChainId,
            decimals: '18',
            numeric: '3',
          );
          await reviewWith(
            tester,
            token: token,
            networkToken: token,
            amount: amount,
          );
          // The amount entered is never changed
          expect(find.text('$amount ETH '), findsOneWidget);
          if (error == null) {
            expect(canSend(tester), isTrue);
            expect(toasts.shown, isEmpty);
          } else {
            expectBlocked(tester, error);
          }
          await close(tester);
        });
      }

      for (final (balance, isEnough) in [
        ('0.000021', true),
        ('0.000020999999999999', false),
        ('0', false),
      ]) {
        testWidgets('of a token is checked with $balance ETH', (tester) async {
          blockchain.nativeBalance = wei(balance);
          await reviewWith(tester, token: usdc, networkToken: eth, amount: '5');
          if (isEnough) {
            expect(canSend(tester), isTrue);
            expect(toasts.shown, isEmpty);
            expect(
              find.textContaining(noGas, findRichText: true),
              findsNothing,
            );
          } else {
            expectWarned(tester, noGas);
          }
          await close(tester);
        });
      }

      testWidgets('is not checked with an unknown balance', (tester) async {
        blockchain.nativeBalance = null;
        await reviewWith(tester, token: usdc, networkToken: eth, amount: '5');
        expect(canSend(tester), isTrue);
        expect(toasts.shown, isEmpty);
        await close(tester);
      });

      testWidgets('is checked again when its price changes', (tester) async {
        Future<void> estimateAt(int gwei) async {
          blockchain.price = BigInt.from(gwei) * BigInt.from(1000000000);
          await tester.pump(const Duration(seconds: 10));
          await settle(tester);
        }

        blockchain.nativeBalance = wei('1.00003');
        await reviewWith(tester, token: eth, networkToken: eth, amount: '1');
        expect(canSend(tester), isTrue);

        await estimateAt(2);
        expectBlocked(tester, noGas);
        // The same error isn't shown again
        await estimateAt(3);
        expectBlocked(tester, noGas);

        await estimateAt(1);
        expect(canSend(tester), isTrue);
        expect(find.textContaining(noGas, findRichText: true), findsNothing);
        await close(tester);
      });

      testWidgets('is checked again when the balance changes', (tester) async {
        blockchain.nativeBalance = BigInt.zero;
        await reviewWith(tester, token: usdc, networkToken: eth, amount: '5');
        expectWarned(tester, noGas);

        blockchain.nativeBalance = wei('1');
        await tester.pump(const Duration(seconds: 10));
        await settle(tester);
        expect(canSend(tester), isTrue);
        expect(find.textContaining(noGas, findRichText: true), findsNothing);
        final context = tester.element(find.byType(PrimaryButton));
        expect(
          messageColor(tester, 'Review transaction carefully'),
          ReownAppKitModalTheme.colorsOf(context).foreground200,
        );
        await close(tester);
      });

      testWidgets('is checked and shown without the native token', (
        tester,
      ) async {
        await reviewWith(tester, token: usdc, networkToken: null, amount: '5');
        expect(canSend(tester), isTrue);
        // The currency of the network, not the token being sent
        expect(find.text('0.0000231 COIN'), findsOneWidget);

        blockchain.nativeBalance = BigInt.zero;
        await tester.pump(const Duration(seconds: 10));
        await settle(tester);
        expectWarned(tester, 'Not enough COIN to pay the network cost');
        await close(tester);
      });

      testWidgets('is not free when its price is unknown', (tester) async {
        blockchain.price = null;
        await reviewWith(tester, token: eth, networkToken: eth, amount: '2');
        expectBlocked(tester, 'Couldn\'t get the network cost');
        await close(tester);
      });

      for (final (error, message) in [
        (
          Exception('<html>Bad gateway</html>'),
          'Couldn\'t estimate the network cost',
        ),
        (
          const JsonRpcError(code: 0, message: 'Failed to estimate gas'),
          'Failed to estimate gas',
        ),
        // Neither is an exception
        (
          const ReownSignError(code: 0, message: 'Error parsing result'),
          'Couldn\'t estimate the network cost',
        ),
        (TypeError(), 'Couldn\'t estimate the network cost'),
      ]) {
        testWidgets('is estimated again after ${error.runtimeType}', (
          tester,
        ) async {
          blockchain.estimateError = error;
          await reviewWith(tester, token: usdc, networkToken: eth, amount: '5');
          expectBlocked(tester, message);
          // There isn't a cost to show yet
          expect(find.text('Network cost'), findsNothing);

          blockchain.estimateError = null;
          await tester.pump(const Duration(seconds: 10));
          await settle(tester);
          expect(canSend(tester), isTrue);
          expect(
            find.textContaining(message, findRichText: true),
            findsNothing,
          );

          // The transaction is still valid if a later estimation fails
          blockchain.estimateError = error;
          await tester.pump(const Duration(seconds: 10));
          await settle(tester);
          expect(canSend(tester), isTrue);
          await close(tester);
        });
      }

      testWidgets('estimations do not overlap', (tester) async {
        await reviewWith(tester, token: usdc, networkToken: eth, amount: '5');
        final blocker = blockchain.estimateBlocker = Completer();
        final estimates = blockchain.estimates;
        await tester.pump(const Duration(seconds: 10));
        await tester.pump(const Duration(seconds: 10));
        expect(blockchain.estimates, estimates + 1);

        // It's given up after a while
        blockchain.estimateBlocker = null;
        await tester.pump(const Duration(seconds: 5));
        await tester.pump(const Duration(seconds: 5));
        await settle(tester);
        expect(blockchain.estimates, estimates + 2);
        expect(canSend(tester), isTrue);
        blocker.complete();
        await close(tester);
      });

      testWidgets('does not wait for a slow balance', (tester) async {
        blockchain.balanceBlocker = Completer();
        await reviewWith(tester, token: usdc, networkToken: eth, amount: '5');
        expect(canSend(tester), isFalse);
        await tester.pump(const Duration(seconds: 5));
        await settle(tester);
        expect(canSend(tester), isTrue);
        await close(tester);
      });

      testWidgets('is subtracted from the whole balance', (tester) async {
        blockchain.nativeBalance = wei('2');
        await reviewWith(tester, token: eth, networkToken: eth, amount: '2');
        expect(canSend(tester), isTrue);
        expect(find.text('1.9999769 ETH '), findsOneWidget);
        await close(tester);
      });

      for (final (error, message) in <(Object, String)>[
        (
          const JsonRpcError(message: 'Insufficient funds for gas'),
          'Insufficient funds for gas',
        ),
        // The service throws it when the response isn't successful
        (
          Exception('insufficient funds for gas * price + value'),
          'Insufficient funds',
        ),
      ]) {
        testWidgets('blocks when the node finds no funds: $error', (
          tester,
        ) async {
          await reviewWith(tester, token: eth, networkToken: eth, amount: '1');
          expect(canSend(tester), isTrue);

          blockchain.estimateError = error;
          for (var i = 0; i < 2; i++) {
            await tester.pump(const Duration(seconds: 10));
            await settle(tester);
            expectBlocked(tester, message);
          }
          await close(tester);
        });

        testWidgets('only warns for a token when the node says: $error', (
          tester,
        ) async {
          blockchain.nativeBalance = null;
          blockchain.estimateError = error;
          await reviewWith(tester, token: usdc, networkToken: eth, amount: '5');
          expectWarned(tester, noGas);

          sendButton(tester).onTap!();
          await settle(tester);
          expect(modal.requests, hasLength(1));
          await close(tester);
        });
      }

      testWidgets('uses the last balance when it can not be read', (
        tester,
      ) async {
        Future<void> estimateWith(BigInt? balance) async {
          blockchain.nativeBalance = balance;
          await tester.pump(const Duration(seconds: 10));
          await settle(tester);
        }

        blockchain.nativeBalance = BigInt.zero;
        await reviewWith(tester, token: usdc, networkToken: eth, amount: '5');
        expectWarned(tester, noGas);
        await estimateWith(null);
        expectWarned(tester, noGas);
        await close(tester);

        blockchain.nativeBalance = wei('1');
        await reviewWith(tester, token: eth, networkToken: eth, amount: '1.5');
        expectBlocked(tester, 'Insufficient funds');
        await estimateWith(null);
        expectBlocked(tester, 'Insufficient funds');
        await estimateWith(wei('2'));
        expect(canSend(tester), isTrue);
        await close(tester);
      });
    });

    testWidgets('a token without decimals can not be sent', (tester) async {
      await pumpPage(
        tester,
        PreviewSendPage(
          sendData: SendData(amount: '1', address: _evmRecipient),
          sendTokenData: TokenBalance(
            symbol: 'USDC',
            chainId: _evmChainId,
            address: '$_evmChainId:$_evmRecipient',
          ),
          networkTokenData: eth,
        ),
        _evmChainId,
      );
      await settle(tester);
      expect(canSend(tester), isFalse);
      expect(toasts.texts(ToastType.error), [
        'This token can\'t be sent: its decimals are missing',
      ]);
      expect(blockchain.estimates, 0);
      await close(tester);
    });

    testWidgets('more decimals than the token has can not be sent', (
      tester,
    ) async {
      await pumpPage(
        tester,
        PreviewSendPage(
          sendData: SendData(amount: '1.2345678', address: _evmRecipient),
          sendTokenData: _token(
            'USDC',
            chainId: _evmChainId,
            address: '$_evmChainId:$_evmRecipient',
          ),
          networkTokenData: eth,
        ),
        _evmChainId,
      );
      await settle(tester);
      expect(canSend(tester), isFalse);
      expect(toasts.texts(ToastType.error), [
        'Invalid amount: this token has 6 decimals',
      ]);
      expect(find.text('1.2345678 USDC '), findsOneWidget);
      expect(blockchain.estimates, 0);
      await close(tester);
    });

    testWidgets('the amount is reported in analytics', (tester) async {
      await send(
        tester,
        token: _token(
          'USDC',
          chainId: _evmChainId,
          address: '$_evmChainId:$_evmRecipient',
          numeric: '5000',
        ),
        amount: '4269.11',
      );
      modal.answer.complete('0xhash');
      await settle(tester);
      expect(analytics.events, ['SEND_INITIATED', 'SEND_SUCCESS']);
      expect(analytics.amounts, ['4269.11', '4269.11']);
      await close(tester);
    });

    testWidgets('an amount with many decimals fits', (tester) async {
      tester.view
        ..physicalSize = const Size(320, 640)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await review(tester, amount: '0.123456789012345');
      expect(tester.takeException(), isNull);
      expect(find.text('0.123456789012345 ETH '), findsOneWidget);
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

    testWidgets('success after closing the modal is not a failure', (
      tester,
    ) async {
      await review(tester);
      sendButton(tester).onTap!();
      await settle(tester);
      stack.isClosed = true;
      await close(tester);
      modal.answer.complete('0xhash');
      await settle(tester);
      expect(toasts.texts(ToastType.success), ['Send success']);
      expect(toasts.texts(ToastType.error), isEmpty);
    });
  });

  for (final isEvm in [true, false]) {
    final name = isEvm ? 'EVM' : 'Solana';
    testWidgets('$name keeps Send visible in a small modal', (tester) async {
      // Without the scroll view of the other tests, which hides the overflow
      final chainId = isEvm ? _evmChainId : solanaChainId;
      await http.runWithClient(() async {
        await pumpPage(
          tester,
          SizedBox(
            height: 420,
            child: PreviewSendPage(
              sendData: SendData(
                amount: '5',
                address: isEvm ? _evmRecipient : recipient,
              ),
              sendTokenData: isEvm
                  ? _token(
                      'USDC',
                      chainId: chainId,
                      address: '$chainId:$_evmRecipient',
                    )
                  : _usdc,
              networkTokenData: isEvm ? null : _sol,
            ),
          ),
          chainId,
        );
        await settle(tester);
        expect(canSend(tester), isTrue);
        expect(tester.takeException(), isNull);
        final page = tester.getRect(find.byType(PreviewSendPage));
        final button = tester.getRect(find.byType(PrimaryButton));
        expect(button.bottom, lessThanOrEqualTo(page.bottom));
        await close(tester);
      }, () => FakeSolanaRpc.usdc().client);
    });
  }

  group('Send page', () {
    BigInt units(String amount, int decimals) =>
        SolanaSendBuilder.parseUnits(amount, decimals);

    final eth = _token(
      'ETH',
      chainId: _evmChainId,
      decimals: '18',
      numeric: '2',
    );
    final usdc = _token(
      'USDC',
      chainId: _evmChainId,
      address: '$_evmChainId:$_evmRecipient',
      numeric: '5',
    );
    const noGas = 'Not enough ETH for the network cost';

    setUp(() {
      blockchain
        ..nativeBalance = units('2', 18)
        ..tokenBalance = units('5', 6);
    });

    Future<void> open(WidgetTester tester, TokenBalance token) async {
      blockchain
        ..tokensList = [token]
        ..selectedSendToken = token;
      await pumpPage(tester, const SendPage(), token.chainId!);
      await settle(tester);
    }

    Future<void> enterAmount(WidgetTester tester, String amount) async {
      await tester.enterText(find.byType(TextFormField).first, amount);
      await settle(tester);
    }

    Future<void> enterAddress(WidgetTester tester, String address) async {
      await tester.enterText(find.byType(TextFormField).last, address);
      await settle(tester);
    }

    Future<void> tapMax(WidgetTester tester) async {
      await tester.tap(find.text(' Max '));
      await settle(tester);
    }

    String title(WidgetTester tester) {
      final primary = find.byType(PrimaryButton);
      if (primary.evaluate().isNotEmpty) {
        final button = tester.widget<PrimaryButton>(primary);
        final tappable = find.descendant(
          of: primary,
          matching: find.byType(FilledButton),
        );
        final isEnabled = tester.widget<FilledButton>(tappable).enabled;
        expect(isEnabled, !button.loading);
        if (button.loading) return 'Loading';
        return button.title;
      }
      final button = tester.widget<SecondaryButton>(
        find.byType(SecondaryButton),
      );
      expect(button.onTap, isNull);
      return button.title;
    }

    PreviewSendPage reviewed(WidgetTester tester) {
      sendButton(tester).onTap!();
      return stack.pushed.last as PreviewSendPage;
    }

    /// Checks each amount without an address, and then with it.
    Future<void> expectTitles(
      WidgetTester tester,
      Map<String, String> titles,
      String address,
    ) async {
      for (final MapEntry(key: amount, value: problem) in titles.entries) {
        await enterAmount(tester, amount);
        final isValid = problem == 'Review send';
        expect(title(tester), isValid ? 'Add address' : problem);
      }
      await enterAddress(tester, address);
      for (final MapEntry(key: amount, value: problem) in titles.entries) {
        await enterAmount(tester, amount);
        expect(title(tester), problem, reason: amount);
      }
    }

    testWidgets('checks the amount of an EVM token', (tester) async {
      // Without funds for the gas, which is a warning of the review screen
      blockchain.nativeBalance = BigInt.zero;
      await open(tester, usdc);
      expect(title(tester), 'Add amount');
      await expectTitles(tester, {
        '0': 'Add amount',
        '0.0000001': 'Too many decimals',
        '1.0000000': 'Review send',
        '5.000001': 'Insufficient funds',
        '4.999999': 'Review send',
        '5': 'Review send',
      }, _evmRecipient);
      expect(blockchain.estimates, 0);
      await close(tester);
    });

    testWidgets('checks the network cost of the native token', (tester) async {
      await open(tester, eth);
      // It costs 0.000021
      await expectTitles(tester, {
        '1': 'Review send',
        '1.999979': 'Review send',
        '1.999979000000000001': noGas,
        '1.9999999': noGas,
        '2': 'Review send',
        '2.000000000000000001': 'Insufficient funds',
        '0.0000000000000000001': 'Too many decimals',
      }, _evmRecipient);
      // One without the address and one with it
      expect(blockchain.estimates, 2);
      await close(tester);
    });

    testWidgets('the maximum must be over the network cost', (tester) async {
      blockchain.nativeBalance = units('0.000021', 18);
      await open(tester, eth);
      await tapMax(tester);
      expect(title(tester), noGas);
      await close(tester);
    });

    testWidgets('checks the amount on Solana', (tester) async {
      await http.runWithClient(() async {
        await open(tester, _usdc);
        await expectTitles(tester, {
          '0.0000001': 'Too many decimals',
          '100.000001': 'Insufficient funds',
          '100': 'Review send',
        }, recipient);
        await close(tester);

        // The list says 1.5 but there is 1
        await open(tester, _sol);
        await expectTitles(tester, {
          '0.0000000001': 'Too many decimals',
          '1.000000001': 'Insufficient funds',
          '1': 'Review send',
        }, recipient);
        await tapMax(tester);
        final page = reviewed(tester);
        expect(page.isMaxSend, isTrue);
        expect(page.sendTokenData.quantity?.numeric, '1');
        await close(tester);
      }, () => FakeSolanaRpc.usdc().client);
    });

    testWidgets('a Solana token without an account has no funds', (
      tester,
    ) async {
      final rpc = FakeSolanaRpc.usdc()..accounts.remove(senderUsdc);
      await http.runWithClient(() async {
        await open(tester, _usdc);
        await enterAmount(tester, '1');
        expect(title(tester), 'Insufficient funds');
        await close(tester);
      }, () => rpc.client);
    });

    testWidgets('a failed read on Solana lets the user continue', (
      tester,
    ) async {
      final rpc = FakeSolanaRpc.usdc()
        ..failingMethods.add('getMultipleAccounts');
      await http.runWithClient(() async {
        await open(tester, _usdc);
        await enterAmount(tester, '1000');
        await enterAddress(tester, recipient);
        expect(title(tester), 'Review send');
        await close(tester);
      }, () => rpc.client);
    });

    for (final token in [eth, usdc]) {
      testWidgets('uses the current balance of ${token.symbol}', (
        tester,
      ) async {
        // More than in the list
        blockchain
          ..nativeBalance = units('10', 18)
          ..tokenBalance = units('10', 6);
        await open(tester, token);
        await enterAddress(tester, _evmRecipient);
        await enterAmount(tester, '7');
        expect(title(tester), 'Review send');
        await tapMax(tester);
        expect(reviewed(tester).sendTokenData.quantity?.numeric, '10');
        await close(tester);

        // Less than in the list
        blockchain
          ..nativeBalance = units('1', 18)
          ..tokenBalance = units('1', 6);
        await open(tester, token);
        await enterAddress(tester, _evmRecipient);
        await enterAmount(tester, '1.5');
        expect(title(tester), 'Insufficient funds');
        await tapMax(tester);
        final page = reviewed(tester);
        expect(page.isMaxSend, isTrue);
        // The review screen subtracts the gas from it
        expect(page.sendTokenData.quantity?.numeric, '1');
        await close(tester);
      });

      testWidgets('continues if nothing can be read for ${token.symbol}', (
        tester,
      ) async {
        blockchain
          ..nativeBalance = null
          ..tokenBalance = null
          ..estimateError = Exception('No connection');
        await open(tester, token);
        await enterAddress(tester, _evmRecipient);
        await enterAmount(tester, '1000');
        expect(title(tester), 'Review send');
        await tapMax(tester);
        expect(reviewed(tester).sendData.amount, token.quantity?.numeric);
        await close(tester);
      });
    }

    testWidgets('Max follows a balance read later, other amounts do not', (
      tester,
    ) async {
      for (final isMax in [true, false]) {
        final blocker = blockchain.balanceBlocker = Completer();
        blockchain.tokenBalance = units('3', 6);
        await open(tester, usdc);
        await enterAddress(tester, _evmRecipient);
        isMax ? await tapMax(tester) : await enterAmount(tester, '5');
        expect(title(tester), 'Loading');
        blocker.complete();
        await settle(tester);
        expect(title(tester), isMax ? 'Review send' : 'Insufficient funds');
        if (isMax) expect(reviewed(tester).sendData.amount, '3');
        await close(tester);
      }
    });

    testWidgets('funds that arrive later enable the button', (tester) async {
      await open(tester, usdc);
      await enterAddress(tester, _evmRecipient);
      await enterAmount(tester, '7');
      expect(title(tester), 'Insufficient funds');
      blockchain.tokenBalance = units('8', 6);
      await tester.pump(const Duration(seconds: 10));
      await settle(tester);
      expect(title(tester), 'Review send');
      await close(tester);
    });

    testWidgets('unknown decimals do not block', (tester) async {
      await open(
        tester,
        TokenBalance(
          symbol: 'NEW',
          chainId: _evmChainId,
          address: '$_evmChainId:$_evmRecipient',
        ),
      );
      await enterAddress(tester, _evmRecipient);
      await enterAmount(tester, '0.0000001');
      expect(title(tester), 'Review send');
      await tapMax(tester);
      expect(tester.takeException(), isNull);
      await close(tester);
    });

    testWidgets('ignores the network cost of a previous address', (
      tester,
    ) async {
      const contract = '0x3333333333333333333333333333333333333333';
      final late = Completer<BigInt>();
      blockchain.gasTo[contract] = late.future;
      await open(tester, eth);
      await enterAmount(tester, '1.9999');
      await enterAddress(tester, contract);
      await enterAddress(tester, _evmRecipient);
      expect(title(tester), 'Review send');

      late.complete(BigInt.from(1000000));
      await settle(tester);
      expect(title(tester), 'Review send');
      // It's the cost of that address
      await enterAddress(tester, contract);
      expect(title(tester), noGas);
      await close(tester);
    });

    group('recipient', () {
      const ownAddress = 'Can\'t send to your own address';
      const notWallet = 'Not a wallet address';
      // The base point of the curve
      final newWallet = base58.encode(
        Uint8List(32)
          ..fillRange(0, 32, 0x66)
          ..[0] = 0x58,
      );

      testWidgets('can be the own address except for a Solana token', (
        tester,
      ) async {
        final rpc = FakeSolanaRpc.usdc();
        await http.runWithClient(() async {
          await open(tester, _usdc);
          rpc.requests.clear();
          await enterAmount(tester, '1');
          await enterAddress(tester, sender);
          expect(title(tester), ownAddress);
          expect(rpc.requests, isEmpty);
          // The problems of the amount are shown first
          await enterAmount(tester, '101');
          expect(title(tester), 'Insufficient funds');
          await close(tester);

          await open(tester, _sol);
          await enterAmount(tester, '0.5');
          await enterAddress(tester, sender);
          expect(title(tester), 'Review send');
          await close(tester);
        }, () => rpc.client);

        for (final token in [eth, usdc]) {
          await open(tester, token);
          await enterAmount(tester, '1');
          await enterAddress(tester, _evmSender);
          expect(title(tester), 'Review send');
          await close(tester);
        }
      });

      for (final token in [_sol, _usdc]) {
        testWidgets('must be a wallet for ${token.symbol}', (tester) async {
          final rpc = FakeSolanaRpc.usdc()
            ..accounts[tokenProgram] = FakeAccount(
              owner: 'BPFLoader2111111111111111111111111111111111',
              data: Uint8List(0),
              executable: true,
            );
          await http.runWithClient(() async {
            await open(tester, token);
            await enterAmount(tester, '0.5');
            for (final (address, expected) in [
              (usdcMint, notWallet),
              (recipientUsdc, notWallet),
              (tokenProgram, notWallet),
              (recipient, 'Review send'),
              // Nobody could move the tokens of a new account
              (offCurveRecipient, token == _usdc ? notWallet : 'Review send'),
              // A wallet without an account
              (newWallet, 'Review send'),
            ]) {
              await enterAddress(tester, address);
              expect(title(tester), expected, reason: address);
            }

            // It isn't read again
            rpc.requests.clear();
            await enterAddress(tester, usdcMint);
            await enterAmount(tester, '0.6');
            expect(title(tester), notWallet);
            expect(rpc.requests, isEmpty);
            await enterAmount(tester, '1000');
            expect(title(tester), 'Insufficient funds');
            await close(tester);
          }, () => rpc.client);
        });
      }

      testWidgets('off curve can have an account for the token', (
        tester,
      ) async {
        final rpc = FakeSolanaRpc.usdc()
          ..accounts[offCurveRecipientUsdc] = fakeTokenAccount(
            mint: usdcMint,
            owner: offCurveRecipient,
          );
        await http.runWithClient(() async {
          await open(tester, _usdc);
          await enterAmount(tester, '1');
          await enterAddress(tester, offCurveRecipient);
          expect(title(tester), 'Review send');
          await close(tester);
        }, () => rpc.client);
      });

      testWidgets('ignores a late answer for another address', (tester) async {
        final blocker = Completer<void>();
        final rpc = FakeSolanaRpc.usdc();
        await http.runWithClient(() async {
          await open(tester, _sol);
          await enterAmount(tester, '0.5');
          rpc.onRequest = (_) => blocker.future;
          await enterAddress(tester, usdcMint);
          expect(title(tester), 'Loading');
          rpc.onRequest = null;
          await enterAddress(tester, recipient);
          expect(title(tester), 'Review send');
          blocker.complete();
          await settle(tester);
          expect(title(tester), 'Review send');
          await enterAddress(tester, usdcMint);
          expect(title(tester), notWallet);
          await close(tester);
        }, () => rpc.client);
      });

      testWidgets('is not blocked by a failed read, which is repeated', (
        tester,
      ) async {
        final rpc = FakeSolanaRpc.usdc();
        await http.runWithClient(() async {
          await open(tester, _usdc);
          await enterAmount(tester, '1');
          rpc.failingMethods.add('getMultipleAccounts');
          await enterAddress(tester, usdcMint);
          expect(title(tester), 'Review send');

          rpc.failingMethods.clear();
          await tester.pump(const Duration(seconds: 10));
          await settle(tester);
          expect(title(tester), notWallet);
          await close(tester);
        }, () => rpc.client);
      });
    });

    group('Max', () {
      String amount(WidgetTester tester) => tester
          .widget<TextFormField>(find.byType(TextFormField).first)
          .controller!
          .text;

      Future<void> refresh(WidgetTester tester) async {
        await tester.pump(const Duration(seconds: 10));
        await settle(tester);
      }

      /// Opens the review screen of the send, checks the amount that it shows
      /// before and after it's prepared, and returns the request.
      Future<SessionRequestParams> review(
        WidgetTester tester, {
        required String chainId,
        required String before,
        String? after,
      }) async {
        final page = reviewed(tester);
        expect(page.sendData.amount, before);
        final text = '$before ${page.sendTokenData.symbol} ';
        await pumpPage(tester, page, chainId);
        expect(find.text(text), findsOneWidget);
        await settle(tester);
        expect(canSend(tester), isTrue);
        final prepared = '${after ?? before} ${page.sendTokenData.symbol} ';
        expect(find.text(prepared), findsOneWidget);
        sendButton(tester).onTap!();
        await settle(tester);
        await close(tester);
        return modal.requests.single;
      }

      testWidgets('of ETH is the amount of the review screen', (tester) async {
        // 2 minus 0.000021 and its margin
        await open(tester, eth);
        await tapMax(tester);
        expect(amount(tester), '1.9999769');
        await enterAddress(tester, _evmRecipient);
        expect(title(tester), 'Review send');
        final request = await review(
          tester,
          chainId: _evmChainId,
          before: '1.9999769',
        );
        final transaction = (request.params as List).single as Map;
        expect(BigInt.parse(transaction['value']), units('1.9999769', 18));
      });

      testWidgets('of ETH uses the current cost when reviewed', (tester) async {
        await open(tester, eth);
        await tapMax(tester);
        await enterAddress(tester, _evmRecipient);
        blockchain.gas = BigInt.from(42000);
        await review(
          tester,
          chainId: _evmChainId,
          before: '1.9999769',
          after: '1.9999538',
        );
      });

      testWidgets('of SOL is the amount of the review screen', (tester) async {
        final rpc = FakeSolanaRpc.usdc()..checksBalances = true;
        await http.runWithClient(() async {
          // 1 minus the fee, 0.00002, and the minimum balance, 0.00089088
          await open(tester, _sol);
          await tapMax(tester);
          expect(amount(tester), '0.99908912');
          await enterAddress(tester, recipient);
          expect(title(tester), 'Review send');
          await review(tester, chainId: solanaChainId, before: '0.99908912');
          final data = decodeInstructions(rpc.simulated.last).single.data;
          expect(readU64(data, 4), units('0.99908912', 9));
        }, () => rpc.client);
      });

      testWidgets('of a token is the whole balance', (tester) async {
        await http.runWithClient(() async {
          for (final (token, balance, address) in [
            (usdc, '5', _evmRecipient),
            (_usdc, '100', recipient),
          ]) {
            await open(tester, token);
            await tapMax(tester);
            expect(amount(tester), balance);
            await enterAddress(tester, address);
            await review(tester, chainId: token.chainId!, before: balance);
          }
        }, () => FakeSolanaRpc.usdc().client);
      });

      testWidgets('follows the balance and the cost', (tester) async {
        final blocker = blockchain.estimateBlocker = Completer();
        await open(tester, eth);
        await tapMax(tester);
        expect(amount(tester), '2');
        blocker.complete();
        await settle(tester);
        expect(amount(tester), '1.9999769');

        blockchain.gas = BigInt.from(42000);
        await refresh(tester);
        expect(amount(tester), '1.9999538');
        blockchain.nativeBalance = units('3', 18);
        await refresh(tester);
        expect(amount(tester), '2.9999538');

        // Each recipient may have a different cost
        blockchain.gasTo[_evmRecipient] = Future.value(BigInt.from(21000));
        await enterAddress(tester, _evmRecipient);
        expect(amount(tester), '2.9999769');
        await close(tester);
      });

      testWidgets('ends when the amount is edited', (tester) async {
        await open(tester, eth);
        await enterAddress(tester, _evmRecipient);
        await tapMax(tester);
        await enterAmount(tester, '1.99997');
        // The same text again isn't the one of the button
        await enterAmount(tester, '1.9999769');
        blockchain.gas = BigInt.from(21001);
        await refresh(tester);
        expect(amount(tester), '1.9999769');
        expect(reviewed(tester).isMaxSend, isFalse);
        await close(tester);
      });

      testWidgets('without funds for the cost keeps the balance', (
        tester,
      ) async {
        // With the margin it needs more than 0.0000231
        for (final (balance, isEnough) in [
          ('0.0000231', false),
          ('0.000023100000000001', true),
        ]) {
          blockchain.nativeBalance = units(balance, 18);
          await open(tester, eth);
          await enterAddress(tester, _evmRecipient);
          await tapMax(tester);
          expect(amount(tester), isEnough ? '0.000000000000000001' : balance);
          expect(title(tester), isEnough ? 'Review send' : noGas);
          await close(tester);
        }

        final rpc = FakeSolanaRpc.usdc()
          ..accounts[sender] = FakeAccount.wallet(lamports: 900000);
        await http.runWithClient(() async {
          await open(tester, _sol);
          await enterAddress(tester, recipient);
          await tapMax(tester);
          expect(amount(tester), '0.0009');
          expect(title(tester), 'Not enough SOL for the network cost');
          await close(tester);
        }, () => rpc.client);
      });

      testWidgets('is also the whole balance typed by hand', (tester) async {
        await open(tester, eth);
        await enterAddress(tester, _evmRecipient);
        await enterAmount(tester, '2');
        expect(title(tester), 'Review send');
        await review(
          tester,
          chainId: _evmChainId,
          before: '2',
          after: '1.9999769',
        );
      });

      testWidgets('is forgotten after going back', (tester) async {
        await open(tester, eth);
        await enterAddress(tester, _evmRecipient);
        await tapMax(tester);
        await pumpPage(tester, reviewed(tester), _evmChainId);
        await settle(tester);

        await open(tester, eth);
        expect(amount(tester), isEmpty);
        await enterAddress(tester, _evmRecipient);
        await enterAmount(tester, '1');
        expect(reviewed(tester).isMaxSend, isFalse);
        await close(tester);
      });
    });

    group('loader', () {
      const notWallet = 'Not a wallet address';

      for (final (address, expected) in [
        (recipient, 'Review send'),
        (usdcMint, notWallet),
      ]) {
        testWidgets('is shown until the recipient is read: $expected', (
          tester,
        ) async {
          final semantics = tester.ensureSemantics();
          final rpc = FakeSolanaRpc.usdc();
          await http.runWithClient(() async {
            await open(tester, _usdc);
            await enterAmount(tester, '1');
            final size = tester.getSize(find.byType(SecondaryButton));
            final blocker = Completer<void>();
            rpc.onRequest = (_) => blocker.future;
            await enterAddress(tester, address);
            expect(title(tester), 'Loading');
            expect(tester.getSize(find.byType(PrimaryButton)), size);
            expect(find.bySemanticsLabel(RegExp('Loading')), findsOneWidget);

            // A known problem is shown instead
            await enterAmount(tester, '0.0000001');
            expect(title(tester), 'Too many decimals');
            await enterAmount(tester, '1');
            expect(title(tester), 'Loading');

            blocker.complete();
            await settle(tester);
            expect(title(tester), expected);
            await close(tester);
          }, () => rpc.client);
          semantics.dispose();
        });
      }

      testWidgets('is not shown when the recipient is read again', (
        tester,
      ) async {
        final rpc = FakeSolanaRpc.usdc();
        await http.runWithClient(() async {
          await open(tester, _usdc);
          await enterAmount(tester, '1');
          var blocker = Completer<void>();
          rpc.onRequest = (_) => blocker.future;
          rpc.failingMethods.add('getMultipleAccounts');
          await enterAddress(tester, recipient);
          expect(title(tester), 'Loading');
          blocker.complete();
          await settle(tester);
          expect(title(tester), 'Review send');

          // The retry, and then a refresh of the balance
          for (var i = 0; i < 2; i++) {
            blocker = Completer();
            rpc.requests.clear();
            await tester.pump(const Duration(seconds: 10));
            await settle(tester);
            expect(rpc.requests, isNotEmpty);
            expect(title(tester), 'Review send');
            rpc.failingMethods.clear();
            blocker.complete();
            await settle(tester);
            expect(title(tester), 'Review send');
          }
          await close(tester);
        }, () => rpc.client);
      });

      testWidgets('has one time limit for all the requests of a check', (
        tester,
      ) async {
        final rpc = FakeSolanaRpc.usdc();
        await http.runWithClient(() async {
          await open(tester, _usdc);
          await enterAmount(tester, '1');
          // The first request answers, the second one never does
          rpc.onRequest = (_) => rpc.requests.length == 1
              ? Future.delayed(const Duration(seconds: 3))
              : Completer<void>().future;
          rpc.requests.clear();
          await enterAddress(tester, offCurveRecipient);
          await tester.pump(const Duration(milliseconds: 3500));
          expect(rpc.requests, hasLength(2));
          expect(title(tester), 'Loading');
          await tester.pump(const Duration(milliseconds: 500));
          expect(title(tester), 'Review send');
          await close(tester);
          await tester.pump(const Duration(seconds: 4));
        }, () => rpc.client);
      });

      for (final token in [eth, usdc, _usdc]) {
        final isSolana = token == _usdc;
        final name = '${token.symbol} on ${isSolana ? 'Solana' : 'EVM'}';
        testWidgets('is shown until the first balance of $name', (
          tester,
        ) async {
          final rpc = FakeSolanaRpc.usdc();
          await http.runWithClient(() async {
            for (final answers in [true, false]) {
              final blocker = Completer<void>();
              blockchain.balanceBlocker = blocker;
              rpc.onRequest = (_) => blocker.future;
              await open(tester, token);
              await enterAmount(tester, '1000');
              expect(title(tester), 'Add address');
              await enterAddress(tester, isSolana ? recipient : _evmRecipient);
              expect(title(tester), 'Loading');
              if (answers) {
                blocker.complete();
                await settle(tester);
                expect(title(tester), 'Insufficient funds');
              } else {
                await tester.pump(const Duration(seconds: 4));
                expect(title(tester), 'Review send');
              }

              // Not in the next ones
              blockchain.balanceBlocker = Completer();
              rpc.onRequest = (_) => Completer<void>().future;
              await enterAmount(tester, '1');
              await tester.pump(const Duration(seconds: 10));
              await settle(tester);
              expect(title(tester), 'Review send');
              await close(tester);
              await tester.pump(const Duration(seconds: 4));
            }
          }, () => rpc.client);
        });
      }

      testWidgets('is shown until the first network cost', (tester) async {
        final blocker = blockchain.estimateBlocker = Completer();
        await open(tester, eth);
        await enterAmount(tester, '1.9999999');
        await enterAddress(tester, _evmRecipient);
        expect(title(tester), 'Loading');
        blocker.complete();
        await settle(tester);
        expect(title(tester), noGas);
        await close(tester);
      });
    });

    for (final scale in [1.0, 2.0, 3.0]) {
      testWidgets('titles fit in a small phone with text x$scale', (
        tester,
      ) async {
        tester.view
          ..physicalSize = const Size(320, 640)
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await pumpPage(
          tester,
          MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: const SizedBox(
              width: 280,
              height: 48,
              child: SecondaryButton(title: noGas),
            ),
          ),
          _evmChainId,
        );
        final button = tester.getRect(find.byType(SecondaryButton));
        final text = tester.getRect(find.text(noGas));
        expect(button.contains(text.topLeft), isTrue);
        expect(button.contains(text.bottomRight), isTrue);
      });
    }
  });

  group('Network change', () {
    const base = 'eip155:8453';
    const polygon = 'eip155:137';
    TokenBalance usdcOf(String chainId) => _token(
      'USDC$chainId',
      chainId: chainId,
      address: '$chainId:$_evmRecipient',
      numeric: '5',
    );

    setUp(() => blockchain.tokenBalance = BigInt.from(5000000));

    Future<void> fill(WidgetTester tester) async {
      await tester.enterText(find.byType(TextFormField).first, '2');
      await tester.enterText(find.byType(TextFormField).last, _evmRecipient);
      await settle(tester);
    }

    void expectNetwork(WidgetTester tester, String chainId) {
      final buttons = tester.widgetList<NetworkButton>(
        find.byType(NetworkButton),
      );
      expect(buttons, isNotEmpty);
      for (final button in buttons) {
        expect(button.chainInfo?.chainId, chainId);
      }
    }

    for (final (previous, current) in [
      (solanaChainId, base),
      (base, polygon),
    ]) {
      testWidgets('from $previous to $current sends in the last', (
        tester,
      ) async {
        final old = previous == base ? usdcOf(base) : _usdc;
        blockchain
          ..evmChainId = current
          ..tokensList = [old]
          ..selectedSendToken = old
          ..loadedTokens[current] = Future.value([usdcOf(current)]);
        await pumpPage(tester, const SendPage(), current);
        await settle(tester);
        await fill(tester);
        expectNetwork(tester, current);
        expect(find.textContaining('USDC$current'), findsOneWidget);
        sendButton(tester).onTap!();
        final review = stack.pushed.single as PreviewSendPage;
        expect(review.sendTokenData.chainId, current);

        await pumpPage(tester, review, current);
        await settle(tester);
        expectNetwork(tester, current);
        await tester.tap(find.byType(PrimaryButton));
        await settle(tester);
        expect(modal.requestedNetworks, [current]);
        await close(tester);
      });
    }

    testWidgets('a token of the same network is kept', (tester) async {
      final eth = _token('ETH', chainId: base, decimals: '18', numeric: '2');
      blockchain
        ..evmChainId = base
        ..tokensList = [usdcOf(base), eth]
        ..selectedSendToken = usdcOf(base);
      await pumpPage(tester, const SendPage(), base);
      await settle(tester);
      expect(find.textContaining('USDC$base'), findsOneWidget);
      await close(tester);
    });

    testWidgets('a late list of the previous network is ignored', (
      tester,
    ) async {
      final late = Completer<List<TokenBalance>>();
      blockchain
        ..evmChainId = polygon
        ..loadedTokens[base] = late.future
        ..loadedTokens[polygon] = Future.value([usdcOf(polygon)]);
      await pumpPage(tester, const SendPage(), base);
      await settle(tester);
      expect(find.byType(TextFormField), findsNothing);
      modal.selectNetwork(polygon);
      await settle(tester);
      late.complete([usdcOf(base)]);
      await settle(tester);
      expect(find.textContaining('USDC$polygon'), findsOneWidget);
      expect(find.textContaining('USDC$base'), findsNothing);
      await close(tester);
    });

    testWidgets('a failed list can be loaded again', (tester) async {
      blockchain
        ..evmChainId = base
        ..tokensList = [_usdc]
        ..selectedSendToken = _usdc
        ..loadedTokens[base] = (Future.error(Exception())..ignore());
      await pumpPage(tester, const SendPage(), base);
      await settle(tester);
      expect(find.text('Couldn\'t load your tokens'), findsOneWidget);
      expect(find.byType(TextFormField), findsNothing);

      blockchain.loadedTokens[base] = Future.value([usdcOf(base)]);
      await tester.tap(find.text('Try again'));
      await settle(tester);
      expect(find.textContaining('USDC$base'), findsOneWidget);
      await close(tester);
    });

    testWidgets('a network without tokens has nothing to send', (tester) async {
      blockchain.tokensList = [];
      await pumpPage(tester, const SendPage(), base);
      await settle(tester);
      expect(find.text('No tokens in this network'), findsOneWidget);
    });

    testWidgets('with Send open starts again', (tester) async {
      blockchain
        ..evmChainId = base
        ..tokensList = [usdcOf(base)]
        ..loadedTokens[polygon] = Future.value([usdcOf(polygon)]);
      await pumpPage(tester, const SendPage(), base);
      await settle(tester);
      await fill(tester);
      expect(canSend(tester), isTrue);

      blockchain.evmChainId = polygon;
      modal.selectNetwork(polygon);
      await settle(tester);
      expect(find.textContaining('USDC$base'), findsNothing);
      expect(find.textContaining('USDC$polygon'), findsOneWidget);
      expect(find.text('Add amount'), findsOneWidget);
      expectNetwork(tester, polygon);
      await close(tester);
    });

    Future<void> review(WidgetTester tester) async {
      blockchain.evmChainId = base;
      await pumpPage(
        tester,
        PreviewSendPage(
          sendData: SendData(amount: '2', address: _evmRecipient),
          sendTokenData: usdcOf(base),
          networkTokenData: null,
        ),
        base,
      );
      await settle(tester);
      expect(canSend(tester), isTrue);
    }

    testWidgets('with Review open blocks the send', (tester) async {
      await review(tester);
      modal.selectNetwork(polygon);
      await settle(tester);
      expect(canSend(tester), isFalse);
      expectHighlighted(tester, 'The network changed');
      expectNetwork(tester, base);

      modal.selectNetwork(base);
      await settle(tester);
      expect(canSend(tester), isTrue);
      expect(find.textContaining('The network changed'), findsNothing);
      await close(tester);
    });

    testWidgets('during a request waits for its answer', (tester) async {
      await review(tester);
      await tester.tap(find.byType(PrimaryButton));
      await settle(tester);
      modal.selectNetwork(polygon);
      await settle(tester);
      expect(find.textContaining('The network changed'), findsNothing);

      modal.answer.completeError(const JsonRpcError(code: 5000, message: 'No'));
      await settle(tester);
      expect(canSend(tester), isFalse);
      expectHighlighted(tester, 'The network changed');
      expect(modal.requestedNetworks, [base]);
      await close(tester);
    });

    testWidgets('just before the request cancels it', (tester) async {
      final rpc = FakeSolanaRpc({
        sender: FakeAccount.wallet(lamports: 1500000000),
        recipient: FakeAccount.wallet(),
      });
      await http.runWithClient(() async {
        await pumpPage(
          tester,
          PreviewSendPage(
            sendData: SendData(amount: '0.1', address: recipient),
            sendTokenData: _sol,
            networkTokenData: _sol,
          ),
          solanaChainId,
        );
        await settle(tester);
        await tester.tap(find.byType(PrimaryButton));
        modal.selectNetwork(base);
        await settle(tester);
        expect(modal.requests, isEmpty);
        expect(toasts.texts(ToastType.error), [
          contains('The network changed'),
        ]);
        await close(tester);
      }, () => rpc.client);
    });

    testWidgets('changes the tokens of the selector', (tester) async {
      final late = Completer<List<TokenBalance>>();
      blockchain
        ..tokensList = [_usdc]
        ..loadedTokens[base] = late.future
        ..loadedTokens[polygon] = Future.value([usdcOf(polygon)]);
      await pumpPage(tester, const SelectTokenPage(), base);
      await settle(tester);
      expect(find.text('USDC'), findsNothing);
      modal.selectNetwork(polygon);
      await settle(tester);
      late.complete([usdcOf(base)]);
      await settle(tester);
      expect(find.text('USDC$polygon'), findsOneWidget);
      expect(find.text('USDC$base'), findsNothing);
    });

    testWidgets('does not change the override tokens', (tester) async {
      await pumpPage(
        tester,
        SelectTokenPage(overrideTokens: [usdcOf(base)]),
        base,
      );
      await settle(tester);
      modal.selectNetwork(polygon);
      await settle(tester);
      expect(find.text('USDC$base'), findsOneWidget);
    });

    for (final isError in [false, true]) {
      testWidgets('a late list after leaving the wallet, error: $isError', (
        tester,
      ) async {
        final late = Completer<List<TokenBalance>>();
        blockchain.loadedTokens[base] = late.future;
        await pumpPage(tester, const WalletFeaturesPage(), base);
        await settle(tester);
        await close(tester);
        isError ? late.completeError(Exception()) : late.complete([]);
        await settle(tester);
        expect(tester.takeException(), isNull);
      });

      test('the service keeps the last list, error: $isError', () async {
        final late = Completer<http.Response>();
        http.Response answer(String chainId) => http.Response(
          '{"balances": [{"symbol": "USDC", "chainId": "$chainId"}]}',
          200,
        );
        final client = MockClient(
          (request) async => request.url.queryParameters['chainId'] == base
              ? late.future
              : answer(polygon),
        );
        await http.runWithClient(() async {
          final service = BlockChainService(core: _FakeCore());
          Future<Object?> load(String chainId) async {
            try {
              return await service.getTokenBalance(
                address: _evmSender,
                caip2Chain: chainId,
              );
            } catch (_) {
              return null;
            }
          }

          final previous = load(base);
          await load(polygon);
          late.complete(isError ? http.Response('', 500) : answer(base));
          await previous;
          expect(service.tokensList?.single.chainId, polygon);
        }, () => client);
      });
    }

    testWidgets('the modal forgets the token', (tester) async {
      GetIt.I.registerSingleton<IMagicService>(_FakeMagic());
      await tester.pumpWidget(const SizedBox());
      final appKitModal = ReownAppKitModal(
        context: tester.element(find.byType(SizedBox)),
        appKit: _FakeAppKit(),
      );
      blockchain.selectedSendToken = usdcOf(base);
      // Notifies without a network, since the project id isn't valid
      await appKitModal.init();
      expect(blockchain.selectedSendToken, isNull);
    });
  });

  group('Displayed amounts', () {
    setUp(() {
      blockchain.tokensList = [
        _token(
          'USDC',
          chainId: _evmChainId,
          numeric: '30384.000000',
          value: 30384,
        ),
        _token(
          'ETH',
          chainId: _evmChainId,
          numeric: '0.000280591234567890',
          value: 0.716,
        ),
        _token('DUST', chainId: _evmChainId, numeric: '0.004', value: 0.004),
        _token('NEW', chainId: _evmChainId, numeric: '1.189', value: null),
      ];
    });

    void expectTokens() {
      for (final text in [
        '30,384 USDC',
        r'$30,384.00',
        '0.0002805 ETH',
        r'$0.72',
        '0.004 DUST',
        r'<$0.01',
        '1.18 NEW',
        r'$_.__',
      ]) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
    }

    /// The total is the only text with the size of a title.
    List<String?> total(WidgetTester tester) => tester
        .widgetList<RichText>(find.byType(RichText))
        .map((widget) => (widget.text as TextSpan).children)
        .nonNulls
        .where((spans) => spans.first.style?.fontSize == 38.0)
        .single
        .map((span) => (span as TextSpan).text)
        .toList();

    testWidgets('in the wallet', (tester) async {
      await pumpPage(tester, const WalletFeaturesPage(), _evmChainId);
      await settle(tester);
      expectTokens();
      expect(total(tester), [r'$30,384', '.72']);
    });

    for (final (value, integer, decimals) in [
      (30.384, r'$30', '.38'),
      (0.0, r'$0', '.00'),
      (0.004, r'<$0', '.01'),
    ]) {
      testWidgets('in the wallet total of $value', (tester) async {
        blockchain.tokensList = [
          _token('USDC', chainId: _evmChainId, value: value),
        ];
        await pumpPage(tester, const WalletFeaturesPage(), _evmChainId);
        await settle(tester);
        expect(total(tester), [integer, decimals]);
      });
    }

    testWidgets('in the list of tokens', (tester) async {
      await pumpPage(tester, const SelectTokenPage(), _evmChainId);
      await settle(tester);
      expectTokens();
    });

    testWidgets('in the activity', (tester) async {
      final activity = Activity.fromJson({
        'metadata': {
          'operationType': 'trade',
          'minedAt': '2026-01-01T00:00:00Z',
          'status': 'confirmed',
        },
        'transfers': [
          {
            'fungible_info': {'symbol': 'USDC'},
            'quantity': {'numeric': '30384.000000'},
          },
          {
            'fungible_info': {'symbol': 'ETH'},
            'quantity': {'numeric': '0.000280591234567890'},
          },
        ],
      });
      await pumpPage(tester, ActivityListItem(activity: activity), _evmChainId);
      expect(find.text('30,384 USDC → 0.0002805 ETH'), findsOneWidget);
    });

    testWidgets('in the send page, where max is the exact balance', (
      tester,
    ) async {
      const balance = '30384.123456';
      blockchain.tokenBalance = SolanaSendBuilder.parseUnits(balance, 6);
      blockchain.selectedSendToken = _token(
        'USDC',
        chainId: _evmChainId,
        address: '$_evmChainId:$_evmRecipient',
        numeric: balance,
      );
      await pumpPage(tester, const SendPage(), _evmChainId);
      expect(find.text('30,384.12'), findsOneWidget);
      expect(find.text(r'$0.00'), findsOneWidget);

      await tester.tap(find.text(' Max '));
      await tester.enterText(find.byType(TextFormField).last, _evmRecipient);
      await settle(tester);
      expect(find.text(balance), findsOneWidget);
      expect(find.text(r'$30,384.12'), findsOneWidget);
      await tester.tap(find.byType(PrimaryButton));
      final page = stack.pushed.single as PreviewSendPage;
      expect(page.sendData.amount, balance);
      await close(tester);
    });
  });
}
