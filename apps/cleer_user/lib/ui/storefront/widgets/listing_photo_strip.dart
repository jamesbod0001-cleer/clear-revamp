import 'package:cleer/domain/use_cases/storage/storage_use_case.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The photos on a listing being edited, each with a button to take it off. The order shown is the order saved.
class ListingPhotoStrip extends StatelessWidget {
  const ListingPhotoStrip({super.key, required this.keys, required this.onRemove});
  final List<String> keys;
  final ValueChanged<String> onRemove;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 76,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: keys.length,
          separatorBuilder: (_, _) => const Gap(8),
          itemBuilder: (_, i) => _Photo(key: ValueKey(keys[i]), storageKey: keys[i], onRemove: () => onRemove(keys[i])),
        ),
      );
}

class _Photo extends HookConsumerWidget {
  const _Photo({super.key, required this.storageKey, required this.onRemove});
  final String storageKey;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final url = useMemoized<Future<Uri?>>(
      () => storageKey.startsWith('http')
          ? Future.value(Uri.parse(storageKey))
          : ref.read(storageUseCaseProvider.notifier).getUrl(storageKey).then((r) => r.getOrNull()),
      [storageKey],
    );
    return SizedBox(
      width: 76,
      height: 76,
      child: Stack(children: [
        Positioned.fill(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: FutureBuilder<Uri?>(
              future: url,
              builder: (_, s) => s.data == null
                  ? const ColoredBox(color: AppColors.grayComponent)
                  : Image.network(s.data.toString(), fit: BoxFit.cover, errorBuilder: (_, _, _) => const ColoredBox(color: AppColors.grayComponent)),
            ),
          ),
        ),
        Positioned(
          top: 0,
          right: 0,
          child: IconButton(
            tooltip: tr.storeRemovePhoto,
            onPressed: onRemove,
            style: IconButton.styleFrom(
              backgroundColor: AppColors.grey1000.withValues(alpha: 0.6),
              foregroundColor: Colors.white,
              minimumSize: const Size(32, 32),
              fixedSize: const Size(32, 32),
              padding: EdgeInsets.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            icon: const Icon(Icons.close, size: 18),
          ),
        ),
      ]),
    );
  }
}
