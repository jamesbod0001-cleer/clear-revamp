import 'package:cleer/ui/storefront/widgets/shop_avatar.dart';
import 'package:cleer/ui/common/with_cleer_label.dart';
import 'dart:async';

import 'package:cleer/domain/policies/find_request.dart';
import 'package:cleer/domain/policies/find_sort.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/guest/sample_buy2.dart';
import 'package:cleer/ui/common/cleer_kit.dart' show KitSegments;
import 'package:cleer/ui/storefront/find/find_ask_screen.dart';
import 'package:cleer/ui/storefront/find/find_edit_screen.dart';
import 'package:cleer/ui/storefront/find/find_widgets.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/ui/common/cleer_kit.dart' show KitChip, KitChips;
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer/ui/common/voice_reply.dart';
import 'package:cleer/ui/storefront/voice/ava_session.dart';
import 'package:cleer/ui/storefront/voice/ava_sheet.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/storefront/widgets/ng_places.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/ui/storefront/widgets/product_requests.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:cleer/ui/storefront/find/find_area_store.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';

/// The radius chips. The backend ignores any other value, so an old app keeps working.
const nearbyRadiiKm = [5, 10, 25, 50, 100];
const _samples = ['iPhone 15', 'Generator 3.5kVA', 'Laptop', '50kg rice', 'Ankara fabric'];

// Prototype palette (Find a product).
const _page = AppColors.surfaceMuted, _ink = AppColors.grey1000, _navy = AppColors.secondary, _mint = AppColors.primary;
const _grey = AppColors.grey600, _body = AppColors.grey800, _line = AppColors.border, _hair = AppColors.surfaceSoft, _blue = AppColors.brandDeep;
TextStyle _t(double size, {FontWeight w = FontWeight.w400, Color c = _ink, double? h, double? ls}) => TextStyle(fontSize: size, fontWeight: w, color: c, height: h, letterSpacing: ls);

/// Whole naira, as the prototype shows prices.
String naira(num v) => '₦${NumberFormat('#,##0').format(v)}';

/// 2.4 km under ten, 18 km above. Locations are rounded to about 1 km, so anything closer reads "Under 1 km".
String _kmText(num d) => d < 1 ? tr.findUnderOneKm : tr.findKm('${d < 10 && d != d.roundToDouble() ? d.toStringAsFixed(1) : d.round()}');

/// A place label without its "Near " lead, for sentences that say "near" themselves.
String _withoutNear(String label) {
  final lead = tr.findNearPlace('');
  return lead.isNotEmpty && label.startsWith(lead) ? label.substring(lead.length) : label;
}

enum _Stage { idle, searching, done, failed }

/// Route: NearbyStorefrontsRoute (/nearby). "Find a product": Cleer sellers first, then shops near you.
/// Laid out one for one from the prototype: one search box with a mic, a location chip with 5/10/25 km,
/// step-by-step progress, then protected Cleer results and unprotected shops from Google.
class NearbyStorefrontsScreen extends HookConsumerWidget {
  const NearbyStorefrontsScreen({super.key, this.initialQuery, this.initialArea, this.ava});

  /// The area a link asked for (`?area=Ikeja`); searched by name.
  final String? initialArea;

  /// Pre-filled from the home search bar.
  final String? initialQuery;

  /// Opened from the home mic: what Ava worked out with the buyer, searched (or shown to correct) on opening.
  final AvaResult? ava;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Not listened to here: listening redrew this whole page, every result included, on each key typed. The clear
    // button and the area list listen for themselves.
    final product = useTextEditingController(text: initialQuery ?? '');
    final stage = useState(_Stage.idle);
    final step = useState(0);
    final radius = useState(nearbyRadiiKm[1]);
    // Where to search: the phone's location (rounded to about 1 km), or an area the buyer typed.
    final location = useState<({double latitude, double longitude})?>(null);
    final place = useState<({String label, String area})?>(null);
    final typedArea = useState('');
    final locating = useState(false);
    // The area picker under the location chip, as in the prototype.
    final locOpen = useState(false);
    final locQ = useTextEditingController();
    // A search waiting for the buyer to say where to look.
    final pending = useRef<String?>(null);
    // The quiet location check made on opening; a search waits for it rather than asking for an area too early.
    final quietLocate = useRef<Future<bool?>?>(null);
    // Counters that let a newer search, or a cancelled recording, drop an older reply.
    final searchRun = useRef(0);
    // What the buyer told Ava about the item (size, colour, budget, …): shown with the results and sent to shops.
    final details = useState<Map<String, String>>(const {});
    final showOverBudget = useState(false);
    // The next search comes from Ava, so she says what was found.
    final avaNext = useRef(false);
    final sellers = useState<List<Map<String, dynamic>>>(const []);
    // Shops the search named, shown as shops ("Zainab Hair" finds Zainab's Hair Palace).
    final namedShops = useState<List<Map<String, dynamic>>>(const []);
    final sortBy = useState(FindSort.best);
    // Product or Service (Nearby / Nearby-Service), and what Find-Edit-Service adds for a job.
    final kind = useState(FindKind.product);
    final includes = useState(JobIncludes.partsAndLabour);
    final when = useState(JobWhen.soon);
    final jobDate = useState<DateTime?>(null);
    // "Anywhere in Lagos" on Find-Edit: the whole city, searched by name rather than around a point.
    final wholeArea = useState(false);
    final businesses = useState<List<Map<String, dynamic>>>(const []);
    // What Ava found at shops outside Cleer (by shop id), and the shops she is still checking.
    final foundAt = useState<Map<String, Map<String, dynamic>>>(const {});
    final checking = useState<Set<String>>(const {});
    final externalUnavailable = useState(false);
    final searchedRadius = useState<int?>(null);
    final searchedArea = useState('');
    // What the server understood the buyer wants, in their words: shown back and put in their messages to shops.
    final understood = useState('');
    // Whether Cleer can ask a shop on WhatsApp for the buyer (switched on per environment; signed-in searches only).
    final cleerAsks = useState(false);
    final note = useState<String?>(null);

