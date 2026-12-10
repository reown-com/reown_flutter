import 'package:reown_core/verify/models/verify_context.dart';

abstract class IVerify {
  Future<void> init();

  /// Resolves the Verify attestation of a received request.
  ///
  /// [attestationId] is the hash of the decrypted JSON-RPC payload and is
  /// only used for the Verify v1 lookup, when no [attestationJWT] is present.
  ///
  /// [encryptedId] is the hash of the encrypted relay message, exactly as it
  /// was received. A Verify v2 [attestationJWT] is only trusted when its `id`
  /// claim equals [encryptedId].
  Future<AttestationResponse?> resolve({
    required String attestationId,
    required String? attestationJWT,
    String? encryptedId,
  });

  Validation getValidation(AttestationResponse? attestation, Uri? metadataUri);
}
