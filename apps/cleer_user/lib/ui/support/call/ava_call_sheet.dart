import 'dart:async';
import 'dart:convert';

import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/support/call/ava_call_engine.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Talk to Ava: the call screen. Opens the call at once, shows what is happening and what was said, and ends on
/// End call, on a drop, or at the time limit. Returns a results action (`find:…`) when the customer taps See results.
Future<String?> showAvaCall(BuildContext context) => showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: AppColors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => const AvaCallSheet(),
    );

class AvaCallSheet extends ConsumerStatefulWidget {
  const AvaCallSheet({super.key});
  @override
  ConsumerState<AvaCallSheet> createState() => _AvaCallSheetState();
}

class _AvaCallSheetState extends ConsumerState<AvaCallSheet> {
  String _state = 'connecting';
  String? _problem, _action;
  final _said = <(bool ava, String text)>[];
  Timer? _limit;
  AvaCallEngine? _engine;
  int _maxSeconds = 180;
  bool _live = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  @override
  void dispose() {
    _limit?.cancel();
    if (_live) _engine?.stop();
    super.dispose();
  }

  Future<void> _start() async {
    final engine = ref.read(avaCallEngineProvider), server = ref.read(avaCallServerProvider);
    _engine = engine;
    setState(() {
      _state = 'connecting';
      _problem = null;
      _action = null;
      _said.clear();
    });
    try {
      final call = await server('call.start');
      if (!mounted) return;
      _maxSeconds = (call['maxSeconds'] as num?)?.toInt() ?? 180;
      _live = true;
      _limit = Timer(Duration(seconds: _maxSeconds), () => _end(tr.avaCallTimeUp((_maxSeconds / 60).round())));
      await engine.start(
        url: call['url'] as String,
        session: Map<String, dynamic>.from(call['session'] as Map),
        onEvent: _onEvent,
        // The agent asked for a lookup: the server runs it for this customer and the answer goes back into the call.
        runTool: (name, arguments) async {
          try {
            Object? input;
            try {
              input = jsonDecode(arguments);
            } catch (_) {/* No input. */}
            return jsonEncode(await server('call.tool', {'name': name, 'input': input is Map ? input : const <String, dynamic>{}}));
          } catch (_) {
            return jsonEncode({'output': 'This lookup failed. Say you could not check.'});
          }
        },
      );
    } on AvaCallRefused catch (e) {
      _end(e.message.isEmpty ? tr.avaCallDropped : e.message);
    } catch (_) {
      _end(tr.avaCallDropped);
    }
  }

  void _onEvent(String type, String data) {
    if (!mounted) return;
    switch (type) {
      case 'state':
        setState(() => _state = data);
      case 'you' || 'ava':
        setState(() {
          _said.add((type == 'ava', data));
          if (_said.length > 6) _said.removeAt(0);
        });
      case 'action':
        setState(() => _action = data);
      case 'ended':
        // Our own hang-up has already closed or explained itself.
        if (!_live) return;
        _live = false;
        _limit?.cancel();
        setState(() => _problem = switch (data) {
              'mic-blocked' => tr.avaCallMicBlocked,
              'no-mic' || 'unsupported' => tr.avaCallNoMic,
              _ => tr.avaCallDropped,
            });
    }
  }

  /// Ends the call and stays open to say why.
  void _end(String why) {
    _limit?.cancel();
    final wasLive = _live;
    _live = false;
    if (wasLive) _engine?.stop();
    if (mounted) setState(() => _problem = why);
  }

  void _hangUp([String? result]) {
    _limit?.cancel();
    final wasLive = _live;
    _live = false;
    if (wasLive) _engine?.stop();
    Navigator.of(context).pop(result);
  }

  String get _status => switch (_state) {
        'connecting' => tr.avaCallConnecting,
        'hearing' => tr.avaCallHearing,
        'checking' => tr.avaCallChecking,
        'speaking' => tr.avaCallSpeaking,
        _ => tr.avaCallListening,
      };

  @override
  Widget build(BuildContext context) {
    final problem = _problem;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 20, 20, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            CircleAvatar(
              radius: 22,
              backgroundColor: AppColors.brandTint,
              child: PhosphorIcon(PhosphorIconsFill.sparkle, size: 20, color: AppColors.brandDeep),
            ),
            const Gap(12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr.avaCallTitle, style: context.typo.titleSmall),
                if (problem == null) Text(_status, key: const Key('ava-call-status'), style: context.typo.bodySmall.copyWith(color: context.color.green700)),
              ]),
            ),
            if (problem == null && _state == 'connecting') const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.secondary)),
          ]),
          const Gap(16),
          if (problem != null)
            Text(problem, key: const Key('ava-call-problem'), style: context.typo.bodyMedium)
          else if (_said.isEmpty)
            Text(tr.avaCallHint, style: context.typo.bodyMedium.copyWith(color: AppColors.grey600))
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 260),
              child: SingleChildScrollView(
                reverse: true,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  for (final (ava, text) in _said)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(ava ? 'Ava' : tr.avaCallYou, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
                        Text(text, style: context.typo.bodyMedium),
                      ]),
                    ),
                ]),
              ),
            ),
          const Gap(12),
          Text(tr.avaCallAi, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
          const Gap(16),
          if (_action != null) ...[
            OutlinedButton(key: const Key('ava-call-results'), onPressed: () => _hangUp(_action), child: Text(tr.avaOpenFind)),
            const Gap(8),
          ],
          if (problem != null) ...[
            FilledButton(key: const Key('ava-call-again'), onPressed: _start, child: Text(tr.avaCallAgain)),
            const Gap(8),
            TextButton(key: const Key('ava-call-close'), onPressed: _hangUp, child: Text(tr.avaCallClose)),
          ] else
            FilledButton.icon(
              key: const Key('ava-call-end'),
              style: FilledButton.styleFrom(backgroundColor: AppColors.error, foregroundColor: AppColors.white, minimumSize: const Size.fromHeight(48)),
              onPressed: _hangUp,
              icon: PhosphorIcon(PhosphorIconsFill.phoneDisconnect, size: 18, color: AppColors.white),
              label: Text(tr.avaCallEnd),
            ),
        ]),
      ),
    );
  }
}
