// Sample data for the Business tools screens, copied from the "Cleer Seller Tools" prototype.
// These screens run on this data until each tool is wired to the backend.
import 'package:cleer/ui/business/tools/biz_mode.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:flutter/material.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';

typedef AutoStep = (IconData icon, String label, String note, bool you);

class AutoFlow {
  const AutoFlow(this.head, this.sub, this.deal, this.steps);
  final String head, sub, deal;
  final List<AutoStep> steps;
}

const _b = PhosphorIconsBold.chatCircleText;

final autoFlows = <BizMode, AutoFlow>{
  BizMode.products: const AutoFlow(
    'A gown sold, packed, delivered and paid while you slept',
    '3 deals ran end to end today · you only handed parcels to riders',
    'Tola bought a blue Ankara gown, ₦52,100',
    [
      (
        _b,
        'Replied to Tola on Instagram',
        'Answered size and price, sent the payment link',
        false,
      ),
      (
        PhosphorIconsBold.lockKey,
        'Tola paid ₦52,100 · locked',
        'Gown reserved so it can\'t sell twice',
        false,
      ),
      (
        PhosphorIconsBold.mapPin,
        'Address and phone checked',
        'Map pin, landmark, phone number confirmed',
        false,
      ),
      (
        PhosphorIconsBold.truck,
        'Cheapest rider booked · GIG ₦3,500',
        'Pickup 11:00 · label sent to your phone',
        false,
      ),
      (
        PhosphorIconsBold.handArrowUp,
        'Hand the parcel to the rider',
        'The only thing Cleer can\'t do for you',
        true,
      ),
      (
        PhosphorIconsBold.navigationArrow,
        'Tracking link and code sent to Tola',
        'No "where is my order?" calls',
        false,
      ),
      (
        PhosphorIconsBold.sealCheck,
        'Delivered · ₦48,000 released',
        '₦33,600 to you, ₦14,400 to Ngozi the tailor',
        false,
      ),
      (
        PhosphorIconsBold.receipt,
        'Receipt sent, books updated, review asked',
        'Tola left 5 stars on your card',
        false,
      ),
      (
        PhosphorIconsBold.arrowsClockwise,
        'Only 1 blue gown left · reorder ready',
        'Draft order to Chidi Fabrics waiting for your OK',
        false,
      ),
    ],
  ),
  BizMode.services: const AutoFlow(
    'Bookings filled, reminded and paid without a single call',
    '5 appointments this week · no-shows covered by deposits',
    'Amaka booked bridal makeup, ₦80,000',
    [
      (
        _b,
        'Amaka asked for Saturday on WhatsApp',
        'Free slots and booking link sent',
        false,
      ),
      (
        PhosphorIconsBold.lockKey,
        '₦80,000 paid · locked',
        'Slot blocked on your calendar',
        false,
      ),
      (
        PhosphorIconsBold.bell,
        'Reminders sent 48h and morning of',
        'Amaka confirmed she\'s coming',
        false,
      ),
      (
        PhosphorIconsBold.mapPin,
        'You arrived · checked in automatically',
        'Your location and time saved as proof',
        false,
      ),
      (PhosphorIconsBold.sparkle, 'Do the makeup', 'Your part', true),
      (
        PhosphorIconsBold.sealCheck,
        'Amaka confirmed · ₦80,000 released',
        'Your assistant\'s 20% sent to her bank',
        false,
      ),
      (
        PhosphorIconsBold.receipt,
        'Receipt, books, review request',
        '5 stars added to your card',
        false,
      ),
      (
        PhosphorIconsBold.calendarPlus,
        'Rebook nudge set for 6 weeks',
        'Amaka gets a link to book again',
        false,
      ),
    ],
  ),
  BizMode.contractors: const AutoFlow(
    'Job quoted, funded and paid stage by stage, no chasing',
    '2 jobs running · ₦936,000 locked and waiting for your next stage',
    'Mrs. Bello\'s kitchen, ₦1,170,000',
    [
      (
        PhosphorIconsBold.microphone,
        'Quote made from your voice note',
        'Items, prices and stages filled in',
        false,
      ),
      (
        PhosphorIconsBold.lockKey,
        'Mrs. Bello accepted · ₦1,170,000 locked',
        'Job and stages created',
        false,
      ),
      (
        PhosphorIconsBold.storefront,
        'Materials ordered from your supplier',
        'Supplier paid in stages, from your share',
        false,
      ),
      (PhosphorIconsBold.hammer, 'Do the work', 'Your part', true),
      (
        PhosphorIconsBold.camera,
        'Friday photo reminder · photos sent',
        'Time and location stamped',
        false,
      ),
      (
        PhosphorIconsBold.sealCheck,
        'Stage approved · ₦468,000 released',
        'If she says nothing in 3 days, it releases anyway',
        false,
      ),
      (
        PhosphorIconsBold.receipt,
        'Invoice, books and tax record updated',
        'Ready for your sales statement',
        false,
      ),
    ],
  ),
  BizMode.freelance: const AutoFlow(
    'Brief to payment without a single follow-up message',
    '4 clients · 1 auto-paid today after the review window closed',
    'Zuri Foods logo, ₦150,000',
    [
      (
        _b,
        'Brief collected from Zuri\'s chat',
        'Scope, deadline and 2 revisions agreed',
        false,
      ),
      (
        PhosphorIconsBold.lockKey,
        'Quote accepted · ₦150,000 locked',
        'Start working knowing you\'ll be paid',
        false,
      ),
      (PhosphorIconsBold.paintBrush, 'Design the logo', 'Your part', true),
      (
        PhosphorIconsBold.eye,
        'Watermarked preview sent',
        'Final files held until payment',
        false,
      ),
      (
        PhosphorIconsBold.bell,
        'Reminders on day 3 and day 5',
        'Zuri didn\'t reply',
        false,
      ),
      (
        PhosphorIconsBold.sealCheck,
        'Review window closed · ₦150,000 released',
        'Final files unlocked for Zuri',
        false,
      ),
      (
        PhosphorIconsBold.repeat,
        'Invoice sent · monthly retainer offered',
        'Zuri can subscribe for social media designs',
        false,
      ),
    ],
  ),
};

