import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:get_it/get_it.dart';
import 'package:reown_appkit/modal/constants/key_constants.dart';
import 'dart:ui' as ui;

import 'package:reown_appkit/modal/models/send_data.dart';
import 'package:reown_appkit/modal/pages/preview_send/send_response.dart';
import 'package:reown_appkit/modal/pages/preview_send/solana_send_builder.dart';
import 'package:reown_appkit/modal/pages/preview_send/widgets.dart';
import 'package:reown_appkit/modal/services/analytics_service/i_analytics_service.dart';
import 'package:reown_appkit/modal/services/analytics_service/models/analytics_event.dart';
import 'package:reown_appkit/modal/services/blockchain_service/i_blockchain_service.dart';
import 'package:reown_appkit/modal/services/blockchain_service/models/token_balance.dart';
import 'package:reown_appkit/modal/services/toast_service/i_toast_service.dart';
import 'package:reown_appkit/modal/services/toast_service/models/toast_message.dart';
import 'package:reown_appkit/modal/utils/core_utils.dart';
import 'package:reown_appkit/modal/utils/display_amount.dart';
import 'package:reown_appkit/modal/widgets/icons/rounded_icon.dart';
import 'package:reown_appkit/modal/widgets/widget_stack/i_widget_stack.dart';
import 'package:reown_appkit/reown_appkit.dart';
import 'package:reown_appkit/modal/constants/style_constants.dart';
import 'package:reown_appkit/modal/widgets/modal_provider.dart';
import 'package:reown_appkit/modal/widgets/navigation/navbar.dart';

class PreviewSendEvm extends StatefulWidget {
  const PreviewSendEvm({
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
  State<PreviewSendEvm> createState() => _PreviewSendEvmState();
}

class _PreviewSendEvmState extends State<PreviewSendEvm> {
  IBlockChainService get _blockchainService => GetIt.I<IBlockChainService>();
  IAnalyticsService get _analyticsService => GetIt.I<IAnalyticsService>();
  IToastService get _toastService => GetIt.I<IToastService>();
  IWidgetStack get _widgetStack => GetIt.I<IWidgetStack>();

  late final IReownAppKitModal _appKitModal;
  late SendData _sendData;
  late final TokenBalance _sendTokenData;
  late final TokenBalance? _networkTokenData;
  late final String _originalSendValue;
  late final bool _isMaxSend;
  late final bool _isContractCall;
  late final String _senderAddress;
  late final String _recipientAddress;

  Transaction? _transaction;
  bool _isSendEnabled = false;
  bool _isSending = false;

  /// Estimated cost of the gas, in base units of the native token.
  BigInt _gasCost = BigInt.zero;
  Timer? _gasEstimationTimer;

  /// Why the funds aren't enough for this send, if they aren't.
  String? _fundsError;

  void _logger(String m) => _appKitModal.appKit!.core.logger.d(m);
  //
  @override
  void initState() {
    super.initState();
    _sendData = widget.sendData;
    _sendTokenData = widget.sendTokenData;
    _networkTokenData = widget.networkTokenData;
    _originalSendValue = widget.originalSendValue;
    _isMaxSend = widget.isMaxSend;
    _isContractCall = widget.isContractCall;
    _senderAddress = widget.senderAddress;
    _recipientAddress = widget.recipientAddress;
    //

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      _appKitModal = ModalProvider.of(context).instance;
      await _estimateNetworkCost();
    });
  }

  Future<void> _reEstimateGas(_) async {
    if (_isSending) return;
    await _estimateNetworkCost();
  }

  int _getDecimals({required bool nativeToken}) {
    if (nativeToken) {
      final decimals = _networkTokenData?.quantity?.decimals ?? '18';
      return int.parse(decimals);
    }
    final decimals = _sendTokenData.quantity?.decimals ?? '18';
    return int.parse(decimals);
  }

  /// The amount entered, in base units of the token.
  BigInt get _originalAmount => SolanaSendBuilder.parseUnits(
    _originalSendValue,
    _getDecimals(nativeToken: false),
  );

  /// The amount of the transaction, in base units of the token. The gas is
  /// subtracted from it when it's the maximum of the native token.
  BigInt get _amount {
    if (!_isMaxSend) return _originalAmount;
    final amount = _originalAmount - _gasCost;
    return amount.isNegative ? BigInt.zero : amount;
  }

  double get _gasValue =>
      _gasCost / BigInt.from(10).pow(_getDecimals(nativeToken: true));

  /// Checks that the native token pays for [gasCost], and for the amount too
  /// when it's the token being sent. An unknown balance isn't an error.
  String? _checkFunds(BigInt gasCost) {
    if (_amount == BigInt.zero) return 'Insufficient funds';

    final nativeToken = _isContractCall ? _networkTokenData : _sendTokenData;
    final BigInt balance;
    try {
      balance = SolanaSendBuilder.parseUnits(
        nativeToken?.quantity?.numeric ?? '',
        int.parse(nativeToken?.quantity?.decimals ?? '18'),
      );
    } on Exception {
      return null;
    }
    final nativeAmount = _isContractCall ? BigInt.zero : _amount;
    if (nativeAmount > balance) return 'Insufficient funds';
    if (nativeAmount + gasCost > balance) {
      final symbol = nativeToken?.symbol ?? 'funds';
      return 'Not enough $symbol to pay the network cost';
    }
    return null;
  }

