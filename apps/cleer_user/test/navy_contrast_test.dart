import 'dart:io';
import 'dart:math' as math;

import 'package:cleer/ui/agreements/agreement_details/widgets/emphasized_action_card.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/picture_button_outline.dart';
import 'package:cleer/ui/auth/log_out/widgets/log_out_button.dart';
import 'package:cleer/ui/business/tools/proto_kit.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer_ui/enums/text_form_field_variant.dart';
import 'package:cleer_ui/l10n/generated/ui_localizations.dart';
import 'package:cleer_ui/themes/theme.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer_ui/widgets/custom_text_form_field.dart';
import 'package:cleer_ui/widgets/on_navy.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The app theme is light, so its default button, link, icon and text colours are dark. On the navy brand colour
/// (#030551) they cannot be seen: the "Send request" button of the cancel sheet was near black on navy (1.1 to 1),
/// several outlined buttons had a 30 to 35% white outline (under 3 to 1), and "Log out" on the web side rail was
/// dark red on navy (2.3 to 1). These tests hold the shared navy pieces to the WCAG figures: 4.5 to 1 for text,
/// 3 to 1 for icons, outlines and anything that can be tapped, in every state (2 Dec 2026).
const _navy = AppColors.secondary;

double _channel(double c) => c <= 0.03928 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();

/// [fg] painted over [bg]; a see-through colour is first mixed with what is behind it.
Color _over(Color fg, Color bg) => Color.from(alpha: 1, red: fg.r * fg.a + bg.r * (1 - fg.a), green: fg.g * fg.a + bg.g * (1 - fg.a), blue: fg.b * fg.a + bg.b * (1 - fg.a));

double _luminance(Color c) => 0.2126 * _channel(c.r) + 0.7152 * _channel(c.g) + 0.0722 * _channel(c.b);

/// WCAG contrast ratio of [fg] on [bg]. [bg] itself may be see-through over [under] (a tinted fill on navy).
double contrast(Color fg, Color bg, {Color under = _navy}) {
  final back = _over(bg, under);
  final a = _luminance(_over(fg, back)), b = _luminance(back);
  return (math.max(a, b) + 0.05) / (math.min(a, b) + 0.05);
}