const autoRules = [
  ('Reply to buyers when I\'m busy', 'Uses your prices and lowest price'),
  ('Chase unpaid links after 2 hours', 'One polite reminder, then stops'),
  ('Book the cheapest good rider', 'GIG, Kwik or inDrive Courier'),
  ('Send receipts and ask for reviews', 'After every completed deal'),
  ('Post new stock to WhatsApp status', 'Every morning at 8'),
  ('Draft reorders when stock is low', 'Never sends without your OK'),
];

/// Today: headline, needs-you rows (icon, label, note, button, tool to open, toast), handled rows.
typedef TodayNeed = (
  IconData icon,
  String label,
  String note,
  String button,
  String? open,
  String? toast,
);

class TodayData {
  const TodayData(this.head, this.needs, this.done);
  final String head;
  final List<TodayNeed> needs;
  final List<(String, String)> done;
}

final todayData = <BizMode, TodayData>{
  BizMode.products: const TodayData(
    '3 deals locked · ₦142,000 waiting on delivery',
    [
      (
        PhosphorIconsFill.arrowsClockwise,
        'Approve reorder: Chidi Fabrics',
        '₦62,000 · blue Ankara almost sold out',
        'Approve',
        null,
        'Reorder sent. Chidi is paid in stages through Cleer.',
      ),
      (
        PhosphorIconsFill.warning,
        'Kene says wrong colour',
        'Reply by 2:00 pm · video attached',
        'Reply',
        null,
        'Reply sent. Funmi from Cleer will review the unboxing video.',
      ),
    ],
    [
      ('Replied to 14 buyers on Instagram and WhatsApp', '1:12 am'),
      ('Booked 3 riders, cheapest with parcel cover', '7:00 am'),
      ('Reminded 2 buyers with unpaid links · 1 paid', '8:30 am'),
      ('Posted new stock to WhatsApp status', '8:00 am'),
    ],
  ),
  BizMode.services: const TodayData(
    '2 new bookings · Saturday is fully booked',
    [
      (
        PhosphorIconsFill.calendarX,
        'Tolu wants to move to Sunday',
        'You have 10 am free',
        'Accept',
        null,
        'Moved to Sunday 10 am. Tolu\'s payment stays locked.',
      ),
      (
        PhosphorIconsFill.starHalf,
        'New 3-star review',
        'Reply to keep your rating high',
        'Reply',
        null,
        'Reply posted under the review.',
      ),
    ],
    [
      ('Sent reminders for 4 appointments', '8:00 am'),
      ('Monthly plan renewed for 11 clients', '6:00 am'),
      ('Rebook nudge sent to 6 past clients · 2 booked', '7:15 am'),
      ('Receipts sent for yesterday\'s sessions', '9:00 pm'),
    ],
  ),
  BizMode.contractors: const TodayData(
    'Stage 2 approved · ₦468,000 sent to your bank',
    [
      (
        PhosphorIconsFill.camera,
        'Send Friday photos: Bello kitchen',
        'Due today for stage 3',
        'Open',
        'job',
        null,
      ),
      (
        PhosphorIconsFill.filePlus,
        'New quote request: Ajah bathroom',
        'Voice note from client',
        'Quote',
        'quote',
        null,
      ),
    ],
    [
      ('Materials paid to supplier, first stage', '9:10 am'),
      ('Weekly update sent to Mrs. Bello', '8:00 am'),
      ('Maintenance plan renewed for 3 estates', '6:00 am'),
      ('Invoice and tax record updated', '6:05 am'),
    ],
  ),
  BizMode.freelance: const TodayData(
    '₦150,000 auto-released · Zuri didn\'t reply in 5 days',
    [
      (
        PhosphorIconsFill.pencilSimple,
        'Kemi asked for revision 2',
        'Due Monday · included in price',
        'Open',
        'deliver',
        null,
      ),
      (
        PhosphorIconsFill.chatCircleText,
        'New brief from Lagos Bites',
        'Menu design · ₦90,000 budget',
        'Quote',
        'quote',
        null,
      ),
    ],
    [
      ('Reminded Zuri on day 5', 'Thu'),
      ('Invoice sent to Zuri Foods', '6:00 am'),
      ('Retainer renewed: Glow Skincare', '6:00 am'),
      ('Watermarked preview sent to Kemi', '11:40 pm'),
    ],
  ),
};

