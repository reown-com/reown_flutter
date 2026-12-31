import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get_it/get_it.dart';

import 'package:reown_appkit/modal/constants/key_constants.dart';
import 'package:reown_appkit/modal/models/send_data.dart';
import 'package:reown_appkit/modal/pages/preview_send/preview_send_evm.dart';
import 'package:reown_appkit/modal/pages/preview_send/preview_send_page.dart';
import 'package:reown_appkit/modal/pages/preview_send/solana_send_builder.dart';
import 'package:reown_appkit/modal/pages/select_token_page.dart';
import 'package:reown_appkit/modal/services/analytics_service/i_analytics_service.dart';
import 'package:reown_appkit/modal/services/analytics_service/models/analytics_event.dart';
import 'package:reown_appkit/modal/services/blockchain_service/i_blockchain_service.dart';
import 'package:reown_appkit/modal/services/blockchain_service/models/token_balance.dart';
import 'package:reown_appkit/modal/services/explorer_service/i_explorer_service.dart';
import 'package:reown_appkit/modal/utils/display_amount.dart';
import 'package:reown_appkit/modal/utils/network_tokens.dart';
import 'package:reown_appkit/modal/widgets/buttons/network_button.dart';
import 'package:reown_appkit/modal/widgets/buttons/simple_icon_button.dart';
import 'package:reown_appkit/modal/widgets/icons/rounded_icon.dart';
import 'package:reown_appkit/modal/widgets/miscellaneous/content_loading.dart';
import 'package:reown_appkit/modal/widgets/miscellaneous/searchbar.dart';
import 'package:reown_appkit/modal/widgets/widget_stack/i_widget_stack.dart';
import 'package:reown_appkit/reown_appkit.dart';
import 'package:reown_appkit/solana/solana_web3/solana_web3.dart' as solana;
import 'package:reown_appkit/modal/constants/style_constants.dart';
import 'package:reown_appkit/modal/widgets/modal_provider.dart';
import 'package:reown_appkit/modal/widgets/navigation/navbar.dart';

class SendPage extends StatefulWidget {
  const SendPage() : super(key: KeyConstants.sendPageKey);

  @override
  State<SendPage> createState() => _SendPageState();
}

/// Chooses the token to send, always one of the selected network. When the
/// network changes it starts again with a token of the new one.
class _SendPageState extends State<SendPage> {
  IBlockChainService get _blockchainService => GetIt.I<IBlockChainService>();

  IReownAppKitModal? _appKitModal;

  /// The network of the tokens.
  String? _chainId;
  List<TokenBalance> _tokens = [];

  /// The token to send, or `null` until the tokens are loaded.
  TokenBalance? _token;

