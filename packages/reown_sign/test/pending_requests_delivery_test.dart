import 'dart:async';

// ignore: depend_on_referenced_packages
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reown_core/reown_core.dart';
import 'package:reown_core/store/generic_store.dart';
import 'package:reown_sign/reown_sign.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences/shared_preferences.dart';

import 'shared/fake_relay.dart';
import 'shared/shared_test_utils.dart';
import 'shared/shared_test_values.dart';

const _topic =
    '7f6e504bfad60b485450578e05678ed3e8e8c4751d3c6160be17160d63ec90f9';
const _method = 'personal_sign';
const _otherMethod = 'eth_sendTransaction';
const _account =
    '$TEST_ETHEREUM_CHAIN:'
    '0x3c582121909DE92Dc89A36898633C1aE4790382b';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  mockPackageInfo();
  mockConnectivity();

  late FakeRelay relay;
  late ReownSign wallet;

  /// Creates a wallet over the storage left by the previous launch.
  ReownSign create() {
    final core = ReownCore(
      projectId: 'test',
      relayUrl: 'wss://relay.test',
      httpClient: getHttpWrapper(),
      webSocketHandler: relay,
    );
    return ReownSign(
      core: core,
      metadata: RESPONDER,
      proposals: GenericStore(
        storage: core.storage,
        context: StoreVersions.CONTEXT_PROPOSALS,
        version: StoreVersions.VERSION_PROPOSALS,
        fromJson: (dynamic value) => ProposalData.fromJson(value),
      ),
      sessions: Sessions(
        storage: core.storage,
        context: StoreVersions.CONTEXT_SESSIONS,
        version: StoreVersions.VERSION_SESSIONS,
        fromJson: (dynamic value) => SessionData.fromJson(value),
      ),
      pendingRequests: GenericStore(
        storage: core.storage,
        context: StoreVersions.CONTEXT_PENDING_REQUESTS,
        version: StoreVersions.VERSION_PENDING_REQUESTS,
        fromJson: (dynamic value) => SessionRequest.fromJson(value),
      ),
      authKeys: GenericStore(
        storage: core.storage,
        context: StoreVersions.CONTEXT_AUTH_KEYS,
        version: StoreVersions.VERSION_AUTH_KEYS,
        fromJson: (dynamic value) => AuthPublicKey.fromJson(value),
      ),
      pairingTopics: GenericStore(
        storage: core.storage,
        context: StoreVersions.CONTEXT_PAIRING_TOPICS,
        version: StoreVersions.VERSION_PAIRING_TOPICS,
        fromJson: (dynamic value) => value,
      ),
      sessionAuthRequests: GenericStore(
        storage: core.storage,
        context: StoreVersions.CONTEXT_AUTH_REQUESTS,
        version: StoreVersions.VERSION_AUTH_REQUESTS,
        fromJson: (dynamic value) => PendingSessionAuthRequest.fromJson(value),
      ),
    );
  }

  Future<void> start(ReownSign sign) async {
    await sign.core.start();
    await sign.init();
  }

  Future<void> stop() async {
    wallet.core.heartbeat.stop();
    await wallet.core.relayClient.disconnect();
  }

  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 50));

  /// Closes the wallet and creates the next launch, without starting it.
  Future<void> relaunch() async {
    await stop();
    wallet = create();
  }

  Future<String> encrypted(int id, {String method = _method}) async {
    final message = await wallet.core.crypto.encode(_topic, {
      'id': id,
      'jsonrpc': '2.0',
      'method': MethodConstants.WC_SESSION_REQUEST,
      'params': {
        'chainId': TEST_ETHEREUM_CHAIN,
        'request': {
          'method': method,
          'params': ['message $id'],
        },
      },
    });
    return message!;
  }

  Future<void> receive(int id, {String method = _method}) async {
    relay.send(_topic, await encrypted(id, method: method));
    await settle();
  }

  Future<void> respond(int id) => wallet.respondSessionRequest(
    topic: _topic,
    response: JsonRpcResponse(id: id, result: 'signature'),
  );

  /// Subscribes to the requests and returns the list that collects their ids.
  List<int> collect() {
    final ids = <int>[];
    wallet.onSessionRequest.subscribe((event) => ids.add(event.id));
    return ids;
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    relay = FakeRelay();
    wallet = create();
    await start(wallet);

    final expiry = ReownCoreUtils.calculateExpiry(ReownConstants.SEVEN_DAYS);
    await wallet.core.crypto.setSymKey(TEST_SYM_KEY, overrideTopic: _topic);
    await wallet.sessions.set(
      _topic,
      SessionData(
        topic: _topic,
        pairingTopic: 'pairing',
        relay: Relay('irn'),
        expiry: expiry,
        acknowledged: true,
        controller: 'self',
        namespaces: const {
          'eip155': Namespace(
            accounts: [_account],
            methods: [_method, _otherMethod],
            events: [],
          ),
        },
        self: const ConnectionMetadata(publicKey: 'self', metadata: RESPONDER),
        peer: const ConnectionMetadata(publicKey: 'peer', metadata: PROPOSER),
      ),
    );
    await wallet.core.expirer.set(_topic, expiry);
    await wallet.core.relayClient.subscribe(
      options: SubscribeOptions(topic: _topic),
    );
  });

  tearDown(() => stop());

  group('requests left pending by the previous launch', () {
    test('are delivered once to a subscriber added after init', () async {
      expect(collect(), isEmpty);
      await receive(1);
      await relaunch();
      await start(wallet);
      await settle();

      final ids = collect();
      await settle();
      expect(ids, [1]);

      // A later subscriber doesn't bring it back.
      final lateIds = collect();
      await settle();
      expect(ids, [1]);
      expect(lateIds, isEmpty);
    });

    test('are delivered once to a subscriber added before init', () async {
      await receive(1);
      await relaunch();
      final ids = collect();
      await start(wallet);
      await settle();

      expect(ids, [1]);
    });

    test('can be answered from the event', () async {
      await receive(1);
      await relaunch();
      wallet.onSessionRequest.subscribe((event) => respond(event.id));
      await start(wallet);
      await settle();

      expect(relay.published, hasLength(1));
      expect(wallet.getPendingSessionRequests(), isEmpty);
    });

    test('are delivered again on the next launch until answered', () async {
      await receive(1);
      for (var launch = 0; launch < 2; launch++) {
        await relaunch();
        await start(wallet);
        final ids = collect();
        await settle();
        expect(ids, [1]);
      }
    });

    test('keep their arrival order', () async {
      // The ids are not sorted on purpose.
      for (final id in [3, 1, 2]) {
        await receive(id);
      }
      await relaunch();
      await start(wallet);
      final ids = collect();
      await settle();

      expect(ids, [3, 1, 2]);
    });

    test('are the last pending request when the subscriber runs', () async {
      for (final id in [1, 2, 3]) {
        await receive(id);
      }
      await relaunch();
      await start(wallet);
      final lookedUp = <(int, int)>[];
      wallet.onSessionRequest.subscribe((event) {
        // Some wallets share this lookup between handlers and subscribers.
        lookedUp.add((event.id, wallet.pendingRequests.getAll().last.id));
      });
      await settle();

      expect(lookedUp, [(1, 1), (2, 2), (3, 3)]);
      expect(wallet.getPendingSessionRequests().keys, ['1', '2', '3']);
    });

    test('are delivered before the ones received during init', () async {
      await receive(2);
      final message = await encrypted(1);
      await relaunch();
      relay.mailbox[_topic] = [message];
      final ids = collect();
      await start(wallet);
      await settle();

      expect(ids, [2, 1]);
    });

    test('reach every subscriber added in the same turn', () async {
      await receive(1);
      await relaunch();
      await start(wallet);
      final first = collect();
      final second = collect();
      await settle();

      expect(first, [1]);
      expect(second, [1]);
    });

    test('are not delivered again after subscribing again', () async {
      await receive(1);
      await relaunch();
      await start(wallet);
      final ids = <int>[];
      void onRequest(SessionRequestEvent event) => ids.add(event.id);

      wallet.onSessionRequest.subscribe(onRequest);
      await settle();
      wallet.onSessionRequest.unsubscribe(onRequest);
      wallet.onSessionRequest.subscribe(onRequest);
      await settle();

      expect(ids, [1]);
    });

    test('wait when the subscriber leaves before the delivery', () async {
      await receive(1);
      await relaunch();
      await start(wallet);
      collect();
      wallet.onSessionRequest.unsubscribeAll();
      await settle();

      final ids = collect();
      await settle();
      expect(ids, [1]);
    });

    test('reach a stream subscriber', () async {
      await receive(1);
      await relaunch();
      await start(wallet);
      final controller = StreamController<dynamic>();
      addTearDown(controller.close);
      wallet.onSessionRequest.subscribeStream(controller.sink);

      final event = await controller.stream.first.timeout(
        const Duration(seconds: 2),
      );
      expect((event as SessionRequestEvent).id, 1);
    });

    test('keep the event data and the verify context', () async {
      await receive(1);
      final stored = wallet.pendingRequests.get('1')!;
      await relaunch();
      await start(wallet);
      final events = <SessionRequestEvent>[];
      wallet.onSessionRequest.subscribe(events.add);
      await settle();

      expect(events.single.topic, _topic);
      expect(events.single.method, _method);
      expect(events.single.chainId, TEST_ETHEREUM_CHAIN);
      expect(events.single.params, ['message 1']);
      expect(events.single.transportType, TransportType.relay);
      expect(
        wallet.pendingRequests.get('1')!.verifyContext,
        stored.verifyContext,
      );
    });

    test('are delivered once when received in link mode', () async {
      await receive(1);
      await wallet.pendingRequests.set(
        '1',
        wallet.pendingRequests
            .get('1')!
            .copyWith(transportType: TransportType.linkMode),
      );
      await relaunch();
      await start(wallet);
      final events = <SessionRequestEvent>[];
      wallet.onSessionRequest.subscribe(events.add);
      await settle();

      expect(events.single.id, 1);
      expect(events.single.transportType, TransportType.linkMode);
    });

    test('are not delivered again when their recorded link is opened '
        'again', () async {
      final message = await encrypted(1);
      relay.send(_topic, message);
      await settle();
      await relaunch();
      await start(wallet);
      final ids = collect();
      await settle();
      wallet.core.pairing.dispatchEnvelope(
        topic: _topic,
        envelope: Uri.encodeComponent(message),
      );
      await settle();

      expect(ids, [1]);
    });

    test('are still returned by getPendingSessionRequests', () async {
      await receive(1);
      await relaunch();
      await start(wallet);
      expect(wallet.getPendingSessionRequests().keys, ['1']);

      collect();
      await settle();
      expect(wallet.getPendingSessionRequests().keys, ['1']);
    });
  });

  group('requests that must not be delivered', () {
    test('expired while the wallet was closed', () async {
      await receive(1);
      await receive(2);
      await wallet.core.expirer.set('1', ReownCoreUtils.calculateExpiry(-1));
      await relaunch();
      await start(wallet);
      final ids = collect();
      await settle();

      expect(ids, [2]);
      expect(wallet.getPendingSessionRequests().keys, ['2']);
      expect(wallet.core.expirer.has('1'), false);

      // Also removed from storage, not only from memory.
      await relaunch();
      await start(wallet);
      expect(wallet.getPendingSessionRequests().keys, ['2']);
    });

    test('expired while waiting for a subscriber', () async {
      await receive(1);
      await relaunch();
      await start(wallet);
      await wallet.core.expirer.set('1', ReownCoreUtils.calculateExpiry(-1));
      final ids = collect();
      await settle();

      expect(ids, isEmpty);
      expect(wallet.getPendingSessionRequests(), isEmpty);
    });

    test('answered in the previous launch', () async {
      await receive(1);
      await receive(2);
      await respond(1);
      await relaunch();
      await start(wallet);
      final ids = collect();
      await settle();

      expect(ids, [2]);
    });

    test('answered before a subscriber was added', () async {
      await receive(1);
      await relaunch();
      await start(wallet);
      await respond(1);
      final ids = collect();
      await settle();

      expect(ids, isEmpty);
    });

    test('being answered when the subscriber is added', () async {
      await receive(1);
      await relaunch();
      await start(wallet);
      final answer = respond(1);
      final ids = collect();
      await answer;
      await settle();

      expect(ids, isEmpty);
    });

    test('of a session deleted before the delivery', () async {
      await receive(1);
      await relaunch();
      await start(wallet);
      await wallet.sessions.delete(_topic);
      final ids = collect();
      await settle();

      expect(ids, isEmpty);
    });

    test('of a session expired before the delivery', () async {
      await receive(1);
      await wallet.sessions.update(
        _topic,
        expiry: ReownCoreUtils.calculateExpiry(-1),
      );
      await relaunch();
      await start(wallet);
      final ids = collect();
      await settle();

      expect(ids, isEmpty);
    });
  });

  test('a pending request stored without expiry gets one', () async {
    await receive(1);
    await wallet.core.expirer.delete('1');
    await relaunch();
    await start(wallet);
    final ids = collect();
    await settle();

    expect(ids, [1]);
    expect(wallet.core.expirer.has('1'), true);
  });

  group('requests received without a subscriber', () {
    test('during init are delivered to a later one', () async {
      final message = await encrypted(1);
      await relaunch();
      relay.mailbox[_topic] = [message];
      await start(wallet);
      await settle();
      expect(wallet.getPendingSessionRequests().keys, ['1']);

      final ids = collect();
      await settle();
      expect(ids, [1]);
    });

    test('after init are delivered to a later one', () async {
      await receive(1);
      final ids = collect();
      await settle();

      expect(ids, [1]);
    });
  });

  test('a request received with a subscriber is delivered once', () async {
    final ids = collect();
    await receive(1);
    expect(ids, [1]);

    final lateIds = collect();
    await settle();
    expect(ids, [1]);
    expect(lateIds, isEmpty);
  });

  group('requests whose method has a handler', () {
    void register(void Function(String, dynamic) handler) =>
        wallet.registerRequestHandler(
          chainId: TEST_ETHEREUM_CHAIN,
          method: _method,
          handler: handler,
        );

    test('go to the handler registered after init, not the event', () async {
      await receive(1);
      await receive(2, method: _otherMethod);
      await relaunch();
      await start(wallet);
      final ids = collect();
      final handled = <dynamic>[];
      register((topic, params) => handled.add(params));
      await settle();

      expect(handled, [
        ['message 1'],
      ]);
      expect(ids, [2]);
    });

    test('go to the handler registered before init', () async {
      await receive(1);
      await relaunch();
      final handled = <dynamic>[];
      register((topic, params) => handled.add(params));
      await start(wallet);
      await settle();

      expect(handled, hasLength(1));
    });

    test('are the last pending request when the handler runs', () async {
      for (final id in [1, 2, 3]) {
        await receive(id);
      }
      await relaunch();
      await start(wallet);
      final handled = <(int, dynamic)>[];
      register((topic, params) {
        // Handlers don't get the id, this is how they look it up.
        handled.add((wallet.pendingRequests.getAll().last.id, params.first));
      });
      await settle();

      expect(handled, [(1, 'message 1'), (2, 'message 2'), (3, 'message 3')]);
      expect(wallet.getPendingSessionRequests().keys, ['1', '2', '3']);
    });

    test('are rejected and removed when the handler throws', () async {
      await receive(1);
      await relaunch();
      await start(wallet);
      register((topic, params) => throw Exception('failed'));
      await settle();

      expect(relay.published, hasLength(1));
      expect(wallet.getPendingSessionRequests(), isEmpty);
    });
  });
}
