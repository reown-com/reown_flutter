import 'package:reown_appkit/modal/services/third_party_wallet_service.dart';
import 'package:reown_appkit/reown_appkit.dart';

/// Throws if [response] isn't the result of a completed send request.
///
/// `IReownAppKitModal.request` returns `null` for some errors, and some
/// wallets answer with an object that describes the error.
void checkSendResponse(dynamic response) {
  if (response == null || response == '') {
    throw ReownAppKitModalException(
      'The wallet didn\'t confirm the send. '
      'Check your wallet before trying again',
    );
  }
  if (response is! Map) return;

  final error = response['error'];
  final hasError =
      response.containsKey('errorCode') ||
      error != null ||
      (response.containsKey('code') && response.containsKey('message'));
  if (!hasError) return;

  final message =
      response['errorMessage'] ??
      (error is Map ? error['message'] : error) ??
      response['message'] ??
      'Request failed';
  throw ReownAppKitModalException('$message');
}

/// Text to show for an [error] thrown by a send request.
String sendErrorMessage(Object error) => switch (error) {
  JsonRpcError(:final message) => message ?? 'Error',
  ReownSignError(:final message) => message,
  ReownAppKitModalException(:final message) => '$message',
  ThirdPartyWalletException(:final message) => message,
  ArgumentError(:final name) => 'Invalid ${name ?? 'argument'}',
  _ => error.toString().replaceFirst('Exception: ', ''),
};