  /// Why there is no token to send, once it's known.
  String? _problem;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final appKitModal = ModalProvider.of(context).instance;
    if (appKitModal == _appKitModal) return;
    _appKitModal?.removeListener(_onModalChange);
    _appKitModal = appKitModal..addListener(_onModalChange);
    _selectToken();
  }

  @override
  void dispose() {
    _appKitModal?.removeListener(_onModalChange);
    super.dispose();
  }

  void _onModalChange() {
    if (_appKitModal!.selectedChain?.chainId == _chainId) return;
    setState(_selectToken);
  }

  void _selectToken() {
    final appKitModal = _appKitModal!;
    _chainId = appKitModal.selectedChain?.chainId;
    _tokens = appKitModal.cachedTokens(_blockchainService);
    _problem = null;
    final selected = _blockchainService.selectedSendToken;
    _token = selected != null && appKitModal.isInSelectedNetwork(selected)
        ? selected
        : _tokens.lastOrNull;
    if (_token == null && _chainId != null) _loadTokens();
  }

  Future<void> _loadTokens() async {
    final chainId = _chainId;
    var tokens = <TokenBalance>[];
    String? problem;
    try {
      tokens = await _appKitModal!.loadTokens(_blockchainService);
      if (tokens.isEmpty) problem = 'No tokens in this network';
    } catch (_) {
      problem = 'Couldn\'t load your tokens';
    }
    // The network may have changed in the meantime
    if (!mounted || chainId != _chainId) return;
    setState(() {
      _tokens = tokens;
      _token = tokens.lastOrNull;
      _problem = problem;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_token case final token?) {
      return _SendForm(key: ValueKey(_chainId), token: token, tokens: _tokens);
    }
    final problem = _problem;
    return ModalNavbar(
      title: 'Send',
      divider: false,
      body: problem == null
          ? const ContentLoading(viewHeight: 200.0)
          : Padding(
              padding: const EdgeInsets.all(kPadding12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    problem,
                    textAlign: TextAlign.center,
                    style: ReownAppKitModalTheme.getDataOf(context)
                        .textStyles
                        .paragraph400
                        .copyWith(
                          color: ReownAppKitModalTheme.colorsOf(
                            context,
                          ).foreground200,
                        ),
                  ),
                  const SizedBox.square(dimension: kPadding16),
                  SizedBox(
                    width: double.infinity,
                    height: kListItemHeight,
                    child: SecondaryButton(
                      title: 'Try again',
                      onTap: () {
                        setState(() => _problem = null);
                        _loadTokens();
                      },
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

class _SendForm extends StatefulWidget {
  const _SendForm({super.key, required this.token, required this.tokens});
  final TokenBalance token;

  /// The tokens of the same network.
  final List<TokenBalance> tokens;

  @override
  State<_SendForm> createState() => _SendFormState();
}

class _SendFormState extends State<_SendForm> with WidgetsBindingObserver {
  IBlockChainService get _blockchainService => GetIt.I<IBlockChainService>();
  IAnalyticsService get _analyticsService => GetIt.I<IAnalyticsService>();
  IWidgetStack get _widgetStack => GetIt.I<IWidgetStack>();

  final _amountController = TextEditingController();
  final _addressController = TextEditingController();
  var _sendData = SendData();
  final _addressFocus = FocusNode();

  /// The token to send, with its current balance once it's read. The one in the
  /// list of tokens may be outdated.
  late TokenBalance _selectedToken;
  late final TokenBalance? _networkToken;

  static const _refreshInterval = Duration(seconds: 10);
  // For each check, even if it takes several requests. It's shorter than the
  // interval, so that they don't overlap
  static const _checkTimeout = Duration(seconds: 4);

  /// The last balance read, in base units of the token.
  BigInt? _balance;

  /// Cost of sending the native token to each recipient, in base units. The one
  /// of `null` is the least it can cost, used until the recipient is known. On
  /// Solana it's the only one, and includes the minimum balance of the sender.
  final Map<String?, BigInt> _networkCosts = {};

  /// Whether the balance and the network cost are being read for the first time.
  late bool _isFirstRead = _isEvm || _isSolana;

  /// Whether each Solana recipient can receive the token, or `null` if it
  /// couldn't be read. It isn't in the map before the first answer.
  final Map<String, bool?> _recipients = {};
  final Set<String> _recipientsBeingRead = {};

  /// The amount entered by the Max button, until the user changes it.
  String? _maxAmount;
  Timer? _refreshTimer;
  solana.Connection? _solanaConnection;

  String get _namespace =>
      NamespaceUtils.getNamespaceFromChain(_selectedToken.chainId!);
  bool get _isEvm => _namespace == 'eip155';
  bool get _isSolana => _namespace == NetworkUtils.solana;

  bool get _isNative => _isSolana
      ? SolanaSendBuilder.isNativeToken(_selectedToken)
      : _selectedToken.address == null;

  /// The decimals of the token, or `null` if they are unknown.
  int? get _decimals {
    final decimals = int.tryParse(_selectedToken.quantity?.decimals ?? '');
    if (decimals != null || !_isNative) return decimals;
    if (_isSolana) return SolanaSendBuilder.solDecimals;
    return _isEvm ? 18 : null;
  }

  /// The address entered, if it's valid.
  String? get _recipient {
    final address = _sendData.address ?? '';
    return _isValidAddress(address) ? address : null;
  }

  @override
  void initState() {
    super.initState();
    _selectedToken = widget.token;
    final namespace = NamespaceUtils.getNamespaceFromChain(
      _selectedToken.chainId!,
    );

    // TODO check this
    if (namespace == 'eip155') {
      _networkToken = widget.tokens.firstWhereOrNull(
        (element) =>
            element.address == null &&
            element.chainId == _selectedToken.chainId,
      );
    } else if (namespace == NetworkUtils.solana) {
      _networkToken = widget.tokens.firstWhereOrNull(
        (element) =>
            element.chainId == _selectedToken.chainId &&
            SolanaSendBuilder.isNativeToken(element),
      );
    } else {
      _networkToken = TokenBalance.fromJson(_selectedToken.toJson());
    }

    _amountController.addListener(() {
      _sendData = _sendData.copyWith(amount: _amountController.text);
      if (_amountController.text != _maxAmount) _maxAmount = null;
      setState(() {});
    });
    _addressController.addListener(() {
      final previous = _recipient;
      _sendData = _sendData.copyWith(address: _addressController.text.trim());
      setState(() {});
      if (_recipient != null && _recipient != previous) {
        if (_isEvm) _readNetworkCost();
        _readRecipient();
      }
      _updateMaxAmount();
    });

    _analyticsService.sendEvent(
      WalletFeatureOpenSend(network: _selectedToken.chainId!),
    );

    if (_isEvm || _isSolana) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _readFirstTime();
        _refreshTimer = Timer.periodic(_refreshInterval, (_) => _refresh());
      });
    }
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _solanaConnection?.dispose();
    _addressFocus.dispose();
    super.dispose();
  }

  Future<void> _readFirstTime() async {
    await Future.wait([_readBalance(), _readNetworkCost()]);
    if (mounted) setState(() => _isFirstRead = false);
  }

  /// Whether a check that may find a problem has no answer yet. It's not the
  /// case when something is read again.
  bool get _isLoading {
    final recipient = _recipient;
    return _isFirstRead ||
        (_recipientsBeingRead.contains(recipient) &&
            !_recipients.containsKey(recipient));
  }

  void _refresh() {
    _readBalance();
    _readNetworkCost();
    _readRecipient();
  }

  String get _senderAddress => _ownAddress!;

  /// The connected address, or `null` after a disconnection.
  String? get _ownAddress =>
      ModalProvider.of(context).instance.session?.getAddress(_namespace);

  /// Only the tokens of Solana can't be sent to the address that has them.
  bool get _isOwnAddressBlocked =>
      _isSolana && !_isNative && _recipient == _ownAddress;

  /// Reads the current balance. If it can't be read the last one is kept, and
  /// without any the amount isn't compared with it.
  Future<void> _readBalance() async {
    final decimals = _decimals;
    if (decimals == null) return;
    try {
      final balance = await (_isEvm ? _evmBalance() : _solanaBalance()).timeout(
        _checkTimeout,
      );
      if (!mounted) return;
      setState(() {
        _balance = balance;
        _selectedToken = _selectedToken.copyWith(
          quantity: Quantity(
            decimals: '$decimals',
            numeric: SolanaSendBuilder.formatUnits(balance, decimals),
          ),
        );
      });
      _updateMaxAmount();
    } catch (_) {
      // The review screen checks it again
    }
  }

  Future<BigInt> _evmBalance() async {
    final owner = _senderAddress;
    final contract = _isNative
        ? null
        : NamespaceUtils.getAccount(_selectedToken.address!);
    // balanceOf(address)
    final data = '0x70a08231${owner.replaceFirst('0x', '').padLeft(64, '0')}';
    final response = await _blockchainService.rawCall(
      chainId: _selectedToken.chainId!,
      method: contract == null ? 'eth_getBalance' : 'eth_call',
      params: [
        contract == null ? owner : {'to': contract, 'data': data},
        'latest',
      ],
    );
    return hexToInt(response.result as String);
  }

  SolanaSendBuilder get _solanaBuilder {
    final appKitModal = ModalProvider.of(context).instance;
    final chain = appKitModal.networkOf(_selectedToken)!;
    final connection = _solanaConnection ??= solana.Connection(
      solana.Cluster.https(Uri.parse(chain.extraRpcUrls.first).authority),
    );
    return SolanaSendBuilder(connection, rpcTimeout: _checkTimeout);
  }

  String? get _solanaTokenAddress =>
      _isNative ? null : _selectedToken.address ?? '';

  Future<BigInt> _solanaBalance() => _solanaBuilder.getBalance(
    chainId: _selectedToken.chainId!,
    owner: _senderAddress,
    tokenAddress: _solanaTokenAddress,
  );

  /// Reads once whether the Solana recipient can receive the token. After a
  /// failure it's read again in the next refresh.
  Future<void> _readRecipient() async {
    final recipient = _recipient;
    if (!_isSolana || recipient == null || _isOwnAddressBlocked) return;
    if (_recipients[recipient] != null) return;
    if (!_recipientsBeingRead.add(recipient)) return;
    bool? isValid;
    try {
      await _solanaBuilder
          .checkRecipient(
            chainId: _selectedToken.chainId!,
            recipient: recipient,
            tokenAddress: _solanaTokenAddress,
          )
          .timeout(_checkTimeout);
      isValid = true;
    } on SolanaRecipientException {
      isValid = false;
    } catch (_) {
      // The review screen checks it again
    }
    _recipientsBeingRead.remove(recipient);
    if (!mounted) return;
    // By recipient, so a late answer never applies to another
    setState(() => _recipients[recipient] = isValid);
  }

  /// Reads the cost of sending the native token. It doesn't depend on the
  /// amount, so it isn't read when the amount changes.
  Future<void> _readNetworkCost() async {
    if (!_isNative) return;
    final recipient = _isEvm ? _recipient : null;
    try {
      final cost =
          await (_isEvm
                  ? _evmNetworkCost(recipient)
                  : _solanaBuilder.getMaxCost(sender: _senderAddress))
              .timeout(_checkTimeout);
      if (!mounted || cost == null) return;
      // By recipient, so a late answer never replaces the one of another
      setState(() => _networkCosts[recipient] = cost);
      _updateMaxAmount();
    } catch (_) {
      // The review screen checks it again
    }
  }

  Future<BigInt?> _evmNetworkCost(String? recipient) async {
    final chainId = _selectedToken.chainId!;
    final transaction = Transaction(
      from: EthereumAddress.fromHex(_senderAddress),
      // Any address without a contract costs the same
      to: EthereumAddress.fromHex(recipient ?? '0x${'0' * 40}'),
      value: EtherAmount.zero(),
    );
    final (price, gas) = await (
      _blockchainService.gasPrice(caip2Chain: chainId),
      _blockchainService.estimateGas(
        transaction: transaction.toJson(),
        caip2Chain: chainId,
      ),
    ).wait;
    final gasPrice = price.standard;
    return gasPrice == null ? null : gasPrice * gas;
  }

  BigInt? get _networkCost => _networkCosts[_recipient] ?? _networkCosts[null];

  /// What the review screen subtracts from the maximum of the native token.
  BigInt? get _maxCost {
    final cost = _networkCost;
    return cost == null || !_isEvm ? cost : addGasMargin(cost);
  }

  void _setMaxAmount() {
    final balance = _selectedToken.quantity?.numeric;
    if (balance == null) return;
    final maxAmount = _subtractMaxCost(balance);
    setState(() => _maxAmount = maxAmount);
    if (_amountController.text != maxAmount) {
      _amountController.text = maxAmount;
    }
  }

  /// Keeps the amount up to date if it's the one entered by the Max button.
  void _updateMaxAmount() {
    if (_maxAmount != null) _setMaxAmount();
  }

  /// The [balance] without the cost, if the cost is known and there is enough.
  String _subtractMaxCost(String balance) {
    final cost = _maxCost;
    final decimals = _decimals;
    if (cost == null || decimals == null) return balance;
    try {
      final units = SolanaSendBuilder.parseUnits(balance, decimals);
      if (units <= cost) return balance;
      return SolanaSendBuilder.formatUnits(units - cost, decimals);
    } on SolanaSendException {
      return balance;
    }
  }

  void _setAddress(String address) {
    _addressController.text = address;
    setState(() {});
  }

  void _pasteAddress() async {
    final clipboardData = await Clipboard.getData(Clipboard.kTextPlain);
    // await Clipboard.setData(ClipboardData(text: ''));
    _setAddress(clipboardData?.text ?? '');
  }

  bool _isValidDecimal(String input) {
    final regex = RegExp(r'^-?\d+(\.\d+)?$');
    return regex.hasMatch(input);
  }

  bool _isValidAddress(String input) {
    final namespace = NamespaceUtils.getNamespaceFromChain(
      _selectedToken.chainId!,
    );
    final regex = RegExp(r'^(0x)?[0-9a-fA-F]{40}$');
    if (namespace == 'eip155') {
      return regex.hasMatch(input);
    }
    if (namespace == NetworkUtils.solana) {
      return SolanaSendBuilder.isValidAddress(input);
    }
    return true;
  }

  bool get _pasteIsVisible {
    return _addressController.text.isEmpty;
  }

  /// What prevents reviewing the send, or `null` if nothing does.
  String? get _problem => _amountProblem ?? _addressProblem;

  String? get _amountProblem {
    final text = _sendData.amount ?? '';
    final isUnfinished = text.endsWith('.') && text.length > 1;
    if (isUnfinished || !text.contains(RegExp('[1-9]'))) return 'Add amount';
    if (!_isValidDecimal(text)) return 'Invalid amount';

    final decimals = _decimals;
    if (decimals == null) return null;
    final BigInt amount;
    try {
      amount = SolanaSendBuilder.parseUnits(text, decimals);
    } on SolanaSendException {
      return 'Too many decimals';
    }

    final balance = _balance;
    if (balance == null) return null;
    if (amount > balance) return 'Insufficient funds';

    final cost = _networkCost;
    final maxCost = _maxCost;
    if (cost == null || maxCost == null) return null;
    // The review screen subtracts the cost from the whole balance. On Solana it
    // checks the other amounts, since they may leave the account empty
    final isEnough = amount == balance
        ? balance > maxCost
        : _isSolana || amount + cost <= balance;
    if (isEnough) return null;
    return 'Not enough ${_selectedToken.symbol ?? 'funds'} '
        'for the network cost';
  }

  String? get _addressProblem {
    if ((_sendData.address ?? '').isEmpty) return 'Add address';
    final recipient = _recipient;
    if (recipient == null) return 'Invalid address';
    if (_isOwnAddressBlocked) return 'Can\'t send to your own address';
    return _recipients[recipient] == false ? 'Not a wallet address' : null;
  }

  @override
  Widget build(BuildContext context) {
    final appKitModal = ModalProvider.of(context).instance;
    final network = appKitModal.networkOf(_selectedToken);
    final chainIcon = GetIt.I<IExplorerService>().getChainIcon(network);
    final themeData = ReownAppKitModalTheme.getDataOf(context);
    final themeColors = ReownAppKitModalTheme.colorsOf(context);
    final problem = _problem;
    final tokenPrice = _selectedToken.price ?? 0.0;
    final sendAmount = _sendData.amount ?? '0.0';
    double sendInFIAT = 0.0;
    if ((_sendData.amount ?? '').isNotEmpty) {
      sendInFIAT = (double.tryParse(sendAmount) ?? 0.0) * tokenPrice;
    }
    return ModalNavbar(
      title: 'Send',
      divider: false,
      body: Container(
        padding: const EdgeInsets.all(kPadding12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              alignment: Alignment.center,
              children: [
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    InputAmountWidget(
                      controller: _amountController,
                      onSubmitted: (value) {
                        _addressFocus.requestFocus();
                      },
                    ),
                    InputAddressWidget(
                      controller: _addressController,
                      focusNode: _addressFocus,
                      onSubmitted: (value) {
                        FocusManager.instance.primaryFocus?.unfocus();
                      },
                    ),
                  ],
                ),
                // Middle rown down icon
                Container(
                  decoration: BoxDecoration(
                    color: themeColors.background125,
                    border: Border.all(
                      color: themeColors.background200,
                      width: 1.0,
                    ),
                    borderRadius: BorderRadius.all(Radius.circular(16.0)),
                  ),
                  padding: const EdgeInsets.all(6.0),
                  child: RoundedIcon(
                    assetPath: 'lib/modal/assets/icons/receive.svg',
                    assetColor: themeColors.foreground275,
                    circleColor: themeColors.grayGlass002,
                    borderColor: themeColors.background125,
                    size: 40.0,
                    borderWidth: 6.0,
                    borderRadius: kPadding12,
                  ),
                ),
                Positioned(
                  top: 18.0,
                  right: kPadding16,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Stack(
                        children: [
                          // TODO rename as TokenButton
                          NetworkButton(
                            serviceStatus: appKitModal.status,
                            chainInfo: network,
                            title: ' ${_selectedToken.symbol}',
                            iconUrl: _selectedToken.iconUrl,
                            onTap: () {
                              _widgetStack.push(SelectTokenPage());
                            },
                          ),
                          Positioned(
                            top: 0,
                            right: 0,
                            child: Container(
                              decoration: BoxDecoration(
                                color: themeColors.background150,
                                borderRadius: BorderRadius.all(
                                  Radius.circular(30.0),
                                ),
                              ),
                              padding: const EdgeInsets.all(1.0),
                              clipBehavior: Clip.antiAlias,
                              child: RoundedIcon(
                                imageUrl: chainIcon,
                                padding: 2.0,
                                size: 16.0,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox.square(dimension: 4.0),
                      Padding(
                        padding: const EdgeInsets.only(right: 4.0),
                        child: GestureDetector(
                          onTap: _setMaxAmount,
                          child: Row(
                            children: [
                              Text(
                                DisplayAmount.tokenBalance(
                                  _selectedToken.quantity?.numeric,
                                ),
                                style: themeData.textStyles.small400.copyWith(
                                  color: themeColors.foreground200,
                                ),
                              ),
                              Text(
                                ' Max ',
                                style: themeData.textStyles.small600.copyWith(
                                  color: themeColors.accent100,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Positioned(
                  top: 70.0,
                  left: 20.0,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 4.0),
                    child: Text(
                      DisplayAmount.fiat(sendInFIAT),
                      style: themeData.textStyles.small400.copyWith(
                        color: themeColors.foreground200,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  bottom: 28.0,
                  right: kPadding16,
                  child: Visibility(
                    visible: _pasteIsVisible,
                    child: SimpleIconButton(
                      leftIcon: 'lib/modal/assets/icons/copy.svg',
                      title: 'Paste',
                      backgroundColor: themeColors.grayGlass002,
                      foregroundColor: themeColors.foreground125,
                      iconSize: 14.0,
                      fontSize: 14.0,
                      onTap: () => _pasteAddress(),
                    ),
                  ),
                ),
                Container(
                  margin: const EdgeInsets.only(left: 60.0),
                  color: themeColors.background125,
                  height: kPadding8,
                  child: SizedBox.square(dimension: 10.0),
                ),
                Container(
                  margin: const EdgeInsets.only(right: 60.0),
                  color: themeColors.background125,
                  height: kPadding8,
                  child: SizedBox.square(dimension: 10.0),
                ),
              ],
            ),
            const SizedBox.square(dimension: kPadding6),
            Row(
              children: [
                const SizedBox.square(dimension: 4.0),
                Expanded(
                  child: SizedBox(
                    height: kListItemHeight,
                    child: problem == null
                        ? PrimaryButton(
                            title: 'Review send',
                            loading: _isLoading,
                            onTap: () {
                              _widgetStack.push(
                                PreviewSendPage(
                                  sendData: _sendData,
                                  sendTokenData: _selectedToken,
                                  networkTokenData: _networkToken,
                                  isMaxSend: _maxAmount != null,
                                ),
                              );
                            },
                          )
                        : SecondaryButton(title: problem),
                  ),
                ),
                const SizedBox.square(dimension: 4.0),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Accepts an amount with a point or a comma as decimal separator, and ignores
/// any other text instead of changing it to a different amount.
class _AmountFormatter extends TextInputFormatter {
  static final _amount = RegExp(r'^\d*\.?\d*$');

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = newValue.text.replaceAll(',', '.');
    return _amount.hasMatch(text) ? newValue.copyWith(text: text) : oldValue;
  }
}

class InputAmountWidget extends StatefulWidget {
  final TextEditingController controller;
  final Function(String value)? onSubmitted;
  final Function(bool value)? onFocus;
  final Widget? suffixIcon;
  const InputAmountWidget({
    super.key,
    required this.controller,
    this.onSubmitted,
    this.onFocus,
    this.suffixIcon,
  });

  @override
  State<InputAmountWidget> createState() => _InputAmountWidgetState();
}

class _InputAmountWidgetState extends State<InputAmountWidget> {
  bool hasFocus = false;

  @override
  Widget build(BuildContext context) {
    final themeData = ReownAppKitModalTheme.getDataOf(context);
    final themeColors = ReownAppKitModalTheme.colorsOf(context);
    return ModalSearchBar(
      height: 100.0,
      controller: widget.controller,
      initialValue: widget.controller.text,
      hint: '0',
      prefixIcon: const SizedBox.square(dimension: kPadding12),
      suffixIcon: const SizedBox.shrink(),
      suffixWidth: 110.0,
      noIcons: true,
      textInputType: const TextInputType.numberWithOptions(decimal: true),
      textInputAction: TextInputAction.next,
      onSubmitted: widget.onSubmitted,
      debounce: false,
      borderOnFocus: false,
      onTextChanged: (_) {},
      onFocusChange: _onFocusChange,
      inputFormatters: [_AmountFormatter()],
      // Aligns the amount with the token button, above the value in USD
      textAlignVertical: const TextAlignVertical(y: -0.35),
      textStyle: themeData.textStyles.title400.copyWith(
        color: themeColors.foreground100,
        fontSize: 32.0,
        height: 1.0,
      ),
    );
  }

  void _onFocusChange(bool focus) {
    if (hasFocus == focus) return;
    widget.onFocus?.call(focus);
    setState(() => hasFocus = focus);
  }
}

class InputAddressWidget extends StatefulWidget {
  final TextEditingController controller;
  final Function(String value)? onSubmitted;
  final Function(bool value)? onFocus;
  final FocusNode? focusNode;
  final Widget? suffixIcon;
  const InputAddressWidget({
    super.key,
    required this.controller,
    this.onSubmitted,
    this.onFocus,
    this.focusNode,
    this.suffixIcon,
  });

  @override
  State<InputAddressWidget> createState() => _InputAddressWidgetState();
}

class _InputAddressWidgetState extends State<InputAddressWidget> {
  bool hasFocus = false;
  @override
  Widget build(BuildContext context) {
    final themeData = ReownAppKitModalTheme.getDataOf(context);
    final themeColors = ReownAppKitModalTheme.colorsOf(context);
    return ModalSearchBar(
      focusNode: widget.focusNode,
      height: 100.0,
      maxLines: widget.controller.text.isEmpty ? 1 : 2,
      controller: widget.controller,
      initialValue: widget.controller.text,
      hint: 'Type or paste address',
      prefixIcon: const SizedBox.square(dimension: kPadding12),
      suffixIcon: const SizedBox.square(dimension: kPadding12),
      noIcons: true,
      textInputType: TextInputType.text,
      textInputAction: TextInputAction.done,
      onSubmitted: widget.onSubmitted,
      debounce: false,
      borderOnFocus: false,
      onTextChanged: (_) {},
      onFocusChange: _onFocusChange,
      textStyle: themeData.textStyles.large500.copyWith(
        color: themeColors.foreground100,
        fontSize: 18.0,
        height: 1.2,
      ),
    );
  }

  void _onFocusChange(bool focus) {
    if (hasFocus == focus) return;
    widget.onFocus?.call(focus);
    setState(() => hasFocus = focus);
  }
}