/// Split payouts: you, example deal, helpers (name, initials, role, percent, avatar colour), extra helper.
typedef Payee = (String name, String ini, String role, int pct, Color av);

class SplitData {
  const SplitData(this.you, this.deal, this.helpers, this.extra);
  final (String, String, String) you;
  final int deal;
  final List<Payee> helpers;
  final Payee extra;
}

const _peach = AppColors.goldTint,
    _sky = AppColors.primaryBlueLight,
    _grey = AppColors.grayComponent;
final splitData = <BizMode, SplitData>{
  BizMode.products: const SplitData(
    ('You · Adaeze', 'AS', 'Your GTBank account'),
    48000,
    [
      ('Ngozi Eze', 'NE', 'Tailor', 30, _peach),
      ('Emeka Okafor', 'EO', 'Business partner', 20, _sky),
    ],
    ('Kunle Ade', 'KA', 'Rider', 10, _grey),
  ),
  BizMode.services: const SplitData(
    ('You · Ife', 'IF', 'Your Access Bank account'),
    80000,
    [
      ('Joy Ade', 'JA', 'Makeup assistant', 20, _peach),
      ('Seun Lawal', 'SL', 'Hair stylist', 25, _sky),
    ],
    ('Dayo Bakare', 'DB', 'Driver', 5, _grey),
  ),
  BizMode.contractors: const SplitData(
    ('You · Kola', 'KB', 'Your Zenith Bank account'),
    468000,
    [
      ('Chidi Fabrications', 'CF', 'Cabinet maker', 35, _peach),
      ('Musa Ibrahim', 'MI', 'Tiler', 15, _sky),
    ],
    ('Emeka Nwosu', 'EN', 'Electrician', 8, _grey),
  ),
  BizMode.freelance: const SplitData(
    ('You · Tobi', 'TD', 'Your Kuda account'),
    150000,
    [('Femi Ola', 'FO', 'Illustrator', 25, _peach)],
    ('Ada Uche', 'AU', 'Copywriter', 15, _grey),
  ),
};