    void toast(String m) => ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(m)));

    /// Reads the phone's location. With [ask] false it only uses a permission already given (no prompt on open).
    /// A fix the device itself says may be more than 5 km out (a browser guessing from the internet connection,
    /// which in Nigeria often lands in another city) is not used: null is returned so the buyer picks their area.
    Future<bool?> locate({required bool ask}) async {
      // The quiet check on opening shows no busy label; only a location the buyer asked for does.
      if (ask) locating.value = true;
      try {
        var perm = await Geolocator.checkPermission();
        if (perm == LocationPermission.denied && ask) perm = await Geolocator.requestPermission();
        if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) return false;
        // High accuracy makes phones and browsers use GPS rather than a guess from the network.
        final p = await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 15)));
        if (!context.mounted) return false;
        if (p.accuracy > 5000) return null;
        // Two decimals (about 1 km): enough to rank by distance without sending an exact position.
        final lat = double.parse(p.latitude.toStringAsFixed(2)), lng = double.parse(p.longitude.toStringAsFixed(2));
        location.value = (latitude: lat, longitude: lng);
        // "Near": the name is only the closest place we know, not where the buyer is standing.
        final near = nearestPlace(lat, lng);
        place.value = near == null ? null : (label: tr.findNearPlace(near.label), area: near.area);
        typedArea.value = '';
        return true;
      } catch (_) {
        return false;
      } finally {
        if (context.mounted) locating.value = false;
      }
    }

    void openAreaPicker() {
      locQ.clear();
      locOpen.value = true;
    }

    late final Future<void> Function([String? text, bool restart]) search;

    /// After the area or radius changes. Only a search the buyer already asked for runs: one that was waiting for
    /// an area, or one still in progress. Results already on screen stay until they press Search again.
    void areaChanged() {
      final waiting = pending.value;
      pending.value = null;
      if (waiting != null) return unawaited(search(waiting, true));
      if (stage.value == _Stage.searching) return unawaited(search(null, true));
      if (stage.value == _Stage.done || stage.value == _Stage.failed) note.value = tr.findPressSearch;
    }

    Future<void> useGps() async {
      locOpen.value = false;
      FocusScope.of(context).unfocus();
      final ok = await locate(ask: true);
      if (!context.mounted) return;
      if (ok == null) {
        openAreaPicker();
        return toast(tr.findRoughLocation);
      }
      if (!ok) return toast(tr.findNoLocation);
      wholeArea.value = false;
      toast(tr.findUsingLocation);
      areaChanged();
    }

    void pickPlace(NgPlace p) {
      wholeArea.value = false;
      location.value = (latitude: p.latitude, longitude: p.longitude);
      place.value = (label: p.label, area: p.name);
      typedArea.value = '';
      locOpen.value = false;
      FocusScope.of(context).unfocus();
      toast(tr.findSearchingNear(p.name));
      areaChanged();
    }

    /// An area that is not in the list: searched by name, without a radius.
    void useTypedArea(String typed) {
      final area = typed.trim();
      if (area.isEmpty) return;
      typedArea.value = area;
      wholeArea.value = false;
      location.value = null;
      place.value = null;
      locOpen.value = false;
      FocusScope.of(context).unfocus();
      toast(tr.findSearchingIn(area));
      areaChanged();
    }

    search = ([String? text, bool restart = false]) async {
      final q = (text ?? product.text).trim();
      if (q.isEmpty) return toast(tr.findSayWhat);
      if (stage.value == _Stage.searching && !restart) return;
      final run = ++searchRun.value;
      final spoken = avaNext.value;
      avaNext.value = false;
      // A search typed afresh starts without the details given to Ava for the last one.
      if (!spoken && !restart) details.value = const {};
      showOverBudget.value = false;
      foundAt.value = const {};
      checking.value = const {};
      final voice = ref.read(voiceReplyProvider);
      if (text != null) product.value = TextEditingValue(text: q, selection: TextSelection.collapsed(offset: q.length));
      FocusScope.of(context).unfocus();
      stage.value = _Stage.searching;
      step.value = 0;
      note.value = null;
      if (location.value == null && typedArea.value.isEmpty && quietLocate.value != null) {
        // Never hold a search for long on a slow location fix.
        await quietLocate.value!.timeout(const Duration(seconds: 3), onTimeout: () => false);
        if (!context.mounted || run != searchRun.value) return;
      }
      if (location.value == null && typedArea.value.isEmpty) {
        // No area yet: ask once, then search.
        stage.value = _Stage.idle;
        pending.value = q;
        openAreaPicker();
        return toast(tr.findChooseWhere);
      }
      locOpen.value = false;
      final km = location.value == null ? null : radius.value;
      // Remembered on this device, so the next search opened from a link does not ask where again.
      unawaited(ref.read(findAreaStoreProvider).save(typed: typedArea.value, label: place.value?.label, area: place.value?.area,
          latitude: place.value == null ? null : location.value?.latitude, longitude: place.value == null ? null : location.value?.longitude));
      try {
        final repository = ref.read(growthRepositoryProvider);
        final query = {
          'product': q,
          'kind': kind.value.name,
          'city': typedArea.value.isNotEmpty ? typedArea.value : (place.value?.area ?? ''),
          // The city or state the area sits in, so a shop that only says "Lagos" is found from Ikeja.
          'state': ?parentCity(typedArea.value.isNotEmpty ? typedArea.value : (place.value?.area ?? '')),
          if (location.value != null) ...{'latitude': location.value!.latitude, 'longitude': location.value!.longitude, 'radiusKm': km},
        };
        final signedIn = ref.read(authUseCaseProvider).value?.currentUserAuthIdentity != null;
        // The preview searches nothing: it shows sample Cleer sellers (or providers) for whatever was typed.
        final payload = ref.read(guestModeProvider)
            ? {'sellers': kind.value == FindKind.service ? SampleBuy2.services() : SampleBuy2.products(), 'understood': q, 'businesses': const [], 'radiusKm': km}
            : (signedIn ? await runGrowth(repository, 'nearbySearch', query) : await runPublic(repository, 'nearbyStorefronts', query)) as Map;
        if (!context.mounted || run != searchRun.value) return;
        sellers.value = [for (final r in payload['sellers'] as List? ?? const []) Map<String, dynamic>.from(r as Map)];
        namedShops.value = [for (final r in payload['shops'] as List? ?? const []) if (r is Map && r['handle'] is String && r['name'] is String) Map<String, dynamic>.from(r)];
        understood.value = (payload['understood'] as String?)?.trim().isNotEmpty == true ? (payload['understood'] as String).trim() : q;
        businesses.value = [for (final r in payload['businesses'] as List? ?? const []) Map<String, dynamic>.from(r as Map)];
        cleerAsks.value = payload['cleerAsks'] == true;
        externalUnavailable.value = const {'disabled', 'unavailable'}.contains(payload['externalStatus']);
        // Ava looks on the shops' own sites for the exact product while the results show. Signed-in buyers only.
        final online = [for (final b in businesses.value) if (b['online'] == true && b['id'] is String) b['id'] as String].take(5).toList();
        Future<void>? shopCheck;
        if (signedIn && online.isNotEmpty) {
          checking.value = online.toSet();
          final wanted = understood.value;
          shopCheck = () async {
            try {
              final r = await runGrowth(repository, 'shopProducts', {'product': wanted, 'shops': online}) as Map;
              if (!context.mounted || run != searchRun.value) return;
              foundAt.value = {
                for (final e in (r['found'] as Map? ?? const {}).entries)
                  if (e.value is Map) '${e.key}': Map<String, dynamic>.from(e.value as Map),
              };
            } catch (_) {
              // The shops still show as before; only the exact product is missing.
            } finally {
              if (context.mounted && run == searchRun.value) checking.value = const {};
            }
          }();
        }
        searchedRadius.value = payload['radiusKm'] is int ? payload['radiusKm'] as int : km;
        searchedArea.value = typedArea.value.isNotEmpty ? typedArea.value : (place.value?.label ?? '');
        // Walk through the steps with the real counts, as in the prototype.
        step.value = 1;
        await Future<void>.delayed(const Duration(milliseconds: 450));
        if (!context.mounted || run != searchRun.value) return;
        if (sellers.value.length < 3) {
          step.value = 2;
          await Future<void>.delayed(const Duration(milliseconds: 450));
          if (!context.mounted || run != searchRun.value) return;
        }
        stage.value = _Stage.done;
        if (spoken) {
          // With nothing on Cleer, Ava waits a moment for the shop check so she can say where she found it.
          if (sellers.value.isEmpty && shopCheck != null) {
            await shopCheck.timeout(const Duration(seconds: 9), onTimeout: () {});
            if (!context.mounted || run != searchRun.value) return;
          }
          final hit = businesses.value.where((b) => foundAt.value.containsKey(b['id'])).firstOrNull;
          unawaited(voice.speak(sellers.value.isEmpty && hit != null
              ? AvaLines.foundAtShops(foundAt.value.length, hit['name'] as String, foundAt.value[hit['id']]!['price'] as num?)
              : AvaLines.found(understood.value, sellers.value.length, businesses.value.length, _withoutNear(searchedArea.value))));
        }
      } catch (e) {
        if (!context.mounted || run != searchRun.value) return;
        note.value = failureText(e);
        stage.value = _Stage.failed;
        if (spoken) unawaited(voice.speak(note.value!));
      }
    };

    /// What Ava and the buyer settled: the area if one was named, then a search, or the words to correct first.
    Future<void> applyAva(AvaResult r) async {
      if (r.product.isEmpty) return;
      note.value = null;
      locOpen.value = false;
      details.value = r.details;
      // A place they said wins only when we have no location to search around. A known place brings its radius.
      if (r.place != null && location.value == null) {
        location.value = (latitude: r.place!.latitude, longitude: r.place!.longitude);
        place.value = (label: r.place!.label, area: r.place!.name);
        typedArea.value = '';
      } else if (r.typedArea != null && location.value == null) {
        typedArea.value = r.typedArea!;
      }
      final what = r.searchText;
      product.value = TextEditingValue(text: what, selection: TextSelection.collapsed(offset: what.length));
      if (r.needsEdit) {
        stage.value = _Stage.idle;
        note.value = r.note;
        return;
      }
      if (r.pickArea && location.value == null && typedArea.value.isEmpty) {
        stage.value = _Stage.idle;
        pending.value = what;
        openAreaPicker();
        return;
      }
      avaNext.value = true;
      await search(what);
    }

    /// The mic: Ava opens over the page.
    Future<void> mic() async {
      if (stage.value == _Stage.searching) return;
      FocusScope.of(context).unfocus();
      unawaited(ref.read(voiceReplyProvider).stop());
      final r = await showAva(context, hasArea: () async {
        if (location.value == null && typedArea.value.isEmpty && quietLocate.value != null) {
          await quietLocate.value!.timeout(const Duration(seconds: 3), onTimeout: () => false);
        }
        return location.value != null || typedArea.value.isNotEmpty;
      });
      if (r == null || !context.mounted) return;
      await applyAva(r);
    }

    /// The area searched, as a place name Find-Edit can show and match ("Ikeja"), or as typed.
    String areaName() => typedArea.value.isNotEmpty ? typedArea.value : (place.value?.area ?? '');

    /// What the buyer is looking for, as the "Here's what we're looking for" card and Find-Edit show it.
    FindRequest current() => FindRequest(
          kind: kind.value,
          item: understood.value.isNotEmpty ? understood.value : product.text.trim(),
          type: details.value['type'] ?? '',
          where: areaName(),
          radiusKm: location.value != null ? radius.value : null,
          wholeArea: wholeArea.value,
          budget: avaBudget(details.value['budget'])?.round(),
          includes: includes.value,
          when: when.value,
          date: jobDate.value,
        );

    /// Find-Edit / Find-Edit-Service: apply the changed request and search again.
    Future<void> edit() async {
      final e = await FindEditScreen.open(context, current(), nearbyRadiiKm);
      if (e == null || !context.mounted) return;
      final d = Map<String, String>.of(details.value)..remove('type')..remove('budget');
      if (!e.isService && e.type.isNotEmpty) d['type'] = e.type;
      if (e.budget != null) d['budget'] = naira(e.budget!);
      details.value = d;
      includes.value = e.includes;
      when.value = e.when;
      jobDate.value = e.date;
      wholeArea.value = e.wholeArea;
      final whereChanged = e.where.toLowerCase() != areaName().toLowerCase();
      if (e.wholeArea) {
        // The whole city: search it by name, without a point and radius.
        final city = parentCity(e.where) ?? (placeNamed(e.where)?.name ?? e.where);
        if (city.isNotEmpty) {
          typedArea.value = city;
          location.value = null;
          place.value = null;
        }
      } else if (whereChanged && e.where.isNotEmpty) {
        final known = placeNamed(e.where);
        if (known != null) {
          location.value = (latitude: known.latitude, longitude: known.longitude);
          place.value = (label: known.label, area: known.name);
          typedArea.value = '';
        } else {
          typedArea.value = e.where;
          location.value = null;
          place.value = null;
        }
      }
      if (!e.wholeArea && e.radiusKm != null) radius.value = e.radiusKm!;
      await search(e.item, true);
    }

    /// Find-Ask / Find-Quotes: send the request to Cleer shops near the buyer, then open their replies.
    Future<void> askSellers() async {
      final area = areaName();
      if (area.isEmpty) return openAreaPicker();
      final id = await postFindRequest(context, ref, current(), area: area, near: location.value);
      if (id != null && context.mounted) await FindAskScreen.open(context, id);
    }

    void switchKind(FindKind k) {
      if (kind.value == k) return;
      kind.value = k;
      searchRun.value++;
      pending.value = null;
      details.value = const {};
      understood.value = '';
      sellers.value = const [];
      namedShops.value = const [];
      businesses.value = const [];
      product.clear();
      stage.value = _Stage.idle;
      note.value = null;
      sortBy.value = FindSort.best;
    }

    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!context.mounted) return;
        // Use the location only if it was already allowed; never prompt just for opening the page.
        quietLocate.value = locate(ask: false).whenComplete(() => quietLocate.value = null);
        // Where to look, without asking: the area a link named, else the device's location if already allowed,
        // else the area last searched in on this device. With none of these a search opens the area picker.
        Future<void> restoreArea() async {
          if (location.value != null || typedArea.value.isNotEmpty) return;
          final last = await ref.read(findAreaStoreProvider).load();
          if (!context.mounted || last == null || location.value != null || typedArea.value.isNotEmpty) return;
          if (last['typed'] is String) {
            typedArea.value = last['typed'] as String;
          } else if (last['latitude'] is num && last['longitude'] is num) {
            location.value = (latitude: (last['latitude'] as num).toDouble(), longitude: (last['longitude'] as num).toDouble());
            place.value = (label: '${last['label']}', area: '${last['area']}');
          }
        }

        if ((initialArea ?? '').trim().isNotEmpty) typedArea.value = initialArea!.trim();
        if (ava != null) {
          // Ava heard the area herself; her own steps decide where to look.
          unawaited(applyAva(ava!));
        } else if ((initialQuery ?? '').trim().isNotEmpty) {
          // As a search does: give an allowed location a moment, then fall back to the remembered area.
          await quietLocate.value?.timeout(const Duration(seconds: 3), onTimeout: () => false);
          if (!context.mounted) return;
          await restoreArea();
          if (context.mounted) unawaited(search());
        } else {
          unawaited(quietLocate.value?.then((_) => restoreArea()));
        }
      });
      return null;
    }, const []);

    final service = kind.value == FindKind.service;
    final near = businesses.value;
    // Cleer listings above the budget the buyer gave Ava are tucked away, with a way to see them.
    final budget = avaBudget(details.value['budget']);
    num? priceOf(Map<String, dynamic> s) => (s['salePrice'] ?? s['price']) as num?;
    final overBudget = budget == null ? 0 : sellers.value.where((s) => priceOf(s) != null && priceOf(s)! > budget).length;
    final inBudget = budget == null || showOverBudget.value ? sellers.value : [for (final s in sellers.value) if (priceOf(s) == null || priceOf(s)! <= budget) s];
    // What the buyer named comes first; the same kind of thing under another name goes below, under its own heading.
    final cleer = [for (final s in inBudget) if (s['match'] != 'similar') s];
    final similar = [for (final s in inBudget) if (s['match'] == 'similar') s];
    // The item as shops are asked for it: what was understood plus the details ("wig (18 inches, black)").
    final asked = avaItemText(understood.value, details.value);
    final done = stage.value == _Stage.done;
    final needNear = cleer.length < 3;
    final locLabel = locating.value
        ? tr.findFindingArea
        : typedArea.value.isNotEmpty
            ? typedArea.value
            : location.value != null
                ? (place.value?.label ?? tr.nearbyNearMe)
                : tr.findSetArea;
    final radiusLabel = searchedRadius.value != null ? tr.nearbyRadiusKm(searchedRadius.value!) : searchedArea.value;
    // Counts appear once the reply is in; until then the second row only says what comes next.
    final steps = <(String, int)>[
      (tr.nearbyStepCleer, 0),
      if (step.value == 0)
        (tr.findStepThenGoogle, 1)
      else ...[
        (needNear ? tr.findFoundOnCleerChecking(cleer.length) : tr.findFoundOnCleer(cleer.length), 1),
        // Google refused or could not be reached: say so, never "Found 0 shops".
        if (needNear) (near.isEmpty && externalUnavailable.value ? tr.findShopsUnavailable : tr.findFoundShops(near.length), 2),
      ],
    ];

    return Scaffold(
      backgroundColor: _page,
      body: SafeArea(
        bottom: false,
        // The space the page actually gets (the sidebar on tablet and desktop takes its share), not the window: wide
        // enough, the results are a table (Web-Find).
        child: LayoutBuilder(builder: (_, box) {
          final wide = box.maxWidth >= findWideMinWidth;
          return Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: wide ? findWideMaxWidth : 640),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
              children: [
                Row(children: [
                  _Tap(
                    onTap: () => Navigator.of(context).canPop() ? Navigator.of(context).pop() : HomeRoute().go(context),
                    radius: 12,
                    color: Colors.white,
                    border: _line,
                    child: const SizedBox(width: 40, height: 40, child: Center(child: PhosphorIcon(PhosphorIconsRegular.arrowLeft, size: 20, color: _ink))),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(tr.nearbyTitle, style: _t(20, w: FontWeight.w600, ls: -.2, h: 1.3)),
                      Text(service ? tr.buy2FindServiceSub : tr.nearbySubtitle, style: _t(12, c: _grey, h: 1.3)),
                    ]),
                  ),
                ]),
                const SizedBox(height: 14),
                KitSegments<FindKind>(
                  key: const ValueKey('find-kind'),
                  items: [(FindKind.product, tr.buy2KindProduct, PhosphorIconsRegular.package), (FindKind.service, tr.buy2KindService, PhosphorIconsRegular.wrench)],
                  value: kind.value,
                  onChanged: switchKind,
                ),
                const SizedBox(height: 14),
                Row(children: [
                  Expanded(
                    child: Container(
                      height: 52,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.brandLine, width: 2)),
                      child: Row(children: [
                        const PhosphorIcon(PhosphorIconsRegular.magnifyingGlass, size: 19, color: _blue),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: product,
                            maxLength: 100,
                            textInputAction: TextInputAction.search,
                            onSubmitted: (_) => search(),
                            style: _t(15, w: FontWeight.w500),
                            decoration: InputDecoration(
                              isCollapsed: true, contentPadding: EdgeInsets.zero, filled: false, counterText: '', border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none,
                              hintText: service ? tr.buy2ServiceHint : tr.nearbyProductHint, hintStyle: _t(15, w: FontWeight.w500, c: AppColors.grey400),
                            ),
                          ),
                        ),
                        ValueListenableBuilder<TextEditingValue>(
                          valueListenable: product,
                          builder: (_, typed, _) => typed.text.isEmpty
                              ? const SizedBox.shrink()
                              : InkResponse(
                                  radius: 18,
                                  onTap: () {
                                    searchRun.value++;
                                    pending.value = null;
                                    unawaited(ref.read(voiceReplyProvider).stop());
                                    details.value = const {};
                                    product.clear();
                                    stage.value = _Stage.idle;
                                    note.value = null;
                                  },
                                  child: const PhosphorIcon(PhosphorIconsFill.xCircle, size: 18, color: AppColors.grey400),
                                ),
                        ),
                      ]),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Semantics(
                    button: true,
                    label: tr.avaAsk,
                    child: _Tap(
                      onTap: mic,
                      radius: 14,
                      color: _mint,
                      child: const SizedBox(key: ValueKey('ava-mic'), width: 52, height: 52, child: Center(child: PhosphorIcon(PhosphorIconsFill.microphone, size: 22, color: _navy))),
                    ),
                  ),
                ]),
                const SizedBox(height: 14),
                _Tap(
                  onTap: () => search(),
                  radius: 14,
                  color: _mint,
                  child: SizedBox(
                    height: 48,
                    child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      const PhosphorIcon(PhosphorIconsBold.magnifyingGlass, size: 16, color: _navy),
                      const SizedBox(width: 8),
                      Text(tr.nearbySearch, style: _t(15, w: FontWeight.w600, c: _navy)),
                    ]),
                  ),
                ),
                const SizedBox(height: 14),
                Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  _Tap(
                    onTap: () => locOpen.value ? locOpen.value = false : openAreaPicker(),
                    radius: 20,
                    color: AppColors.infoLight,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        const PhosphorIcon(PhosphorIconsFill.mapPin, size: 12, color: _navy),
                        const SizedBox(width: 5),
                        Flexible(child: Text(locLabel, maxLines: 1, overflow: TextOverflow.ellipsis, style: _t(12, w: FontWeight.w600, c: _navy))),
                        const SizedBox(width: 5),
                        PhosphorIcon(locOpen.value ? PhosphorIconsBold.caretUp : PhosphorIconsBold.caretDown, size: 10, color: _navy),
                      ]),
                    ),
                  ),
                  for (final km in nearbyRadiiKm)
                    Opacity(
                      // A radius only means something around a location: a place from the list or the phone's.
                      opacity: location.value == null ? .45 : 1,
                      child: _Tap(
                        onTap: location.value == null
                            ? openAreaPicker
                            : () {
                                if (radius.value == km) return;
                                radius.value = km;
                                areaChanged();
                              },
                        radius: 20,
                        color: radius.value == km ? AppColors.brandTint : Colors.white,
                        border: radius.value == km ? AppColors.brandDeep : AppColors.outline,
                        child: Padding(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4), child: Text('$km km', style: _t(12, w: FontWeight.w600, c: radius.value == km ? AppColors.brandDeep : _body))),
                      ),
                    ),
                ]),
                if (locOpen.value) ...[
                  const SizedBox(height: 14),
                  _AreaPicker(query: locQ, selected: typedArea.value.isEmpty ? place.value?.label : null, onGps: useGps, onPlace: pickPlace, onTyped: useTypedArea),
                ],
                if (note.value != null) ...[
                  const SizedBox(height: 10),
                  Text(note.value!, style: _t(12, c: AppColors.amberText, h: 1.45)),
                ],
                const SizedBox(height: 14),
                YourRequestsSection(onAskAnother: (item) => search(item)),
                if (stage.value == _Stage.idle) ...[
                  Text(tr.nearbyTry, style: _t(13, w: FontWeight.w600, c: _body)),
                  const SizedBox(height: 8),
                  Wrap(spacing: 6, runSpacing: 6, children: [
                    for (final s in service ? tr.buy2ServiceSamples.split('|') : _samples)
                      _Tap(
                        onTap: () => search(s),
                        radius: 20,
                        color: Colors.white,
                        border: AppColors.outline,
                        child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7), child: Text(s, style: _t(13, w: FontWeight.w500))),
                      ),
                  ]),
                  const SizedBox(height: 14),
                  const _HowCard(),
                ],
                if (stage.value == _Stage.searching)
                  _Card(
                    radius: 16,
                    padding: const EdgeInsets.all(16),
                    child: Column(children: [
                      for (final (i, s) in steps.indexed)
                        Padding(
                          padding: EdgeInsets.only(top: i == 0 ? 0 : 12),
                          child: Row(children: [
                            if (step.value > s.$2)
                              const PhosphorIcon(PhosphorIconsFill.checkCircle, size: 18, color: AppColors.success)
                            else if (step.value == s.$2)
                              const SizedBox(width: 18, height: 18, child: Padding(padding: EdgeInsets.all(2), child: CircularProgressIndicator(strokeWidth: 2, color: _ink)))
                            else
                              const PhosphorIcon(PhosphorIconsRegular.circle, size: 18, color: AppColors.grey400),
                            const SizedBox(width: 10),
                            Expanded(child: Text(s.$1, style: _t(13, c: step.value > s.$2 ? AppColors.success : step.value == s.$2 ? _ink : AppColors.grey400))),
                          ]),
                        ),
                    ]),
                  ),
                if (stage.value == _Stage.failed)
                  _Card(
                    radius: 16,
                    padding: const EdgeInsets.all(14),
                    child: Row(children: [
                      const PhosphorIcon(PhosphorIconsFill.warningCircle, size: 20, color: AppColors.error),
                      const SizedBox(width: 10),
                      Expanded(child: Text(tr.nearbyUnavailable, style: _t(13, c: _body, h: 1.45))),
                      TextButton(onPressed: () => search(), child: Text(tr.tryAgain)),
                    ]),
                  ),
                if (done) ...[
                  if (understood.value.isNotEmpty) ...[
                    // Here's what we're looking for: item / job, type or includes, where, when, budget. A tap opens Find-Edit.
                    FindLookingForCard(
                      request: current(),
                      onEdit: edit,
                      whereLine: [
                        if (locLabel.isNotEmpty && (location.value != null || typedArea.value.isNotEmpty)) locLabel,
                        ?findRadiusText(current()),
                      ].join(' · '),
                    ),
                    const SizedBox(height: 8),
                    Text(service ? tr.buy2OnlyProviders : tr.buy2OnlyInStock, style: _t(12, c: _grey, h: 1.4)),
                    if (details.value.keys.any((k) => k != 'type' && k != 'budget')) ...[
                      const SizedBox(height: 10),
                      Wrap(key: const ValueKey('ava-details'), spacing: 8, runSpacing: 8, children: [
                        for (final d in details.value.entries)
                          if (d.key != 'type' && d.key != 'budget')
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(color: AppColors.brandTint, borderRadius: BorderRadius.circular(20)),
                              child: Text(d.value, style: _t(12, w: FontWeight.w600, c: _navy)),
                            ),
                      ]),
                    ],
                    if (overBudget > 0) ...[
                      const SizedBox(height: 4),
                      Row(children: [
                        Expanded(child: Text(showOverBudget.value ? tr.findOverBudgetShowing(overBudget) : tr.findOverBudgetHidden(overBudget), style: _t(12, c: _grey))),
                        TextButton(onPressed: () => showOverBudget.value = !showOverBudget.value, child: Text(showOverBudget.value ? tr.qaHide : tr.findShow)),
                      ]),
                    ],
                    const SizedBox(height: 14),
                  ],
                  if (findMatchCountLine([...cleer, ...similar]) case final counts?) ...[
                    Text(counts, key: const ValueKey('find-match-count'), style: _t(13, w: FontWeight.w600, c: _body)),
                    const SizedBox(height: 10),
                  ],
                  if (cleer.isNotEmpty) ...[
                    Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                      Expanded(child: Text(tr.nearbyOnCleer, style: _t(15, w: FontWeight.w600))),
                      Text(searchedRadius.value != null ? tr.nearbyWithinRadius(cleer.length, searchedRadius.value!) : tr.nearbyInCity(cleer.length, searchedArea.value), style: _t(12, c: _grey)),
                    ]),
                    const SizedBox(height: 14),
                    if (cleer.length > 1) ...[
                      KitChips(children: [
                        for (final (by, label) in [
                          (FindSort.best, tr.xtraFindSortBest),
                          (FindSort.cheapest, tr.xtraFindSortCheapest),
                          if (service) (FindSort.soonest, tr.buy2SortSoonest) else (FindSort.closest, tr.xtraFindSortClosest),
                          (FindSort.topRated, tr.xtraFindSortTopRated),
                        ])
                          KitChip(key: ValueKey('find-sort-${by.name}'), label: label, selected: sortBy.value == by, onTap: () => sortBy.value = by),
                      ]),
                      const SizedBox(height: 14),
                    ],
                    if (wide) ...[
                      // Once above the table: what "You pay" includes, as the cards say it under "Other matches".
                      Text(cleer.any((r) => findCost(r)?.delivery == FindDelivery.ownRider) ? tr.buy2TotalsIncludeDelivery : (service ? tr.buy2TotalsIncludeFee : tr.buy2TotalsInclude),
                          key: const ValueKey('find-table-note'), style: _t(12, c: _grey)),
                      const SizedBox(height: 10),
                      _ResultsTable(
                        key: const ValueKey('find-table'),
                        rows: sortFindResults(cleer, sortBy.value),
                        best: sortBy.value == FindSort.best,
                        service: service,
                        overBudget: (s) => current().overBudget(findCost(s)?.total ?? 0),
                        lowest: lowestTotalOf(cleer),
                        onAskQuote: askSellers,
                      ),
                      const SizedBox(height: 14),
                    ] else
                    for (final (i, s) in sortFindResults(cleer, sortBy.value).indexed) ...[
                      // The second result starts "Other matches"; totals on each say what they include.
                      if (i == 1)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Row(children: [
                            Expanded(child: Text(service ? tr.buy2OtherProviders : tr.buy2OtherMatches, style: _t(14, w: FontWeight.w600))),
                            Text(cleer.any((r) => findCost(r)?.delivery == FindDelivery.ownRider) ? tr.buy2TotalsIncludeDelivery : (service ? tr.buy2TotalsIncludeFee : tr.buy2TotalsInclude), style: _t(11, c: _grey)),
                          ]),
                        ),
                      _SellerCard(
                        key: ValueKey('find-seller-${s['listingId'] ?? s['handle']}'),
                        seller: s,
                        top: i == 0,
                        best: i == 0 && sortBy.value == FindSort.best,
                        service: service,
                        overBudget: current().overBudget(findCost(s)?.total ?? 0),
                        lowest: identical(s, lowestTotalOf(cleer)),
                        onAskQuote: askSellers,
                      ),
                    ],
                  ],
                  if (similar.isNotEmpty) ...[
                    if (cleer.isNotEmpty) const SizedBox(height: 6),
                    Text(tr.findSimilarHeading, key: const ValueKey('find-similar-heading'), style: _t(15, w: FontWeight.w600)),
                    const SizedBox(height: 2),
                    Text(tr.findSimilarSub, style: _t(12, c: _grey)),
                    const SizedBox(height: 12),
                    if (wide) ...[
                      _ResultsTable(
                        key: const ValueKey('find-similar-table'),
                        rows: similar,
                        service: service,
                        overBudget: (s) => current().overBudget(findCost(s)?.total ?? 0),
                        onAskQuote: askSellers,
                      ),
                      const SizedBox(height: 14),
                    ] else
                    for (final s in similar)
                      _SellerCard(key: ValueKey('find-similar-${s['listingId'] ?? s['handle']}'), seller: s, service: service, overBudget: current().overBudget(findCost(s)?.total ?? 0), onAskQuote: askSellers),
                  ],
                  if (namedShops.value.isNotEmpty) ...[
                    if (cleer.isNotEmpty || similar.isNotEmpty) const SizedBox(height: 6),
                    Text(tr.findShopsNamed, key: const ValueKey('find-shops-heading'), style: _t(15, w: FontWeight.w600)),
                    const SizedBox(height: 12),
                    for (final shop in namedShops.value) _NamedShopCard(key: ValueKey('find-shop-${shop['handle']}'), shop: shop),
                  ],
                  if (cleer.isEmpty && similar.isEmpty && namedShops.value.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: CustomPaint(
                        painter: _Dashed(),
                        child: Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
                          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            const PhosphorIcon(PhosphorIconsDuotone.storefront, size: 22, color: _blue),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                near.isNotEmpty
                                    ? (searchedRadius.value != null ? tr.nearbyNoCleerRadius(searchedRadius.value!) : tr.nearbyNoCleerCity(radiusLabel))
                                    : (searchedRadius.value != null ? tr.findNoCleerRadiusTry(searchedRadius.value!) : tr.findNoCleerCityTry(radiusLabel)),
                                style: _t(13, c: _body, h: 1.45),
                              ),
                            ),
                          ]),
                        ),
                      ),
                    ),
                  if (needNear && near.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Row(children: [
                      Expanded(child: Text('${tr.nearbyExternalTitle} · ${tr.findExternalCount(near.length)}', key: const ValueKey('find-external-title'), style: _t(15, w: FontWeight.w600))),
                      const PhosphorIcon(PhosphorIconsBold.googleLogo, size: 11, color: _grey),
                      const SizedBox(width: 4),
                      Text(tr.nearbyFromGoogle, style: _t(11, c: _grey)),
                    ]),
                    const SizedBox(height: 4),
                    Text(
                      cleer.isNotEmpty ? tr.nearbyWhySome(cleer.length) : tr.nearbyWhyNone,
                      style: _t(12, c: _grey, h: 1.45),
                    ),
                    if (checking.value.isNotEmpty || foundAt.value.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Row(key: const ValueKey('ava-shop-check'), children: [
                        if (checking.value.isNotEmpty) const SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.brandDeep)) else const PhosphorIcon(PhosphorIconsFill.checkCircle, size: 14, color: AppColors.brandDeep),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            checking.value.isNotEmpty
                                ? tr.findAvaChecking(understood.value)
                                : tr.findAvaFound(foundAt.value.length),
                            style: _t(12, w: FontWeight.w600, c: AppColors.brandDeep),
                          ),
                        ),
                      ]),
                    ],
                    const SizedBox(height: 14),
                    for (final b in near)
                      _BusinessCard(
                        business: b,
                        item: asked,
                        area: _withoutNear(searchedArea.value),
                        found: foundAt.value[b['id']],
                        checking: checking.value.contains(b['id']),
                        cleerAsks: cleerAsks.value,
                      ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(color: AppColors.amberTint, borderRadius: BorderRadius.circular(14)),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const Padding(padding: EdgeInsets.only(top: 1), child: PhosphorIcon(PhosphorIconsFill.shieldWarning, size: 18, color: AppColors.amberText)),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text.rich(
                            TextSpan(style: _t(12, c: AppColors.warning, h: 1.45), children: [
                              // One sentence with the button's name in bold where it falls.
                              for (final (i, part) in tr.findExternalWarning('\u0000').split('\u0000').indexed) ...[
                                if (i > 0) TextSpan(text: tr.nearbyPayViaCleer, style: const TextStyle(fontWeight: FontWeight.w700)),
                                TextSpan(text: part),
                              ],
                            ]),
                          ),
                        ),
                      ]),
                    ),
                    Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Text(tr.googleMaps, style: TextStyle(fontFamily: 'Roboto', fontWeight: FontWeight.w500))),
                  ],
                  if (needNear && near.isEmpty && externalUnavailable.value)
                    Container(
                      key: const ValueKey('find-external-unavailable'),
                      margin: const EdgeInsets.only(top: 6),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(color: AppColors.amberTint, borderRadius: BorderRadius.circular(14)),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const Padding(padding: EdgeInsets.only(top: 1), child: PhosphorIcon(PhosphorIconsFill.info, size: 18, color: AppColors.amberText)),
                        const SizedBox(width: 10),
                        Expanded(child: Text(tr.nearbyExternalUnavailable, style: _t(13, c: AppColors.warning, h: 1.45))),
                      ]),
                    ),
                  // Can't see the right one? Ask Cleer sellers (or providers) near the buyer for this exact item or job.
                  if (understood.value.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    _Card(
                      radius: 16,
                      padding: const EdgeInsets.all(14),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Row(children: [
                          Container(width: 32, height: 32, decoration: BoxDecoration(color: AppColors.successLight, borderRadius: BorderRadius.circular(9)),
                              child: const Center(child: PhosphorIcon(PhosphorIconsFill.megaphone, size: 16, color: AppColors.success))),
                          const SizedBox(width: 10),
                          Expanded(child: Text(service ? tr.buy2NeedQuote : tr.buy2CantSee, style: _t(14, w: FontWeight.w600))),
                        ]),
                        const SizedBox(height: 6),
                        Text(service ? tr.buy2NeedQuoteBody : tr.buy2CantSeeBody(areaName().isEmpty ? searchedArea.value : areaName()), style: _t(12, c: _grey, h: 1.45)),
                        const SizedBox(height: 10),
                        _Tap(
                          key: const ValueKey('find-ask-sellers'),
                          onTap: askSellers,
                          radius: 12,
                          color: _mint,
                          child: SizedBox(height: 44, child: Center(child: Text(service ? tr.buy2AskForQuotes : tr.buy2AskSellers, style: _t(14, w: FontWeight.w600, c: _navy)))),
                        ),
                      ]),
                    ),
                  ],
                ],
              ],
            ),
          ),
        );
        }),
      ),
    );
  }
}

