import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:reown_core/i_core_impl.dart';
import 'package:reown_core/relay_client/websocket/i_http_client.dart';
import 'package:reown_core/verify/i_verify.dart';
import 'package:reown_core/verify/i_verify_store.dart';
import 'package:reown_core/verify/jwt_validation.dart';
import 'package:reown_core/verify/models/jwk.dart';
import 'package:reown_core/verify/models/verify_context.dart';
import 'package:reown_core/utils/constants.dart';

class Verify implements IVerify {
  final IReownCore _core;
  final IHttpClient _httpClient;
  final IVerifyStore _verifyStore;
  JWK? _publicKey;

  static const String _verifyUrl = ReownConstants.VERIFY_SERVER;
  static const String _verifyUrlV2 = '$_verifyUrl/v2';

  Verify({
    required IReownCore core,
    required IHttpClient httpClient,
    required IVerifyStore verifyStore,
  }) : _core = core,
       _httpClient = httpClient,
       _verifyStore = verifyStore;

  @override
  Future<void> init() async {
    _core.logger.d('[$runtimeType] init');
    await _verifyStore.init();
    await checkPublicKey();
  }

  @override
  Future<AttestationResponse?> resolve({
    required String attestationId,
    required String? attestationJWT,
    String? encryptedId,
  }) async {
    try {
      // An empty attestation means the relay has no attestation for this
      // message. Like the JS SDK, resolve to unknown without the v1 lookup.
      if (attestationJWT != null && attestationJWT.isEmpty) {
        throw AttestationNotFound(
          code: 404,
          message: 'No attestation for this message',
        );
      }

      // resolve v2: the attestation is bound to the encrypted relay message
      final hasAttestationJWT = (attestationJWT ?? '').isNotEmpty;
      final v2Response = await resolveV2(encryptedId, attestationJWT);
      if (v2Response != null) {
        return v2Response;
      }

      // A v2 attestation was present but could not be validated. Do not fall
      // back to the v1 lookup; resolve to UNKNOWN instead.
      if (hasAttestationJWT) {
        throw AttestationNotValid(
          code: 400,
          message: 'Attestation for this dapp could not be validated',
        );
      }

      // resolve v1: looked up by the decrypted payload hash
      final uri = Uri.parse(
        '$_verifyUrl/attestation/$attestationId?v2Supported=true',
      );
      _core.logger.d('[$runtimeType] resolve attestationId: $attestationId');
      final response = await _httpClient.get(uri).timeout(Duration(seconds: 5));
      if (response.statusCode == 404 || response.body.isEmpty) {
        throw AttestationNotFound(
          code: 404,
          message: 'Attestion for this dapp could not be found',
        );
      }
      if (response.statusCode != 200) {
        throw Exception('Attestation response error: ${response.statusCode}');
      }
      return AttestationResponse.fromJson(jsonDecode(response.body));
    } catch (e, s) {
      if (e is! AttestationNotFound && e is! AttestationNotValid) {
        _core.logger.e('[$runtimeType] resolve error: $e, $s');
      }
      rethrow;
    }
  }

  @override
  Validation getValidation(AttestationResponse? attestation, Uri? metadataUri) {
    if (attestation?.isScam == true) {
      return Validation.SCAM;
    }

    if ((attestation?.origin ?? '').isEmpty ||
        (metadataUri?.origin ?? '').isEmpty) {
      return Validation.INVALID;
    }

    return attestation!.origin == metadataUri!.origin
        ? Validation.VALID
        : Validation.INVALID;
  }
}

extension VerifyV2 on Verify {
  Future<String?> register({
    required String id,
    required String decryptedId,
  }) async {
    throw UnimplementedError();
  }

  /// Resolves a Verify v2 [attestationJWT]. [encryptedId] is the hash of the
  /// encrypted relay message the attestation must be bound to.
  Future<AttestationResponse?> resolveV2(
    String? encryptedId,
    String? attestationJWT,
  ) async {
    if ((attestationJWT ?? '').isNotEmpty) {
      _core.logger.d('[$runtimeType] resolve attestationJWT: $attestationJWT');
      if ((encryptedId ?? '').isEmpty) {
        _core.logger.e('[$runtimeType] no encrypted message id to bind to');
        return null;
      }
      final response = await isValidJwtAttestation(
        encryptedId!,
        attestationJWT!,
      );
      return response;
    }
    return null;
  }

  Future<void> checkPublicKey() async {
    _publicKey = getPersistedPublicKey();
    if (_publicKey != null && _publicKey!.isExpired()) {
      _core.logger.d('[$runtimeType] verify v2 public key has expired');
      await removePublicKey();
    }
    if (_publicKey == null) {
      await fetchAndPersistPublicKey();
    } else {
      _core.logger.d('[$runtimeType] verify v2 publicKey is still valid');
    }
  }

