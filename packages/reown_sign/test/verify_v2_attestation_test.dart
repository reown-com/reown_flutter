import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:mockito/mockito.dart';
import 'package:reown_core/reown_core.dart';
import 'package:reown_core/store/generic_store.dart';
import 'package:reown_core/verify/models/jwk.dart' as jwk;
import 'package:reown_core/verify/verify.dart';
import 'package:reown_sign/reown_sign.dart';

import 'shared/shared_test_utils.dart';
import 'shared/shared_test_utils.mocks.dart';
import 'shared/shared_test_values.dart';
import 'shared/verify_v2_test_vector.dart';

/// Regression tests for https://github.com/reown-com/reown_flutter/issues/458.
///
/// The Verify server binds a v2 attestation to the hash of the *encrypted*
/// relay message. The envelopes, hashes and JWTs used here come from the JS
/// reference implementation (see `shared/verify_v2_test_vector.js`), so the
/// expected attestation id is never computed by the code under test.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  mockPackageInfo();
  mockConnectivity();

  late ReownSign signEngine;
  late ReownCore core;
  late MockHttpWrapper httpWrapper;

  setUp(() async {
    httpWrapper = MockHttpWrapper();
    when(httpWrapper.get(any)).thenAnswer((_) async => Response('', 200));

    core = ReownCore(
      projectId: TEST_PROJECT_ID,
      relayUrl: TEST_RELAY_URL,
      memoryStore: true,
      logLevel: LogLevel.nothing,
      httpClient: httpWrapper,
    );

    signEngine = ReownSign(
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

    await core.start();
    await signEngine.init();

    // Use the vector's ES256 key in place of the Verify server key.
    await (core.verify as Verify).persistPublicKey(
      jwk.JWK(
        publicKey: jwk.PublicKey(
          crv: 'P-256',
          ext: true,
          keyOps: ['verify'],
          kty: 'EC',
          x: VERIFY_V2_JWK_X,
          y: VERIFY_V2_JWK_Y,
        ),
        expiresAt: 4102444800,
      ),
    );
    await core.crypto.setSymKey(
      VERIFY_V2_SYM_KEY,
      overrideTopic: VERIFY_V2_TOPIC,
    );
    await core.pairing.getStore().set(
      VERIFY_V2_TOPIC,
      PairingInfo(
        topic: VERIFY_V2_TOPIC,
        expiry: 4102444800,
        relay: Relay('irn'),
        active: true,
      ),
    );
  });

  tearDown(() async {
    await core.relayClient.disconnect();
  });

  /// Feeds the JS-encrypted envelope into the relay message pipeline exactly
  /// as the relay client does when a `irn_subscription` message arrives.
  void receive(VerifyV2Vector vector, String? attestationJWT) {
    core.relayClient.onRelayClientMessage.broadcast(
      MessageEvent(
        VERIFY_V2_TOPIC,
        vector.encrypted,
        DateTime.now().millisecondsSinceEpoch,
        attestationJWT,
        TransportType.relay,
      ),
    );
  }

  Future<VerifyContext?> proposalVerifyContext(String? jwt) async {
    final completer = Completer<VerifyContext?>();
    signEngine.onSessionProposal.subscribe((args) {
      if (!completer.isCompleted) completer.complete(args.verifyContext);
    });
    receive(VERIFY_V2_PROPOSE, jwt);
    return completer.future.timeout(const Duration(seconds: 5));
  }

  group('Verify v2 attestation bound to the encrypted message', () {
    test('test vector decrypts to the JS payload', () async {
      final decoded = await core.crypto.decode(
        VERIFY_V2_TOPIC,
        VERIFY_V2_PROPOSE.encrypted,
      );
      expect(jsonDecode(decoded!), jsonDecode(VERIFY_V2_PROPOSE.message));
    });

    test('session proposal with a valid attestation is VALID', () async {
      final context = await proposalVerifyContext(VERIFY_V2_PROPOSE.validJwt);

      expect(context?.validation, Validation.VALID);
      expect(context?.origin, VERIFY_V2_ORIGIN);
      expect(context?.isScam, isNot(true));
    });

    test('session proposal with a scam attestation is SCAM', () async {
      final context = await proposalVerifyContext(VERIFY_V2_PROPOSE.scamJwt);

      expect(context?.validation, Validation.SCAM);
      expect(context?.isScam, true);
    });

    test('session proposal whose attestation id is the decrypted payload hash '
        'is not VALID', () async {
      final context = await proposalVerifyContext(
        VERIFY_V2_PROPOSE.jwtBoundToDecryptedId,
      );

      expect(context?.validation, Validation.UNKNOWN);
      expect(context?.origin, '');
    });

    test('attestation for another message is not VALID', () async {
      // A valid, signed attestation, but for a different relay message.
      final context = await proposalVerifyContext(
        VERIFY_V2_AUTHENTICATE.validJwt,
      );

      expect(context?.validation, Validation.UNKNOWN);
    });

    test('session authenticate with a valid attestation is VALID', () async {
      final completer = Completer<VerifyContext?>();
      signEngine.onSessionAuthRequest.subscribe((args) {
        if (!completer.isCompleted) completer.complete(args.verifyContext);
      });
      receive(VERIFY_V2_AUTHENTICATE, VERIFY_V2_AUTHENTICATE.validJwt);
      final context = await completer.future.timeout(
        const Duration(seconds: 5),
      );

      expect(context?.validation, Validation.VALID);
      expect(context?.origin, VERIFY_V2_ORIGIN);
    });

    test('session request with a valid attestation is VALID', () async {
      final peer = ConnectionMetadata(
        publicKey:
            'a3ad5e26070ddb2809200c6f56e739333512015bceeadbb8ea1731'
            'c4c7ddb207',
        metadata: PairingMetadata(
          name: 'Verify Test dApp',
          description: 'Verify v2 test vector',
          url: VERIFY_V2_ORIGIN,
          icons: [],
        ),
      );
      await signEngine.sessions.set(
        VERIFY_V2_TOPIC,
        SessionData(
          topic: VERIFY_V2_TOPIC,
          pairingTopic: 'pairing-topic',
          relay: Relay('irn'),
          expiry: 4102444800,
          acknowledged: true,
          controller: 'controller',
          namespaces: {
            'eip155': Namespace(
              accounts: ['eip155:1:0x0000000000000000000000000000000000000001'],
              methods: ['personal_sign'],
              events: [],
            ),
          },
          self: ConnectionMetadata(publicKey: 'self', metadata: RESPONDER),
          peer: peer,
        ),
      );

      final completer = Completer<VerifyContext?>();
      signEngine.onSessionRequest.subscribe((args) {
        if (completer.isCompleted) return;
        final pending = signEngine.pendingRequests.get(args.id.toString());
        completer.complete(pending?.verifyContext);
      });
      receive(VERIFY_V2_REQUEST, VERIFY_V2_REQUEST.validJwt);
      final context = await completer.future.timeout(
        const Duration(seconds: 5),
      );

      expect(context?.validation, Validation.VALID);
      expect(context?.origin, VERIFY_V2_ORIGIN);
    });
  });

  group('Verify v1 (no attestation JWT)', () {
    test('looks up the attestation by the decrypted payload hash', () async {
      when(httpWrapper.get(any)).thenAnswer((invocation) async {
        final uri = invocation.positionalArguments.first as Uri;
        if (uri.path.endsWith(
          '/attestation/${VERIFY_V2_PROPOSE.decryptedId}',
        )) {
          return Response(
            jsonEncode({
              'origin': VERIFY_V2_ORIGIN,
              'attestationId': VERIFY_V2_PROPOSE.decryptedId,
              'isScam': false,
            }),
            200,
          );
        }
        return Response('', 404);
      });

      final context = await proposalVerifyContext(null);

      expect(context?.validation, Validation.VALID);
      expect(context?.origin, VERIFY_V2_ORIGIN);
    });

    test('an empty attestation is UNKNOWN without the v1 lookup', () async {
      // Same v1 attestation as above, but the relay sent an empty
      // attestation: like the JS SDK, v1 must not be consulted.
      when(httpWrapper.get(any)).thenAnswer((invocation) async {
        final uri = invocation.positionalArguments.first as Uri;
        if (uri.path.endsWith('/attestation/${VERIFY_V2_PROPOSE.decryptedId}')) {
          return Response(
            jsonEncode({
              'origin': VERIFY_V2_ORIGIN,
              'attestationId': VERIFY_V2_PROPOSE.decryptedId,
              'isScam': false,
            }),
            200,
          );
        }
        return Response('', 404);
      });

      final context = await proposalVerifyContext('');

      expect(context?.validation, Validation.UNKNOWN);
      expect(context?.origin, '');
    });
  });
}