/// Content width from which Find shows its results as a table.
const findWideMinWidth = 900.0;

/// The widest Find grows when it shows the table.
const findWideMaxWidth = 1100.0;

/// "3 exact matches, 1 close match": how the results match what was asked, counted from the server's `match`.
String? findMatchCountLine(List<Map<String, dynamic>> results) {
  int count(String m) => results.where((r) => r['match'] == m).length;
  final exact = count('exact'), close = count('close'), similar = count('similar');
  final parts = [
    if (exact > 0) tr.findCountExact(exact),
    if (close > 0) tr.findCountClose(close),
    if (similar > 0) tr.findCountSimilar(similar),
  ];
  return parts.isEmpty ? null : parts.join(', ');
}

/// Tappable rounded surface with an optional hairline border.
class _Tap extends StatelessWidget {
  const _Tap({super.key, required this.child, required this.onTap, required this.radius, required this.color, this.border});
  final Widget child;
  final VoidCallback? onTap;
  final double radius;
  final Color color;
  final Color? border;
  @override
  Widget build(BuildContext context) => Material(
        color: color,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius), side: border == null ? BorderSide.none : BorderSide(color: border!)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(onTap: onTap, child: child),
      );
}

class _Card extends StatelessWidget {
  const _Card({required this.child, this.radius = 18, this.padding = EdgeInsets.zero});
  final Widget child;
  final double radius;
  final EdgeInsets padding;
  @override
  Widget build(BuildContext context) => Container(
        padding: padding,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(radius), border: Border.all(color: _line)),
        child: child,
      );
}