/// Customers: segments, one campaign per segment (title, body, button, result), rows (name, initials, note, spent).
class CustomerData {
  const CustomerData(this.segments, this.campaigns, this.rows);
  final List<(String, int)> segments;
  final List<(String, String, String, String)> campaigns;
  final List<(String, String, String, String)> rows;
}

final customerData = <BizMode, CustomerData>{
  BizMode.products: const CustomerData(
    [
      ('All', 128),
      ('Repeat', 34),
      ('Gone quiet', 19),
      ('Asked for restock', 7),
    ],
    [
      (
        'Your best week is coming',
        'December sales were 2× higher last year. Send a "pre-Christmas" message to all 128 buyers?',
        'Message 128 buyers',
        '128 sent · 9 paid already · ₦214,000 locked',
      ),
      (
        'Thank your 34 repeat buyers',
        'Offer them 5% off their next order. Discount comes off your share, not Cleer\'s.',
        'Send thank-you offer',
        '34 sent · 6 paid already · ₦131,000 locked',
      ),
      (
        '19 buyers haven\'t ordered in 60 days',
        'Show them what\'s new since their last order.',
        'Send "new in" message',
        '19 sent · 2 paid already · ₦48,000 locked',
      ),
      (
        'Blue gown, size 12 is back',
        '7 people asked for it. They get first pick before you post it publicly.',
        'Tell all 7',
        '7 sent · 3 paid already · ₦72,000 locked',
      ),
    ],
    [
      ('Tola Martins', 'TM', '9 orders · last week', '₦286,000'),
      ('Funke Adeyemi', 'FA', '6 orders · asked for size 12', '₦174,000'),
      ('Chioma Obi', 'CO', '4 orders · London · pays in USDT', '₦152,000'),
      ('Halima Bello', 'HB', '3 orders · gone quiet 72 days', '₦81,000'),
    ],
  ),
  BizMode.services: const CustomerData(
    [('All', 96), ('Regulars', 41), ('Gone quiet', 22), ('Waiting list', 9)],
    [
      (
        'Wedding season is coming',
        'Last December you were fully booked by the 5th. Offer December slots to all 96 clients first?',
        'Message 96 clients',
        '96 sent · 14 booked · ₦1,120,000 locked',
      ),
      (
        'Thank your 41 regulars',
        'Offer a free touch-up with their next booking.',
        'Send thank-you offer',
        '41 sent · 8 booked · ₦480,000 locked',
      ),
      (
        '22 clients haven\'t booked in 3 months',
        'Remind them of your free slots this month.',
        'Send free slots',
        '22 sent · 4 booked · ₦240,000 locked',
      ),
      (
        '9 people on your Saturday waiting list',
        'A slot opened on 6 Dec. The first to pay gets it.',
        'Tell all 9',
        '9 sent · slot filled in 4 minutes · ₦80,000 locked',
      ),
    ],
    [
      ('Amaka N.', 'AN', '5 bookings · bridal party', '₦420,000'),
      ('Tolu B.', 'TB', 'Monthly glam plan', '₦360,000'),
      ('Ngozi E.', 'NE', '4 bookings · on waiting list', '₦240,000'),
      ('Kemi A.', 'KA', '2 bookings · gone quiet 95 days', '₦120,000'),
    ],
  ),
  BizMode.contractors: const CustomerData(
    [('All', 38), ('Repeat', 12), ('Past jobs', 9), ('Quote, no reply', 6)],
    [
      (
        'Rainy season repairs',
        'Offer roof and drainage checks to all 38 past clients before the rains.',
        'Message 38 clients',
        '38 sent · 5 accepted quotes · ₦2,350,000 locked',
      ),
      (
        '12 repeat clients',
        'Offer them a maintenance plan at ₦85,000 a month.',
        'Send plan offer',
        '12 sent · 3 joined · ₦255,000 a month',
      ),
      (
        '9 jobs finished over a year ago',
        'Offer a 1-year check-up. It builds trust and brings repairs.',
        'Send check-up offer',
        '9 sent · 2 booked · ₦340,000 locked',
      ),
      (
        '6 people got a quote and went quiet',
        'Remind them with your quote and next start date.',
        'Remind all 6',
        '6 sent · 2 accepted · ₦1,480,000 locked',
      ),
    ],
    [
      ('Mrs. Bello', 'MB', 'Kitchen · stage 3 of 3', '₦1,170,000'),
      ('Lekki Gardens Estate', 'LG', 'Maintenance plan', '₦1,020,000'),
      ('Mr. Okon', 'MO', '2 jobs · bathroom, roof', '₦860,000'),
      ('Ajah Homes', 'AH', 'Quote sent · no reply', '—'),
    ],
  ),
  BizMode.freelance: const CustomerData(
    [
      ('All', 27),
      ('Repeat', 11),
      ('Gone quiet', 8),
      ('Asked about retainers', 5),
    ],
    [
      (
        'Brands plan January in December',
        'Offer January content packs to all 27 clients.',
        'Message 27 clients',
        '27 sent · 6 accepted · ₦780,000 locked',
      ),
      (
        '11 repeat clients',
        'Offer them a monthly design retainer.',
        'Send retainer offer',
        '11 sent · 3 joined · ₦360,000 a month',
      ),
      (
        '8 clients went quiet',
        'Share 3 new pieces from your portfolio.',
        'Send portfolio update',
        '8 sent · 2 new briefs · ₦240,000 locked',
      ),
      (
        '5 clients asked about retainers',
        'Send them your monthly plan link.',
        'Send plan link',
        '5 sent · 4 joined · ₦480,000 a month',
      ),
    ],
    [
      ('Glow Skincare', 'GS', 'Monthly retainer', '₦720,000'),
      ('Zuri Foods', 'ZF', 'Logo + 3 projects', '₦450,000'),
      ('Kemi A.', 'KA', 'Revision 2 due Monday', '₦90,000'),
      ('Lagos Bites', 'LB', 'New brief · menu design', '—'),
    ],
  ),
};