Future<void> _pump(WidgetTester tester, Widget child, {Size size = const Size(390, 844)}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    child: MaterialApp(
      theme: AppTheme.lightTheme,
      localizationsDelegates: [...AppLocalizations.localizationsDelegates, ...UiLocalizations.localizationsDelegates],
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: ColoredBox(color: _navy, child: Center(child: SingleChildScrollView(child: child)))),
    ),
  ));
  // The wording loads first; a spinner never settles, so pump a few frames instead of settling.
  for (var i = 0; i < 3; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// The colour a piece of text or an icon is really painted in (icons are painted as text).
Color _inkOf(WidgetTester tester, Finder within) {
  final text = tester.widget<RichText>(find.descendant(of: within, matching: find.byType(RichText), matchRoot: true).first);
  return text.text.style!.color!;
}

/// Every piece of text and every icon inside [within] that takes up room (a zero-size text is not shown).
List<Color> _inksOf(WidgetTester tester, Finder within) => [
      for (final t in tester.widgetList<RichText>(find.descendant(of: within, matching: find.byType(RichText), matchRoot: true)))
        if ((t.text.style?.fontSize ?? 14) > 0) t.text.style!.color!,
    ];

Material _materialOf(WidgetTester tester, Finder button) => tester.widget<Material>(find.descendant(of: button, matching: find.byType(Material)).first);

Color _outlineOf(WidgetTester tester, Finder button) => (_materialOf(tester, button).shape! as OutlinedBorder).side.color;

void main() {
  test('the contrast function gives the known figures', () {
    expect(contrast(Colors.white, Colors.black, under: Colors.black), closeTo(21, 0.01));
    expect(contrast(Colors.white, _navy), closeTo(18.35, 0.05));
    expect(contrast(AppColors.grey1000, _navy), lessThan(1.2)); // the theme's button label on navy: the defect
    expect(contrast(AppColors.blue700, _navy), lessThan(3)); // the theme's link and outline colour on navy
    expect(contrast(AppColors.error, _navy), lessThan(3));
  });

  testWidgets('plain controls on navy cannot be read: this is what OnNavy is for', (tester) async {
    await _pump(tester, Column(children: [
      TextButton(key: const ValueKey('link'), onPressed: () {}, child: const Text('Edit')),
      OutlinedButton(key: const ValueKey('outlined'), onPressed: () {}, child: const Text('Add money')),
    ]));
    // The theme's link and outline are deep green since the mint theme (7 Dec 2026): still under 4.5 to 1 on navy.
    expect(contrast(_inkOf(tester, find.byKey(const ValueKey('link'))), _navy), lessThan(4.5));
    expect(contrast(_outlineOf(tester, find.byKey(const ValueKey('outlined'))), _navy), lessThan(4.5));
  });

  testWidgets('inside OnNavy every control reads on navy, on and off', (tester) async {
    await _pump(tester, OnNavy(
      child: Column(children: [
        const Text('Available balance', key: ValueKey('text')),
        const Icon(Icons.lock, key: ValueKey('icon')),
        TextButton(key: const ValueKey('link'), onPressed: () {}, child: const Text('Edit')),
        const TextButton(key: ValueKey('link-off'), onPressed: null, child: Text('Edit')),
        OutlinedButton(key: const ValueKey('outlined'), onPressed: () {}, child: const Text('Add money')),
        const OutlinedButton(key: ValueKey('outlined-off'), onPressed: null, child: Text('Add money')),
        IconButton(key: const ValueKey('icon-button'), onPressed: () {}, icon: const Icon(Icons.close)),
        const IconButton(key: ValueKey('icon-button-off'), onPressed: null, icon: Icon(Icons.close)),
        FilledButton(key: const ValueKey('filled'), onPressed: () {}, child: const Text('Withdraw')),
        const FilledButton(key: ValueKey('filled-off'), onPressed: null, child: Text('Withdraw')),
        const CircularProgressIndicator(key: ValueKey('spinner')),
        Checkbox(key: const ValueKey('checkbox'), value: false, onChanged: (_) {}),
        const Divider(),
      ]),
    ));
    expect(tester.takeException(), isNull);
    Finder k(String key) => find.byKey(ValueKey(key));

    expect(contrast(_inkOf(tester, find.text('Available balance')), _navy), greaterThanOrEqualTo(4.5));
    expect(contrast(_inkOf(tester, k('icon')), _navy), greaterThanOrEqualTo(3.0));

    expect(contrast(_inkOf(tester, k('link')), _navy), greaterThanOrEqualTo(4.5));
    expect(contrast(_inkOf(tester, k('link-off')), _navy), greaterThanOrEqualTo(3.0));

    expect(contrast(_inkOf(tester, k('outlined')), _navy), greaterThanOrEqualTo(4.5));
    expect(contrast(_outlineOf(tester, k('outlined')), _navy), greaterThanOrEqualTo(3.0));
    expect(contrast(_inkOf(tester, k('outlined-off')), _navy), greaterThanOrEqualTo(3.0));
    expect(contrast(_outlineOf(tester, k('outlined-off')), _navy), greaterThanOrEqualTo(3.0));

    expect(contrast(_inkOf(tester, k('icon-button')), _navy), greaterThanOrEqualTo(3.0));
    expect(contrast(_inkOf(tester, k('icon-button-off')), _navy), greaterThanOrEqualTo(3.0));

    // The main action: a mint button that stands out from navy, with a label that reads on the mint.
    final filled = _materialOf(tester, k('filled')).color!;
    expect(contrast(filled, _navy), greaterThanOrEqualTo(3.0));
    expect(contrast(_inkOf(tester, k('filled')), filled), greaterThanOrEqualTo(4.5));
    // Off: the fill is only a tint, so the label is what has to be seen.
    final filledOff = _materialOf(tester, k('filled-off')).color!;
    expect(contrast(_inkOf(tester, k('filled-off')), filledOff), greaterThanOrEqualTo(3.0));

    final themed = tester.element(k('spinner'));
    expect(contrast(ProgressIndicatorTheme.of(themed).color!, _navy), greaterThanOrEqualTo(3.0));
    expect(contrast(CheckboxTheme.of(themed).side!.color, _navy), greaterThanOrEqualTo(3.0));
    expect(contrast(CheckboxTheme.of(themed).fillColor!.resolve({WidgetState.selected})!, _navy), greaterThanOrEqualTo(3.0));
  });

  testWidgets('a colour set on the widget itself still wins inside OnNavy', (tester) async {
    await _pump(tester, const OnNavy(child: Text('Held in escrow', style: TextStyle(color: AppColors.blue200))));
    expect(_inkOf(tester, find.text('Held in escrow')), AppColors.blue200);
  });

  testWidgets('the shared hero is royal blue and gives its content white ink that reads on it', (tester) async {
    await _pump(tester, PHero(children: [TextButton(key: const ValueKey('hero-link'), onPressed: () {}, child: const Text('See all'))]));
    expect(tester.takeException(), isNull);
    expect(_inkOf(tester, find.byKey(const ValueKey('hero-link'))), AppColors.onHero);
    for (final mint in [AppColors.heroTop, AppColors.heroBottom]) {
      expect(contrast(_inkOf(tester, find.byKey(const ValueKey('hero-link'))), mint, under: mint), greaterThanOrEqualTo(4.5));
      expect(contrast(AppColors.onHeroSoft, mint, under: mint), greaterThanOrEqualTo(4.5));
    }
  });

  testWidgets('the deal action card is light: white, a hairline border, a mint left edge, and controls that read on white', (tester) async {
    await _pump(tester, EmphasizedActionCard(
      child: Column(children: [
        const Text('Is the work done?', key: ValueKey('card-text')),
        TextButton(key: const ValueKey('card-link'), onPressed: () {}, child: const Text('Skip')),
        OutlinedButton(key: const ValueKey('card-outlined'), onPressed: () {}, child: const Text('Later')),
        FilledButton(key: const ValueKey('card-main'), onPressed: () {}, child: const Text('Release money')),
        const Icon(Icons.info_outline, key: ValueKey('card-icon')),
      ]),
    ));
    expect(tester.takeException(), isNull);
    final card = find.byType(EmphasizedActionCard);
    // No navy surface and no navy theme inside it.
    expect(find.descendant(of: card, matching: find.byType(OnNavy)), findsNothing);
    final box = tester.widget<Container>(find.descendant(of: card, matching: find.byType(Container)).first).decoration! as BoxDecoration;
    expect(box.color, Colors.white);
    expect((box.border! as Border).top.color, AppColors.border);
    expect(tester.widgetList<ColoredBox>(find.descendant(of: card, matching: find.byType(ColoredBox))).map((b) => b.color), contains(AppColors.primary));
    expect(tester.getSize(find.descendant(of: card, matching: find.byWidgetPredicate((w) => w is ColoredBox && w.color == AppColors.primary))).width, 4);
    for (final key in ['card-text', 'card-link', 'card-outlined']) {
      expect(contrast(_inkOf(tester, find.byKey(ValueKey(key))), Colors.white, under: Colors.white), greaterThanOrEqualTo(4.5), reason: key);
    }
    expect(contrast(_outlineOf(tester, find.byKey(const ValueKey('card-outlined'))), Colors.white, under: Colors.white), greaterThanOrEqualTo(3.0));
    expect(contrast(_inkOf(tester, find.byKey(const ValueKey('card-icon'))), Colors.white, under: Colors.white), greaterThanOrEqualTo(3.0));
    // The one main button is the mint one, with a label that reads on it.
    final main = _materialOf(tester, find.byKey(const ValueKey('card-main'))).color!;
    expect(main, AppColors.primary);
    expect(contrast(_inkOf(tester, find.byKey(const ValueKey('card-main'))), main, under: Colors.white), greaterThanOrEqualTo(4.5));
  });

  test('the deal journey surfaces never paint navy as a background', () {
    // Owner decision (Dec 2026): light cards, navy text. Navy (AppColors.secondary) is for text, icons and small
    // accents (a dot, a ring, a selected outline), never a card, header, sheet or button fill on these screens.
    const files = [
      'lib/ui/agreements/agreement_details/widgets/agreement_details_screen.dart',
      'lib/ui/agreements/agreement_details/widgets/dynamic_agreement_header.dart',
      'lib/ui/agreements/agreement_details/widgets/emphasized_action_card.dart',
      'lib/ui/agreements/agreement_details/widgets/awaiting_response_card.dart',
      'lib/ui/agreements/agreement_details/widgets/release_funds_bottom_sheet.dart',
      'lib/ui/agreements/agreement_details/widgets/price_proposal_card.dart',
      'lib/ui/agreements/agreement_details/widgets/approve_service_payment_card.dart',
      'lib/ui/agreements/agreement_details/widgets/mark_service_completed_card.dart',
      'lib/ui/agreements/agreement_details/widgets/review_package_photos_card.dart',
      'lib/ui/agreements/accept_agreement/widgets/steps/agreement_details_step.dart',
      'lib/ui/agreements/accept_agreement/widgets/decline_agreement_bottom_sheet.dart',
      'lib/ui/cancel/cancel_widgets.dart',
      'lib/ui/disputes/widgets/dispute_screen.dart',
      'lib/ui/wallet/widgets/wallet_screen.dart',
    ];
    const navy = r'(context\.color\.|c\.|AppColors\.|PP\.)?(secondary|navy|_navy)\b';
    final fills = [
      RegExp('backgroundColor:\\s*$navy'),
      RegExp('BoxDecoration\\(\\s*color:\\s*[^,)]*$navy'),
      RegExp('(Material|ColoredBox|Container)\\(\\s*color:\\s*[^,)]*$navy'),
      RegExp('\\bbg:\\s*[^,)]*$navy'),
      RegExp(r'\bOnNavy\('),
    ];
    final offenders = <String>[];
    for (final path in files) {
      final lines = File(path).readAsLinesSync();
      for (final (i, line) in lines.indexed) {
        // A dot or ring in a timeline is a small accent, not a surface.
        if (line.contains('BoxShape.circle') || line.contains('static const dark = false')) continue;
        if (fills.any((r) => r.hasMatch(line))) offenders.add('$path:${i + 1}');
      }
    }
    expect(offenders, isEmpty, reason: 'Use Colors.white with Border.all(color: AppColors.border), or AppColors.infoLight for the one "what to do now" card');
  });

  testWidgets('the kit button is mint even when asked for navy: label, icon, off state and spinner can all be seen', (tester) async {
    await _pump(tester, Column(children: [
      KitPrimaryButton(key: const ValueKey('on'), label: 'Get prices', icon: Icons.add, navy: true, onPressed: () {}),
      const KitPrimaryButton(key: ValueKey('off'), label: 'Get prices', icon: Icons.add, navy: true, onPressed: null),
      KitPrimaryButton(key: const ValueKey('busy'), label: 'Get prices', navy: true, busy: true, onPressed: () {}),
      KitPrimaryButton(key: const ValueKey('mint-busy'), label: 'Save', busy: true, onPressed: () {}),
    ]));
    Finder k(String key) => find.byKey(ValueKey(key));

    final on = _materialOf(tester, k('on')).color!;
    expect(on, AppColors.primary);
    final onInks = _inksOf(tester, k('on'));
    expect(onInks, hasLength(2)); // the icon and the label
    for (final ink in onInks) {
      expect(contrast(ink, on, under: Colors.white), greaterThanOrEqualTo(4.5));
    }

    final off = _materialOf(tester, k('off')).color!;
    for (final ink in _inksOf(tester, k('off'))) {
      expect(contrast(ink, off, under: Colors.white), greaterThanOrEqualTo(3.0));
    }

    for (final key in ['busy', 'mint-busy']) {
      final fill = _materialOf(tester, k(key)).color!;
      final spinner = tester.widget<CircularProgressIndicator>(find.descendant(of: k(key), matching: find.byType(CircularProgressIndicator)));
      final colour = spinner.color ?? ProgressIndicatorTheme.of(tester.element(find.byWidget(spinner))).color ?? Theme.of(tester.element(find.byWidget(spinner))).colorScheme.primary;
      expect(contrast(colour, fill, under: Colors.white), greaterThanOrEqualTo(3.0), reason: '$key spinner');
    }
  });

  testWidgets('the navy text field: typed text, hint, error and the show-password icon read on navy', (tester) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await _pump(tester, Padding(
      padding: const EdgeInsets.all(16),
      child: Column(children: [
        CustomTextFormField(variant: TextFormFieldVariant.dark, labelText: 'Driver phone number', hintText: '0803 000 0000', controller: controller, validator: (v) => (v ?? '').length < 5 ? 'Enter the full number' : null),
        const CustomTextFormField(variant: TextFormFieldVariant.dark, isPassword: true),
      ]),
    ));
    // The field's own fill is white at 20% (10% once it has text), on navy.
    const emptyFill = Color.from(alpha: 0.20, red: 1, green: 1, blue: 1);
    Color inkOfText(String s) => _inkOf(tester, find.text(s));

    expect(contrast(inkOfText('Driver phone number'), _navy), greaterThanOrEqualTo(4.5));
    expect(contrast(inkOfText('0803 000 0000'), emptyFill), greaterThanOrEqualTo(4.5));
    expect(contrast(_inkOf(tester, find.byType(IconButton)), emptyFill), greaterThanOrEqualTo(3.0));

    await tester.enterText(find.byType(TextField).first, '080');
    await tester.pump();
    expect(contrast(tester.widget<TextField>(find.byType(TextField).first).style!.color!, emptyFill), greaterThanOrEqualTo(4.5));
    // The message under the field (the field's own copy of it is zero-size and never shown).
    final errors = _inksOf(tester, find.text('Enter the full number'));
    expect(errors, hasLength(1));
    expect(contrast(errors.single, _navy), greaterThanOrEqualTo(4.5));
    // Its warning icon sits just before it in the same row.
    final row = find.ancestor(of: find.text('Enter the full number').last, matching: find.byType(Row)).first;
    for (final ink in _inksOf(tester, row)) {
      expect(contrast(ink, _navy), greaterThanOrEqualTo(3.0));
    }
  });

  testWidgets('"Log out" on the navy side rail of the web app reads on navy', (tester) async {
    await _pump(tester, const SizedBox(width: 248, child: LogOutButton()), size: const Size(1280, 800));
    final label = find.descendant(of: find.byType(LogOutButton), matching: find.byType(Text));
    expect(contrast(_inkOf(tester, label), _navy), greaterThanOrEqualTo(4.5));
    final icon = find.descendant(of: find.byType(LogOutButton), matching: find.byWidgetPredicate((w) => w is RichText && w.text.style?.fontFamily != null && w.text.toPlainText().runes.length == 1));
    expect(contrast(tester.widget<RichText>(icon.first).text.style!.color!, _navy), greaterThanOrEqualTo(3.0));
  });

  testWidgets('the picture buttons on a navy card get an outline that follows the picture', (tester) async {
    // skip_button.png and call_button.png are dark blue with an edge of about 1.5 to 1 on navy.
    await _pump(tester, Column(children: [
      SizedBox(width: 200, child: PictureButtonOutline.skip(key: const ValueKey('skip'), height: 46, child: const ColoredBox(color: AppColors.blue900))),
      Row(children: [PictureButtonOutline.call(key: const ValueKey('call'), height: 28, child: const ColoredBox(color: AppColors.blue900))]),
    ]));
    expect(tester.takeException(), isNull);
    for (final (key, ratio, radius) in [('skip', 272 / 184, 46 * 30 / 184), ('call', 260 / 112, 14.0)]) {
      final box = find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(DecoratedBox));
      final decoration = tester.widget<DecoratedBox>(box).decoration as BoxDecoration;
      expect(contrast((decoration.border! as Border).top.color, _navy), greaterThanOrEqualTo(3.0), reason: key);
      expect((decoration.borderRadius! as BorderRadius).topLeft.x, closeTo(radius, 0.01), reason: key);
      // The outline is the picture's own shape, not the cell it sits in.
      final size = tester.getSize(box);
      expect(size.width / size.height, closeTo(ratio, 0.01), reason: key);
      expect(tester.getSize(find.byKey(ValueKey(key))).height, key == 'skip' ? 46 : 28);
    }
  });

  testWidgets('spinners on light surfaces are navy: the theme mint cannot be seen on white or grey', (tester) async {
    expect(contrast(AppColors.primary, Colors.white, under: Colors.white), lessThan(3)); // why they are not left to the theme
    await _pump(tester, const KitProofTile(icon: Icons.photo_camera, title: 'Add packing photo', subtitle: 'Shows what you sent', done: false, busy: true, onTap: null));
    final spinner = tester.widget<CircularProgressIndicator>(find.byType(CircularProgressIndicator));
    expect(contrast(spinner.color!, Colors.white, under: Colors.white), greaterThanOrEqualTo(3.0));
    expect(contrast(spinner.color!, AppColors.grey200, under: Colors.white), greaterThanOrEqualTo(3.0)); // a button that is off while busy
  });

  test('no spinner on a light surface is left to the theme mint', () {
    // These files paint navy; there the theme's mint is the right colour (11 to 1).
    const navySurfaces = ['splash_screen.dart', 'seller_card_screen.dart'];
    final offenders = <String>[];
    for (final file in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      if (navySurfaces.any(file.path.endsWith) || file.path.contains('storefront/proto/') || file.path.contains('report_issue/')) continue;
      final source = file.readAsStringSync();
      for (final call in RegExp(r'CircularProgressIndicator\(').allMatches(source)) {
        var depth = 1, end = call.end;
        while (depth > 0 && end < source.length) {
          final ch = source[end++];
          if (ch == '(') depth++;
          if (ch == ')') depth--;
        }
        if (!RegExp(r'\b(color|valueColor):').hasMatch(source.substring(call.end, end))) {
          offenders.add('${file.path}:${'\n'.allMatches(source.substring(0, call.start)).length + 1}');
        }
      }
    }
    expect(offenders, isEmpty, reason: 'On a light surface give the spinner color: AppColors.secondary');
  });

  test('no button is given a navy background without a label colour', () {
    // FilledButton.styleFrom(backgroundColor: navy) alone keeps the theme's near-black label: 1.1 to 1 on navy.
    final navyName = RegExp(r'backgroundColor:\s*(context\.color\.|c\.|AppColors\.|PC\.|PP\.)?(secondary|navy|_navy|blue1[0-4]00)\b');
    final offenders = <String>[];
    for (final dir in ['lib', '../cleer_admin/lib']) {
      for (final file in Directory(dir).listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
        final source = file.readAsStringSync();
        for (final call in RegExp(r'(FilledButton|ElevatedButton|TextButton|OutlinedButton|IconButton)\.styleFrom\(').allMatches(source)) {
          var depth = 1, end = call.end;
          while (depth > 0 && end < source.length) {
            final ch = source[end++];
            if (ch == '(') depth++;
            if (ch == ')') depth--;
          }
          final args = source.substring(call.end, end);
          if (navyName.hasMatch(args) && !args.contains('foregroundColor:')) {
            offenders.add('${file.path}:${'\n'.allMatches(source.substring(0, call.start)).length + 1}');
          }
        }
      }
    }
    expect(offenders, isEmpty, reason: 'Add foregroundColor: Colors.white (or wrap the button in OnNavy)');
  });
}
