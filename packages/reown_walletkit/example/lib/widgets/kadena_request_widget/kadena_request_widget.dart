import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:kadena_dart_sdk/kadena_dart_sdk.dart';
import 'package:reown_walletkit/reown_walletkit.dart';
import 'package:reown_walletkit_wallet/theme/app_colors.dart';
import 'package:reown_walletkit_wallet/theme/app_spacing.dart';
import 'package:reown_walletkit_wallet/utils/test_ids.dart';
import 'package:reown_walletkit_wallet/widgets/custom_button.dart';
import 'package:reown_walletkit_wallet/widgets/shared/app_icon_widget.dart';
import 'package:reown_walletkit_wallet/widgets/shared/request_info_row.dart';
import 'package:reown_walletkit_wallet/widgets/wc_connection_request/verify_section.dart';
import 'package:reown_walletkit_wallet/widgets/wc_request_modal/request_sheet_controller.dart';

/// Multi-step signing modal for Kadena requests.
///
/// Handles both single-payload (kadena_sign_v1) and multi-payload
/// (kadena_quicksign_v1) flows. The user approves or rejects each
/// [PactCommandPayload] one at a time.
///
/// Decides [controller] with a [List<bool>] where each entry corresponds to
/// the user's decision for the payload at the same index, then stays open
/// until the controller is closed.
class KadenaRequestWidget extends StatefulWidget {
  const KadenaRequestWidget({
    super.key,
    required this.controller,
    this.requester,
    this.verifyContext,
    required this.payloads,
  });

  final RequestSheetController<List<bool>> controller;
  final ConnectionMetadata? requester;
  final VerifyContext? verifyContext;
  final List<PactCommandPayload> payloads;

  @override
  State<KadenaRequestWidget> createState() => _KadenaRequestWidgetState();
}

class _KadenaRequestWidgetState extends State<KadenaRequestWidget> {
  int _currentIndex = 0;
  final List<bool> _responses = [];

  bool get _isMultiStep => widget.payloads.length > 1;

  String get _title {
    final appName = widget.requester?.metadata.name ?? '';
    final suffix = appName.isNotEmpty ? ' for $appName' : '';
    if (_isMultiStep) {
      return 'Sign ${_currentIndex + 1} of ${widget.payloads.length}$suffix';
    }
    return 'Sign transaction$suffix';
  }

  void _onApprove() => _respond(true);

  void _onReject() => _respond(false);

  void _respond(bool approved) {
    _responses.add(approved);
    if (_currentIndex < widget.payloads.length - 1) {
      setState(() => _currentIndex++);
    } else if (approved) {
      widget.controller.approve(_responses);
    } else {
      widget.controller.reject(_responses);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final metadata = widget.requester?.metadata;
    final payload = widget.payloads[_currentIndex];
    final caps =
        payload.signers.isNotEmpty ? (payload.signers.first.clist ?? []) : [];

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: AppSpacing.s2),
        if (metadata != null)
          Center(child: AppIcon(metadata: metadata, size: 64.0)),
        const SizedBox(height: AppSpacing.s3),
        Text(
          _title,
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 20.0,
            fontWeight: FontWeight.w400,
            letterSpacing: -0.6,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: AppSpacing.s5),
        Flexible(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                VerifySection(
                  verifyContext: widget.verifyContext,
                  declaredUrl: metadata?.url,
                ),
                const SizedBox(height: AppSpacing.s2),
                RequestInfoRow(
                  label: 'Pact Command',
                  value: jsonEncode(payload),
                ),
                ...caps.map(
                  (cap) {
                    final dynamic rawName = cap.name;
                    final String label = rawName?.toString() ?? 'Unknown';
                    final dynamic rawArgs = cap.args;
                    final List<dynamic> argsList =
                        rawArgs is List ? rawArgs : const [];
                    final String value = argsList.isEmpty
                        ? '—'
                        : argsList.map((a) => a.toString()).join(', ');

                    return Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.s2),
                      child: RequestInfoRow(
                        label: label,
                        value: value,
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.s5),
        RequestSheetScope(
          controller: widget.controller,
          builder: (context, status) => Row(
            children: [
              CustomButton(
                testId: TestIds.walletRequestReject,
                onTap: status == RequestSheetStatus.idle ? _onReject : null,
                isLoading: status == RequestSheetStatus.rejecting,
                style: CustomButtonStyle.outlined,
                child: Text(
                  'Reject',
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 16.0,
                    fontWeight: FontWeight.w400,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
              const SizedBox(width: AppSpacing.s3),
              CustomButton(
                testId: TestIds.walletRequestApprove,
                onTap: status == RequestSheetStatus.idle ? _onApprove : null,
                isLoading: status == RequestSheetStatus.approving,
                type: CustomButtonType.normal,
                child: Text(
                  'Sign',
                  style: TextStyle(
                    color: colors.onAccent,
                    fontSize: 16.0,
                    fontWeight: FontWeight.w400,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
