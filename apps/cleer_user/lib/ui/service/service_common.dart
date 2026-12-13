import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureText;
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/common/voice_capture.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_api/cleer_api.dart' show storefrontRepositoryProvider;
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

/// A calendar day as the seller reads it: "Thu 17 Dec".
String svcDay(DateTime day) => DateFormat('EEE d MMM').format(day);

/// A time of day in Lagos: "3:30 PM".
String svcTime(DateTime at) => DateFormat('h:mm a').format(toLagos(at));

/// Today's Lagos calendar day.
DateTime svcToday() => lagosDay(DateTime.now());

Future<T?> svcPush<T>(BuildContext context, Widget screen) => Navigator.of(context).push<T>(MaterialPageRoute<T>(builder: (_) => screen));

void svcSnack(BuildContext context, String text) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text)));

/// What Cleer picked out of a voice note: the words heard and, when said, a name and a price.
typedef SvcHeard = ({String heard, String? title, double? price});

/// "Just say it": a big mic button. Tap to talk, tap again (or stop talking) to finish. Cleer's server turns the
/// clip into words and picks out a name and a price; nothing is invented. In preview it hears [sample].
class SvcVoiceButton extends HookConsumerWidget {
  const SvcVoiceButton({super.key, required this.label, required this.hint, required this.onHeard, this.sample});
  final String label, hint;
  final void Function(SvcHeard heard) onHeard;
  final SvcHeard? sample;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final capture = useMemoized(() => VoiceCapture(maxSeconds: 15));
    final listening = useState(false);
    final working = useState(false);
    final note = useState<String?>(null);
    useEffect(() => () { capture.dispose(); }, [capture]);

    Future<void> finish() async {
      final audio = await capture.stop();
      if (!context.mounted) return;
      listening.value = false;
      if (audio == null) {
        note.value = tr.voiceListingNothing;
        return;
      }
      working.value = true;
      final r = await ref.read(storefrontRepositoryProvider).action('draftListingFromVoice', {'audio': audio});
      if (!context.mounted) return;
      working.value = false;
      r.fold((m) {
        final heard = '${m['heard'] ?? ''}'.trim();
        note.value = heard.isEmpty ? tr.voiceListingNothing : null;
        if (heard.isNotEmpty) onHeard((heard: heard, title: m['title'] as String?, price: (m['price'] as num?)?.toDouble()));
      }, (e) => note.value = failureText(e));
    }

    Future<void> toggle() async {
      final s = sample;
      if (ref.read(guestModeProvider) && s != null) {
        onHeard(s);
        return;
      }
      if (capture.isRecording) {
        await finish();
        return;
      }
      note.value = null;
      final ok = await capture.start(onLimit: () { if (context.mounted) finish(); });
      if (!context.mounted) return;
      listening.value = ok;
      if (!ok) note.value = tr.voiceListingUnavailable;
    }

    final busy = working.value;
    return KitCard(
      key: const Key('svc-voice'),
      onTap: busy ? null : toggle,
      color: AppColors.surfaceMuted,
      child: Row(children: [
        Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(color: listening.value ? AppColors.error : AppColors.brandDeep, shape: BoxShape.circle),
          child: Center(
            child: busy
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.white))
                : PhosphorIcon(listening.value ? PhosphorIconsFill.stop : PhosphorIconsFill.microphone, color: AppColors.white, size: 22),
          ),
        ),
        const Gap(12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(busy ? tr.voiceListingWorking : listening.value ? tr.voiceListingListening : label,
                style: context.typo.titleSmall.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
            const Gap(2),
            Text(note.value ?? hint, style: context.typo.bodySmall.copyWith(color: note.value == null ? AppColors.grey700 : AppColors.error, height: 1.4)),
          ]),
        ),
      ]),
    );
  }
}

/// A row in a schedule: a dot, a title and sub-line, and an amount with a small state pill.
class SvcStageRow extends StatelessWidget {
  const SvcStageRow({super.key, required this.title, required this.sub, this.amount, this.pill, this.pillTone = KitTone.neutral, this.lead, this.done = false});
  final String title, sub;
  final double? amount;
  final String? pill;
  final KitTone pillTone;
  final String? lead;
  final bool done;

  @override
  Widget build(BuildContext context) {
    final p = pill, a = amount, l = lead;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: 26,
          height: 26,
          margin: const EdgeInsets.only(top: 2),
          decoration: BoxDecoration(color: done ? AppColors.success : AppColors.brandTint, shape: BoxShape.circle),
          child: Center(
            child: done
                ? const PhosphorIcon(PhosphorIconsBold.check, size: 14, color: AppColors.white)
                : Text(l ?? '', style: context.typo.labelSmall.copyWith(fontWeight: FontWeight.w700, color: AppColors.brandDeep)),
          ),
        ),
        const Gap(10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: context.typo.bodyMedium.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
            const Gap(2),
            Text(sub, style: context.typo.bodySmall.copyWith(color: AppColors.grey700, height: 1.4)),
          ]),
        ),
        const Gap(8),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          if (a != null) Text(naira(a), style: context.typo.bodyMedium.copyWith(fontWeight: FontWeight.w700, color: AppColors.grey1000)),
          if (p != null) ...[const Gap(4), KitPill(p, tone: pillTone)],
        ]),
      ]),
    );
  }
}
