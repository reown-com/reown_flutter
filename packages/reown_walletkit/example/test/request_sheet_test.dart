import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:kadena_dart_sdk/kadena_dart_sdk.dart';
// Not exported by reown_walletkit.
// ignore: depend_on_referenced_packages
import 'package:reown_core/store/i_generic_store.dart';
import 'package:reown_walletkit/reown_walletkit.dart';
import 'package:reown_walletkit_wallet/dependencies/bottom_sheet/bottom_sheet_listener.dart';
import 'package:reown_walletkit_wallet/dependencies/bottom_sheet/bottom_sheet_service.dart';
import 'package:reown_walletkit_wallet/dependencies/bottom_sheet/i_bottom_sheet_service.dart';
import 'package:reown_walletkit_wallet/dependencies/chain_services/kadena_service.dart';
import 'package:reown_walletkit_wallet/dependencies/chain_services/solana_service.dart';
import 'package:reown_walletkit_wallet/dependencies/chain_services/solana_service_2.dart';
import 'package:reown_walletkit_wallet/dependencies/i_walletkit_service.dart';
import 'package:reown_walletkit_wallet/dependencies/key_service/chain_key.dart';
import 'package:reown_walletkit_wallet/dependencies/key_service/i_key_service.dart';
import 'package:reown_walletkit_wallet/models/chain_data.dart';
import 'package:reown_walletkit_wallet/utils/methods_utils.dart';
import 'package:reown_walletkit_wallet/utils/test_ids.dart';
import 'package:reown_walletkit_wallet/widgets/wc_connection_request/verify_section.dart';
import 'package:reown_walletkit_wallet/widgets/wc_request_modal/wc_request_modal.dart';
import 'package:solana_web3/solana_web3.dart' as solana;
import 'package:toastification/toastification.dart';

const _topic = 'topic';

class _FakeStore<T> extends Fake implements IGenericStore<T> {
  final List<T> items = [];

  @override
  List<T> getAll() => List.of(items);
}

const _peer = ConnectionMetadata(
  publicKey: '',
  metadata: PairingMetadata(
    name: 'Test dapp',
    description: '',
    url: 'https://dapp.example.com/app',
    icons: [],
  ),
);

class _FakeSessions extends Fake implements ISessions {
  @override
  SessionData? get(String key) => SessionData(
        topic: key,
        pairingTopic: '',
        relay: Relay('irn'),
        expiry: 0,
        acknowledged: true,
        controller: '',
        namespaces: const {},
        self: _peer,
        peer: _peer,
      );
}

class _FakeWalletKit extends Fake implements ReownWalletKit {
  final List<JsonRpcResponse> responses = [];
  int redirects = 0;

  /// Completes when the "relay" confirms the answer.
  Completer<void> relay = Completer<void>();

  @override
  final _FakeStore<SessionRequest> pendingRequests = _FakeStore();

  @override
  final ISessions sessions = _FakeSessions();

  @override
  final Event<SessionRequestEvent> onSessionRequest = Event();

  @override
  void registerEventEmitter({required String chainId, required String event}) {}

  @override
  void registerRequestHandler({
    required String chainId,
    required String method,
    dynamic Function(String, dynamic)? handler,
  }) {}

  @override
  Future<void> respondSessionRequest({
    required String topic,
    required JsonRpcResponse response,
  }) {
    responses.add(response);
    return relay.future;
  }

  @override
  Future<bool> redirectToDapp({
    required String topic,
    required Redirect? redirect,
  }) async {
    redirects++;
    // No dapp to open: the wallet shows its result toast instead.
    throw const ReownSignError(code: 0, message: 'no redirect');
  }
}

class _FakeWalletKitService extends Fake implements IWalletKitService {
  _FakeWalletKitService(this.walletKit);

  @override
  final ReownWalletKit walletKit;
}

