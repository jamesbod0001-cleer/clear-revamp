import 'package:cleer/domain/use_cases/storage/storage_use_case.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The first letters of a shop's name, shown when it has no picture.
String avatarInitials(String name) {
  final w = name.trim().split(RegExp(r'\s+')).where((x) => x.isNotEmpty).toList();
  if (w.isEmpty) return '·';
  return (w.length == 1 ? w.first.substring(0, w.first.length.clamp(1, 2)) : w[0][0] + w[1][0]).toUpperCase();
}

/// A shop's picture or logo. Without one, or when it cannot be loaded, the shop's initials show instead.
/// With [onEdit] it is a button with a small camera mark, for the owner to add or change the picture.
class ShopAvatar extends HookConsumerWidget {
  const ShopAvatar({super.key, required this.name, this.logoKey, this.size = 52, this.radius, this.background = AppColors.brandTint, this.foreground = AppColors.secondary, this.onEdit, this.resolve});
  final String name;
  final String? logoKey;
  final double size;

  /// Corner radius; a circle when left out.
  final double? radius;
  final Color background, foreground;
  final VoidCallback? onEdit;

  /// Where the picture is read from. Left out, it comes from the app's storage.
  final Future<Uri?> Function(String key)? resolve;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = logoKey;
    final url = useMemoized<Future<Uri?>>(
      () => key == null || key.isEmpty
          ? Future.value()
          : key.startsWith('http')
              ? Future.value(Uri.parse(key))
              : resolve != null
                  ? resolve!(key)
                  // A picture that cannot be read shows the initials; it never breaks the page it sits on.
                  : Future.sync(() => ref.read(storageUseCaseProvider.notifier).getUrl(key)).then<Uri?>((r) => r.getOrNull()).catchError((Object _) => null),
      [key],
    );
    final initials = Container(
      color: background,
      alignment: Alignment.center,
      child: Text(avatarInitials(name), style: TextStyle(fontSize: size * 0.36, fontWeight: FontWeight.w700, color: foreground)),
    );
    final picture = SizedBox(
      width: size,
      height: size,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius ?? size / 2),
        child: FutureBuilder<Uri?>(
          future: url,
          builder: (_, s) => s.data == null ? initials : Image.network(s.data.toString(), fit: BoxFit.cover, width: size, height: size, errorBuilder: (_, _, _) => initials),
        ),
      ),
    );
    if (onEdit == null) return picture;
    return Semantics(
      button: true,
      label: key == null ? tr.shopPictureAdd : tr.shopPictureChange,
      child: InkWell(
        key: const Key('shop-avatar-edit'),
        onTap: onEdit,
        borderRadius: BorderRadius.circular(radius ?? size / 2),
        child: Stack(clipBehavior: Clip.none, children: [
          picture,
          Positioned(
            right: -4,
            bottom: -4,
            child: Container(
              width: 24,
              height: 24,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle, border: Border.all(color: AppColors.brandLine)),
              child: PhosphorIcon(PhosphorIconsBold.camera, size: 13, color: AppColors.secondary),
            ),
          ),
        ]),
      ),
    );
  }
}
