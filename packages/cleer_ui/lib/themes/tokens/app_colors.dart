import 'package:flutter/material.dart';

/// Colours used outside the theme, named in one place so screens never carry raw values.
abstract final class AppColors {
  // The Cleer theme (owner, 7-8 Dec 2026: "Cleer theme is blue not green"; the first blue was "too pale"; chosen:
  // royal blue, solid blue hero cards with white text, main buttons stay mint). Royal blue ([brandDeep]) is the
  // theme colour: hero cards, links, selected states and icons on white. Mint ([primary]) fills main buttons only.
  // Navy ([secondary]) is the ink on white and never a large fill. Green otherwise means success.
  // Change the theme here, not in screens. (Names that say "mint", such as OnMint, mean the hero colour.)
  //
  // Owner, 19 Dec 2026 (prototype v2 approved, "rebuild to match this design exactly"): the theme colour is now the
  // navy ink (#030551) instead of royal blue, on one faint-blue page colour (#F3F6FB) with fields #EAEEF5 and lines
  // #E1E6EF. Navy panels and main buttons carry a light gloss (a gradient and a soft shadow, no pictures, no blur).
  // This reverses "navy is never a large fill" above.
  static const Color brand = Color(0xFF030551);
  static const Color brandDeep = Color(0xFF030551);
  static const Color brandTint = Color(0xFFEAEEF5);
  static const Color brandLine = Color(0xFFC5CCE0);
  static const Color heroTop = Color(0xFF151A7C);
  static const Color heroBottom = Color(0xFF030551);
  /// White, see-through: chips and inner tiles on a royal-blue hero card.
  static const Color onHeroTile = Color(0x29FFFFFF);
  /// Second-line text on a royal-blue hero (white, softer).
  static const Color onHeroSoft = Color(0xD9FFFFFF);
  /// Main text, icons and links on a royal-blue hero.
  static const Color onHero = Color(0xFFFFFFFF);
  /// Outlines, dividers and disabled content on a royal-blue hero.
  static const Color onHeroLine = Color(0x8CFFFFFF);
  static const Color onHeroFaint = Color(0x33FFFFFF);
  static const Color onHeroDisabled = Color(0x73FFFFFF);
  // Opening screen: deep navy wash with two faint rings, as in the app icon.
  static const Color splashTop = Color(0xFF0A1684);
  static const Color splashBottom = Color(0xFF050B63);
  static const Color splashRing = Color(0x1262AFFF);
  static const Color onSplashSoft = Color(0xCCFFFFFF);
  static const Color onSplashFaint = Color(0x99FFFFFF);
  // Splash (prototype v2): a blue glow behind the mark fading to navy, and the glass tile the mark sits on.
  static const Color splashGlow = Color(0xFF0B1FA8);
  static const Color splashEdge = Color(0xFF02033A);
  /// The navy entry background (splash, welcome slides, look-around): a blue glow fading to navy.
  static const RadialGradient splashGradient = RadialGradient(center: Alignment(0, -0.24), radius: 1.5, colors: [splashGlow, secondary, splashEdge], stops: [0, 0.58, 1]);
  static const Color splashTile = Color(0x0FFAFAFA);
  static const Color splashTileLine = Color(0x24FAFAFA);
  /// The soft shadow under a hero card.
  static const Color heroShadow = Color(0x33030551);
  /// The light that sits on the top half of every filled button (prototype v2 gloss), fading to nothing.
  static const Color buttonGloss = Color(0x47FFFFFF);
  static const LinearGradient buttonGlossGradient = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [buttonGloss, Color(0x00FFFFFF)]);
  static const LinearGradient heroGradient = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [heroTop, heroBottom]);
  static const Color amberBright = Color(0xFFE8A317);
  static const Color amberStrong = Color(0xFFB86E00);
  static const Color amberText = Color(0xFF7A5320);
  static const Color amberTint = Color(0xFFFDF0E1);
  static const Color blue100 = Color(0xFFE0E5EE);
  static const Color blue200 = Color(0xFFC2CBDE);
  static const Color blue400 = Color(0xFF8799BB);
  static const Color blue700 = Color(0xFF365287);
  static const Color blue800 = Color(0xFF1D3B75);
  static const Color blueWash = Color(0xFFF1F4FF);
  static const Color border = Color(0xFFE1E6EF);
  static const Color c0D0C0C0D = Color(0x0D0C0C0D);
  static const Color c1E050857 = Color(0x1E050857);
  static const Color cFF007443 = Color(0xFF007443);
  static const Color cFF0B0D1A = Color(0xFF0B0D1A);
  static const Color cFF1A8244 = Color(0xFF1A8244);
  static const Color cFF1E293B = Color(0xFF1E293B);
  static const Color cFF2F2F2F = Color(0xFF2F2F2F);
  static const Color cFF3D0A0B = Color(0xFF3D0A0B);
  static const Color cFF3D2300 = Color(0xFF3D2300);
  static const Color cFF4390FD = Color(0xFF4390FD);
  static const Color cFF5C0F11 = Color(0xFF5C0F11);
  static const Color cFF7A4A1E = Color(0xFF7A4A1E);
  static const Color cFF933B3B = Color(0xFF933B3B);
  static const Color cFFC39E71 = Color(0xFFC39E71);
  static const Color cFFD6F4E0 = Color(0xFFD6F4E0);
  static const Color cFFE4E7EC = Color(0xFFDCE4F0);
  static const Color cFFE9EBEF = Color(0xFFE4EBF6);
  static const Color cFFEFF3FB = Color(0xFFEFF3FB);
  static const Color cFFF11010 = Color(0xFFF11010);
  static const Color cFFF2C4CF = Color(0xFFF2C4CF);
  static const Color cFFF3DFCB = Color(0xFFF3DFCB);
  static const Color cFFF5D6DF = Color(0xFFF5D6DF);
  static const Color cFFF97316 = Color(0xFFF97316);
  static const Color cFFFBF6EF = Color(0xFFFBF6EF);
  static const Color error = Color(0xFF9F1B1D);
  static const Color errorLight = Color(0xFFFBEEF2);
  static const Color goldText = Color(0xFF7A5A00);
  static const Color goldTint = Color(0xFFFBE7B0);
  static const Color grayComponent = Color(0xFFEAEEF5);
  static const Color green1000 = Color(0xFF04190C);
  static const Color green200 = Color(0xFFBFF5D3);
  static const Color green700 = Color(0xFF3B935C);
  static const Color green800 = Color(0xFF296B42);
  static const Color grey100 = Color(0xFFE5E6E5);
  static const Color grey1000 = Color(0xFF1C211C);
  static const Color grey200 = Color(0xFFCCCDCC);
  static const Color grey300 = Color(0xFFB3B5B3);
  static const Color grey400 = Color(0xFF9B9E9B);
  static const Color grey500 = Color(0xFF848784);
  static const Color grey600 = Color(0xFF6D716D);
  static const Color grey700 = Color(0xFF575C57);
  static const Color grey800 = Color(0xFF424742);
  static const Color grey900 = Color(0xFF2E342E);
  static const Color info = Color(0xFF0144CD);
  static const Color infoLight = Color(0xFFEBF1FC);
  static const Color outline = Color(0xFFE1E6EF);
  static const Color primary = Color(0xFF60E491);
  static const Color primaryBlueLight = Color(0xFFC0DFFF);
  static const Color redBorder = Color(0xFFEED8D8);
  static const Color bankOrange = Color(0xFFDD4F05);
  static const Color secondary = Color(0xFF030551);
  static const Color success = Color(0xFF005833);
  static const Color successLight = Color(0xFFEEFDF3);
  static const Color surfaceMuted = Color(0xFFF2F6FD);
  static const Color surfaceSoft = Color(0xFFEAF0FA);
  static const Color warning = Color(0xFF563105);
  static const Color warningLight = Color(0xFFEBDBC7);
  static const Color white = Color(0xFFFFFFFF);
  static const Color black = Color(0xFF000000);
  static const Color background = Color(0xFFF3F6FB);
  static const Color primaryBlue = Color(0xFF62AFFF);
  static const Color green050 = Color(0xFFEFFCF4);
  static const Color green100 = Color(0xFFDFFAE9);
  static const Color green150 = Color(0xFFCFF7DE);
  static const Color green300 = Color(0xFFA0EFBE);
  static const Color green400 = Color(0xFF80EAA8);
  static const Color green500 = Color(0xFF60E592);
  static const Color green600 = Color(0xFF4EBC77);
  static const Color green850 = Color(0xFF205634);
  static const Color green900 = Color(0xFF164227);
  static const Color green950 = Color(0xFF0D2D19);
  static const Color greenSoft = Color(0xFF99D2AE);
  static const Color blue300 = Color(0xFFA3B1CC);
  static const Color blue500 = Color(0xFF6A82A9);
  static const Color blue600 = Color(0xFF4E6A98);
  static const Color blue900 = Color(0xFF052464);
  static const Color blue1100 = Color(0xFF020445);
  static const Color blue1200 = Color(0xFF01033B);
  static const Color blue1300 = Color(0xFF01022E);
  static const Color blue1400 = Color(0xFF000010);
  static const Color whatsapp = Color(0xFF25D366);
  static const Color whatsappBubble = Color(0xFFD9FDD3);
  static const Color primaryA14 = Color(0x2460E491);
  static const Color warningLightA20 = Color(0x33EBDBC7);
  static const Color errorLightA18 = Color(0x2EFBEEF2);
  static const Color primaryA18 = Color(0x2E60E491);
  static const Color backgroundA12 = Color(0x1FFAFAFA);
  static const Color primaryBlueA18 = Color(0x2E62AFFF);
  static const Color blackA08 = Color(0x14000000);
  static const Color blue200A20 = Color(0x33C2CBDE);
  static const Color whiteA80 = Color(0xCCFFFFFF);
  static const Color whiteA53 = Color(0x88FFFFFF);
  static const Color whiteA60 = Color(0x99FFFFFF);
  static const Color primaryA45 = Color(0x7360E491);
  static const Color primaryBlueA28 = Color(0x4762AFFF);
  static const Color primaryA16 = Color(0x2960E491);
  static const Color backgroundA08 = Color(0x14FAFAFA);
  static const Color secondaryA35 = Color(0x59030551);
  static const Color backgroundA45 = Color(0x73FAFAFA);
  static const Color secondaryA08 = Color(0x14030551);
  static const Color secondaryA55 = Color(0x8C030551);
  static const Color blackA35 = Color(0x59000000);
  static const Color blackA20 = Color(0x33000000);
  static const Color backgroundA10 = Color(0x1AFAFAFA);
  static const Color backgroundA05 = Color(0x0DFAFAFA);
  static const Color blue300A20 = Color(0x33A3B1CC);
  static const Color blue300A40 = Color(0x66A3B1CC);
  static const Color backgroundA07 = Color(0x12FAFAFA);
  static const Color blue200A14 = Color(0x24C2CBDE);
  static const Color secondaryA60 = Color(0x99030551);
  static const Color primaryBlueA22 = Color(0x3862AFFF);
  static const Color primaryBlueA00 = Color(0x0062AFFF);
  static const Color blue1400A25 = Color(0x40000010);
  static const Color primaryA15 = Color(0x2660E491);
  static const Color secondaryA10 = Color(0x1A030551);
  static const Color secondaryA45 = Color(0x73030551);
  static const Color secondaryA15 = Color(0x26030551);
  static const Color primaryA08 = Color(0x1460E491);
  static const Color blue1400A50 = Color(0x80000010);
  static const Color backgroundA06 = Color(0x0FFAFAFA);
  static const Color blue200A16 = Color(0x29C2CBDE);
  static const Color backgroundA35 = Color(0x59FAFAFA);
  static const Color primaryA20 = Color(0x3360E491);
  static const Color primaryA00 = Color(0x0060E491);
  static const Color warningLightA16 = Color(0x29EBDBC7);
  static const Color blackA04 = Color(0x0A000000);

  // Staff console. Muted helper text, and the chart series: one measure is always blue, and the order of the
  // others is fixed so a colour always means the same slice.
  static const Color slate500 = Color(0xFF64748B);
  static const Color chartBlue = Color(0xFF257DE0);
  static const Color chartOrange = Color(0xFFF47230);
  static const Color chartTeal = Color(0xFF00B894);
  static const Color chartPink = Color(0xFFEE7FAC);
}
