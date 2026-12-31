import 'package:flutter/material.dart';

import 'package:reown_appkit/modal/constants/key_constants.dart';
import 'package:reown_appkit/modal/models/send_data.dart';
import 'package:reown_appkit/modal/pages/preview_send/preview_send_evm.dart';
import 'package:reown_appkit/modal/pages/preview_send/preview_send_solana.dart';
import 'package:reown_appkit/modal/pages/preview_send/solana_send_builder.dart';
import 'package:reown_appkit/modal/services/blockchain_service/models/token_balance.dart';
import 'package:reown_appkit/reown_appkit.dart';
import 'package:reown_appkit/modal/widgets/modal_provider.dart';

class PreviewSendPage extends StatelessWidget {
  final SendData sendData;
  final TokenBalance sendTokenData;
  final TokenBalance? networkTokenData;

  /// Whether the user chose to send the maximum. In that case the amount is the
  /// balance of [sendTokenData] and, for a native token, the current cost is
  /// subtracted from it. Entering the whole balance has the same result.
  final bool isMaxSend;

  const PreviewSendPage({
    required this.sendData,
    required this.sendTokenData,
    required this.networkTokenData,
    this.isMaxSend = false,
  }) : super(key: KeyConstants.previewSendPageKey);

  String get _namespace =>
      NamespaceUtils.getNamespaceFromChain(sendTokenData.chainId!);

  // if sendTokenData.address is not null it means a contract should be called
  bool get _isContractCall => sendTokenData.address != null;

  @override
  Widget build(BuildContext context) {
    final appKitModal = ModalProvider.of(context).instance;
    final chainId = sendTokenData.chainId!;
    final namespace = NamespaceUtils.getNamespaceFromChain(chainId);
    final senderAddress = appKitModal.session!.getAddress(namespace)!;

    // The amount is passed as entered, since formatting it could round it
    final sendValue = isMaxSend
        ? sendTokenData.quantity?.numeric ?? sendData.amount!
        : sendData.amount!;

    if (_namespace == NetworkUtils.solana) {
      final isNative = SolanaSendBuilder.isNativeToken(sendTokenData);
      return PreviewSendSolana(
        sendData: sendData,
        sendTokenData: sendTokenData,
        networkTokenData: networkTokenData,
        originalSendValue: sendValue,
        // Only SOL pays the fee out of the amount
        isMaxSend:
            isNative &&
            SolanaSendBuilder.isMaxAmount(
              sendValue,
              sendTokenData.quantity?.numeric,
              SolanaSendBuilder.solDecimals,
            ),
        isContractCall: !isNative,
        senderAddress: senderAddress,
        recipientAddress: sendData.address!,
      );
    }

    return PreviewSendEvm(
      sendData: sendData,
      sendTokenData: sendTokenData,
      networkTokenData: networkTokenData,
      originalSendValue: sendValue,
      // Only the native token pays the gas out of the amount
      isMaxSend:
          !_isContractCall &&
          SolanaSendBuilder.isMaxAmount(
            sendValue,
            sendTokenData.quantity?.numeric,
            int.parse(sendTokenData.quantity?.decimals ?? '18'),
          ),
      isContractCall: _isContractCall,
      senderAddress: senderAddress,
      recipientAddress: sendData.address!,
    );
  }
}
