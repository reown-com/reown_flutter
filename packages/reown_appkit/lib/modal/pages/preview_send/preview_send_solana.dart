import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:get_it/get_it.dart';
import 'dart:ui' as ui;

import 'package:reown_appkit/modal/constants/key_constants.dart';
import 'package:reown_appkit/modal/models/send_data.dart';
import 'package:reown_appkit/modal/pages/preview_send/send_response.dart';
import 'package:reown_appkit/modal/pages/preview_send/solana_send_builder.dart';
import 'package:reown_appkit/modal/pages/preview_send/widgets.dart';
import 'package:reown_appkit/modal/services/analytics_service/i_analytics_service.dart';
import 'package:reown_appkit/modal/services/analytics_service/models/analytics_event.dart';
import 'package:reown_appkit/modal/services/blockchain_service/models/token_balance.dart';
import 'package:reown_appkit/modal/services/toast_service/i_toast_service.dart';
import 'package:reown_appkit/modal/services/toast_service/models/toast_message.dart';
import 'package:reown_appkit/modal/utils/core_utils.dart';
import 'package:reown_appkit/modal/widgets/icons/rounded_icon.dart';
import 'package:reown_appkit/modal/widgets/widget_stack/i_widget_stack.dart';
import 'package:reown_appkit/reown_appkit.dart' hide TransactionExtension;
import 'package:reown_appkit/modal/constants/style_constants.dart';
import 'package:reown_appkit/modal/widgets/modal_provider.dart';
import 'package:reown_appkit/modal/widgets/navigation/navbar.dart';

import 'package:reown_appkit/solana/solana_web3/solana_web3.dart' as solana;

class PreviewSendSolana extends StatefulWidget {
  const PreviewSendSolana({
    required this.sendData,
    required this.sendTokenData,
    required this.networkTokenData,
    required this.originalSendValue,
    required this.isMaxSend,
    required this.isContractCall,
    required this.senderAddress,
    required this.recipientAddress,
  });

  final SendData sendData;
  final TokenBalance sendTokenData;
  final TokenBalance? networkTokenData;
  final String originalSendValue;
  final bool isMaxSend;
  final bool isContractCall;
  final String senderAddress;
  final String recipientAddress;

  @override
  State<PreviewSendSolana> createState() => _PreviewSendSolanaState();
}

class _PreviewSendSolanaState extends State<PreviewSendSolana> {
  IAnalyticsService get _analyticsService => GetIt.I<IAnalyticsService>();
  IToastService get _toastService => GetIt.I<IToastService>();
  IWidgetStack get _widgetStack => GetIt.I<IWidgetStack>();

  late final IReownAppKitModal _appKitModal;
  late SendData _sendData;
  late final TokenBalance _sendTokenData;
  late final TokenBalance _nativeTokenData;
  late final String _originalSendValue;
  late final bool _isMaxSend;
  late final bool _isContractCall;
  late final String _senderAddress;
  late final String _recipientAddress;

  solana.Connection? _connection;
  SolanaPreparedSend? _preparedSend;
  String? _errorMessage;
  bool _isPreparing = false;

  /// Updates in a row that couldn't read the network, and how many of them are
  /// accepted before the prepared transaction is considered too old.
  int _failedUpdates = 0;
  static const _maxFailedUpdates = 2;
  bool _isSending = false;

  Timer? _refreshTimer;

  bool get _isSendEnabled => _preparedSend != null && !_isSending;