  Future<JWK?> fetchPublicKey() async {
    try {
      final url = Uri.parse('${Verify._verifyUrlV2}/public-key');
      _core.logger.d('[$runtimeType] fetching public key from $url');
      final response = await _httpClient.get(url).timeout(Duration(seconds: 5));
      final pk = JWK.fromJson(jsonDecode(response.body));
      final expDate = DateTime.fromMillisecondsSinceEpoch(pk.expiresAt * 1000);
      _core.logger.d('[$runtimeType] public key fetched: ${pk.toJson()}');
      _core.logger.d('[$runtimeType] public key expires on: $expDate');
      return pk;
    } catch (e) {
      _core.logger.e('[$runtimeType] fetching public error: $e');
    }
    return null;
  }

  JWK? getPersistedPublicKey() => _verifyStore.getItem();

  Future<void> persistPublicKey(JWK key) async {
    _core.logger.d('[$runtimeType] persisting public key: ${key.toJson()}');
    await _verifyStore.setItem(key);
    _publicKey = key;
  }

  Future<void> removePublicKey() async {
    _core.logger.d('[$runtimeType] removing verify v2 public key');
    await _verifyStore.removeItem();
    _publicKey = null;
  }

  Future<AttestationResponse?> isValidJwtAttestation(
    String encryptedId,
    String attestationJWT,
  ) async {
    final key = await getPublicKey();
    _core.logger.d('[$runtimeType] validating v2 public key: ${key?.toJson()}');
    VerifyClaims? claims;
    try {
      if (key != null) {
        claims = validateAttestation(attestationJWT, key);
        _core.logger.d('[$runtimeType] claims: $claims');
      }
    } catch (e) {
      _core.logger.e('[$runtimeType] error validating attestation: $e');
    }

    if (claims == null) {
      final newKey = await fetchAndPersistPublicKey();
      try {
        if (newKey != null) {
          claims = validateAttestation(attestationJWT, newKey);
          _core.logger.d('[$runtimeType] claims: $claims');
        }
      } catch (e) {
        _core.logger.e('[$runtimeType] error validating attestation: $e');
      }
    }

    if (claims == null) return null;
    return attestationResponseFromClaims(encryptedId, claims);
  }

  /// Applies attestation policy to signature-validated JWT claims.
  ///
  /// The signed claims are trusted only when they are bound to the message
  /// being verified (the `id` claim equals [encryptedId], the hash of the
  /// encrypted relay message as received) and the server
  /// marked the attestation as verified (`isVerified`). A scam attestation
  /// bound to the message is surfaced even when it is not marked as verified,
  /// so it can be shown to the user. Returns null when the
  /// attestation must not be trusted, which resolves to an unknown/invalid
  /// verify context rather than a valid one.
  @visibleForTesting
  AttestationResponse? attestationResponseFromClaims(
    String encryptedId,
    VerifyClaims claims,
  ) {
    // The attestation must be bound to this message: the JWT `id` claim must
    // match [encryptedId].
    if (claims.id != encryptedId) {
      _core.logger.e(
        '[$runtimeType] attestation id does not match the message',
      );
      return null;
    }
    // Surface a scam attestation even when it is not marked as verified.
    if (claims.isScam == true) {
      return AttestationResponse(
        origin: claims.origin,
        attestationId: encryptedId,
        isScam: true,
      );
    }
    // Honour the server's verification flag.
    if (!claims.isVerified) {
      _core.logger.e('[$runtimeType] attestation is not verified');
      return null;
    }
    return AttestationResponse(
      origin: claims.origin,
      attestationId: encryptedId,
      isScam: claims.isScam,
    );
  }

  Future<JWK?> getPublicKey() async {
    if (_publicKey != null) return _publicKey;
    return await fetchAndPersistPublicKey();
  }

  Future<JWK?> fetchAndPersistPublicKey() async {
    try {
      final key = await fetchPublicKey();
      if (key == null) return null;
      await persistPublicKey(key);
      return key;
    } catch (e) {
      _core.logger.e('[$runtimeType] fetch and persist public key error, $e');
    }
    return null;
  }

  VerifyClaims validateAttestation(String attestation, JWK key) {
    final isValid = JWTValidator.verifyES256JWT(attestation, key.toBytes());
    // invalid, expired
    if (isValid) {
      final Map<String, dynamic> claims = JWTValidator.decodeClaimsJWT(
        attestation,
      );
      final verifyClaims = VerifyClaims.fromJson(claims);
      if (verifyClaims.isExpired()) {
        throw StateError('JWT attestation expired');
      }
      return verifyClaims;
    }
    throw StateError('Invalid JWT attestation');
  }
}
