import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureText;
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_api/cleer_api.dart' show storefrontRepositoryProvider;
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer/ui/common/voice_capture.dart';

/// Fields the backend could pick out of what the seller said. Missing ones are null and left for the seller.
typedef VoiceDraft = ({String? title, num? price, int? stock, String? tag, String? description, String? category});

/// "Describe it out loud": the phone or browser turns speech into text, Cleer fills in the listing, the seller checks it.
class VoiceListingButton extends HookConsumerWidget {
  const VoiceListingButton({super.key, required this.onDraft});
  final void Function(VoiceDraft draft) onDraft;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Records a short clip; Cleer's server turns it into words and fills in the fields. Works in every browser.
    final capture = useMemoized(() => VoiceCapture(maxSeconds: 15));
    final listening = useState(false);
    final working = useState(false);
    final heard = useState('');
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
        heard.value = '${m['heard'] ?? ''}';
        final d = (title: m['title'] as String?, price: m['price'] as num?, stock: (m['stock'] as num?)?.toInt(), tag: m['tag'] as String?,
            description: m['description'] as String?, category: m['category'] as String?);
        final any = d.title != null || d.price != null || d.stock != null || d.tag != null || d.description != null;
        note.value = any ? tr.voiceListingFilled : tr.voiceListingNothing;
        if (any) onDraft(d);
      }, (e) => note.value = failureText(e));
    }

    Future<void> toggle() async {
      if (capture.isRecording) {
        await finish();
        return;
      }
      note.value = null;
      heard.value = '';
      final ok = await capture.start(onLimit: () { if (context.mounted) finish(); });
      if (!context.mounted) return;
      listening.value = ok;
      if (!ok) note.value = tr.voiceListingUnavailable;
    }

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: AppColors.surfaceMuted, borderRadius: BorderRadius.circular(14)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        OutlinedButton.icon(
          onPressed: working.value ? null : toggle,
          icon: PhosphorIcon(listening.value ? PhosphorIconsFill.stopCircle : PhosphorIconsFill.microphone, size: 18),
          label: Text(working.value ? tr.voiceListingWorking : listening.value ? tr.voiceListingListening : tr.voiceListingStart),
        ),
        const Gap(6),
        if (heard.value.isNotEmpty)
          Text(tr.voiceListingHeard(heard.value), style: const TextStyle(fontSize: 12, height: 1.4, color: AppColors.grey800))
        else
          Text(tr.voiceListingHint, style: const TextStyle(fontSize: 11, height: 1.4, color: AppColors.grey600)),
        if (note.value != null) ...[
          const Gap(6),
          Text(note.value!, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, height: 1.4, color: AppColors.brandDeep)),
        ],
      ]),
    );
  }
}