/// Monthly plans: name, price, what is included, clients on the plan.
const planData = <BizMode, (String, int, String, int)>{
  BizMode.products: (
    'Monthly hair restock',
    45000,
    '1 wig refresh + delivery each month',
    18,
  ),
  BizMode.services: (
    'Monthly glam',
    60000,
    '2 sessions a month, booked automatically',
    12,
  ),
  BizMode.contractors: (
    'Estate maintenance',
    85000,
    'Monthly check-up + 1 small repair',
    3,
  ),
  BizMode.freelance: (
    'Social media designs',
    120000,
    '12 post designs a month, 1 revision each',
    4,
  ),
};

/// Delivery prices from Lekki: per area, couriers (name, icon, eta, cover, price).
const deliveryAreas = ['Yaba', 'Ikeja', 'Abuja', 'Port Harcourt'];
typedef Courier = (
  String name,
  IconData icon,
  String eta,
  String cover,
  int price,
);
const deliveryCouriers = <List<Courier>>[
  [
    ('Kwik', PhosphorIconsBold.moped, '2–3 hrs', 'Cover to ₦50,000', 3200),
    (
      'GIG Logistics',
      PhosphorIconsBold.truck,
      'Same day',
      'Cover to ₦100,000',
      3500,
    ),
    (
      'inDrive Courier',
      PhosphorIconsBold.car,
      '1–2 hrs',
      'Cover to ₦50,000',
      4100,
    ),
  ],
  [
    ('Kwik', PhosphorIconsBold.moped, '3–4 hrs', 'Cover to ₦50,000', 4500),
    (
      'GIG Logistics',
      PhosphorIconsBold.truck,
      'Same day',
      'Cover to ₦100,000',
      4300,
    ),
    (
      'inDrive Courier',
      PhosphorIconsBold.car,
      '2–3 hrs',
      'Cover to ₦50,000',
      5200,
    ),
  ],
  [
    (
      'GIG Logistics',
      PhosphorIconsBold.truck,
      '2 days',
      'Cover to ₦100,000',
      6500,
    ),
    (
      'DHL Domestic',
      PhosphorIconsBold.airplane,
      'Next day',
      'Cover to ₦200,000',
      11800,
    ),
    ('Bus park + rider', PhosphorIconsBold.bus, '1–2 days', 'No cover', 4000),
  ],
  [
    (
      'GIG Logistics',
      PhosphorIconsBold.truck,
      '2–3 days',
      'Cover to ₦100,000',
      7000,
    ),
    (
      'DHL Domestic',
      PhosphorIconsBold.airplane,
      'Next day',
      'Cover to ₦200,000',
      12500,
    ),
    ('Bus park + rider', PhosphorIconsBold.bus, '2 days', 'No cover', 4500),
  ],
];