  void _logger(String m) => _appKitModal.appKit!.core.logger.d(m);
  //
  @override
  void initState() {
    super.initState();
    _sendData = widget.sendData;
    _sendTokenData = widget.sendTokenData;
    _originalSendValue = widget.originalSendValue;
    _isMaxSend = widget.isMaxSend;
    _isContractCall = widget.isContractCall;
    _senderAddress = widget.senderAddress;
    _recipientAddress = widget.recipientAddress;
    // Fees are paid in SOL, whatever token is sent
    final networkTokenData = widget.networkTokenData;
    _nativeTokenData =
        networkTokenData != null &&
            SolanaSendBuilder.isNativeToken(networkTokenData)
        ? networkTokenData
        : TokenBalance(symbol: 'SOL');
    //

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      _appKitModal = ModalProvider.of(context).instance;
      await _prepareSend();
    });
  }

  SolanaSendBuilder get _sendBuilder {
    final rpcUrl = _appKitModal.selectedChain!.extraRpcUrls.first;
    _connection ??= solana.Connection(
      solana.Cluster.https(Uri.parse(rpcUrl).authority),
    );
    return SolanaSendBuilder(_connection!);
  }

  Future<SolanaPreparedSend> _buildSend() {
    if (_isContractCall) {
      return _sendBuilder.prepareToken(
        chainId: _sendTokenData.chainId!,
        sender: _senderAddress,
        recipient: _recipientAddress,
        tokenAddress: _sendTokenData.address ?? '',
        amount: _originalSendValue,
        tokenDecimals: int.tryParse(_sendTokenData.quantity?.decimals ?? ''),
      );
    }
    return _sendBuilder.prepareNative(
      sender: _senderAddress,
      recipient: _recipientAddress,
      amount: _originalSendValue,
      isMaxSend: _isMaxSend,
    );
  }

  /// Builds the transaction and estimates its cost. It never changes the
  /// transaction nor the state of the button while a request is pending.
  Future<void> _prepareSend() async {
    if (_isPreparing || _isSending) return;
    _isPreparing = true;
    try {
      final preparedSend = await _buildSend();
      if (!mounted || _isSending) return;
      _logger(
        '[$runtimeType] transaction '
        '${jsonEncode(preparedSend.transaction.toJson())}',
      );
      setState(() {
        _preparedSend = preparedSend;
        _failedUpdates = 0;
        _sendData = _sendData.copyWith(amount: preparedSend.formattedAmount);
        _errorMessage = null;
      });
      _startRefreshTimer();
    } catch (e) {
      if (!mounted || _isSending) return;
      // The timer tries again, meanwhile the last transaction can be sent
      if (_preparedSend != null &&
          e is SolanaSendException &&
          e.isReadError &&
          ++_failedUpdates <= _maxFailedUpdates) {
        return;
      }
      final message = e is SolanaSendException
          ? e.message
          : 'Couldn\'t prepare the transaction';
      if (message != _errorMessage) {
        _toastService.show(ToastMessage(type: ToastType.error, text: message));
      }
      setState(() {
        _preparedSend = null;
        _errorMessage = message;
      });
      if (e is SolanaSendException && !e.canRetry) {
        _refreshTimer?.cancel();
      } else {
        _startRefreshTimer();
      }
    } finally {
      _isPreparing = false;
    }
  }

  void _startRefreshTimer() {
    _refreshTimer ??= Timer.periodic(
      const Duration(seconds: 10),
      (_) => _prepareSend(),
    );
  }

  /// The Solana methods of the protocol take the transaction in base64.
  String _encodeTransaction(solana.Transaction transaction) {
    const config = solana.TransactionSerializableConfig(
      verifySignatures: false,
    );
    final bytes = transaction.serialize(config).asUint8List();
    return base64.encode(bytes);
  }

  Future<void> _sendTransaction() async {
    final preparedSend = _preparedSend;
    if (_isSending || preparedSend == null) return;
    setState(() => _isSending = true);

    final valueToSend = CoreUtils.formatStringBalance(
      _sendData.amount!,
      precision: 3,
    );
    _analyticsService.sendEvent(
      WalletFeatureSendInitiated(
        network: _sendTokenData.chainId!,
        sendToken: _sendTokenData.symbol!,
        sendAmount: valueToSend,
      ),
    );
    try {
      final send = await _sendBuilder.refresh(preparedSend);
      // The user left the screen before the request was made
      if (!mounted) return;

      final response = await _appKitModal.request(
        topic: _appKitModal.session!.topic,
        chainId: _sendTokenData.chainId!,
        request: SessionRequestParams(
          method: 'solana_signAndSendTransaction',
          params: {
            'transaction': _encodeTransaction(send.transaction),
            'pubkey': _senderAddress,
            'feePayer': _senderAddress,
            ...send.transaction.message.toJson(),
          },
        ),
      );
      checkSolanaSendResponse(response);

      _analyticsService.sendEvent(
        WalletFeatureSendSuccess(
          network: _sendTokenData.chainId!,
          sendToken: _sendTokenData.symbol!,
          sendAmount: valueToSend,
          hash: response.toString(),
        ),
      );
    } catch (e) {
      _toastService.show(
        ToastMessage(type: ToastType.error, text: sendErrorMessage(e)),
      );
      _analyticsService.sendEvent(
        WalletFeatureSendError(
          network: _sendTokenData.chainId!,
          sendToken: _sendTokenData.symbol!,
          sendAmount: valueToSend,
        ),
      );
      if (mounted) setState(() => _isSending = false);
      return;
    }

    _toastService.show(
      ToastMessage(type: ToastType.success, text: 'Send success'),
    );
    // The modal may have been closed, or the user may be on another screen
    if (mounted && _widgetStack.containsKey(KeyConstants.walletFeaturesPage)) {
      _widgetStack.popUntil(KeyConstants.walletFeaturesPage);
    }
  }

  /// Leaving the screen doesn't cancel a request that the wallet already has.
  void _leave() {
    if (_isSending) {
      _toastService.show(
        ToastMessage(
          type: ToastType.info,
          text: 'It may still be sent. Check your wallet before sending again',
        ),
      );
    }
    _widgetStack.pop();
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _refreshTimer = null;
    _connection?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final themeColors = ReownAppKitModalTheme.colorsOf(context);
    final themeData = ReownAppKitModalTheme.getDataOf(context);
    return ModalNavbar(
      title: 'Review send',
      onBack: _leave,
      divider: false,
      body: Container(
        padding: const EdgeInsets.only(
          left: kPadding16,
          right: kPadding16,
          top: kPadding16,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SendRow(
              sendTokenData: _sendTokenData,
              sendData: _sendData,
              originalSendValue: _originalSendValue,
              // Exact amount, without rounding
              displayAmount: _isContractCall ? _sendData.amount : null,
            ),
            const SizedBox.square(dimension: kPadding6),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: kPadding8),
              child: SvgPicture.asset(
                colorFilter: ColorFilter.mode(
                  themeColors.foreground200,
                  BlendMode.srcIn,
                ),
                'lib/modal/assets/icons/arrow_down.svg',
                package: 'reown_appkit',
                width: 14.0,
                height: 14.0,
              ),
            ),
            ReceiveRow(sendData: _sendData),
            const SizedBox.square(dimension: kPadding16),
            if (_preparedSend case final preparedSend?)
              DetailsRow(
                nativeTokenData: _nativeTokenData,
                sendData: _sendData,
                requiredGasInTokens: solana.lamportsToSol(
                  preparedSend.networkCost,
                ),
              ),
            const SizedBox.square(dimension: kPadding16),
            Center(
              child: RichText(
                textAlign: TextAlign.center,
                text: TextSpan(
                  children: [
                    WidgetSpan(
                      child: RoundedIcon(
                        assetPath: 'lib/modal/assets/icons/warning.svg',
                        assetColor: themeColors.foreground250,
                        circleColor: Colors.transparent,
                        borderColor: Colors.transparent,
                        padding: 0.0,
                        size: 14.0,
                      ),
                      alignment: ui.PlaceholderAlignment.middle,
                    ),
                    TextSpan(
                      text:
                          ' ${_errorMessage ?? 'Review transaction carefully'}',
                      style: themeData.textStyles.small400.copyWith(
                        color: themeColors.foreground200,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox.square(dimension: kPadding16),
            SendButtonRow(
              onCancel: _leave,
              onSend: _isSendEnabled ? _sendTransaction : null,
              isSending: _isSending,
            ),
            const SizedBox.square(dimension: kPadding12),
          ],
        ),
      ),
    );
  }
}
