import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:get_it/get_it.dart';
import 'package:reown_appkit/modal/constants/key_constants.dart';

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
import 'package:reown_appkit/modal/utils/network_tokens.dart';
import 'package:reown_appkit/modal/widgets/widget_stack/i_widget_stack.dart';
import 'package:reown_appkit/reown_appkit.dart';
import 'package:reown_appkit/modal/constants/style_constants.dart';
import 'package:reown_appkit/modal/widgets/modal_provider.dart';
import 'package:reown_appkit/modal/widgets/navigation/navbar.dart';

/// Adds a margin of 10% to the cost of the gas, since it's just an estimation.
/// It's what is subtracted from the balance to send the maximum.
BigInt addGasMargin(BigInt gasCost) =>
    gasCost * BigInt.from(11) ~/ BigInt.from(10);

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

  static const _requestTimeout = Duration(seconds: 15);
  static const _balanceTimeout = Duration(seconds: 5);

  /// Estimated cost of the gas, in base units of the native token. It's `null`
  /// until the first estimation.
  BigInt? _gasCost;

  /// The last native balance read, in base units.
  BigInt? _nativeBalance;
  bool _isEstimating = false;
  Timer? _gasEstimationTimer;

  /// Why the last estimation failed, if it did.
  String? _errorMessage;

  /// A problem of the last estimation that doesn't prevent sending.
  String? _warningMessage;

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
    final decimals = _sendTokenData.quantity?.decimals;
    if (decimals == null && _isContractCall) {
      // With other decimals it would be another amount
      throw const SolanaSendException(
        'This token can\'t be sent: its decimals are missing',
        canRetry: false,
      );
    }
    return int.parse(decimals ?? '18');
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
    final amount = _originalAmount - (_gasCost ?? BigInt.zero);
    return amount.isNegative ? BigInt.zero : amount;
  }

  /// The token that pays the gas.
  TokenBalance get _nativeTokenData =>
      _networkTokenData ??
      (_isContractCall
          ? TokenBalance(
              symbol: _appKitModal.networkOf(_sendTokenData)?.currency,
            )
          : _sendTokenData);

  /// The current balance of the native token in base units. If it can't be read
  /// it's the last known one, or `null` if there is none. The one in the list of
  /// tokens may be outdated.
  Future<BigInt?> _getNativeBalance() async {
    try {
      final response = await _blockchainService
          .rawCall(
            chainId: _sendTokenData.chainId!,
            method: 'eth_getBalance',
            params: [_senderAddress, 'latest'],
          )
          .timeout(_balanceTimeout);
      return _nativeBalance = hexToInt(response.result as String);
    } catch (e) {
      _logger('[$runtimeType] the native balance can\'t be read: $e');
      return _nativeBalance;
    }
  }

  String get _noGasMessage {
    final symbol = _nativeTokenData.symbol ?? 'funds';
    return 'Not enough $symbol to pay the network cost';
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
    // Until the cost is known, the amount shown is the one of the first screen
    if (_isMaxSend && _gasCost == null) return;
    _sendData = _sendData.copyWith(
      amount: SolanaSendBuilder.formatUnits(
        amount,
        _getDecimals(nativeToken: false),
      ),
    );
    _logger('[$runtimeType] transaction ${jsonEncode(_transaction?.toJson())}');
  }

  Future<void> _estimateNetworkCost() async {
    // A slow estimation must not replace the result of a newer one
    if (_isEstimating) return;
    _isEstimating = true;
    try {
      if (_transaction == null) _constructTransaction();
      final chainId = _sendTokenData.chainId!;
      final balanceRequest = _getNativeBalance();
      final gasPrices = await _blockchainService
          .gasPrice(caip2Chain: chainId)
          .timeout(_requestTimeout);
      final gasPrice = gasPrices.standard;
      if (gasPrice == null) {
        throw const SolanaSendException('Couldn\'t get the network cost');
      }
      final balance = await balanceRequest;
      // The estimation would fail without saying why
      if (!_isContractCall && balance != null && _originalAmount > balance) {
        throw const SolanaSendException('Insufficient funds');
      }
      //
      final estimatedGas = await _blockchainService
          .estimateGas(
            transaction: _buildTransaction(_originalAmount).toJson(),
            caip2Chain: chainId,
          )
          .timeout(_requestTimeout);
      // Don't change the transaction while a request is pending
      if (!mounted || _isSending) return;
      //
      final gasCost = gasPrice * estimatedGas;
      _gasCost = addGasMargin(gasCost);

      _constructTransaction();

      if (_amount == BigInt.zero) {
        throw const SolanaSendException('Insufficient funds');
      }
      // Without the buffer, which could block a send that is possible
      final nativeCost = _isContractCall ? gasCost : _amount + gasCost;
      String? warning;
      if (balance != null && nativeCost > balance) {
        warning = _noGasMessage;
        // Some wallets don't pay the gas of a token with the native balance
        if (!_isContractCall) throw SolanaSendException(warning);
      }

      setState(() {
        _errorMessage = null;
        _warningMessage = warning;
        _isSendEnabled = true;
      });
      _startEstimationTimer();
    } catch (e) {
      if (!mounted || _isSending) return;
      _onEstimationError(e);
    } finally {
      _isEstimating = false;
    }
  }

  /// Why it can't be sent or may fail, if there is a problem.
  String? get _problem => _isSendEnabled ? _warningMessage : _errorMessage;

  void _startEstimationTimer() {
    _gasEstimationTimer ??= Timer.periodic(
      const Duration(seconds: 10),
      _reEstimateGas,
    );
  }

  void _onEstimationError(Object error) {
    _logger('[$runtimeType] the estimation failed: $error');
    final description = error.toString().toLowerCase();
    if (_isContractCall && description.contains('insufficient funds for gas')) {
      // The same warning as when the balance is too low
      setState(() {
        _errorMessage = null;
        _warningMessage = _noGasMessage;
        _isSendEnabled = true;
      });
      _startEstimationTimer();
      return;
    }
    final isFundsError = description.contains('insufficient funds');
    // Other errors may have the whole response or the URL of the request
    final message = switch (error) {
      ArgumentError(:final name) => 'Invalid ${name ?? 'argument'}',
      JsonRpcError(:final message) => message ?? 'Some error happened',
      SolanaSendException(:final message) => message,
      _ when isFundsError => 'Insufficient funds',
      _ => 'Couldn\'t estimate the network cost',
    };
    if (message != _errorMessage) {
      _toastService.show(ToastMessage(type: ToastType.error, text: message));
    }
    setState(() {
      _errorMessage = message;
      // After any other error the last transaction is still valid
      if (error is SolanaSendException || isFundsError) {
        _isSendEnabled = false;
      }
    });
    // Trying again doesn't fix a wrong amount or address
    final canRetry =
        error is! ArgumentError &&
        (error is! SolanaSendException || error.canRetry);
    if (canRetry) _startEstimationTimer();
  }

  Future<void> _sendTransaction() async {
    if (_isSending || !_appKitModal.isInSelectedNetwork(_sendTokenData)) return;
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
    // The modal may have been closed in the meantime
    if (isSent && _widgetStack.containsKey(KeyConstants.walletFeaturesPage)) {
      _widgetStack.popUntil(KeyConstants.walletFeaturesPage);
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
          children: [
            // The message and the buttons are always visible
            Flexible(
              child: SingleChildScrollView(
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
                      padding: const EdgeInsets.symmetric(
                        horizontal: kPadding8,
                      ),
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
                    if (_gasCost case final gasCost?)
                      DetailsRow(
                        sendTokenData: _sendTokenData,
                        nativeTokenData: _nativeTokenData,
                        sendData: _sendData,
                        requiredGasInTokens:
                            gasCost /
                            BigInt.from(
                              10,
                            ).pow(_getDecimals(nativeToken: true)),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox.square(dimension: kPadding16),
            ReviewActions(
              sendTokenData: _sendTokenData,
              problem: _problem,
              isSending: _isSending,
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