/// Promote: shop name, initials, link, posts (kicker, headline, body).
class PromoData {
  const PromoData(this.name, this.ini, this.link, this.posts);
  final String name, ini, link;
  final List<(String, String, String)> posts;
}

final promoData = <BizMode, PromoData>{
  BizMode
      .products: const PromoData('Adaeze Styles', 'AS', 'cleerpayments.com/s/adaeze', [
    (
      'Just delivered',
      '214 happy buyers',
      'Another order reached Abuja this morning. Every payment protected by Cleer until delivery.',
    ),
    (
      'New in',
      'Ankara gowns, sizes 10–16',
      'Blue and green, ₦24,000. Pay safely: you get the gown or your money back.',
    ),
    (
      'Reviews',
      '"Exactly like the photo"',
      'Tola M., verified Cleer buyer · 5 stars · 9 orders with Adaeze Styles',
    ),
  ]),
  BizMode
      .services: const PromoData('Glam by Ife', 'IF', 'cleerpayments.com/s/glambyife', [
    (
      'Just finished',
      '96 happy clients',
      'Bridal party of 6 done this morning. Every booking protected by Cleer.',
    ),
    (
      'Free slots',
      'December slots now open',
      'Book and pay safely. If I cancel, you get every naira back.',
    ),
    (
      'Reviews',
      '"She made me look like myself, only better"',
      'Amaka N., verified Cleer client · 5 stars · 5 bookings',
    ),
  ]),
  BizMode
      .contractors: const PromoData('Kola Builds', 'KB', 'cleerpayments.com/s/kolabuilds', [
    (
      'Just completed',
      '38 jobs, paid stage by stage',
      'Bello kitchen finished in Lekki. Clients only pay as each stage is done.',
    ),
    (
      'Now booking',
      'January renovation slots',
      'Get a quote in 24 hours. Your money stays locked until each stage is approved.',
    ),
    (
      'Reviews',
      '"Finished on time, no surprise costs"',
      'Mrs. Bello, verified Cleer client · 5 stars · ₦1.17m job',
    ),
  ]),
  BizMode.freelance: const PromoData(
    'Tobi Designs',
    'TD',
    'cleerpayments.com/s/tobidesigns',
    [
      (
        'Just delivered',
        '27 brands, all paid on time',
        'New logo for Zuri Foods. Every project protected by Cleer.',
      ),
      (
        'Now open',
        '2 project slots for December',
        'Logos, menus, social media. Your money stays locked until you approve.',
      ),
      (
        'Reviews',
        '"Fast, clear and worth every naira"',
        'Zuri Foods, verified Cleer client · 5 stars · 4 projects',
      ),
    ],
  ),
};

/// Hub: tool key, name, sub, icon.
/// The hub's sections, in order, with the tools under each. A tool shows only when the business type has it.
const toolGroups = <(String, List<String>)>[
  ('sell', ['store', 'import', 'voice', 'pre', 'booking', 'stock', 'promote']),
  ('paid', ['today', 'paid', 'split', 'plans', 'quote', 'supplier', 'crypto']),
  ('customers', ['customers', 'bring', 'warn']),
  ('delivery', ['delivery', 'track', 'deliver', 'job']),
  ('records', ['books', 'statement', 'staff']),
];