  /// Creates a transaction that sends [amount] base units of the token.
  Transaction _buildTransaction(BigInt amount) {
    if (_isContractCall) {
      final contractAddress = NamespaceUtils.getAccount(
        _sendTokenData.address!,
      );
      return Transaction(
        from: EthereumAddress.fromHex(_senderAddress),
        to: EthereumAddress.fromHex(contractAddress),
        data: hexToBytes(constructCallData(_recipientAddress, amount)),
      );
    }
    return Transaction(
      from: EthereumAddress.fromHex(_senderAddress),
      to: EthereumAddress.fromHex(_recipientAddress),
      value: EtherAmount.fromBigInt(EtherUnit.wei, amount),
    );
  }

  void _constructTransaction() {
    final amount = _amount;
    _transaction = _buildTransaction(amount);
    _sendData = _sendData.copyWith(
      amount: SolanaSendBuilder.formatUnits(
        amount,
        _getDecimals(nativeToken: false),
      ),
    );
    _logger('[$runtimeType] transaction ${jsonEncode(_transaction?.toJson())}');
  }

  Future<void> _estimateNetworkCost() async {
    try {
      if (_transaction == null) _constructTransaction();
      final chainId = _sendTokenData.chainId!;
      final gasPrices = await _blockchainService.gasPrice(caip2Chain: chainId);
      final standardGasPrice = gasPrices.standard ?? BigInt.zero;
      //
      final estimatedGas = await _blockchainService.estimateGas(
        transaction: _buildTransaction(_originalAmount).toJson(),
        caip2Chain: chainId,
      );
      // Don't change the transaction while a request is pending
      if (!mounted || _isSending) return;
      //
      final gasCost = standardGasPrice * estimatedGas;
      // Add a buffer of 10% since this is just an estimation
      _gasCost = gasCost * BigInt.from(11) ~/ BigInt.from(10);

      _constructTransaction();

      // Without the buffer, which could block a send that is possible
      final fundsError = _checkFunds(gasCost);
      if (fundsError != null && fundsError != _fundsError) {
        _toastService.show(
          ToastMessage(type: ToastType.error, text: fundsError),
        );
      }
      setState(() {
        _fundsError = fundsError;
        _isSendEnabled = fundsError == null;
      });

      // The gas may cost less later
      _gasEstimationTimer ??= Timer.periodic(
        Duration(seconds: 10),
        _reEstimateGas,
      );
    } on ArgumentError catch (e) {
      if (!mounted || _isSending) return;
      _toastService.show(
        ToastMessage(
          type: ToastType.error,
          text: 'Invald ${e.name ?? 'argument'}',
        ),
      );
    } on Exception catch (e) {
      if (!mounted || _isSending) return;
      _toastService.show(
        ToastMessage(type: ToastType.error, text: e.toString()),
      );
    } on JsonRpcError catch (e) {
      if (!mounted || _isSending) return;
      _toastService.show(
        ToastMessage(
          type: ToastType.error,
          text: e.message ?? 'Some error happened',
        ),
      );
    }
  }

  Future<void> _sendTransaction() async {
    if (_isSending) return;
    setState(() => _isSending = true);

    var isSent = false;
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
    final appKitModal = ModalProvider.of(context).instance;
    try {
      final response = await appKitModal.request(
        topic: appKitModal.session!.topic,
        chainId: _sendTokenData.chainId!,
        request: SessionRequestParams(
          method: MethodsConstants.ethSendTransaction,
          params: [_transaction!.toJson()],
        ),
      );
      checkSendResponse(response);
      isSent = true;
      _analyticsService.sendEvent(
        WalletFeatureSendSuccess(
          network: _sendTokenData.chainId!,
          sendToken: _sendTokenData.symbol!,
          sendAmount: valueToSend,
          hash: response.toString(),
        ),
      );
      _toastService.show(
        ToastMessage(type: ToastType.success, text: 'Send success'),
      );
      _widgetStack.popUntil(KeyConstants.walletFeaturesPage);
    } on ArgumentError catch (e) {
      _toastService.show(
        ToastMessage(
          type: ToastType.error,
          text: 'Invald ${e.name ?? 'argument'}',
        ),
      );
      _analyticsService.sendEvent(
        WalletFeatureSendError(
          network: _sendTokenData.chainId!,
          sendToken: _sendTokenData.symbol!,
          sendAmount: valueToSend,
        ),
      );
    } on Exception catch (e) {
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
    } on JsonRpcError catch (e) {
      _toastService.show(
        ToastMessage(type: ToastType.error, text: e.message ?? 'Error'),
      );
      _analyticsService.sendEvent(
        WalletFeatureSendError(
          network: _sendTokenData.chainId!,
          sendToken: _sendTokenData.symbol!,
          sendAmount: valueToSend,
        ),
      );
    } finally {
      if (!isSent && mounted) {
        setState(() => _isSending = false);
      }
    }
  }

  @override
  void dispose() {
    _gasEstimationTimer?.cancel();
    _gasEstimationTimer = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final themeColors = ReownAppKitModalTheme.colorsOf(context);
    final themeData = ReownAppKitModalTheme.getDataOf(context);
    return ModalNavbar(
      title: 'Review send',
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
              displayAmount: DisplayAmount.exact(_sendData.amount),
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
            if (_transaction != null)
              DetailsRow(
                nativeTokenData: _networkTokenData ?? _sendTokenData,
                sendData: _sendData,
                requiredGasInTokens: _gasValue,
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
                      text: ' ${_fundsError ?? 'Review transaction carefully'}',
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
              onCancel: () => _widgetStack.pop(),
              onSend: _isSendEnabled && !_isSending ? _sendTransaction : null,
            ),
            const SizedBox.square(dimension: kPadding12),
          ],
        ),
      ),
    );
  }
}