class _Dashed extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = AppColors.brandLine
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final path = Path()..addRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(16)));
    for (final m in path.computeMetrics()) {
      for (double d = 0; d < m.length; d += 8) {
        canvas.drawPath(m.extractPath(d, d + 4), paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// The panel under the location chip: use the phone's location, or search and pick a city or area in Nigeria.
/// An area that is not in the list can still be used as typed.
class _AreaPicker extends StatelessWidget {
  const _AreaPicker({required this.query, required this.selected, required this.onGps, required this.onPlace, required this.onTyped});
  final TextEditingController query;
  final String? selected;
  final VoidCallback onGps;
  final ValueChanged<NgPlace> onPlace;
  final ValueChanged<String> onTyped;
  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: query, builder: (context, _) => _list(context));

  Widget _list(BuildContext context) {
    final typed = query.text.trim();
    final places = searchPlaces(typed);
    final exact = places.any((p) => p.name.toLowerCase() == typed.toLowerCase() || p.label.toLowerCase() == typed.toLowerCase());
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.outline)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        InkWell(
          onTap: onGps,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(children: [
              const PhosphorIcon(PhosphorIconsFill.navigationArrow, size: 13, color: _navy),
              const SizedBox(width: 8),
              Text(tr.useMyCurrentLocation, style: _t(13, w: FontWeight.w600, c: _navy)),
            ]),
          ),
        ),
        const SizedBox(height: 8),
        Container(
          height: 38,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(color: _page, borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.outline)),
          child: Row(children: [
            const PhosphorIcon(PhosphorIconsRegular.magnifyingGlass, size: 13, color: AppColors.grey500),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: query,
                maxLength: 60,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.done,
                onSubmitted: (v) {
                  if (v.trim().isEmpty) return;
                  final match = places.where((p) => p.name.toLowerCase() == v.trim().toLowerCase()).firstOrNull ?? (places.length == 1 ? places.first : null);
                  match != null ? onPlace(match) : onTyped(v);
                },
                style: _t(13),
                decoration: InputDecoration(
                  isCollapsed: true, contentPadding: EdgeInsets.zero, filled: false, counterText: '', border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none,
                  hintText: tr.findAreaSearchHint, hintStyle: _t(13, c: AppColors.grey400),
                ),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 8),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 216),
          child: ListView(
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            children: [
              for (final p in places)
                _AreaRow(title: p.name, trailing: p.state, selected: p.label == selected, onTap: () => onPlace(p)),
              if (typed.length >= 2 && !exact) _AreaRow(title: tr.findUseTyped(typed), trailing: tr.findAsTyped, selected: false, onTap: () => onTyped(typed)),
            ],
          ),
        ),
      ]),
    );
  }
}