const toolDefs = <String, (String, String, IconData)>{
  'import': (
    'Import products',
    'From WhatsApp, Instagram and more',
    PhosphorIconsBold.downloadSimple,
  ),
  'store': (
    'My storefront',
    'Your shop, products and reviews',
    PhosphorIconsBold.storefront,
  ),
  'supplier': (
    'Protected stock buying',
    'Pay suppliers in stages',
    PhosphorIconsBold.storefront,
  ),
  'pre': (
    'Pre-orders',
    'Money locked till batch lands',
    PhosphorIconsBold.airplaneLanding,
  ),
  'voice': (
    'Voice note to listing',
    'Speak it, sell it',
    PhosphorIconsBold.microphone,
  ),
  'warn': (
    'Buyer warnings',
    'Check before you ship',
    PhosphorIconsBold.shieldWarning,
  ),
  'stock': ('Stock', 'Updates when buyers pay', PhosphorIconsBold.package),
  'books': ('My books', 'Profit, expenses, tax', PhosphorIconsBold.chartLineUp),
  'statement': (
    'Sales statement',
    'Proof for banks',
    PhosphorIconsBold.fileText,
  ),
  'staff': (
    'Staff',
    'Helpers without bank access',
    PhosphorIconsBold.usersThree,
  ),
  'track': (
    'Tracking link',
    'Fewer "where is it?" calls',
    PhosphorIconsBold.mapPin,
  ),
  'booking': (
    'Bookings',
    'Deposits that stop no-shows',
    PhosphorIconsBold.calendarCheck,
  ),
  'quote': ('Quotes', 'Quote becomes a paid job', PhosphorIconsBold.filePlus),
  'job': (
    'Staged jobs',
    'Paid as each stage is done',
    PhosphorIconsBold.hardHat,
  ),
  'deliver': (
    'Deliver work',
    'Auto-paid if client goes quiet',
    PhosphorIconsBold.paintBrush,
  ),
  'crypto': (
    'Get paid in USDT',
    'Crypto in, naira out',
    PhosphorIconsBold.currencyCircleDollar,
  ),
  'split': (
    'Split payouts',
    'Pay helpers automatically',
    PhosphorIconsBold.gitFork,
  ),
  'today': ('Today', 'Only what needs you', PhosphorIconsBold.sunHorizon),
  // Shown through tr (see _ToolCard); these words are only the fallback.
  'paid': ('Getting paid', 'When and how money reaches you', PhosphorIconsBold.wallet),
  'bring': ('Bring your customers', 'Rewards for new buyers', PhosphorIconsBold.usersFour),
  'customers': (
    'Customers',
    'Bring buyers back',
    PhosphorIconsBold.addressBook,
  ),
  'plans': (
    'Monthly plans',
    'Steady income every month',
    PhosphorIconsBold.repeat,
  ),
  'delivery': (
    'Delivery prices',
    'Best courier, every order',
    PhosphorIconsBold.truck,
  ),
  'promote': ('Promote', 'Posts from real sales', PhosphorIconsBold.megaphone),
};

/// Hub: label, tool order, greeting (used when no profile name is loaded), initials.
const modeDefs = <BizMode, (String, String, String, String)>{
  BizMode.products: (
    'Products',
    'store today paid customers bring promote supplier pre voice warn stock delivery track split crypto books statement staff',
    'Adaeze',
    'AS',
  ),
  BizMode.services: (
    'Services',
    'store today paid booking plans customers bring promote quote warn split crypto books statement staff',
    'Ife · Glam by Ife',
    'IF',
  ),
  BizMode.contractors: (
    'Contractors',
    'store today paid quote job plans customers bring supplier split crypto books statement staff',
    'Kola · Kola Builds',
    'KB',
  ),
  BizMode.freelance: (
    'Freelance & gigs',
    'store today paid quote deliver plans customers bring promote split crypto warn books statement',
    'Tobi · Tobi Designs',
    'TD',
  ),
};
