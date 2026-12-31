import 'dart:convert';

import 'package:convert/convert.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/mockito.dart';
import 'package:reown_core/pairing/utils/json_rpc_utils.dart';
import 'package:reown_core/relay_client/relay_client.dart';
import 'package:reown_core/reown_core.dart';
import 'package:reown_sign/reown_sign.dart';

import 'shared/shared_test_utils.dart';
import 'shared/shared_test_utils.mocks.dart';
import 'shared/signature_constants.dart';

const _topic =
    'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const _symKey =
    'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
const _chainId = 'eip155:1';
const _dappLink = 'https://example.com/dapp';
const _walletLink = 'https://example.com/wallet';
const _farExpiry = 4102444800;

/// These tests need a reown_core that records link mode messages. Until one is
/// published, run them with `scripts/convert_to_local_deps.sh` and
/// `flutter test --run-skipped`.
const _needsCoreRelease = 'Needs a reown_core that records link mode messages';

const _dappMetadata = PairingMetadata(
  name: 'dApp',
  description: 'dApp',
  url: 'https://example.com',
  icons: [],
  redirect: Redirect(native: 'dapp://', universal: _dappLink, linkMode: true),
);
const _walletMetadata = PairingMetadata(
  name: 'Wallet',
  description: 'Wallet',
  url: 'https://example.com',
  icons: [],
  redirect: Redirect(
    native: 'wallet://',
    universal: _walletLink,
    linkMode: true,
  ),
);

/// Keeps what would be published instead of sending it to a relay.
class _FakeRelayClient extends RelayClient {
  _FakeRelayClient(IReownCore core, MockWebSocketHandler socketHandler)
    : super(
        core: core,
        messageTracker: getMessageTracker(core: core),
        topicMap: getTopicMap(core: core),
        socketHandler: socketHandler,
      );

  final List<String> published = [];

  @override
  Future<void> publish({
    required String topic,
    required String message,
    required PublishOptions options,
  }) async {
    published.add(message);
  }
}

class _Client {
  _Client(this.sign, this.relay);

  final ReownSignClient sign;
  final _FakeRelayClient relay;

  IReownCore get core => sign.core;

