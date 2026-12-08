// Business tools screens, part 2. Each one follows the matching screen in the "Cleer Seller Tools" prototype
// and runs on its sample data (tools_data.dart).
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/business/tools/biz_mode.dart';
import 'package:cleer/ui/business/tools/proto_kit.dart';
import 'package:cleer/ui/business/tools/tool_screens_a.dart'
    show DottedBox, useLater;
import 'package:cleer/ui/business/tools/tools_data.dart';
import 'package:cleer/config/assets.gen.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';

// ------------------------------------------------------------------ S06 My books

class BooksToolScreen extends HookWidget {
  const BooksToolScreen({super.key});
  static const _base = [
    (
      'Fabric · Chidi Fabrics',
      'Auto from Cleer deal',
      62000,
      PhosphorIconsBold.storefront,
    ),
    ('Tailor', 'Receipt photo', 18000, PhosphorIconsBold.receipt),
  ];
  static const _extra = [
    (
      'Rider · GIG Logistics',
      'Receipt photo · just now',
      3500,
      PhosphorIconsBold.receipt,
    ),
    ('Packaging', 'Receipt photo · just now', 4200, PhosphorIconsBold.receipt),
    (
      'Data bundle',
      'Receipt photo · just now',
      2000,
      PhosphorIconsBold.receipt,
    ),
  ];
  @override
  Widget build(BuildContext context) {
    final added = useState(0);
    final rows = [..._base, ..._extra.take(added.value)];
    final total = rows.fold<int>(0, (a, e) => a + e.$3);
    return PScreen(
      title: 'My books',
      trailing: 'This week',
      children: [
        PHero(
          gap: 12,
          children: [
            Text('Profit this week', style: pt(13, c: PC.navySub)),
            Text(
              naira(186000 - total),
              style: pt(32, w: w6, c: AppColors.onHero, ls: -.02),
            ),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Sales (from Cleer deals)',
                        style: pt(13, c: PC.navySub),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '₦186,000',
                        style: pt(15, w: w6, c: AppColors.onHero),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Expenses', style: pt(13, c: PC.navySub)),
                      const SizedBox(height: 2),
                      Text(
                        naira(total),
                        style: pt(15, w: w6, c: AppColors.onHero),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
        Text(
          'Expenses',
          style: pt(15, w: w6, c: PC.navy),
        ),
        PList(
          rows: [
            for (final e in rows)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    PhosphorIcon(e.$4, size: 20, color: PC.brand),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(e.$1, style: pt(14)),
                          Text(e.$2, style: pt(12, c: PC.mute)),
                        ],
                      ),
                    ),
                    Text(naira(e.$3), style: pt(14, w: w6)),
                  ],
                ),
              ),
          ],
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: PC.soft,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              const PhosphorIcon(
                PhosphorIconsBold.fileText,
                size: 20,
                color: PC.brand,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Tax-ready yearly summary builds itself from these records.',
                  style: pt(13, c: PC.slate, h: 1.4),
                ),
              ),
              const SizedBox(width: 10),
              InkWell(
                // Opens the seller's real books: sales paid to them and the expenses they recorded.
                onTap: () => const BusinessBooksRoute().push(context),
                child: Text(
                  'View',
                  style: pt(13, w: w6, c: PC.brand),
                ),
              ),
            ],
          ),
        ),
      ],
      footer: [
        PBtn(
          'Snap a receipt',
          icon: PhosphorIconsBold.camera,
          size: 16,
          onTap: () {
            if (added.value < _extra.length) added.value++;
          },
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------ S07 Sales statement

class StatementToolScreen extends HookWidget {
  const StatementToolScreen({super.key});
  static const _data = {3: (1240000, 41), 6: (2610000, 88), 12: (4980000, 214)};
  @override
  Widget build(BuildContext context) {
    final period = useState(6);
    final sent = useState(false);
    final p = _data[period.value]!;
    Widget stat(String k, String v) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(k, style: pt(12, c: PC.mute)),
          const SizedBox(height: 2),
          Text(
            v,
            style: pt(18, w: w7, c: PC.navy),
          ),
        ],
      ),
    );
    return PScreen(
      title: 'Sales statement',
      children: [
        Text(
          'Show a bank, landlord or supplier your real, checked sales. Cleer doesn\'t lend; this helps you get credit elsewhere.',
          style: pt(14, c: PC.slate, h: 1.5),
        ),
        Row(
          children: [
            for (final (i, m) in [3, 6, 12].indexed) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(
                child: Material(
                  color: period.value == m ? PC.brandTint : PC.chip,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: period.value == m ? PC.brand : PC.chip)),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () {
                      period.value = m;
                      sent.value = false;
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Text(
                        '$m months',
                        textAlign: TextAlign.center,
                        style: pt(
                          14,
                          w: w6,
                          c: period.value == m ? PC.brand : PC.navy,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: PC.line2),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Assets.icons.cleerPrimaryLogo.svg(height: 18),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: PC.greenBg,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      'Verified',
                      style: pt(11, w: w6, c: PC.green),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                'Adaeze Styles · Adaeze Okafor (NIN checked)',
                style: pt(15, w: w6),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  stat('Completed sales', naira(p.$1)),
                  const SizedBox(width: 10),
                  stat('Deals', '${p.$2}'),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  stat(
                    'Avg. per month',
                    naira((p.$1 / period.value / 1000).round() * 1000),
                  ),
                  const SizedBox(width: 10),
                  stat('Disputes lost', '1'),
                ],
              ),
              const SizedBox(height: 12),
              const Divider(height: 1, color: PC.hair),
              const SizedBox(height: 12),
              Row(
                children: [
                  const SizedBox(
                    width: 52,
                    height: 52,
                    child: CustomPaint(painter: _CheckerPainter()),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Scan to confirm on cleer.ng. Anyone who edits the PDF will fail this check.',
                      style: pt(12, c: PC.slate, h: 1.4),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (sent.value)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: PC.greenBg,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                const PhosphorIcon(
                  PhosphorIconsBold.check,
                  size: 16,
                  color: PC.greenInk,
                ),
                const SizedBox(width: 8),
                Text(
                  'Statement downloaded',
                  style: pt(14, w: w6, c: PC.greenInk),
                ),
              ],
            ),
          ),
      ],
      footer: [
        PBtn(
          'Download PDF',
          icon: PhosphorIconsBold.fileArrowDown,
          size: 16,
          // The real monthly statements and their PDFs live on the statements screen.
          onTap: () {
            sent.value = true;
            const StatementsRoute().push(context);
          },
        ),
      ],
    );
  }
}

/// The prototype's stand-in for a verification QR code.
class _CheckerPainter extends CustomPainter {
  const _CheckerPainter();
  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(6)),
    );
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    final navy = Paint()..color = PC.brand;
    const cell = 5.0;
    for (var y = 0; y * cell < size.height; y++) {
      for (var x = 0; x * cell < size.width; x++) {
        if ((x + y).isEven)
          canvas.drawRect(Rect.fromLTWH(x * cell, y * cell, cell, cell), navy);
      }
    }
  }

  @override
  bool shouldRepaint(_CheckerPainter old) => false;
}

