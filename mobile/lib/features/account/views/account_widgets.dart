import 'dart:async';

import 'package:flutter/material.dart';

import '../../../design_system/tokens/app_colors.dart';
import '../../../design_system/tokens/app_dimensions.dart';
import '../../../l10n/generated/app_localizations.dart';

/// "Send a new code" that stays disabled, with a visible countdown, until [availableAt]. After a successful
/// resend it confirms inline (announced to screen readers): a snackbar would cover the pinned primary button.
class ResendCodeButton extends StatefulWidget {
  const ResendCodeButton({required this.availableAt, required this.onPressed, super.key});

  final DateTime? availableAt;

  /// Returns true when a new code was sent.
  final Future<bool> Function() onPressed;

  @override
  State<ResendCodeButton> createState() => _ResendCodeButtonState();
}

class _ResendCodeButtonState extends State<ResendCodeButton> {
  Timer? _timer;
  bool _busy = false;
  bool _sent = false;

  int get _secondsLeft {
    final at = widget.availableAt;
    if (at == null) return 0;
    final left = at.difference(DateTime.now()).inMilliseconds;
    return left <= 0 ? 0 : (left / 1000).ceil();
  }

  @override
  void initState() {
    super.initState();
    _tick();
  }

  @override
  void didUpdateWidget(ResendCodeButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.availableAt != widget.availableAt) _tick();
  }

  void _tick() {
    _timer?.cancel();
    if (_secondsLeft > 0) {
      _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (!mounted) return;
        setState(() {});
        if (_secondsLeft == 0) timer.cancel();
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _press() async {
    setState(() {
      _busy = true;
      _sent = false;
    });
    final sent = await widget.onPressed();
    if (mounted) {
      setState(() {
        _busy = false;
        _sent = sent;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final seconds = _secondsLeft;
    final waiting = seconds > 0;
    return Column(
      children: [
        if (_sent)
          Semantics(
            liveRegion: true,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.check_circle_outline, color: AppColors.success, size: AppSizes.iconMd),
                const SizedBox(width: AppSpacing.xs),
                Flexible(
                  child: Text(
                    l10n.accountCodeResent,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: AppColors.onSuccessSoft),
                  ),
                ),
              ],
            ),
          ),
        Center(
          child: TextButton(
            onPressed: waiting || _busy ? null : _press,
            child: Text(waiting ? l10n.accountResendIn(seconds) : l10n.accountResendCode),
          ),
        ),
      ],
    );
  }
}