  Future<List<Map<String, dynamic>>> publishedPayloads() async => [
    for (final message in relay.published)
      jsonDecode((await core.crypto.decode(_topic, message))!),
  ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  mockPackageInfo();
  mockConnectivity();

  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const launcherChannel = MethodChannel('plugins.flutter.io/url_launcher');

  final openedLinks = <String>[];
  bool canOpenLinks = true;
  final clients = <_Client>[];

  /// Starts a client without a relay. With [previous] it starts from what that
  /// client stored, like an app restart.
  Future<_Client> startClient({
    PairingMetadata metadata = _walletMetadata,
    _Client? previous,
  }) async {
    final socketHandler = MockWebSocketHandler();
    when(socketHandler.setup(url: anyNamed('url'))).thenAnswer((_) async {});
    when(socketHandler.close()).thenAnswer((_) async {});
    when(socketHandler.connect()).thenThrow(
      const ReownCoreError(code: -1, message: 'No relay in this test'),
    );
    final core = ReownCore(
      projectId: 'abc',
      memoryStore: true,
      httpClient: getHttpWrapper(),
    );
    if (previous != null) {
      final stored = jsonDecode(jsonEncode(previous.core.storage.map));
      for (final entry in (stored as Map<String, dynamic>).entries) {
        core.storage.map[entry.key] = entry.value;
      }
    }
    final relay = _FakeRelayClient(core, socketHandler);
    core.relayClient = relay;
    final client = _Client(
      ReownSignClient(core: core, metadata: metadata),
      relay,
    );
    await client.sign.init();
    clients.add(client);
    return client;
  }

  /// A wallet with a session where both sides support link mode.
  Future<_Client> startWallet({
    PairingMetadata metadata = _walletMetadata,
    TransportType sessionTransport = TransportType.relay,
  }) async {
    final wallet = await startClient(metadata: metadata);
    await wallet.core.addLinkModeSupportedApp(_dappLink);
    await wallet.core.crypto.setSymKey(_symKey, overrideTopic: _topic);
    await wallet.relay.topicMap.set(_topic, 'subscription');
    await wallet.sign.sessions.set(
      _topic,
      SessionData(
        topic: _topic,
        pairingTopic: 'pairing',
        relay: Relay('irn'),
        expiry: _farExpiry,
        acknowledged: true,
        controller: 'wallet',
        namespaces: {
          'eip155': const Namespace(
            accounts: ['$_chainId:$TEST_ADDRESS_EIP191'],
            methods: ['personal_sign'],
            events: [],
          ),
        },
        self: ConnectionMetadata(publicKey: 'wallet', metadata: metadata),
        peer: const ConnectionMetadata(
          publicKey: 'dapp',
          metadata: _dappMetadata,
        ),
        transportType: sessionTransport,
      ),
    );
    await wallet.core.expirer.set(_topic, _farExpiry);
    return wallet;
  }

  Map<String, dynamic> requestPayload(int id, {String? method}) =>
      JsonRpcUtils.formatJsonRpcRequest(
        MethodConstants.WC_SESSION_REQUEST,
        WcSessionRequestRequest(
          chainId: _chainId,
          request: SessionRequestParams(
            method: method ?? 'personal_sign',
            params: ['0x00', TEST_ADDRESS_EIP191],
          ),
        ).toJson(),
        id: id,
      );

  Future<String> requestLink(_Client wallet, int id, {String? method}) async {
    final envelope = await wallet.core.crypto.encode(
      _topic,
      requestPayload(id, method: method),
      options: EncodeOptions(type: EncodeOptions.TYPE_2),
    );
    return ReownCoreUtils.getLinkModeURL(_walletLink, _topic, envelope!);
  }

  Future<void> receiveByLink(_Client client, String link) async {
    await client.sign.dispatchEnvelope(link);
    await pumpEventQueue();
  }

  Future<void> receiveByRelay(_Client wallet, int id, {String? method}) async {
    final message = await wallet.core.crypto.encode(
      _topic,
      requestPayload(id, method: method),
    );
    await wallet.relay.handlePublish(_topic, message!);
    await pumpEventQueue();
  }

  Future<void> answer(_Client wallet, int id) => wallet.sign.respond(
    topic: _topic,
    response: JsonRpcResponse(id: id, result: '0xsignature'),
  );

  Map<String, dynamic> payloadFromLink(String link) => jsonDecode(
    utf8.decode(
      base64Url
          .decode(
            base64Url.normalize(Uri.parse(link).queryParameters['wc_ev']!),
          )
          .sublist(1),
    ),
  );

  List<int> sessionRequestIds(_Client wallet) {
    final ids = <int>[];
    wallet.sign.onSessionRequest.subscribe((event) => ids.add(event.id));
    return ids;
  }

  setUp(() {
    openedLinks.clear();
    canOpenLinks = true;
    messenger.setMockMethodCallHandler(launcherChannel, (call) async {
      if (!canOpenLinks) return false;
      if (call.method == 'launch') openedLinks.add(call.arguments['url']);
      return true;
    });
  });

  tearDown(() async {
    for (final client in clients) {
      await client.core.relayClient.disconnect();
      await client.core.connectivity.dispose();
    }
    clients.clear();
    messenger.setMockMethodCallHandler(launcherChannel, null);
  });

  group('response channel', () {
    test('a relay request is answered through the relay when both sides '
        'support link mode', () async {
      final wallet = await startWallet();
      await receiveByRelay(wallet, 1);

      await answer(wallet, 1);

      expect(openedLinks, isEmpty);
      final published = await wallet.publishedPayloads();
      expect(published.single['id'], 1);
      expect(published.single['result'], '0xsignature');
      expect(wallet.sign.getPendingSessionRequests(), isEmpty);
    });

    test('a link mode request is answered through the link', () async {
      final wallet = await startWallet();
      await receiveByLink(wallet, await requestLink(wallet, 1));

      await answer(wallet, 1);

      expect(wallet.relay.published, isEmpty);
      expect(openedLinks.single, startsWith('$_dappLink?'));
      final payload = payloadFromLink(openedLinks.single);
      expect(payload['id'], 1);
      expect(payload['result'], '0xsignature');
      expect(wallet.sign.getPendingSessionRequests(), isEmpty);
    });

    test('a relay request still pending when a link switches the session to '
        'link mode is answered through the relay', () async {
      final wallet = await startWallet();
      await receiveByRelay(wallet, 1);
      await receiveByLink(wallet, await requestLink(wallet, 2));
      expect(
        wallet.sign.sessions.get(_topic)!.transportType,
        TransportType.linkMode,
      );

      await answer(wallet, 1);
      expect(openedLinks, isEmpty);
      expect((await wallet.publishedPayloads()).single['id'], 1);

      await answer(wallet, 2);
      expect(wallet.relay.published, hasLength(1));
      expect(payloadFromLink(openedLinks.single)['id'], 2);
    });

    test('only answers sent through the relay need a connection', () async {
      final wallet = await startWallet();
      await receiveByRelay(wallet, 1);
      await receiveByLink(wallet, await requestLink(wallet, 2));
      wallet.core.connectivity.isOnline.value = false;

      await expectLater(answer(wallet, 1), throwsA(isA<ReownCoreError>()));
      expect(wallet.relay.published, isEmpty);
      expect(openedLinks, isEmpty);
      expect(wallet.sign.getPendingSessionRequests().keys, contains('1'));

      await answer(wallet, 2);
      expect(payloadFromLink(openedLinks.single)['id'], 2);
    });

    test('a link mode request needs a connection when the wallet cannot '
        'answer through the link', () async {
      final wallet = await startWallet(
        metadata: _walletMetadata.copyWith(
          redirect: const Redirect(native: 'wallet://', universal: _walletLink),
        ),
      );
      await receiveByLink(wallet, await requestLink(wallet, 1));

      wallet.core.connectivity.isOnline.value = false;
      await expectLater(answer(wallet, 1), throwsA(isA<ReownCoreError>()));

      wallet.core.connectivity.isOnline.value = true;
      await answer(wallet, 1);
      expect(openedLinks, isEmpty);
      expect((await wallet.publishedPayloads()).single['id'], 1);
    });

    test('a pending request stored without a transport type loads and is '
        'answered through the relay', () async {
      final wallet = await startWallet(
        sessionTransport: TransportType.linkMode,
      );
      await receiveByRelay(wallet, 1);
      final stored = wallet.sign.pendingRequests.get('1')!.toJson()
        ..remove('transportType');
      final storage = wallet.core.storage;
      await storage.set(wallet.sign.pendingRequests.storageKey, {'1': stored});

      final restarted = await startClient(previous: wallet);
      expect(restarted.sign.getPendingSessionRequests().keys, ['1']);
      await restarted.core.crypto.setSymKey(_symKey, overrideTopic: _topic);
      await answer(restarted, 1);

      expect(openedLinks, isEmpty);
      expect((await restarted.publishedPayloads()).single['id'], 1);
    });

    for (final byLink in [true, false]) {
      final channel = byLink ? 'link' : 'relay';

      Future<void> receive(_Client wallet, {String? method}) async => byLink
          ? receiveByLink(wallet, await requestLink(wallet, 1, method: method))
          : receiveByRelay(wallet, 1, method: method);

      Future<void> expectErrorSent(_Client wallet) async {
        final published = await wallet.publishedPayloads();
        final sent = byLink ? openedLinks.map(payloadFromLink) : published;
        expect(sent.single['id'], 1);
        expect(sent.single['error'], isNotNull);
        expect(byLink ? published : openedLinks, isEmpty);
        expect(wallet.sign.getPendingSessionRequests(), isEmpty);
      }

      test(
        'an invalid $channel request is rejected through the $channel',
        () async {
          final wallet = await startWallet();
          await receive(wallet, method: 'not_approved');
          await expectErrorSent(wallet);
        },
      );

      test('a $channel request whose handler fails is rejected through the '
          '$channel', () async {
        for (final error in [
          StateError('failed'),
          const ReownSignError(code: 5000, message: 'rejected'),
        ]) {
          openedLinks.clear();
          final wallet = await startWallet();
          wallet.sign.registerRequestHandler(
            chainId: _chainId,
            method: 'personal_sign',
            handler: (_, __) => throw error,
          );
          await receive(wallet);
          await expectErrorSent(wallet);
        }
      });

      test(
        'a $channel request answered inside its handler uses the $channel',
        () async {
          final wallet = await startWallet();
          wallet.sign.registerRequestHandler(
            chainId: _chainId,
            method: 'personal_sign',
            handler: (_, __) => answer(wallet, 1),
          );
          await receive(wallet);

          expect(openedLinks, hasLength(byLink ? 1 : 0));
          expect(wallet.relay.published, hasLength(byLink ? 0 : 1));
          expect(wallet.sign.getPendingSessionRequests(), isEmpty);
        },
      );
    }
  });

  group('repeated envelopes', () {
    test(
      'a handler that fails after answering does not open the dapp again',
      () async {
        final wallet = await startWallet();
        wallet.sign.registerRequestHandler(
          chainId: _chainId,
          method: 'personal_sign',
          handler: (_, __) async {
            await answer(wallet, 1);
            throw StateError('failed');
          },
        );
        await receiveByLink(wallet, await requestLink(wallet, 1));

        expect(payloadFromLink(openedLinks.single)['result'], '0xsignature');
        expect(wallet.relay.published, isEmpty);
      },
    );

    test('if the link of the answer cannot be opened the error goes through '
        'the relay and the envelope works again', () async {
      final wallet = await startWallet();
      int handled = 0;
      wallet.sign.registerRequestHandler(
        chainId: _chainId,
        method: 'personal_sign',
        handler: (_, __) async {
          handled++;
          await answer(wallet, 1);
        },
      );
      final link = await requestLink(wallet, 1);

      canOpenLinks = false;
      await receiveByLink(wallet, link);
      expect(handled, 1);
      final sent = await wallet.publishedPayloads();
      expect(sent.single['id'], 1);
      expect(sent.single['error'], isNotNull);

      canOpenLinks = true;
      await receiveByLink(wallet, link);
      expect(handled, 2);
      expect(payloadFromLink(openedLinks.single)['result'], '0xsignature');
      expect(wallet.sign.getPendingSessionRequests(), isEmpty);
    });

    test('a link request answered after it expired is rejected once through '
        'the link', () async {
      final wallet = await startWallet();
      wallet.sign.registerRequestHandler(
        chainId: _chainId,
        method: 'personal_sign',
        handler: (_, __) async {
          await wallet.core.expirer.set('1', 0);
          await answer(wallet, 1);
        },
      );
      await receiveByLink(wallet, await requestLink(wallet, 1));

      expect(payloadFromLink(openedLinks.single)['error'], isNotNull);
      expect(wallet.relay.published, isEmpty);
      expect(wallet.sign.getPendingSessionRequests(), isEmpty);
    });

    test('the same envelope twice fires one event', () async {
      final wallet = await startWallet();
      final ids = sessionRequestIds(wallet);
      final link = await requestLink(wallet, 1);

      await receiveByLink(wallet, link);
      await receiveByLink(wallet, link);

      expect(ids, [1]);
      expect(wallet.sign.getPendingSessionRequests().keys, ['1']);
    });

    test('the envelope of a pending request is ignored after a restart, and '
        'the request can still be answered', () async {
      final wallet = await startWallet();
      final link = await requestLink(wallet, 1);
      await receiveByLink(wallet, link);

      final restarted = await startClient(previous: wallet);
      final ids = sessionRequestIds(restarted);
      await receiveByLink(restarted, link);

      expect(ids, isEmpty);
      expect(restarted.sign.getPendingSessionRequests().keys, ['1']);
      await answer(restarted, 1);
      expect(payloadFromLink(openedLinks.single)['id'], 1);
    });

    test('the envelope of an answered request is ignored, also after a '
        'restart', () async {
      final wallet = await startWallet();
      final ids = sessionRequestIds(wallet);
      final link = await requestLink(wallet, 1);
      await receiveByLink(wallet, link);
      await answer(wallet, 1);
      await receiveByLink(wallet, link);
      expect(ids, [1]);

      final restarted = await startClient(previous: wallet);
      final idsAfterRestart = sessionRequestIds(restarted);
      await receiveByLink(restarted, link);

      expect(idsAfterRestart, isEmpty);
      expect(restarted.sign.getPendingSessionRequests(), isEmpty);
    }, skip: _needsCoreRelease);
  });

  group('session authenticate', () {
    /// Sends a link mode auth request. Returns it with the wallet's events.
    Future<(SessionAuthRequestResponse, List<SessionAuthRequest>)> authenticate(
      _Client dapp,
      _Client wallet,
    ) async {
      await dapp.core.addLinkModeSupportedApp(_walletLink);
      final requests = <SessionAuthRequest>[];
      wallet.sign.onSessionAuthRequest.subscribe(requests.add);
      // ignore: deprecated_member_use_from_same_package
      final response = await dapp.sign.authenticate(
        params: const SessionAuthRequestParams(
          domain: 'example.com',
          chains: [_chainId],
          nonce: 'nonce',
          uri: 'https://example.com/login',
          methods: ['personal_sign'],
        ),
        walletUniversalLink: _walletLink,
      );
      await receiveByLink(wallet, '${response.uri}');
      return (response, requests);
    }

    Future<void> approve(_Client wallet, SessionAuthRequest request) async {
      const issuer = 'did:pkh:$_chainId:$TEST_ADDRESS_EIP191';
      final payload = CacaoRequestPayload.fromSessionAuthPayload(
        request.authPayload,
      );
      final message = wallet.sign.formatAuthMessage(
        iss: issuer,
        cacaoPayload: payload,
      );
      final signature = EthPrivateKey.fromHex(
        TEST_PRIVATE_KEY_EIP191,
      ).signPersonalMessageToUint8List(utf8.encode(message));
      await wallet.sign.approveSessionAuthenticate(
        id: request.id,
        auths: [
          AuthSignature.buildAuthObject(
            requestPayload: payload,
            signature: CacaoSignature(
              t: CacaoSignature.EIP191,
              s: '0x${hex.encode(signature)}',
            ),
            iss: issuer,
          ),
        ],
      );
    }

    test('works through links, and so does a request on its session', () async {
      final dapp = await startClient(metadata: _dappMetadata);
      final wallet = await startClient();
      final (response, requests) = await authenticate(dapp, wallet);

      await approve(wallet, requests.single);
      expect(openedLinks.single, startsWith('$_dappLink?'));
      await receiveByLink(dapp, openedLinks.single);
      final result = await response.completer.future;
      expect(result.error, isNull);
      expect(result.jsonRpcError, isNull);
      final session = result.session!;

      openedLinks.clear();
      wallet.sign.onSessionRequest.subscribe((event) {
        wallet.sign.respond(
          topic: event.topic,
          response: JsonRpcResponse(id: event.id, result: '0xsignature'),
        );
      });
      final signature = dapp.sign.request(
        topic: session.topic,
        chainId: _chainId,
        request: const SessionRequestParams(
          method: 'personal_sign',
          params: ['0x00', TEST_ADDRESS_EIP191],
        ),
      );
      await pumpEventQueue();
      await receiveByLink(wallet, openedLinks.first);
      expect(openedLinks, hasLength(2));
      await receiveByLink(dapp, openedLinks.last);

      expect(await signature, '0xsignature');
      expect(dapp.relay.published, isEmpty);
      expect(wallet.relay.published, isEmpty);
    });

    for (final approved in [true, false]) {
      test(
        'if the link of the ${approved ? 'approval' : 'rejection'} cannot be '
        'opened the request can be answered again',
        () async {
          final dapp = await startClient(metadata: _dappMetadata);
          final wallet = await startClient();
          final (response, requests) = await authenticate(dapp, wallet);
          Future<void> respond() => approved
              ? approve(wallet, requests.last)
              : wallet.sign.rejectSessionAuthenticate(
                  id: requests.last.id,
                  reason: const ReownSignError(code: 5000, message: 'rejected'),
                );
          openedLinks.clear();

          canOpenLinks = false;
          await expectLater(respond(), throwsA(isA<ReownCoreError>()));
          await pumpEventQueue();
          expect(wallet.sign.sessions.getAll(), isEmpty);
          expect(wallet.sign.getPendingSessionAuthRequests(), hasLength(1));

          canOpenLinks = true;
          await receiveByLink(wallet, '${response.uri}');
          expect(requests, hasLength(2));
          await respond();
          expect(openedLinks, hasLength(1));
          expect(wallet.sign.sessions.getAll(), hasLength(approved ? 1 : 0));
          expect(wallet.sign.getPendingSessionAuthRequests(), isEmpty);
        },
      );
    }

    test('a request that arrived through the relay is answered through the '
        'relay', () async {
      for (final approved in [true, false]) {
        openedLinks.clear();
        final dapp = await startClient(metadata: _dappMetadata);
        final wallet = await startClient();
        final (_, requests) = await authenticate(dapp, wallet);
        // Same request, as if it had arrived through the relay
        final id = requests.single.id;
        await wallet.sign.sessionAuthRequests.set(
          '$id',
          wallet.sign.sessionAuthRequests
              .get('$id')!
              .copyWith(transportType: TransportType.relay),
        );

        if (approved) {
          await approve(wallet, requests.single);
        } else {
          await wallet.sign.rejectSessionAuthenticate(
            id: id,
            reason: const ReownSignError(code: 5000, message: 'rejected'),
          );
        }

        expect(openedLinks, isEmpty);
        expect(wallet.relay.published, hasLength(1));
      }
    });

    test(
      'a request not answered before a restart can be opened again',
      () async {
        final dapp = await startClient(metadata: _dappMetadata);
        final wallet = await startClient();
        final (response, requests) = await authenticate(dapp, wallet);
        expect(requests, hasLength(1));

        final restarted = await startClient(previous: wallet);
        final again = <SessionAuthRequest>[];
        restarted.sign.onSessionAuthRequest.subscribe(again.add);
        await receiveByLink(restarted, '${response.uri}');
        expect(again.single.id, requests.single.id);

        await restarted.sign.rejectSessionAuthenticate(
          id: again.single.id,
          reason: const ReownSignError(code: 5000, message: 'rejected'),
        );
        await receiveByLink(restarted, '${response.uri}');
        expect(again, hasLength(1));
      },
      skip: _needsCoreRelease,
    );

    test('the same envelope twice fires one event', () async {
      final dapp = await startClient(metadata: _dappMetadata);
      final wallet = await startClient();
      final (response, requests) = await authenticate(dapp, wallet);
      await receiveByLink(wallet, '${response.uri}');
      expect(requests, hasLength(1));

      await approve(wallet, requests.single);
      await receiveByLink(wallet, '${response.uri}');
      expect(requests, hasLength(1));

      final restarted = await startClient(previous: wallet);
      restarted.sign.onSessionAuthRequest.subscribe(requests.add);
      await receiveByLink(restarted, '${response.uri}');
      expect(requests, hasLength(1));
    }, skip: _needsCoreRelease);
  });
}