class _FakeKeyService extends Fake implements IKeyService {
  // A throwaway Solana key, or a public test vector from kadena_dart_sdk.
  @override
  List<ChainKey> getKeysForChain(String value) => [
        ChainKey(
          chains: [value],
          privateKey: value.startsWith('solana')
              ? base58.encode(solana.Keypair.generateSync().seckey)
              : '30eace3480165c443d206511d191d0fb60f5a86f8da5592e4f35e06ffef4bb49',
          publicKey:
              '049bce6f327763d0da82e20cd61972cd98f2737eb29de5bea6afd08370b1fce2',
          address: '',
          namespace: 'kadena',
        ),
      ];
}

SessionRequest _request(int id, dynamic params, {String topic = _topic}) =>
    SessionRequest(
      id: id,
      topic: topic,
      chainId: 'eip155:1',
      method: 'personal_sign',
      params: params,
      verifyContext: _context(''),
    );

VerifyContext _context(
  String origin, [
  Validation validation = Validation.UNKNOWN,
]) =>
    VerifyContext(
      origin: origin,
      validation: validation,
      verifyUrl: 'https://verify.walletconnect.org',
    );

/// What every chain service does with a request.
Future<void> _handle(int id, {String message = 'hello'}) async {
  final approved = await MethodsUtils.requestApproval(
    message,
    requestId: id,
    method: 'personal_sign',
    transportType: 'relay',
    verifyContext: _context(''),
    requester: _peer,
  );
  await MethodsUtils.respond(
    _topic,
    approved
        ? JsonRpcResponse(id: id, result: '0xsigned')
        : JsonRpcResponse(
            id: id,
            error: const JsonRpcError(code: 5000, message: 'User rejected.'),
          ),
  );
}

Finder _button(String testId) => find.byWidgetPredicate(
      (w) => w is Semantics && w.properties.identifier == testId,
    );

final _approve = _button(TestIds.walletRequestApprove);
final _reject = _button(TestIds.walletRequestReject);
final _close = _button('pay-button-close');
final _sheet = find.byType(WCRequestModal);

Finder _loaderIn(Finder button) => find.descendant(
      of: button,
      matching: find.byType(CircularProgressIndicator),
    );