// ------------------------------------------------------------------ S08 Staff

class StaffToolScreen extends HookWidget {
  const StaffToolScreen({super.key});
  static const _perms = [
    'Create deals & payment links',
    'Book riders',
    'See sales numbers',
    'Issue refunds',
  ];
  @override
  Widget build(BuildContext context) {
    final perms = useState([true, true, false, false]);
    return PScreen(
      title: 'Staff',
      children: [
        PBox(
          child: Row(
            children: [
              const PAvatar('BI', bg: PC.peach, fg: PC.amberInk, size: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Bisi Ibrahim', style: pt(15, w: w6)),
                    Text(
                      'Sales assistant · joined Oct',
                      style: pt(13, c: PC.slate),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Text(
          'What Bisi can do',
          style: pt(13, w: w6, c: PC.navy),
        ),
        PList(
          rows: [
            for (final (i, l) in _perms.indexed)
              InkWell(
                onTap: () => perms.value = [
                  for (final (j, v) in perms.value.indexed) j == i ? !v : v,
                ],
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      Expanded(child: Text(l, style: pt(14))),
                      const SizedBox(width: 12),
                      PToggle(perms.value[i]),
                    ],
                  ),
                ),
              ),
            Container(
              color: AppColors.surfaceMuted,
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  const PhosphorIcon(
                    PhosphorIconsFill.lockSimple,
                    size: 18,
                    color: PC.mute,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Change payout bank', style: pt(14, c: PC.slate)),
                        const SizedBox(height: 2),
                        Text(
                          'Owner only · needs your face check',
                          style: pt(12, c: PC.mute),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: PC.blueBg,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Text.rich(
            TextSpan(
              style: pt(13, c: PC.blueInk, h: 1.5),
              children: const [
                TextSpan(text: 'Every deal Bisi creates still pays into '),
                TextSpan(
                  text: 'your',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                TextSpan(text: ' bank. Staff can\'t redirect money.'),
              ],
            ),
          ),
        ),
      ],
      footer: [
        PBtn(
          'Invite staff',
          icon: PhosphorIconsBold.userPlus,
          kind: PBtnKind.outline,
          onTap: () => say(
            context,
            'Invite sent on WhatsApp. They join with their own ID check and the permissions you set.',
          ),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------ S10 Bookings

class BookingToolScreen extends HookWidget {
  const BookingToolScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final book = useState<String?>(null);
    Widget rule(IconData icon, Color c, String text, {bool first = false}) =>
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: PhosphorIcon(icon, size: 16, color: c),
              ),
              const SizedBox(width: 10),
              Expanded(child: Text(text, style: pt(14, h: 1.4))),
            ],
          ),
        );
    return PScreen(
      title: 'Booking',
      tag: 'Service',
      children: [
        PHero(
          children: [
            Text('Amaka N. · Ikeja', style: pt(13, c: PC.navySub)),
            Text(
              'Bridal makeup · Sat 7:00 am',
              style: pt(22, w: w6, c: AppColors.onHero),
            ),
            Text(
              '₦80,000 paid & locked',
              style: pt(14, w: w6, c: AppColors.onHero),
            ),
          ],
        ),
        PList(
          rows: [
            rule(
              PhosphorIconsBold.check,
              PC.green,
              'Service done → you get ₦80,000',
            ),
            rule(
              PhosphorIconsBold.userMinus,
              PC.amber,
              'Client cancels under 48h or doesn\'t show → you keep the ₦24,000 deposit',
            ),
            rule(
              PhosphorIconsBold.arrowUUpLeft,
              PC.navy,
              'You cancel → client gets a full refund',
            ),
          ],
        ),
        if (book.value == null) ...[
          Text(
            'Saturday came. What happened?',
            style: pt(15, w: w6, c: PC.navy),
          ),
          PChoices(
            items: [
              (
                PhosphorIconsFill.sparkle,
                PC.green,
                'Service done',
                () => book.value = 'done',
              ),
              (
                PhosphorIconsFill.door,
                PC.amber,
                'Client no-show',
                () => book.value = 'noshow',
              ),
              (
                PhosphorIconsFill.calendarX,
                PC.red,
                'I can\'t make it',
                () => book.value = 'cancel',
              ),
            ],
          ),
        ],
        if (book.value == 'done')
          const PNote(
            icon: PhosphorIconsFill.checkCircle,
            title: 'Amaka confirmed · ₦80,000 to your bank',
            body: 'She left a 5-star review on your Cleer card.',
          ),
        if (book.value == 'noshow')
          const PNote(
            tone: PTone.amber,
            icon: PhosphorIconsFill.clock,
            title: 'You keep ₦24,000 · ₦56,000 refunded',
            body:
                'Your arrival check-in at 6:52 am, with your location, is the proof.',
          ),
        if (book.value == 'cancel')
          const PNote(
            tone: PTone.red,
            icon: PhosphorIconsFill.warningCircle,
            title: '₦80,000 refunded to Amaka',
            body:
                'Cancelling often lowers your rating. Offer another date instead.',
          ),
      ],
      footer: [
        PBtn(
          'Share booking link',
          icon: PhosphorIconsBold.calendarPlus,
          onTap: () => say(
            context,
            'Booking link copied: cleer.ng/b/glambyife. Clients pick a free slot and pay to confirm.',
          ),
        ),
        if (book.value != null)
          PSquareBtn(
            PhosphorIconsBold.arrowCounterClockwise,
            onTap: () => book.value = null,
          ),
      ],
    );
  }
}

// ------------------------------------------------------------------ S11 Quotes

class QuoteToolScreen extends HookWidget {
  const QuoteToolScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final q = useState(0); // 0 new, 1 waiting, 2 accepted
    final later = useLater();
    Widget stage(String t, int flex) => Expanded(
      flex: flex,
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: PC.blueBg,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          t,
          maxLines: 2,
          style: pt(12, w: w6, c: PC.blueInk),
        ),
      ),
    );
    const pad = EdgeInsets.symmetric(horizontal: 14, vertical: 12);
    return PScreen(
      title: 'New quote',
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('For Mrs. Bello · Lekki', style: pt(13, c: PC.slate)),
            const SizedBox(height: 4),
            Text(
              'Kitchen renovation',
              style: pt(22, w: w6, c: PC.navy),
            ),
          ],
        ),
        const PList(
          border: PC.line2,
          rows: [
            PKV('Cabinets & fitting', '₦650,000', padding: pad),
            PKV('Wall & floor tiling', '₦220,000', padding: pad),
            PKV('Labour (3 weeks)', '₦300,000', padding: pad),
            PKV('Total', '₦1,170,000', size: 16, bold: true, padding: pad),
          ],
        ),
        Text(
          'Paid in 3 stages',
          style: pt(13, w: w6, c: PC.navy),
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            stage('Start · 20%', 2),
            const SizedBox(width: 6),
            stage('Cabinets in · 40%', 4),
            const SizedBox(width: 6),
            stage('Finished · 40%', 4),
          ],
        ),
        if (q.value == 1)
          const PNote(
            tone: PTone.grey,
            icon: PhosphorIconsBold.circleNotch,
            spin: true,
            body: 'Sent on WhatsApp · waiting for Mrs. Bello',
            bodySize: 14,
          ),
        if (q.value == 2)
          const PNote(
            icon: PhosphorIconsFill.checkCircle,
            title: 'Accepted · ₦1,170,000 paid & locked',
            body:
                'The quote is now a signed job. You can buy materials knowing the money is there.',
          ),
      ],
      footer: [
        if (q.value == 0)
          PBtn(
            'Send quote',
            icon: PhosphorIconsBold.whatsappLogo,
            onTap: () {
              q.value = 1;
              later(1800, () => q.value = 2);
            },
          ),
        if (q.value == 1) const Expanded(child: SizedBox(height: 54)),
        if (q.value == 2)
          PBtn(
            'Open job',
            trailingIcon: PhosphorIconsBold.arrowRight,
            onTap: () {
              q.value = 0;
              Navigator.of(context).pushReplacement(
                MaterialPageRoute<void>(builder: (_) => const JobToolScreen()),
              );
            },
          ),
      ],
    );
  }
}