class _AreaRow extends StatelessWidget {
  const _AreaRow({required this.title, required this.trailing, required this.selected, required this.onTap});
  final String title, trailing;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Material(
        color: selected ? AppColors.infoLight : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
            child: Row(children: [
              const PhosphorIcon(PhosphorIconsRegular.mapPin, size: 13, color: _blue),
              const SizedBox(width: 8),
              Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: _t(13))),
              Text(trailing, style: _t(11, c: AppColors.grey500)),
            ]),
          ),
        ),
      );
}

class _HowCard extends StatelessWidget {
  const _HowCard();
  @override
  Widget build(BuildContext context) {
    final rows = [
      (PhosphorIconsFill.microphone, tr.nearbyHowVoiceTitle, tr.nearbyHowVoiceBody, AppColors.infoLight, _navy),
      (PhosphorIconsFill.sealCheck, tr.nearbyHowCleerTitle, tr.nearbyHowCleerBody, AppColors.successLight, AppColors.success),
      (PhosphorIconsFill.mapPin, tr.nearbyHowGoogleTitle, tr.nearbyHowGoogleBody, AppColors.amberTint, AppColors.amberText),
    ];
    return _Card(
      radius: 16,
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(tr.nearbyHowTitle, style: _t(14, w: FontWeight.w600)),
        for (final r in rows)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(width: 28, height: 28, decoration: BoxDecoration(color: r.$4, borderRadius: BorderRadius.circular(8)), child: Center(child: PhosphorIcon(r.$1, size: 15, color: r.$5))),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(r.$2, style: _t(13, w: FontWeight.w600)),
                  const SizedBox(height: 1),
                  Text(r.$3, style: _t(12, c: _grey, h: 1.45)),
                ]),
              ),
            ]),
          ),
      ]),
    );
  }
}

/// The result with the lowest total that is fully known (a price, any rider fee, any call-out; never an estimate and
/// never a courier still to be priced). Null with fewer than two such results: one result is not "lowest".
Map<String, dynamic>? lowestTotalOf(List<Map<String, dynamic>> results) {
  final known = [
    for (final r in results)
      if (findCost(r) case final c? when !c.estimate && c.delivery != FindDelivery.courier && c.delivery != FindDelivery.seller) (r, c.total),
  ];
  if (known.length < 2) return null;
  known.sort((a, b) => a.$2.compareTo(b.$2));
  return known.first.$2 < known[1].$2 ? known.first.$1 : null;
}

/// An icon that fits what was found, as the prototype shows for phones, laptops, generators and food.
(IconData, Color, Color) _itemLook(String title) {
  final t = title.toLowerCase();
  if (RegExp(r'laptop|macbook|elitebook|latitude|thinkpad').hasMatch(t)) return (PhosphorIconsDuotone.laptop, AppColors.grayComponent, AppColors.grey900);
  if (RegExp(r'generator|kva|inverter|solar').hasMatch(t)) return (PhosphorIconsDuotone.lightning, AppColors.amberTint, AppColors.amberText);
  if (RegExp(r'rice|beans|garri|yam|oil|food').hasMatch(t)) return (PhosphorIconsDuotone.grains, AppColors.successLight, AppColors.success);
  if (RegExp(r'phone|iphone|samsung|tecno|infinix|pixel|itel|redmi').hasMatch(t)) return (PhosphorIconsDuotone.deviceMobile, AppColors.infoLight, _navy);
  return (PhosphorIconsDuotone.package, AppColors.infoLight, _navy);
}

