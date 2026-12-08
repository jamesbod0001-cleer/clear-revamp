import 'dart:async';

import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer/ui/common/chime.dart';
import 'package:cleer/ui/common/voice_capture.dart';
import 'package:cleer/ui/common/voice_orb.dart';
import 'package:cleer/ui/common/voice_reply.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/storefront/voice/ava_session.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Opens Ava over the current screen: she listens, shows the words as they come, asks what is missing, and hands back
/// what to search for. Null when the buyer closed her. [hasArea] says whether Find a product already knows where to look.
Future<AvaResult?> showAva(BuildContext context, {required Future<bool> Function() hasArea}) {
  final scope = ProviderScope.containerOf(context, listen: false);
  final voice = scope.read(voiceReplyProvider);
  // Inside the tap: a browser only lets a page speak later if it spoke during a tap.
  unawaited(voice.load().then((_) => voice.prime()));
  return showModalBottomSheet<AvaResult>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (_) => AvaSheet(hasArea: hasArea),
  );
}

/// The real microphone, server and voice behind Ava.
AvaDeps avaDepsFor(WidgetRef ref, VoiceMic mic, Future<bool> Function() hasArea) {
  final repository = ref.read(growthRepositoryProvider);
  final voice = ref.read(voiceReplyProvider);
  bool signedIn() => ref.read(authUseCaseProvider).value?.currentUserAuthIdentity != null;
  Future<dynamic> call(String action, Map<String, dynamic> payload) => signedIn() ? runGrowth(repository, action, payload) : runPublic(repository, action, payload);
  return AvaDeps(
    mic: mic,
    hear: (audio, {expect}) async => (await call('voiceSearch', {'audio': audio, 'expect': ?expect})) as Map,
    preview: (audio) async => '${((await call('voicePreview', {'audio': audio})) as Map)['text'] ?? ''}',
    questions: (product, said) async {
      final r = (await call('avaQuestions', {'product': product, 'said': said})) as Map;
      return [
        for (final d in r['details'] as List? ?? const [])
          if (d is Map && d['key'] is String && d['question'] is String) AvaQuestion(d['key'] as String, d['question'] as String, [for (final c in d['chips'] as List? ?? const []) '$c']),
      ];
    },
    speak: voice.speak,
    stopSpeaking: voice.stop,
    hasArea: hasArea,
    errorText: failureText,
  );
}

class AvaSheet extends ConsumerStatefulWidget {
  const AvaSheet({super.key, required this.hasArea, this.deps, this.greet});
  final Future<bool> Function() hasArea;

  /// Tests pass their own microphone, server and voice.
  final AvaDeps? deps;
  final bool? greet;

  @override
  ConsumerState<AvaSheet> createState() => _AvaSheetState();
}

class _AvaSheetState extends ConsumerState<AvaSheet> {
  VoiceCapture? _capture;
  AvaSession? _session;
  final _typed = TextEditingController();
  bool _popped = false;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  Future<void> _open() async {
    final voice = ref.read(voiceReplyProvider);
    final deps = widget.deps ?? avaDepsFor(ref, _capture = VoiceCapture(maxSeconds: 15), widget.hasArea);
    final greet = widget.greet ?? (widget.deps == null && await voice.firstMeeting());
    if (!mounted) return;
    final session = AvaSession(deps, greet: greet)..addListener(_changed);
    setState(() => _session = session);
    // The cue plays before the mic opens, so it is not part of the recording.
    unawaited(listeningCue());
    if (widget.deps == null) await Future<void>.delayed(const Duration(milliseconds: 240));
    if (mounted) unawaited(session.start());
  }

  void _changed() {
    final s = _session;
    if (!mounted || s == null) return;
    if (s.stage == AvaStage.done && !_popped) {
      _popped = true;
      unawaited(listeningCue(end: true));
      Navigator.of(context).pop(s.result);
      return;
    }
    setState(() {});
  }

  @override
  void dispose() {
    final s = _session;
    s?.removeListener(_changed);
    unawaited(Future(() async {
      await s?.close();
      s?.dispose();
      await _capture?.dispose();
    }));
    _typed.dispose();
    super.dispose();
  }

  void _send() {
    final text = _typed.text.trim();
    if (text.isEmpty) return;
    _typed.clear();
    FocusScope.of(context).unfocus();
    unawaited(_session?.answer(text));
  }