// ------------------------------------------------------------------ S12 Staged jobs

class JobToolScreen extends HookWidget {
  const JobToolScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final stage = useState(0);
    final reviewing = useState(false);
    final change = useState(false);
    final later = useLater();
    final stages = [
      ('Start · 20%', 234000, 'Site cleared, materials on site'),
      ('Cabinets in · 40%', 468000, 'Cabinets fitted and level'),
      ('Finished · 40%', 468000, 'Tiling done, site cleaned'),
      if (change.value)
        (
          'Marble worktop · change',
          180000,
          'Mrs. Bello approved and paid extra',
        ),
    ];
    final released = stages.take(stage.value).fold<int>(0, (a, s) => a + s.$2);
    final all = stages.fold<int>(0, (a, s) => a + s.$2);
    final open = stage.value < stages.length;
    return PScreen(
      title: 'Kitchen · Mrs. Bello',
      tag: 'Contractor',
      children: [
        PHero(
          children: [
            Text('Released to you', style: pt(13, c: PC.navySub)),
            Text(
              naira(released),
              style: pt(28, w: w6, c: AppColors.onHero, ls: -.02),
            ),
            Text(
              '${naira(all - released)} still locked',
              style: pt(13, w: w6, c: AppColors.onHero),
            ),
          ],
        ),
        Column(
          children: [
            for (final (i, s) in stages.indexed)
              PStep(
                last: i == stages.length - 1,
                marker: stageMarker(i, stage.value),
                child: PStageText(
                  label: s.$1,
                  amount: naira(s.$2),
                  note: i < stage.value
                      ? 'Approved · released'
                      : (i == stage.value && reviewing.value
                            ? 'Photos sent · waiting for approval'
                            : s.$3),
                ),
              ),
          ],
        ),
        if (!change.value && open)
          DottedBox(
            color: PC.line2,
            radius: 14,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            onTap: () => change.value = true,
            child: Row(
              children: [
                const PhosphorIcon(
                  PhosphorIconsBold.plusCircle,
                  size: 20,
                  color: PC.brand,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Client wants something extra?',
                        style: pt(14, w: w6, c: PC.navy),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Send a change request: marble worktop, +₦180,000',
                        style: pt(12, c: PC.slate),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        Text(
          'Site photos carry the time and your location, so they can\'t be reused from another job.',
          style: pt(12, c: PC.mute, h: 1.45),
        ),
      ],
      footer: [
        if (reviewing.value)
          const PBtn(
            'Mrs. Bello is checking the photos',
            icon: PhosphorIconsBold.circleNotch,
            spin: true,
            kind: PBtnKind.greyMuted,
          )
        else if (open)
          PBtn(
            'Send photos: ${stages[stage.value].$1.split(' ·').first}',
            icon: PhosphorIconsBold.camera,
            onTap: () {
              reviewing.value = true;
              later(1800, () {
                reviewing.value = false;
                stage.value++;
              });
            },
          )
        else
          PBtn(
            'Job complete · paid in full',
            icon: PhosphorIconsBold.check,
            kind: PBtnKind.greenSoft,
            onTap: () {
              stage.value = 0;
              change.value = false;
            },
          ),
      ],
    );
  }
}

// ------------------------------------------------------------------ S13 Deliver work

class DeliverToolScreen extends HookWidget {
  const DeliverToolScreen({super.key});
  static const _notes = {
    1: 'Revision 1 of 2. Included in the price.',
    2: 'Revision 2 of 2. Included in the price.',
    3: 'You\'ve used both free revisions. Zuri pays ₦20,000 extra before you start this one.',
  };
  @override
  Widget build(BuildContext context) {
    final del = useState(
      0,
    ); // 0 new, 1 submitted, 2 approved, 3 changes, 4 silent
    final rev = useState(0);
    final d = del.value;
    return PScreen(
      title: 'Logo · Zuri Foods',
      tag: 'Freelance',
      children: [
        PHero(
          children: [
            Text('Zuri Foods paid & locked', style: pt(13, c: PC.navySub)),
            Text(
              '₦150,000',
              style: pt(28, w: w6, c: AppColors.onHero, ls: -.02),
            ),
            Text(
              'Revisions used: ${rev.value.clamp(0, 2)} of 2 included',
              style: pt(13, c: PC.navyText),
            ),
          ],
        ),
        PStripe(
          height: 150,
          label: d == 0
              ? 'upload your files'
              : 'ZURI FOODS logo\nPREVIEW · watermarked',
        ),
        if (d == 0 || d == 3)
          Text(
            'Zuri sees a watermarked preview. Your final files unlock only when you\'re paid.',
            style: pt(13, c: PC.slate, h: 1.5),
          ),
        if (d == 1) ...[
          const PNote(
            tone: PTone.amber,
            icon: PhosphorIconsFill.clock,
            title: 'Zuri has 5 days to reply',
            body:
                'If they say nothing, you get paid automatically. No chasing.',
          ),
          Text(
            'What does Zuri do?',
            style: pt(15, w: w6, c: PC.navy),
          ),
          PChoices(
            items: [
              (
                PhosphorIconsFill.thumbsUp,
                PC.green,
                'Approves',
                () => del.value = 2,
              ),
              (
                PhosphorIconsFill.pencilSimple,
                PC.amber,
                'Asks for changes',
                () {
                  del.value = 3;
                  rev.value++;
                },
              ),
              (
                PhosphorIconsFill.hourglass,
                PC.navy,
                'Goes silent',
                () => del.value = 4,
              ),
            ],
          ),
        ],
        if (d == 2)
          const PNote(
            icon: PhosphorIconsFill.checkCircle,
            title: '₦150,000 sent to your bank',
            body:
                'Final files unlocked for Zuri. Repeat client saved to your list.',
          ),
        if (d == 4)
          const PNote(
            icon: PhosphorIconsFill.checkCircle,
            title: '5 days, no reply · ₦150,000 released',
            body: 'Paid automatically. Zuri was reminded on day 3 and day 5.',
          ),
        if (d == 3)
          PNote(
            tone: PTone.amber,
            icon: PhosphorIconsFill.clock,
            title: '"Make the green darker"',
            body: _notes[rev.value] ?? _notes[3],
          ),
      ],
      footer: [
        if (d == 0 || d == 3)
          PBtn(
            d == 3 ? 'Send revised work' : 'Send work for review',
            icon: PhosphorIconsBold.uploadSimple,
            onTap: () => del.value = 1,
          ),
        if (d == 2 || d == 4)
          PBtn(
            'Restart demo',
            icon: PhosphorIconsBold.arrowCounterClockwise,
            kind: PBtnKind.grey,
            onTap: () {
              del.value = 0;
              rev.value = 0;
            },
          ),
        if (d == 1) const Expanded(child: SizedBox(height: 54)),
      ],
    );
  }
}

// ------------------------------------------------------------------ S14 Get paid in USDT

class CryptoToolScreen extends HookWidget {
  const CryptoToolScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final on = useState(true);
    final pay = useState(0); // 0 ready, 1 converting, 2 paid
    final later = useLater();
    Widget how(int n, String t, String d, {bool last = false}) => PStep(
      last: last,
      minLine: 14,
      marker: Container(
        width: 26,
        height: 26,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: last ? PC.mint : PC.brandTint,
          shape: BoxShape.circle,
        ),
        child: Text(
          '$n',
          style: pt(12, w: w7, c: last ? PC.greenInk : PC.brand),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(t, style: pt(14, w: w6)),
          const SizedBox(height: 2),
          Text(d, style: pt(13, c: PC.slate)),
          if (!last) const SizedBox(height: 6),
        ],
      ),
    );
    return PScreen(
      title: 'Get paid in USDT',
      tag: 'Diaspora buyers',
      children: [
        PBox(
          padding: const EdgeInsets.all(14),
          onTap: () {
            on.value = !on.value;
            pay.value = 0;
          },
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: PC.greenBg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Center(
                  child: PhosphorIcon(
                    PhosphorIconsBold.currencyCircleDollar,
                    size: 22,
                    color: PC.green,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Accept USDT on my links', style: pt(15, w: w6)),
                    const SizedBox(height: 2),
                    Text(
                      'Buyers abroad can pay with crypto',
                      style: pt(12, c: PC.slate),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              PToggle(on.value),
            ],
          ),
        ),
        Text(
          'How it works',
          style: pt(15, w: w6, c: PC.navy),
        ),
        Column(
          children: [
            how(1, 'Buyer pays in USDT', 'From their own crypto app, anywhere'),
            how(
              2,
              'A licensed partner turns it into naira',
              'Straight away, at the rate shown before paying',
            ),
            how(
              3,
              'Naira is held safely',
              'You always get naira. No price swings for you.',
              last: true,
            ),
          ],
        ),
        if (pay.value == 1)
          const PNote(
            tone: PTone.grey,
            icon: PhosphorIconsBold.circleNotch,
            spin: true,
            body: 'Chioma in London sent 35.20 USDT · converting…',
            bodySize: 14,
          ),
        if (pay.value == 2)
          PHero(
            children: [
              Row(
                children: [
                  const PhosphorIcon(
                    PhosphorIconsFill.sealCheck,
                    size: 22,
                    color: AppColors.onHero,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Paid & locked',
                    style: pt(16, w: w6, c: AppColors.onHero),
                  ),
                ],
              ),
              Text(
                '₦52,100',
                style: pt(28, w: w6, c: AppColors.onHero, ls: -.02),
              ),
              Text(
                '35.20 USDT at ₦1,480 · converted by partner. Same rules as any Cleer deal: released when Chioma confirms delivery.',
                style: pt(13, c: PC.navyText, h: 1.45),
              ),
            ],
          ),
        Text(
          'Refunds go back as naira to a bank, or as USDT at that day\'s rate. The amount can differ from what was paid. Cleer never holds crypto.',
          style: pt(12, c: PC.mute, h: 1.5),
        ),
      ],
      footer: [
        if (!on.value)
          Expanded(
            child: Container(
              height: 54,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: PC.chip,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                'Turn on USDT first',
                style: pt(15, w: w6, c: PC.mute),
              ),
            ),
          )
        else if (pay.value == 0)
          PBtn(
            'Try it: a buyer abroad pays',
            icon: PhosphorIconsBold.play,
            onTap: () {
              pay.value = 1;
              later(1800, () => pay.value = 2);
            },
          )
        else if (pay.value == 2)
          PBtn(
            'Restart demo',
            icon: PhosphorIconsBold.arrowCounterClockwise,
            kind: PBtnKind.grey,
            onTap: () => pay.value = 0,
          )
        else
          const Expanded(child: SizedBox(height: 54)),
      ],
    );
  }
}

// ------------------------------------------------------------------ S15 Split payouts

class SplitToolScreen extends HookConsumerWidget {
  const SplitToolScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = splitData[ref.watch(bizModeProvider)]!;
    final off = useState(<int>{});
    final extra = useState(false);
    final people = <Payee>[
      ...d.helpers,
      ('Tax savings', 'TX', 'Your own savings account', 5, PC.greenBg),
      if (extra.value) d.extra,
    ];
    var rest = 100;
    for (final (i, p) in people.indexed) {
      if (!off.value.contains(i)) rest -= p.$4;
    }
    Widget row(
      String ini,
      Color av,
      String name,
      String role,
      String amt,
      String pct, {
      double opacity = 1,
      VoidCallback? onTap,
    }) => InkWell(
      onTap: onTap,
      child: Opacity(
        opacity: opacity,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              PAvatar(ini, bg: av),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, style: pt(14, w: w6)),
                    const SizedBox(height: 2),
                    Text(role, style: pt(12, c: PC.mute)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    amt,
                    style: pt(15, w: w7, c: PC.navy),
                  ),
                  const SizedBox(height: 2),
                  Text(pct, style: pt(12, c: PC.slate)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    return PScreen(
      title: 'Split payouts',
      children: [
        Text(
          'When a deal is released, everyone who worked on it is paid straight to their own bank. No more sending transfers one by one.',
          style: pt(14, c: PC.slate, h: 1.5),
        ),
        PHero(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          gap: 4,
          children: [
            Text('Example deal released', style: pt(13, c: PC.navySub)),
            Text(
              naira(d.deal),
              style: pt(26, w: w6, c: AppColors.onHero),
            ),
          ],
        ),
        PList(
          rows: [
            row(
              d.you.$2,
              PC.blueBg,
              d.you.$1,
              d.you.$3,
              naira(d.deal * rest / 100),
              '$rest%',
            ),
            for (final (i, p) in people.indexed)
              Builder(
                builder: (_) {
                  final on = !off.value.contains(i);
                  return row(
                    p.$2,
                    p.$5,
                    p.$1,
                    p.$3,
                    on ? naira(d.deal * p.$4 / 100) : '₦0',
                    on ? '${p.$4}%' : 'Off',
                    opacity: on ? 1 : .45,
                    onTap: () => off.value = on
                        ? {...off.value, i}
                        : ({...off.value}..remove(i)),
                  );
                },
              ),
          ],
        ),
        Text(
          'Tap a person to switch their share on or off. The rest goes to you.',
          style: pt(12, c: PC.mute, h: 1.45),
        ),
      ],
      footer: [
        PBtn(
          'Add someone',
          icon: PhosphorIconsBold.userPlus,
          kind: PBtnKind.outline,
          onTap: () {
            final x = d.extra;
            if (extra.value) {
              say(context, '${x.$1} is already added.');
              return;
            }
            extra.value = true;
            say(
              context,
              '${x.$1} (${x.$3.toLowerCase()}) added at ${x.$4}%. Their share goes straight to their bank.',
            );
          },
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------ S18 Monthly plans

class PlansToolScreen extends HookConsumerWidget {
  const PlansToolScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = planData[ref.watch(bizModeProvider)]!;
    final run = useState(0); // 0 idle, 1 collecting, 2 done
    final later = useLater();
    return PScreen(
      title: 'Monthly plans',
      children: [
        Text(
          'Clients pay at the start of each month. The money is locked and released as you deliver.',
          style: pt(14, c: PC.slate, h: 1.5),
        ),
        PHero(
          children: [
            Text(p.$1, style: pt(13, c: PC.navySub)),
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: naira(p.$2),
                    style: pt(26, w: w6, c: AppColors.onHero, ls: -.02),
                  ),
                  TextSpan(
                    text: ' / month',
                    style: pt(14, w: w5, c: PC.navySub),
                  ),
                ],
              ),
            ),
            Text(p.$3, style: pt(13, c: PC.navyText)),
            const Divider(height: 9, color: AppColors.onHeroFaint),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Clients on plan', style: pt(12, c: PC.navySub)),
                      const SizedBox(height: 2),
                      Text(
                        '${p.$4}',
                        style: pt(18, w: w6, c: AppColors.onHero),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Expected this month', style: pt(12, c: PC.navySub)),
                      const SizedBox(height: 2),
                      Text(
                        naira(p.$2 * p.$4),
                        style: pt(18, w: w6, c: AppColors.onHero),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
        if (run.value == 1)
          PNote(
            tone: PTone.grey,
            icon: PhosphorIconsBold.circleNotch,
            spin: true,
            body: '1 December · collecting from ${p.$4} clients…',
            bodySize: 14,
          ),
        if (run.value == 2) ...[
          PNote(
            title:
                '${p.$4 - 1} clients renewed automatically · ${naira(p.$2 * (p.$4 - 1))} locked',
            body:
                'All locked. Each session releases its share when the client confirms.',
          ),
          const PNote(
            tone: PTone.amber,
            border: true,
            padding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            body:
                '1 payment failed. Cleer sent a new link and will try again tomorrow. You don\'t need to call.',
          ),
        ],
      ],
      footer: [
        if (run.value == 0)
          PBtn(
            'Try it: a new month starts',
            icon: PhosphorIconsBold.play,
            onTap: () {
              run.value = 1;
              later(1800, () => run.value = 2);
            },
          ),
        if (run.value == 1) const Expanded(child: SizedBox(height: 54)),
        if (run.value == 2)
          PBtn(
            'Restart demo',
            icon: PhosphorIconsBold.arrowCounterClockwise,
            kind: PBtnKind.grey,
            onTap: () => run.value = 0,
          ),
      ],
    );
  }
}

// ------------------------------------------------------------------ S19 Delivery prices

class DeliveryPricesToolScreen extends HookWidget {
  const DeliveryPricesToolScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final area = useState(0);
    final pick = useState<(int, int)?>(null);
    final list = deliveryCouriers[area.value];
    final covered = list.where((c) => c.$4 != 'No cover');
    final best = covered.reduce((a, c) => c.$5 < a.$5 ? c : a);
    final chosen = pick.value != null && pick.value!.$1 == area.value
        ? list[pick.value!.$2]
        : best;
    return PScreen(
      title: 'Delivery prices',
      children: [
        Text(
          'Cleer compares couriers for every order and adds the right delivery fee to the payment link.',
          style: pt(14, c: PC.slate, h: 1.5),
        ),
        Text(
          'From Lekki to',
          style: pt(13, w: w6, c: PC.navy),
        ),
        PPills(
          labels: deliveryAreas,
          index: area.value,
          onPick: (i) {
            area.value = i;
            pick.value = null;
          },
        ),
        Column(
          children: [
            for (final (i, c) in list.indexed)
              Padding(
                padding: EdgeInsets.only(top: i == 0 ? 0 : 8),
                child: PBox(
                  border: c == chosen ? PC.green : PC.line,
                  borderWidth: c == chosen ? 2 : 1,
                  onTap: () {
                    pick.value = (area.value, i);
                    say(
                      context,
                      '${c.$1} set for ${deliveryAreas[area.value]}. ${naira(c.$5)} will be added to payment links.${c.$4 == 'No cover' ? ' Note: no parcel cover.' : ''}',
                    );
                  },
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: PC.soft,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Center(
                          child: PhosphorIcon(c.$2, size: 20, color: PC.navy),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    c.$1,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: pt(14, w: w6),
                                  ),
                                ),
                                if (c == chosen) ...[
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: PC.mint,
                                      borderRadius: BorderRadius.circular(20),
                                    ),
                                    child: Text(
                                      c == best
                                          ? 'Autopilot pick'
                                          : 'Your pick',
                                      style: pt(11, w: w7, c: PC.greenInk),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '${c.$3} · ${c.$4}',
                              style: pt(12, c: PC.mute),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        naira(c.$5),
                        style: pt(15, w: w7, c: PC.navy),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        Text(
          'Prices shown are examples until courier partnerships are signed.',
          style: pt(12, c: PC.mute, h: 1.45),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------ S09 Tracking link

class TrackToolScreen extends HookWidget {
  const TrackToolScreen({super.key});
  static const _steps = [
    ('Paid & locked', '10:14'),
    ('Packed by Adaeze', '11:02'),
    ('Picked up by Tunde · GIG', '12:30'),
    ('At your door · give your code', ''),
  ];
  @override
  Widget build(BuildContext context) {
    final track = useState(1);
    final t = track.value;
    return PScreen(
      title: 'Order #8F2K',
      tag: 'What the buyer sees',
      children: [
        const PStripe(height: 180, label: 'live rider map'),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Arriving', style: pt(13, c: PC.slate)),
            const SizedBox(height: 2),
            Text(
              t >= 3
                  ? 'Rider is here'
                  : (t == 2 ? 'About 25 min' : 'Today, 2–4 pm'),
              style: pt(24, w: w6, c: PC.navy),
            ),
          ],
        ),
        Column(
          children: [
            for (final (i, s) in _steps.indexed)
              PStep(
                last: i == _steps.length - 1,
                minLine: 14,
                marker: PhosphorIcon(
                  i <= t
                      ? PhosphorIconsFill.checkCircle
                      : PhosphorIconsRegular.circle,
                  size: 20,
                  color: i <= t ? PC.green : PC.line2,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.$1,
                      style: pt(14, w: w6, c: i <= t ? PC.ink : PC.mute),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      i <= t ? (s.$2.isEmpty ? 'Now' : s.$2) : '',
                      style: pt(12, c: PC.mute),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ],
      footer: [
        PBtn(
          t >= 3 ? 'Restart demo' : 'Next update',
          icon: PhosphorIconsBold.fastForward,
          onTap: () => track.value = t >= 3 ? 1 : t + 1,
        ),
      ],
    );
  }
}