/// The price a result shows (the sale price while a sale runs), and whether a sale is running.
(Object?, bool) _shownPrice(Map<String, dynamic> seller) {
  final saleEnds = DateTime.tryParse(seller['saleEndsAt']?.toString() ?? '');
  final saleActive = seller['salePrice'] is num && (saleEnds?.isAfter(DateTime.now()) ?? false);
  return (saleActive ? seller['salePrice'] as num : seller['price'], saleActive);
}

/// As drawn: "About 2 km away · 14 deals · ★ 4.9" on the first result, "About 6 km" on the rest. A shop that has
/// shared no location shows its city instead.
String _sellerMeta(Map<String, dynamic> seller, {bool top = false, bool service = false}) {
  final deals = seller['completed'];
  final rating = seller['rating'];
  final distance = seller['distanceKm'];
  return [
    if (distance is num)
      distance < 1 ? tr.findUnderOneKm : (top ? tr.nearbyDistance(distance.round()) : tr.findAboutKm(distance.round()))
    else if ((seller['city'] as String? ?? '').isNotEmpty)
      seller['city'] as String,
    if (deals is int && deals > 0) service ? tr.findJobs(deals) : tr.nearbyDeals(deals),
    if (seller['priceKind'] == 'QUOTE') tr.buy2QuoteAfterLook,
    if (rating is num) tr.findStars(rating.toStringAsFixed(1)),
    // A shop still under the new-seller order cap: said plainly, next to its deal count.
    if (seller['newSeller'] == true) tr.findNewSeller,
  ].join(' · ');
}

/// The shop, and where "Buy safely" goes: the shop with this item's checkout already started (buy=<time tapped>),
/// so there is no second Buy tap.
(String, String) _sellerLinks(Map<String, dynamic> seller) {
  final storeLocation = PublicStorefrontRoute(handle: seller['handle'] as String).location;
  final listingId = seller['listingId'];
  final buyLocation = listingId is String ? Uri(path: storeLocation, queryParameters: {'listing': listingId, 'buy': '${DateTime.now().millisecondsSinceEpoch}'}).toString() : storeLocation;
  return (storeLocation, buyLocation);
}

/// Web-Find: the Cleer results as one table, Seller | Match | Delivery | You pay | action, with the same figures and
/// wording the cards use. A courier is never priced here: it says "Courier delivery" and the total "+ delivery".
class _ResultsTable extends StatelessWidget {
  const _ResultsTable({super.key, required this.rows, this.best = false, required this.service, required this.overBudget, this.lowest, this.onAskQuote});
  final List<Map<String, dynamic>> rows;

  /// The first row is "Best deal for you" (Best deal order).
  final bool best;
  final bool service;
  final bool Function(Map<String, dynamic>) overBudget;
  final Map<String, dynamic>? lowest;
  final VoidCallback? onAskQuote;

  @override
  Widget build(BuildContext context) {
    Widget head(String text) => Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10), child: Text(text, style: _t(12, w: FontWeight.w600, c: _grey)));
    Widget cell(Widget child) => Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12), child: child);
    Widget pill(String text, Color bg, Color fg, {Key? key}) => Container(
          key: key,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
          child: Text(text, style: _t(11, w: FontWeight.w600, c: fg)),
        );
    return _Card(
      radius: 16,
      child: Table(
        columnWidths: const {0: FlexColumnWidth(3), 1: FlexColumnWidth(1.3), 2: FlexColumnWidth(1.7), 3: FlexColumnWidth(1.6), 4: FixedColumnWidth(190)},
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        children: [
          TableRow(
            decoration: const BoxDecoration(color: AppColors.surfaceMuted, border: Border(bottom: BorderSide(color: _line))),
            children: [head(tr.seller), head(tr.findMatchColumn), head(tr.delivery), head(tr.youPay), const SizedBox.shrink()],
          ),
          for (final (i, s) in rows.indexed) _row(context, s, i, cell, pill),
        ],
      ),
    );
  }

  TableRow _row(BuildContext context, Map<String, dynamic> s, int i, Widget Function(Widget) cell, Widget Function(String, Color, Color, {Key? key}) pill) {
    final price = s['price'];
    final (shown, saleActive) = _shownPrice(s);
    final meta = _sellerMeta(s, service: service);
    final (storeLocation, buyLocation) = _sellerLinks(s);
    final cost = findCost(s);
    final estimate = cost?.estimate ?? false;
    final starts = DateTime.tryParse('${s['startsAt'] ?? ''}')?.toLocal();
    final over = overBudget(s);
    final match = s['match'];
    final delivery = <String>[
      if (cost != null) ...[
        if (findDeliversTag(cost) case final t?) ...[t, naira(cost.deliveryFee)] else ?findDeliveryShort(cost.delivery),
      ],
      if (starts != null) tr.buy2NextOpen(DateFormat('EEE h:mm a').format(starts)),
    ];
    return TableRow(
      key: ValueKey('find-row-${s['listingId'] ?? s['handle']}'),
      decoration: BoxDecoration(border: i == rows.length - 1 ? null : const Border(bottom: BorderSide(color: _hair))),
      children: [
        cell(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (best && i == 0) ...[
            Row(key: const ValueKey('find-best-deal'), children: [
              const PhosphorIcon(PhosphorIconsFill.sparkle, size: 12, color: AppColors.success),
              const SizedBox(width: 4),
              Flexible(child: Text(tr.buy2BestDealForYou, style: _t(11, w: FontWeight.w700, c: AppColors.success))),
            ]),
            const SizedBox(height: 3),
          ],
          if (s['sponsored'] == true) Text(tr.sponsored, style: _t(10, w: FontWeight.w600, c: _grey, ls: .4)),
          Text(s['product'] as String, maxLines: 1, overflow: TextOverflow.ellipsis, style: _t(14, w: FontWeight.w600)),
          const SizedBox(height: 2),
          Row(children: [
            Flexible(child: Text(s['name'] as String, maxLines: 1, overflow: TextOverflow.ellipsis, style: _t(13, c: _body))),
            const SizedBox(width: 4),
            const PhosphorIcon(PhosphorIconsFill.sealCheck, size: 13, color: AppColors.green700),
          ]),
          if (meta.isNotEmpty) ...[const SizedBox(height: 2), Text(meta, maxLines: 2, overflow: TextOverflow.ellipsis, style: _t(12, c: _grey))],
        ])),
        cell(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          switch (match) {
            'exact' => pill(tr.buy2ExactMatch, AppColors.successLight, AppColors.success, key: const ValueKey('find-match')),
            'close' => pill(tr.buy2CloseMatch, AppColors.amberTint, AppColors.amberText, key: const ValueKey('find-close-match')),
            'similar' => pill(tr.findSimilarMatch, AppColors.infoLight, _navy),
            _ => Text('—', style: _t(13, c: _grey)),
          },
          if (over) ...[const SizedBox(height: 4), Text(tr.buy2OverBudget, style: _t(11, w: FontWeight.w600, c: AppColors.amberText))],
        ])),
        cell(delivery.isEmpty
            ? Text('—', style: _t(13, c: _grey))
            : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                for (final (j, d) in delivery.indexed) Text(d, style: j == 0 ? _t(13, c: _body) : _t(12, c: _grey)),
              ])),
        cell(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (cost == null)
            Text(shown is num ? naira(shown) : '—', style: _t(15, w: FontWeight.w600))
          else if (estimate) ...[
            Text(tr.buy2FromEstimate(naira(cost.price)), style: _t(15, w: FontWeight.w600)),
            Text(tr.buy2Estimate, style: _t(11, c: _grey)),
          ] else
            Text(findTotalLine(cost), key: const ValueKey('find-total'), style: _t(14, w: FontWeight.w600)),
          if (saleActive && price is num) Text(naira(price), style: _t(11, c: _grey).copyWith(decoration: TextDecoration.lineThrough)),
          if (identical(s, lowest)) ...[const SizedBox(height: 4), pill(tr.buy2LowestTotal, AppColors.infoLight, _navy)],
        ])),
        cell(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: estimate
                // Priced after a look: nothing is bought at an estimate, so the provider is asked for a quote.
                ? _CardAction(key: const ValueKey('find-ask-quote'), icon: PhosphorIconsBold.chatCircleText, label: tr.buy2AskForQuote, fg: _navy, bg: _mint, onTap: onAskQuote ?? () => context.push(storeLocation))
                : _CardAction(icon: PhosphorIconsBold.lockSimple, cleer: true, label: service ? tr.buy2BookSafely : tr.buy2BuySafely, fg: AppColors.success, bg: AppColors.successLight, onTap: () => context.push(buyLocation)),
          ),
          TextButton(onPressed: () => context.push(storeLocation), child: Text(tr.nearbyViewStore, style: _t(13, w: FontWeight.w600, c: _blue))),
        ])),
      ],
    );
  }
}

class _SellerCard extends StatelessWidget {
  const _SellerCard({super.key, required this.seller, this.top = false, this.best = false, this.service = false, this.overBudget = false, this.lowest = false, this.onAskQuote});
  final Map<String, dynamic> seller;

  /// The first result shows the whole cost (price, delivery, Cleer fee, total); the rest show their total.
  final bool top;

  /// Labelled "Best deal for you" (the first result in Best deal order).
  final bool best;
  final bool service;
  final bool overBudget;

  /// The lowest total among the results that have one ("Lowest total").
  final bool lowest;

  /// A job priced after a look: asks providers for a quote, as the page's own "Ask for quotes" does.
  final VoidCallback? onAskQuote;