  @override
  Widget build(BuildContext context) {
    final s = _session;
    final voice = ref.watch(voiceReplyProvider);
    final stage = s?.stage ?? AvaStage.starting;
    final mode = switch (stage) {
      AvaStage.listening => VoiceOrbMode.listening,
      AvaStage.thinking => VoiceOrbMode.thinking,
      AvaStage.asking => VoiceOrbMode.speaking,
      _ => VoiceOrbMode.idle,
    };
    final question = s?.question;
    final words = s?.words ?? '';
    final failed = stage == AvaStage.failed;
    final headline = failed
        ? (s?.note ?? '')
        : question ?? (stage == AvaStage.thinking ? tr.avaThinking : tr.avaListening);
    TextStyle t(double size, {FontWeight w = FontWeight.w400, Color c = AppColors.secondary, double? h}) => TextStyle(fontSize: size, fontWeight: w, color: c, height: h);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 10, 20, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(width: 40, height: 4, decoration: BoxDecoration(color: AppColors.border, borderRadius: BorderRadius.circular(4))),
            const SizedBox(height: 6),
            Row(children: [
              Text(tr.avaName, key: const ValueKey('ava-title'), style: t(17, w: FontWeight.w700)),
              const Spacer(),
              ValueListenableBuilder<bool>(
                valueListenable: voice.muted,
                builder: (_, off, _) => IconButton(
                  key: const ValueKey('ava-voice'),
                  tooltip: off ? tr.avaVoiceOff : tr.avaVoiceOn,
                  onPressed: () => unawaited(voice.setMuted(!off)),
                  icon: PhosphorIcon(off ? PhosphorIconsRegular.speakerSlash : PhosphorIconsRegular.speakerHigh, size: 22, color: AppColors.brandDeep),
                ),
              ),
              IconButton(
                key: const ValueKey('ava-close'),
                tooltip: tr.avaClose,
                onPressed: () => Navigator.of(context).pop(),
                icon: const PhosphorIcon(PhosphorIconsRegular.x, size: 22, color: AppColors.grey600),
              ),
            ]),
            VoiceOrb(
              mode: mode,
              level: s?.deps.mic.level ?? const AlwaysStoppedAnimation(0),
              size: 84,
              semanticLabel: stage == AvaStage.listening ? tr.nearbyVoiceStop : tr.avaName,
              onTap: stage == AvaStage.listening ? () => unawaited(s?.stopListening()) : failed ? () => unawaited(s?.retry()) : null,
            ),
            Text(headline, key: const ValueKey('ava-headline'), textAlign: TextAlign.center, style: t(17, w: FontWeight.w600, h: 1.35)),
            const SizedBox(height: 8),
            // The buyer's own words, live while they speak.
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Text(
                words.isNotEmpty ? '“$words”' : (question == null && !failed ? tr.avaHint : ''),
                key: const ValueKey('ava-words'),
                textAlign: TextAlign.center,
                style: words.isNotEmpty ? t(16, c: AppColors.grey1000, h: 1.4) : t(14, c: AppColors.grey600, h: 1.4),
              ),
            ),
            if (stage == AvaStage.listening && question == null) Text(tr.avaLanguages, style: t(12, c: AppColors.grey600)),
            if (stage == AvaStage.listening) Padding(padding: const EdgeInsets.only(top: 4), child: Text(tr.avaTapToFinish, style: t(12, c: AppColors.grey600))),
            if ((s?.chips ?? const []).isNotEmpty && (stage == AvaStage.listening || stage == AvaStage.asking)) ...[
              const SizedBox(height: 12),
              Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
                for (final c in s!.chips)
                  Material(
                    key: ValueKey('ava-chip-$c'),
                    color: AppColors.brandTint,
                    borderRadius: BorderRadius.circular(20),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(20),
                      onTap: () => unawaited(s.answer(c)),
                      child: Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10), child: Text(c, style: t(14, w: FontWeight.w600))),
                    ),
                  ),
              ]),
            ],
            if (failed) ...[
              const SizedBox(height: 12),
              OutlinedButton(key: const ValueKey('ava-retry'), onPressed: () => unawaited(s?.retry()), child: Text(tr.avaTryAgain)),
            ],
            if (s?.offerPickArea == true && s?.expecting == 'place') ...[
              const SizedBox(height: 8),
              TextButton(key: const ValueKey('ava-pick-area'), onPressed: () => unawaited(s?.pickAreaByHand()), child: Text(tr.avaPickArea)),
            ],
            const SizedBox(height: 14),
            // Typing always works: no microphone, a noisy street, or a word Ava keeps mishearing.
            if (stage != AvaStage.thinking && stage != AvaStage.starting)
              Row(children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('ava-type'),
                    controller: _typed,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _send(),
                    maxLength: 100,
                    decoration: InputDecoration(
                      counterText: '',
                      isDense: true,
                      hintText: question == null ? tr.avaTypeIt : tr.avaTypeAnswer,
                      filled: true,
                      fillColor: AppColors.surfaceMuted,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  key: const ValueKey('ava-send'),
                  tooltip: tr.avaSend,
                  style: IconButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: AppColors.secondary),
                  onPressed: _send,
                  icon: const PhosphorIcon(PhosphorIconsBold.arrowUp, size: 18),
                ),
              ]),
          ]),
        ),
      ),
    );
  }
}