void main() {
  // MethodsUtils keeps the first walletKit it reads, so share one.
  final walletKit = _FakeWalletKit();

  setUpAll(() {
    GetIt.I.registerSingleton<IWalletKitService>(
      _FakeWalletKitService(walletKit),
    );
  });

  setUp(() {
    walletKit.responses.clear();
    walletKit.redirects = 0;
    walletKit.pendingRequests.items.clear();
    GetIt.I.registerSingleton<IBottomSheetService>(BottomSheetService());
  });

  tearDown(() => GetIt.I.unregister<IBottomSheetService>());

  // The loader never settles, so tests pump fixed durations.
  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> pumpWallet(WidgetTester tester) async {
    // Created here, not in setUp, to live in the test's fake async zone.
    walletKit.relay = Completer<void>();
    await tester.pumpWidget(
      const ToastificationWrapper(
        child: MaterialApp(
          home: Scaffold(
            body: BottomSheetListener(child: SizedBox.expand()),
          ),
        ),
      ),
    );
  }

  // Lets the result toast run its timers out.
  Future<void> finish(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
  }

  group('request sheet', () {
    testWidgets('stays open with a loader until the answer is sent', (
      tester,
    ) async {
      await pumpWallet(tester);
      unawaited(_handle(1));
      await settle(tester);
      expect(_loaderIn(_approve), findsNothing);

      await tester.tap(_approve);
      await settle(tester);

      expect(_sheet, findsOneWidget);
      expect(_loaderIn(_approve), findsOneWidget);
      expect(_loaderIn(_reject), findsNothing);
      expect(walletKit.responses.single.result, '0xsigned');
      expect(walletKit.redirects, 0);

      walletKit.relay.complete();
      await settle(tester);

      expect(_sheet, findsNothing);
      expect(walletKit.redirects, 1);
      expect(find.text('Success'), findsOneWidget);
      await finish(tester);
    });

    testWidgets('shows the loader on Cancel when rejecting', (tester) async {
      await pumpWallet(tester);
      unawaited(_handle(1));
      await settle(tester);

      await tester.tap(_reject);
      await settle(tester);

      expect(_sheet, findsOneWidget);
      expect(_loaderIn(_reject), findsOneWidget);
      expect(_loaderIn(_approve), findsNothing);
      expect(walletKit.responses.single.error?.code, 5000);

      walletKit.relay.complete();
      await settle(tester);
      expect(_sheet, findsNothing);
      await finish(tester);
    });

    testWidgets('sends one answer when buttons are tapped again', (
      tester,
    ) async {
      await pumpWallet(tester);
      unawaited(_handle(1));
      await settle(tester);

      // Second tap lands before the sheet rebuilds.
      await tester.tap(_approve);
      await tester.tap(_approve);
      await tester.tap(_reject);
      await settle(tester);
      await tester.tap(_approve);
      await tester.tap(_reject);
      await settle(tester);

      expect(walletKit.responses, hasLength(1));
      expect(walletKit.responses.single.result, '0xsigned');
      expect(_loaderIn(_approve), findsOneWidget);
      expect(_loaderIn(_reject), findsNothing);

      walletKit.relay.complete();
      await settle(tester);
      await finish(tester);
    });

    testWidgets('can not be dismissed while the answer is being sent', (
      tester,
    ) async {
      await pumpWallet(tester);
      unawaited(_handle(1));
      await settle(tester);
      await tester.tap(_approve);
      await settle(tester);

      await tester.tap(_close);
      await tester.binding.handlePopRoute();
      await tester.tapAt(const Offset(5, 5));
      await tester.drag(
        find.text('Sign a message for Test dapp'),
        const Offset(0, 600),
      );
      await settle(tester);

      expect(_sheet, findsOneWidget);
      expect(walletKit.responses, hasLength(1));

      walletKit.relay.complete();
      await settle(tester);
      expect(_sheet, findsNothing);
      await finish(tester);
    });

    for (final (name, dismiss) in [
      ('close button', (WidgetTester t) => t.tap(_close)),
      ('system back', (WidgetTester t) => t.binding.handlePopRoute()),
    ]) {
      testWidgets('$name rejects and waits like Cancel', (tester) async {
        await pumpWallet(tester);
        unawaited(_handle(1));
        await settle(tester);

        await dismiss(tester);
        await settle(tester);

        expect(_loaderIn(_reject), findsOneWidget);
        expect(walletKit.responses.single.error?.code, 5000);

        walletKit.relay.complete();
        await settle(tester);
        expect(_sheet, findsNothing);
        await finish(tester);
      });
    }

    for (final (name, error) in [
      ('sdk', const ReownSignError(code: 1, message: 'relay down')),
      ('unexpected', StateError('relay down')),
    ]) {
      testWidgets('closes and shows the error on a $name failure', (
        tester,
      ) async {
        await pumpWallet(tester);
        unawaited(_handle(1));
        await settle(tester);
        await tester.tap(_approve);
        await settle(tester);

        walletKit.relay.completeError(error);
        await settle(tester);

        expect(_sheet, findsNothing);
        expect(find.text('Error'), findsOneWidget);
        expect(find.textContaining('relay down'), findsOneWidget);
        await finish(tester);
      });
    }

    testWidgets('closes on its own if the answer is never sent', (
      tester,
    ) async {
      await pumpWallet(tester);
      unawaited(_handle(1));
      await settle(tester);
      await tester.tap(_approve);
      await settle(tester);

      await tester.pump(const Duration(seconds: 61));
      await settle(tester);
      expect(_sheet, findsNothing);
    });

    testWidgets('queued requests show one at a time and answer their own id', (
      tester,
    ) async {
      await pumpWallet(tester);
      unawaited(_handle(1, message: 'first'));
      unawaited(_handle(2, message: 'second'));
      await settle(tester);
      expect(find.text('first'), findsOneWidget);
      expect(find.text('second'), findsNothing);

      await tester.tap(_approve);
      await settle(tester);
      expect(find.text('second'), findsNothing);

      walletKit.relay.complete();
      walletKit.relay = Completer<void>();
      await settle(tester);
      expect(find.text('first'), findsNothing);
      expect(find.text('second'), findsOneWidget);
      expect(_loaderIn(_approve), findsNothing);

      // The first request's toast covers the buttons for a few seconds.
      await tester.pump(const Duration(seconds: 5));
      await settle(tester);
      await tester.tap(_reject);
      await settle(tester);
      walletKit.relay.complete();
      await settle(tester);

      expect(_sheet, findsNothing);
      expect(walletKit.responses.map((r) => r.id), [1, 2]);
      expect(walletKit.responses.first.result, '0xsigned');
      expect(walletKit.responses.last.error?.code, 5000);
      await finish(tester);
    });
  });

  group('kadena_sign_v1', () {
    setUp(() => GetIt.I.registerSingleton<IKeyService>(_FakeKeyService()));
    tearDown(() => GetIt.I.unregister<IKeyService>());

    for (final approve in [true, false]) {
      testWidgets(approve ? 'signs when approved' : 'does not sign a rejection',
          (tester) async {
        await pumpWallet(tester);
        final params = <String, dynamic>{
          'code': '(+ 1 2)',
          'sender': 'k:sender',
          'networkId': 'testnet04',
          'chainId': '1',
        };
        walletKit.pendingRequests.items.add(_request(1, params));
        final service = KadenaService(
          chainSupported: ChainsDataList.kadenaChains.last,
        );
        unawaited(service.kadenaSignV1(_topic, params));
        await settle(tester);

        await tester.tap(approve ? _approve : _reject);
        await settle(tester);
        expect(_loaderIn(approve ? _approve : _reject), findsOneWidget);

        final response = walletKit.responses.single;
        if (approve) {
          expect(response.error, isNull);
          expect(response.result, isNotNull);
        } else {
          expect(response.result, isNull);
          expect(
            response.error?.code,
            Errors.getSdkError(Errors.USER_REJECTED).code,
          );
        }

        walletKit.relay.complete();
        await settle(tester);
        expect(_approve, findsNothing);
        await finish(tester);
      });
    }
  });

  group('chain service sheets show the dapp domain', () {
    setUp(() => GetIt.I.registerSingleton<IKeyService>(_FakeKeyService()));
    tearDown(() => GetIt.I.unregister<IKeyService>());

    final solanaChain = ChainsDataList.solanaChains.first;
    final kadenaChain = ChainsDataList.kadenaChains.last;
    final signParams = <String, dynamic>{
      'code': '(+ 1 2)',
      'sender': 'k:sender',
      'networkId': 'testnet04',
      'chainId': '1',
    };
    final command = SigningApi().constructPactCommandPayload(
      request: SigningApi().parseSignRequest(request: signParams),
      signingPubKey: 'abc',
    );
    // Handlers are only looked up here: services need GetIt to be ready.
    final cases = <String,
        (
      Map<String, dynamic Function(String, dynamic)> Function(),
      Map<String, dynamic>,
    )>{
      for (final (name, handlers) in [
        (
          'solana',
          () => SolanaService(chainSupported: solanaChain).solanaRequestHandlers
        ),
        (
          'solana 2',
          () =>
              SolanaService2(chainSupported: solanaChain).solanaRequestHandlers
        ),
      ]) ...{
        '$name/solana_signMessage': (handlers, {'message': 'Cn8eVZg'}),
        '$name/solana_signTransaction': (handlers, {'transaction': ''}),
        '$name/solana_signAllTransactions': (
          handlers,
          {'transactions': <String>[]}
        ),
      },
      'kadena/kadena_sign_v1': (
        () => KadenaService(chainSupported: kadenaChain).kadenaRequestHandlers,
        signParams,
      ),
      'kadena/kadena_quicksign_v1': (
        () => KadenaService(chainSupported: kadenaChain).kadenaRequestHandlers,
        {
          'commandSigDatas': [
            {'cmd': jsonEncode(command), 'sigs': <dynamic>[]},
          ],
        },
      ),
    };

    for (final MapEntry(key: name, value: (handlers, params))
        in cases.entries) {
      for (final (origin, validation, domain, badge) in [
        ('', Validation.UNKNOWN, 'dapp.example.com', 'Unverified'),
        // Only the request's own context has this one.
        ('https://attested.com', Validation.VALID, 'attested.com', 'Verified'),
      ]) {
        testWidgets('$name: $badge', (tester) async {
          await pumpWallet(tester);
          walletKit.pendingRequests.items.add(
            _request(1, params).copyWith(
              verifyContext: _context(origin, validation),
            ),
          );
          unawaited(
            handlers()[name.split('/').last]!(_topic, params) as Future<void>,
          );
          await settle(tester);

          expect(find.text(domain), findsOneWidget);
          expect(find.text(badge), findsOneWidget);

          await tester.tap(_close);
          walletKit.relay.complete();
          await settle(tester);
          await finish(tester);
        });
      }
    }
  });

  group('pendingRequest', () {
    test('finds the request of the handler, not the last one', () {
      final params = ['0x1', '0xabc'];
      walletKit.pendingRequests.items.addAll([
        _request(1, params),
        // Same content, and same params on another session.
        _request(2, ['0x1', '0xabc']),
        _request(3, params, topic: 'other'),
      ]);
      expect(MethodsUtils.pendingRequest(_topic, params).id, 1);
    });

    test('falls back to the last request', () {
      walletKit.pendingRequests.items.addAll([
        _request(1, ['a']),
        _request(2, ['b']),
      ]);
      expect(MethodsUtils.pendingRequest(_topic, ['c']).id, 2);
    });
  });

  group('VerifySection', () {
    Future<void> pumpSection(
      WidgetTester tester,
      VerifyContext? context,
      String declaredUrl,
    ) =>
        tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: VerifySection(
                verifyContext: context,
                declaredUrl: declaredUrl,
              ),
            ),
          ),
        );

    testWidgets('shows the declared domain as unverified without an origin', (
      tester,
    ) async {
      await pumpSection(tester, _context(''), 'https://www.dapp.com/app?x=1');
      expect(find.text('dapp.com'), findsOneWidget);
      expect(find.text('Unverified'), findsOneWidget);
    });

    testWidgets('shows the declared domain as unverified without a context', (
      tester,
    ) async {
      await pumpSection(tester, null, 'https://dapp.com');
      expect(find.text('dapp.com'), findsOneWidget);
      expect(find.text('Unverified'), findsOneWidget);
    });

    testWidgets('is not fooled by user info in the declared url', (
      tester,
    ) async {
      await pumpSection(tester, _context(''), 'https://bank.com@evil.com/');
      expect(find.text('evil.com'), findsOneWidget);
    });

    testWidgets('prefers the origin over the declared url', (tester) async {
      await pumpSection(
        tester,
        _context('https://real.com', Validation.VALID),
        'https://declared.com',
      );
      expect(find.text('real.com'), findsOneWidget);
      expect(find.text('declared.com'), findsNothing);
      expect(find.text('Verified'), findsOneWidget);
    });

    testWidgets('never shows the declared domain as verified', (tester) async {
      await pumpSection(
        tester,
        _context('', Validation.VALID),
        'https://declared.com',
      );
      expect(find.text('declared.com'), findsNothing);
    });

    testWidgets('request sheet passes the metadata url', (tester) async {
      await pumpWallet(tester);
      unawaited(_handle(1));
      await settle(tester);
      expect(find.text('dapp.example.com'), findsOneWidget);
      expect(find.text('Unverified'), findsOneWidget);

      await tester.tap(_reject);
      walletKit.relay.complete();
      await settle(tester);
      await finish(tester);
    });
  });
}