  @override
  Widget build(BuildContext context) {
    final price = seller['price'];
    final (shown, saleActive) = _shownPrice(seller);
    final stock = seller['stock'];
    final lowStock = stock is int && stock <= 3;
    final meta = _sellerMeta(seller, top: top, service: service);
    final (storeLocation, buyLocation) = _sellerLinks(seller);
    final look = _itemLook(seller['product'] as String? ?? '');
    final cost = findCost(seller);
    final starts = DateTime.tryParse('${seller['startsAt'] ?? ''}')?.toLocal();
    final how = cost == null ? null : findDeliveryShort(cost.delivery);
    // The server says whether this is the exact thing asked for, or the same thing in another size or count.
    final close = seller['match'] == 'close';
    final exact = seller['match'] == 'exact';
    final estimate = cost?.estimate ?? false;
    final delivers = cost == null ? null : findDeliversTag(cost);
    final tags = [
      if (estimate) tr.buy2PriceNotFixed,
      if (lowest) tr.buy2LowestTotal,
      if (!service && stock is int) lowStock ? tr.nearbyStockLeft(stock) : tr.nearbyInStock,
      ?delivers,
      if (starts != null) tr.buy2NextOpen(DateFormat('EEE h:mm a').format(starts)),
      ?how,
      if (service && !estimate) tr.buy2PayAfterWork,
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: _Card(
        child: Column(children: [
          if (best)
            Container(
              key: const ValueKey('find-best-deal'),
              color: AppColors.successLight,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              child: Row(children: [
                const PhosphorIcon(PhosphorIconsFill.sparkle, size: 13, color: AppColors.success),
                const SizedBox(width: 6),
                Expanded(child: Text(tr.buy2BestDealForYou, style: _t(12, w: FontWeight.w700, c: AppColors.success))),
                if (overBudget)
                  Text(tr.buy2OverBudget, style: _t(11, w: FontWeight.w600, c: AppColors.amberText))
                else if (exact || close)
                  Text(exact ? tr.buy2ExactMatch : tr.buy2CloseMatch, key: const ValueKey('find-match'), style: _t(11, w: FontWeight.w500, c: _body)),
              ]),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(children: [
              Container(width: 52, height: 52, decoration: BoxDecoration(color: look.$2, borderRadius: BorderRadius.circular(12)), child: Center(child: PhosphorIcon(look.$1, size: 26, color: look.$3))),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (seller['sponsored'] == true) Text(tr.sponsored, style: _t(10, w: FontWeight.w600, c: _grey, ls: .4)),
                  Row(children: [
                    Flexible(child: Text(seller['product'] as String, maxLines: 1, overflow: TextOverflow.ellipsis, style: _t(14, w: FontWeight.w600))),
                    // Only a close match is marked on the row itself: an exact one needs no label.
                    if (close && !(best && !overBudget)) ...[
                      const SizedBox(width: 6),
                      Container(
                        key: const ValueKey('find-close-match'),
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(color: AppColors.amberTint, borderRadius: BorderRadius.circular(20)),
                        child: Text(tr.buy2CloseMatch, style: _t(10, w: FontWeight.w600, c: AppColors.amberText)),
                      ),
                    ],
                  ]),
                  const SizedBox(height: 2),
                  Row(children: [
                    Flexible(child: Text(seller['name'] as String, maxLines: 1, overflow: TextOverflow.ellipsis, style: _t(13, c: _body))),
                    const SizedBox(width: 4),
                    const PhosphorIcon(PhosphorIconsFill.sealCheck, size: 13, color: AppColors.green700),
                  ]),
                  if (meta.isNotEmpty) ...[const SizedBox(height: 2), Text(meta, maxLines: 2, overflow: TextOverflow.ellipsis, style: _t(12, c: _grey))],
                ]),
              ),
              const SizedBox(width: 8),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                if (shown is num) Text(estimate ? tr.buy2FromEstimate(naira(shown)) : naira(shown), style: _t(15, w: FontWeight.w600)),
                if (estimate) Text(tr.buy2Estimate, style: _t(11, c: _grey)),
                if (saleActive && price is num) Text(naira(price), style: _t(11, c: _grey).copyWith(decoration: TextDecoration.lineThrough)),
                const SizedBox(height: 2),
                if (!top && cost != null && !estimate) Text(findTotalLine(cost), key: const ValueKey('find-total'), style: _t(11, c: _grey)),
              ]),
            ]),
          ),
          if (tags.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
              child: Wrap(spacing: 6, runSpacing: 6, children: [
                for (final t in tags)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(color: AppColors.infoLight, borderRadius: BorderRadius.circular(20)),
                    child: Text(t, style: _t(11, w: FontWeight.w600, c: _navy)),
                  ),
              ]),
            ),
          if (top && cost != null && !estimate) ...[
            Container(height: 1, color: _hair),
            Padding(padding: const EdgeInsets.fromLTRB(14, 6, 14, 6), child: FindCostRows(cost: cost)),
          ],
          Container(height: 1, color: _hair),
          Row(children: [
            Expanded(child: _CardAction(icon: PhosphorIconsBold.storefront, label: tr.nearbyViewStore, fg: _blue, onTap: () => context.push(storeLocation))),
            Container(width: 1, height: 42, color: _hair),
            Expanded(
              child: estimate
                  // Priced after a look: nothing is bought at an estimate, so the provider is asked for a quote.
                  ? _CardAction(key: const ValueKey('find-ask-quote'), icon: PhosphorIconsBold.chatCircleText, label: tr.buy2AskForQuote, fg: _navy, bg: _mint, onTap: onAskQuote ?? () => context.push(storeLocation))
                  : _CardAction(icon: PhosphorIconsBold.lockSimple, cleer: true, label: service ? tr.buy2BookSafely : tr.buy2BuySafely, fg: AppColors.success, bg: AppColors.successLight, onTap: () => context.push(buyLocation)),
            ),
          ]),
          if (top)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
              child: Text(tr.buy2HeldUntilConfirm, textAlign: TextAlign.center, style: _t(11, c: _grey)),
            ),
        ]),
      ),
    );
  }
}

/// A shop the search named: its picture, name, where it is and how many items it has, opening the shop.
class _NamedShopCard extends StatelessWidget {
  const _NamedShopCard({super.key, required this.shop});
  final Map<String, dynamic> shop;

  @override
  Widget build(BuildContext context) {
    final distance = shop['distanceKm'];
    final items = shop['items'];
    final deals = shop['completed'];
    final meta = [
      if (distance is num) distance < 1 ? tr.findUnderOneKm : tr.findAboutKm(distance.round()) else if ((shop['city'] as String? ?? '').isNotEmpty) shop['city'] as String,
      if (items is int && items > 0) tr.findShopItems(items),
      if (deals is int && deals > 0) tr.nearbyDeals(deals),
      if (shop['newSeller'] == true) tr.findNewSeller,
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: _Card(
        child: InkWell(
          onTap: () => context.push(PublicStorefrontRoute(handle: shop['handle'] as String).location),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(children: [
              ShopAvatar(name: shop['name'] as String, logoKey: shop['logo'] as String?, size: 44),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Flexible(child: Text(shop['name'] as String, maxLines: 1, overflow: TextOverflow.ellipsis, style: _t(14, w: FontWeight.w600))),
                    const SizedBox(width: 4),
                    const PhosphorIcon(PhosphorIconsFill.sealCheck, size: 13, color: AppColors.green700),
                  ]),
                  if (meta.isNotEmpty) ...[const SizedBox(height: 2), Text(meta, maxLines: 2, overflow: TextOverflow.ellipsis, style: _t(12, c: _grey))],
                ]),
              ),
              const SizedBox(width: 8),
              Text(tr.nearbyViewStore, style: _t(13, w: FontWeight.w600, c: _blue)),
            ]),
          ),
        ),
      ),
    );
  }
}

class _CardAction extends StatelessWidget {
  const _CardAction({super.key, required this.icon, required this.label, required this.fg, required this.onTap, this.bg, this.cleer = false});
  final IconData icon;

  /// The Cleer logo stands in for the icon: "Buy safely with Cleer".
  final bool cleer;
  final String label;
  final Color fg;
  final Color? bg;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Material(
        color: bg ?? Colors.white,
        child: InkWell(
          onTap: onTap,
          child: Opacity(
            opacity: onTap == null ? .4 : 1,
            child: SizedBox(
              height: 42,
              child: cleer
                  ? Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: Center(child: WithCleerLabel(label, color: fg, style: _t(13, w: FontWeight.w600, c: fg))))
                  : Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                PhosphorIcon(icon, size: 14, color: fg),
                const SizedBox(width: 5),
                Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: _t(13, w: FontWeight.w600, c: fg))),
              ]),
            ),
          ),
        ),
      );
}

/// Google's address without the trailing country and six-digit postcode: "12 Allen Ave, Ikeja, Lagos".
String _shortAddress(String address) {
  final short = address.replaceFirst(RegExp(r',?\s*Nigeria\s*$', caseSensitive: false), '').replaceAll(RegExp(r'\s+\d{6}(?=,|$)'), '').trim();
  return short.isEmpty ? address.trim() : short;
}

class _BusinessCard extends HookConsumerWidget {
  const _BusinessCard({required this.business, required this.item, required this.area, this.found, this.checking = false, this.cleerAsks = false});
  final Map<String, dynamic> business;

  /// Cleer can ask this shop on WhatsApp for the buyer (needs a mobile number from Google).
  final bool cleerAsks;

  /// The exact product Ava found on this shop's own site or page, and whether she is still looking.
  final Map<String, dynamic>? found;
  final bool checking;

  static final _mobile = RegExp(r'^\+234[789]\d{9}$');
  static String _sourceText(Object? source) => switch (source) {
        'website' => tr.findOnWebsite,
        'instagram' => tr.findOnInstagram,
        'facebook' => tr.findOnFacebook,
        _ => tr.findOnline,
      };

  /// What the buyer is looking for, as we understood it; [area] is where they searched.
  final String item;
  final String area;

  static final _phone = RegExp(r'^\+234\d{10}$');
  static final _landline = RegExp(r'^\+234\d{7,9}$');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = business['name'] as String;
    final phone = business['phone'];
    final validPhone = phone is String && _phone.hasMatch(phone) ? phone : null;
    // A landline (fewer digits) cannot take WhatsApp or a Cleer invite, but it can still be called.
    final callPhone = validPhone ?? (phone is String && _landline.hasMatch(phone) ? phone : null);
    final rating = business['rating'];
    final openNow = business['openNow'];
    final addr = [
      if (_shortAddress(business['address'] as String? ?? '') case final a when a.isNotEmpty) a,
      if (business['distanceKm'] case final num d) _kmText(d),
    ].join(' · ');
    final meta = [
      if (rating is num) tr.nearbyReviews(rating.toStringAsFixed(1), business['ratingCount'] is int ? business['ratingCount'] as int : 0),
      if (openNow is bool) openNow ? tr.nearbyOpenNow : tr.findClosedNow,
    ].join(' · ');
    // Already asked (from this phone or another): the request on the server says so.
    String key(String v) => v.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
    final requests = ref.watch(productRequestsProvider).value ?? const <ProductRequestView>[];
    final request = requests.where((r) => key(r.item) == key(item)).firstOrNull;
    final askedShop = request?.shops.where((s) => validPhone != null ? s.phone == validPhone : s.name == name).firstOrNull;
    final askedHere = useState(false);
    final asked = askedShop != null || askedHere.value;
    final firstName = ref.watch(userProfileProvider).value?.firstName;
    final foundTitle = found?['title'] is String ? found!['title'] as String : null;
    final foundLink = Uri.tryParse(found?['link'] is String ? found!['link'] as String : '');
    final seeIt = foundTitle != null && foundLink != null && foundLink.scheme == 'https' && foundLink.host.isNotEmpty ? foundLink : null;
    final foundImage = found?['imageUrl'] is String && (found!['imageUrl'] as String).startsWith('https://') ? found!['imageUrl'] as String : null;
    final foundPrice = found?['price'] is num && (found!['price'] as num) > 0 ? found!['price'] as num : null;
    // Once Ava has found the exact product, the question and the deal are about that product.
    final exact = seeIt == null ? null : foundTitle;
    final question = askShopMessage(item: item, area: area, firstName: firstName, found: exact, link: seeIt?.toString());

    void toast(String m) => ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(m)));

    Future<void> call() async {
      if (callPhone == null) return;
      try {
        if (await launchUrl(Uri(scheme: 'tel', path: callPhone))) return;
      } catch (_) {
        // Desktop browsers and some devices cannot place calls.
      }
      await Clipboard.setData(ClipboardData(text: callPhone));
      if (context.mounted) toast(tr.nearbyCallUnavailable(callPhone));
    }

    Future<void> directions() async {
      final url = Uri.tryParse(business['mapUrl'] as String? ?? '');
      if (url == null || url.scheme != 'https' || url.host != 'www.google.com' || !const {'/maps/dir/', '/maps/search/'}.contains(url.path)) return;
      if (!await launchUrl(url, mode: LaunchMode.externalApplication) && context.mounted) toast(tr.nearbyMapUnavailable);
    }

    // Cleer asks for the buyer: one WhatsApp question from Cleer's number, and the reply comes back to "Your requests".
    final placeId = business['id'];
    final canAskForMe = cleerAsks && validPhone != null && _mobile.hasMatch(validPhone) && placeId is String;
    final asking = useState(false);
    final cleerAsked = askedShop?.cleerAsking == true || asking.value;
    Future<void> askForMe() async {
      if (cleerAsked || placeId is! String) return;
      asking.value = true;
      final refused = await askShopForMe(ref, item: exact ?? item, area: area.isEmpty ? null : area, placeId: placeId, mapUrl: business['mapUrl'] as String?);
      if (!context.mounted) return;
      if (refused != null) asking.value = false;
      toast(refused ?? tr.findCleerAskingToast(name));
    }

    /// The buyer's own normal question, from their own WhatsApp: no link and no sign-up pitch. The ask is recorded so
    /// the buyer is reminded if the shop is slow.
    Future<void> ask() async {
      await openWhatsAppTo(context, validPhone, question);
      askedHere.value = true;
      await recordShopAsk(ref, item: item, area: area.isEmpty ? null : area, shop: business);
    }

    Future<void> copyQuestion() async {
      await Clipboard.setData(ClipboardData(text: question));
      if (context.mounted) toast(tr.findQuestionCopied);
    }

    void setUpPayment() => openSetUpPayment(context, ref,
        setUpPaymentLocation(item: exact ?? item, phone: validPhone!, requestId: request?.id, shopKey: askedShop?.key));

    Future<void> open(Uri url) async {
      try {
        if (await launchUrl(url, mode: LaunchMode.externalApplication)) return;
      } catch (_) {
        // Falls through to the note.
      }
      if (context.mounted) toast(tr.findCouldNotOpen);
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: _Card(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(width: 40, height: 40, decoration: const BoxDecoration(color: AppColors.grayComponent, shape: BoxShape.circle), child: const Center(child: PhosphorIcon(PhosphorIconsFill.mapPin, size: 19, color: AppColors.grey700))),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(name, style: _t(14, w: FontWeight.w600)),
                  if (addr.isNotEmpty) ...[const SizedBox(height: 2), Text(addr, style: _t(12, c: _grey))],
                  if (meta.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Row(children: [
                      const PhosphorIcon(PhosphorIconsFill.star, size: 12, color: AppColors.amberBright),
                      const SizedBox(width: 4),
                      Expanded(child: Text(meta, style: _t(12, c: _body))),
                    ]),
                  ],
                ]),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(color: AppColors.amberTint, borderRadius: BorderRadius.circular(20)),
                child: Text(tr.nearbyNotProtected, style: _t(11, w: FontWeight.w600, c: AppColors.amberText)),
              ),
            ]),
          ),
          if (seeIt != null)
            Container(
              key: const ValueKey('shop-found'),
              margin: const EdgeInsets.fromLTRB(14, 0, 14, 12),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: AppColors.brandTint, borderRadius: BorderRadius.circular(12)),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (foundImage != null) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.network(foundImage, width: 56, height: 56, fit: BoxFit.cover,
                        webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
                        errorBuilder: (_, _, _) => const SizedBox.shrink()),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(tr.avaFoundThis(_sourceText(found?['source'])), style: _t(11, w: FontWeight.w600, c: AppColors.brandDeep)),
                    const SizedBox(height: 2),
                    Text(foundTitle!, maxLines: 2, overflow: TextOverflow.ellipsis, style: _t(13, w: FontWeight.w600, h: 1.3)),
                    if (foundPrice != null) ...[
                      const SizedBox(height: 2),
                      Text(naira(foundPrice), style: _t(14, w: FontWeight.w700)),
                      Text(tr.priceOnTheirSiteConfirmWith, style: _t(11, c: _grey)),
                    ] else
                      Text(tr.noPriceShownAskTheShop, style: _t(11, c: _grey)),
                  ]),
                ),
                const SizedBox(width: 8),
                TextButton(
                  key: const ValueKey('shop-found-see'),
                  onPressed: () => open(seeIt),
                  style: TextButton.styleFrom(foregroundColor: AppColors.brandDeep, padding: const EdgeInsets.symmetric(horizontal: 10), minimumSize: const Size(0, 36)),
                  child: Text(tr.seeIt, style: _t(13, w: FontWeight.w700, c: AppColors.brandDeep)),
                ),
              ]),
            )
          else if (checking)
            Padding(
              key: const ValueKey('shop-checking'),
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
              child: Row(children: [
                const SizedBox(width: 11, height: 11, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.brandDeep)),
                const SizedBox(width: 8),
                Text(tr.avaIsCheckingThisShop, style: _t(12, c: _grey)),
              ]),
            ),
          Container(height: 1, color: _hair),
          Row(children: [
            if (callPhone != null) ...[
              Expanded(flex: 8, child: _CardAction(icon: PhosphorIconsBold.phone, label: tr.findCall, fg: _blue, onTap: call)),
              Container(width: 1, height: 42, color: _hair),
            ],
            Expanded(flex: 10, child: _CardAction(icon: PhosphorIconsBold.navigationArrow, label: tr.nearbyDirections, fg: _blue, onTap: directions)),
            Expanded(
              flex: 14,
              child: validPhone == null
                  ? _CardAction(icon: PhosphorIconsBold.copy, label: tr.findCopyQuestion, fg: _navy, bg: _mint, onTap: copyQuestion)
                  : asked
                      ? _CardAction(icon: PhosphorIconsBold.check, label: tr.findAskedAgain, fg: AppColors.success, bg: AppColors.successLight, onTap: ask)
                      : _CardAction(icon: PhosphorIconsFill.whatsappLogo, label: tr.findAskOnWhatsApp, fg: _navy, bg: _mint, onTap: ask),
            ),
          ]),
          if (canAskForMe) ...[
            Container(height: 1, color: _hair),
            cleerAsked
                ? _CardAction(key: const ValueKey('shop-cleer-asked'), icon: PhosphorIconsBold.check, label: tr.findCleerAsked, fg: AppColors.success, bg: AppColors.successLight, onTap: () {})
                : _CardAction(key: const ValueKey('shop-ask-for-me'), icon: PhosphorIconsBold.chatCircleText, label: tr.findAskForMe, fg: _navy, bg: _mint, onTap: askForMe),
          ],
          if (validPhone != null && _mobile.hasMatch(validPhone)) ...[
            Container(height: 1, color: _hair),
            // WhatsApp shows a shop's catalogue only inside WhatsApp, so this opens it there.
            _CardAction(
              key: const ValueKey('shop-catalogue'),
              icon: PhosphorIconsBold.storefront,
              label: 'See WhatsApp catalogue',
              fg: _blue,
              onTap: () => open(Uri.https('wa.me', '/c/${validPhone.substring(1)}')),
            ),
          ],
          if (validPhone != null) ...[
            Container(height: 1, color: _hair),
            // Quieter until the buyer has asked: a deal link is for a shop that has already said yes.
            _CardAction(
              icon: PhosphorIconsBold.lockSimple,
              label: tr.nearbyPayViaCleer,
              fg: asked ? AppColors.green1000 : _blue,
              bg: asked ? _mint : Colors.white,
              onTap: setUpPayment,
            ),
          ],
        ]),
      ),
    );
  }
}
