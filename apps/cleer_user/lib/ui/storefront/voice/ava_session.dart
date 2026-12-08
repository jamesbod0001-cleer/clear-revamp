import 'dart:async';

import 'package:cleer/ui/common/voice_capture.dart';
import 'package:cleer/ui/storefront/widgets/ng_places.dart';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';

/// What Ava hands back to Find a product when the conversation ends.
class AvaResult {
  const AvaResult({required this.product, this.details = const {}, this.place, this.typedArea, this.needsEdit = false, this.pickArea = false, this.note});

  /// What the buyer wants, in their words.
  final String product;

  /// Answers to Ava's questions, by detail key (size, colour, budget, …), in the order asked.
  final Map<String, String> details;

  /// A known place the buyer named.
  final NgPlace? place;

  /// A place the buyer named that is not in the list: shown for them to check, never searched by itself.
  final String? typedArea;

  /// Ava was not sure: the words go in the search box for the buyer to correct, and nothing is searched.
  final bool needsEdit;

  /// No area is known and the buyer chose to pick it by hand.
  final bool pickArea;

  /// What to tell the buyer under the search box.
  final String? note;

  /// The words to search with: the product plus the details that name the item (not budget, quantity or timing).
  String get searchText {
    final extra = [for (final k in const ['model', 'size', 'colour', 'condition']) if (details[k] != null && details[k]!.toLowerCase() != 'either') details[k]!];
    final have = product.toLowerCase();
    final text = [product, ...extra.where((e) => !have.contains(e.toLowerCase()))].join(' ');
    return text.length > 100 ? text.substring(0, 100).trim() : text;
  }
}

/// One of Ava's questions about the product, worded by the server.
class AvaQuestion {
  const AvaQuestion(this.key, this.question, [this.chips = const []]);
  final String key;
  final String question;
  final List<String> chips;
}

/// Everything Ava needs from outside, so the conversation can be tested without a mic, a server or a speaker.
class AvaDeps {
  const AvaDeps({required this.mic, required this.hear, required this.preview, required this.questions, required this.speak, required this.stopSpeaking, required this.hasArea, required this.errorText, this.place = placeNamed});
  final VoiceMic mic;

  /// The finished recording as words: `{text, unsure, product, city}`. [expect] is null for a product request.
  final Future<Map<dynamic, dynamic>> Function(String audio, {String? expect}) hear;

  /// The words so far, while the buyer is still speaking. Empty when unavailable.
  final Future<String> Function(String audio) preview;
  final Future<List<AvaQuestion>> Function(String product, String said) questions;

  /// Says a line out loud and finishes when it has been said (at once when Ava's voice is off).
  final Future<void> Function(String text) speak;
  final Future<void> Function() stopSpeaking;

  /// True when Find a product already knows where to look.
  final Future<bool> Function() hasArea;
  final String Function(Object error) errorText;
  final NgPlace? Function(String name) place;
}

enum AvaStage { starting, listening, thinking, asking, done, failed }

/// The words Ava shows and says. Kept in one place so the name and wording can change together.
class AvaLines {
  static const hello = 'Hi, I’m Ava. What do you need?';
  static const whatNeed = 'What do you need?';
  static const where = 'Where should I look?';
  static String didYouSay(String what) => 'Did you say “$what”?';
  static String whereHeard(String heard) => 'I heard “$heard” for the area. Where should I look?';
  static String whereAgain(String heard) => 'I don’t know “$heard”. Say the area again, or pick it.';
  /// What Ava says when the results are in.
  static String found(String what, int onCleer, int nearby, String area) {
    final where = area.isEmpty ? '' : ' near $area';
    if (onCleer > 0) return 'I found $onCleer on Cleer for $what$where.';
    if (nearby > 0) return 'I couldn’t find $what on Cleer. Here ${nearby == 1 ? 'is 1 shop' : 'are $nearby shops'} nearby.';
    return 'I couldn’t find $what$where. You can post what you want and sellers will come to you.';
  }

  /// Nothing on Cleer, but the exact product is on a nearby shop's own site or page.
  static String foundAtShops(int shops, String shop, num? price) {
    final cost = price == null || price <= 0 ? '' : ' for ${NumberFormat('#,##0').format(price)} naira';
    return 'It’s not on Cleer yet, but I found it at ${shops == 1 ? '1 shop' : '$shops shops'} nearby. $shop has it$cost. Confirm the price with the shop.';
  }

  static const noMic = 'I couldn’t use the microphone. Allow it for Cleer and try again, or type it.';
  static const heardNothing = 'I didn’t hear anything. Tap the mic and try again, or type it.';
  static const notClear = 'I couldn’t make that out. Try again, or type it.';
  static const checkHeard = 'Check what Ava heard. Edit it if it’s wrong, then search.';
  static String checkPlace(String heard) => 'Ava heard the place as “$heard”. Tap the area to change it if that’s wrong, then search.';
}

const _yes = {'yes', 'yeah', 'yep', 'yup', 'correct', 'right', 'sure', 'ok', 'okay', 'na so', 'na im', 'na him', 'ehen', 'beeni', 'bẹẹni', 'eh', 'ee', 'eeh', 'i', 'ehe', 'ee e'};
const _no = {'no', 'nope', 'nah', 'wrong', 'no be', 'no be so', 'no be that', 'rara', 'rárá', 'a a', 'aa', 'mba', 'mbanu', 'not that'};
const _skip = {'skip', 'any', 'anything', 'anyone', 'no', 'none', 'nothing', 'either', 'i don t know', 'don t know', 'not sure', 'no idea', 'any one', 'anyhow', 'e no matter', 'no matter', 'doesn t matter', 'kosi', 'ko si', 'babu', 'ọ dịghị', 'next'};
String _plain(String v) => v.toLowerCase().replaceAll(RegExp(r"[^\p{L}\p{N}]+", unicode: true), ' ').trim();

/// True, false, or null when the answer is neither yes nor no (then it is taken as what they meant to say).
bool? avaYesNo(String said) {
  final t = _plain(said);
  if (_yes.contains(t) || t.startsWith('yes ') || t.startsWith('yeah ')) return true;
  if (_no.contains(t) || t.startsWith('no ')) return false;
  return null;
}

bool avaSkips(String said) => _skip.contains(_plain(said));

/// Ava's side of a spoken search: listen, show the words as they come, ask what is missing, hand back the result.
class AvaSession extends ChangeNotifier {
  AvaSession(this.deps, {this.greet = false, this.previewEvery = const Duration(milliseconds: 1500)});
  final AvaDeps deps;

  /// First use: Ava says who she is before listening.
  final bool greet;
  final Duration previewEvery;

  static const maxPreviews = 6;
  static const maxProductTries = 2;

  AvaStage stage = AvaStage.starting;

  /// The buyer's words: live while they speak, then what was heard.
  String words = '';

  /// Ava's current question, or null while she waits for the first request.
  String? question;
  List<String> chips = const [];

  /// Offered when the area could not be understood by voice.
  bool offerPickArea = false;
  String? note;
  AvaResult? result;

  String _expect = 'product';
  int _run = 0;
  bool _closed = false;
  Timer? _previewTimer;
  int _previews = 0;
  bool _previewing = false;

  String _product = '';
  String _said = '';
  final _details = <String, String>{};
  NgPlace? _place;
  String? _heardPlace;
  int _productTries = 0;
  int _placeTries = 0;
  List<AvaQuestion> _questions = const [];
  int _asked = 0;

  bool get listening => stage == AvaStage.listening;
  String get expecting => _expect;

  void _set(AvaStage s) {
    if (_closed) return;
    stage = s;
    notifyListeners();
  }

  Future<void> start() => greet ? _ask(AvaLines.hello, 'product') : _listen('product');

  Future<void> _ask(String q, String expect, {List<String> chips = const []}) async {
    final run = ++_run;
    _stopPreviews();
    if (deps.mic.isRecording) await deps.mic.stop();
    _expect = expect;
    question = q;
    this.chips = chips;
    words = '';
    _set(AvaStage.asking);
    // Ava finishes speaking before the mic opens, so she never records her own voice.
    try {
      await deps.speak(q);
    } catch (_) {/* The question is on screen either way. */}
    if (_closed || run != _run) return;
    await _listen(expect, run: run);
  }

  Future<void> _listen(String expect, {int? run}) async {
    final mine = run ?? ++_run;
    _expect = expect;
    words = '';
    note = null;
    final ok = await deps.mic.start(onLimit: () => unawaited(_finish(mine)));
    if (_closed || mine != _run) {
      // Something else took over while the mic was opening (a typed answer, or the panel closed): don't leave it on.
      if (ok && (_closed || stage != AvaStage.listening)) await deps.mic.stop();
      return;
    }
    if (!ok) {
      note = AvaLines.noMic;
      _set(AvaStage.failed);
      return;
    }
    _previews = 0;
    _previewTimer = Timer.periodic(previewEvery, (_) => unawaited(_preview(mine)));
    _set(AvaStage.listening);
  }

  Future<void> _preview(int run) async {
    if (_previewing || _previews >= maxPreviews || run != _run || stage != AvaStage.listening || !deps.mic.spoke) return;
    final audio = deps.mic.snapshot();
    if (audio == null) return;
    _previewing = true;
    _previews++;
    try {
      final text = (await deps.preview(audio)).trim();
      // A preview that comes back after the recording ended is dropped: the checked words are already on their way.
      if (!_closed && run == _run && stage == AvaStage.listening && text.isNotEmpty) {
        words = text;
        notifyListeners();
      }
    } catch (_) {/* No live words this time. */} finally {
      _previewing = false;
    }
  }

  void _stopPreviews() {
    _previewTimer?.cancel();
    _previewTimer = null;
  }

  /// The buyer tapped the orb: stop listening now.
  Future<void> stopListening() => stage == AvaStage.listening ? _finish(_run) : Future.value();

  Future<void> _finish(int run) async {
    if (_closed || run != _run || stage != AvaStage.listening) return;
    _stopPreviews();
    final expect = _expect;
    _set(AvaStage.thinking);
    final audio = await deps.mic.stop();
    if (_closed || run != _run) return;
    if (audio == null) return _silence(expect);
    try {
      final r = await deps.hear(audio, expect: expect == 'product' ? null : expect);
      if (_closed || run != _run) return;
      final text = '${r['text'] ?? ''}'.trim();
      if (text.isNotEmpty) words = text;
      await _answer(expect, text, r);
    } catch (e) {
      if (_closed || run != _run) return;
      note = deps.errorText(e);
      _set(AvaStage.failed);
    }
  }

  /// Nothing was said. On a follow-up Ava moves on instead of stopping the whole search.
  Future<void> _silence(String expect) async {
    switch (expect) {
      case 'detail':
        return _nextDetail();
      case 'place':
        return _noPlace();
      case 'confirm':
        return _finishWith(needsEdit: true, note: AvaLines.checkHeard);
      default:
        note = AvaLines.heardNothing;
        _set(AvaStage.failed);
    }
  }

  /// An answer typed, or picked from the chips, in place of speaking.
  Future<void> answer(String text) async {
    final t = text.trim();
    if (t.isEmpty || _closed || stage == AvaStage.thinking || stage == AvaStage.done) return;
    final expect = _expect;
    final run = ++_run;
    _stopPreviews();
    unawaited(deps.stopSpeaking());
    if (deps.mic.isRecording) await deps.mic.stop();
    if (_closed || run != _run) return;
    words = t;
    _set(AvaStage.thinking);
    await _answer(expect, t, expect == 'product' ? {'text': t, 'product': t, 'city': null, 'unsure': false} : {'text': t, 'city': null, 'unsure': false});
  }

  Future<void> _answer(String expect, String text, Map<dynamic, dynamic> r) async {
    switch (expect) {
      case 'product':
        final what = '${r['product'] ?? ''}'.trim(), where = (r['city'] as String?)?.trim() ?? '';
        if (what.isEmpty) {
          note = AvaLines.notClear;
          return _set(AvaStage.failed);
        }
        _product = what;
        _said = text;
        if (where.isNotEmpty) {
          _place = deps.place(where);
          // Speech-to-text mishears place names ("Lekki" came back as "lucky"), so an unlisted one is asked about.
          _heardPlace = _place == null ? where : null;
        }
        if (r['unsure'] == true) return _ask(AvaLines.didYouSay(what), 'confirm', chips: const ['Yes', 'No']);
        return _afterProduct();
      case 'confirm':
        final yes = avaYesNo(text);
        if (yes == true) return _afterProduct();
        if (yes == false) {
          if (++_productTries >= maxProductTries) return _finishWith(needsEdit: true, note: AvaLines.checkHeard);
          _product = '';
          _place = null;
          _heardPlace = null;
          return _ask(AvaLines.whatNeed, 'product');
        }
        // Neither yes nor no: they said it again, so that is the request.
        if (text.isEmpty) return _finishWith(needsEdit: true, note: AvaLines.checkHeard);
        _product = text;
        _said = text;
        return _afterProduct();
      case 'detail':
        if (_asked > 0 && _asked <= _questions.length && text.isNotEmpty && !avaSkips(text)) _details[_questions[_asked - 1].key] = text;
        return _nextDetail();
      case 'place':
        final where = ((r['city'] as String?) ?? text).trim();
        if (where.isEmpty) return _noPlace();
        final known = deps.place(where);
        if (known != null) {
          _place = known;
          _heardPlace = null;
          return _finishWith();
        }
        _heardPlace = where;
        return _noPlace();
    }
  }

  Future<void> _afterProduct() async {
    final run = _run;
    try {
      _questions = (await deps.questions(_product, _said)).take(3).toList();
    } catch (_) {
      _questions = const [];
    }
    if (_closed || run != _run) return;
    _asked = 0;
    await _nextDetail();
  }

  Future<void> _nextDetail() async {
    if (_asked < _questions.length) {
      final q = _questions[_asked++];
      return _ask(q.question, 'detail', chips: [...q.chips, 'Skip']);
    }
    if (_place != null) return _finishWith();
    if (_heardPlace != null) {
      _placeTries++;
      return _ask(AvaLines.whereHeard(_heardPlace!), 'place');
    }
    final run = _run;
    bool known;
    try {
      known = await deps.hasArea();
    } catch (_) {
      known = false;
    }
    if (_closed || run != _run) return;
    if (known) return _finishWith();
    _placeTries++;
    return _ask(AvaLines.where, 'place');
  }

  /// The area was not understood. One more try by voice, then the buyer picks it by hand.
  Future<void> _noPlace() async {
    if (_placeTries < 2) {
      _placeTries++;
      offerPickArea = true;
      return _ask(_heardPlace == null ? AvaLines.where : AvaLines.whereAgain(_heardPlace!), 'place');
    }
    if (_heardPlace != null) return _finishWith(typedArea: _heardPlace, needsEdit: true, note: AvaLines.checkPlace(_heardPlace!));
    return _finishWith(pickArea: true);
  }

  /// The buyer would rather choose the area from the list.
  Future<void> pickAreaByHand() async {
    if (_product.isEmpty) return;
    ++_run;
    _stopPreviews();
    unawaited(deps.stopSpeaking());
    if (deps.mic.isRecording) await deps.mic.stop();
    _finishWith(pickArea: true);
  }

  void _finishWith({String? typedArea, bool needsEdit = false, bool pickArea = false, String? note}) {
    _stopPreviews();
    result = AvaResult(product: _product, details: Map.unmodifiable(_details), place: _place, typedArea: typedArea, needsEdit: needsEdit, pickArea: pickArea, note: note);
    _set(AvaStage.done);
  }

  /// Try again after a failure (no mic, nothing heard).
  Future<void> retry() => _listen(_product.isEmpty ? 'product' : _expect);

  /// Closes the conversation: stops the mic and Ava's voice, and drops any reply still on its way.
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _run++;
    _stopPreviews();
    unawaited(deps.stopSpeaking());
    if (deps.mic.isRecording) await deps.mic.stop();
  }

  @override
  void dispose() {
    _closed = true;
    _stopPreviews();
    super.dispose();
  }
}

/// A spoken or typed budget as naira: "40k", "₦40,000", "1.5m", "40 thousand". Null when it isn't a number.
num? avaBudget(String? said) {
  if (said == null) return null;
  final m = RegExp(r'(\d[\d,]*(?:\.\d+)?)\s*(k|m|thousand|million)?', caseSensitive: false).firstMatch(said);
  if (m == null) return null;
  final n = num.tryParse(m.group(1)!.replaceAll(',', ''));
  if (n == null || n <= 0) return null;
  final unit = (m.group(2) ?? '').toLowerCase();
  return unit.startsWith('k') || unit == 'thousand' ? n * 1000 : unit.startsWith('m') ? n * 1000000 : n;
}

/// The item as a shop is asked for it: what was understood, plus the details not already in it.
String avaItemText(String item, Map<String, String> details) {
  if (item.isEmpty || details.isEmpty) return item;
  final have = item.toLowerCase();
  final extra = [
    for (final d in details.entries)
      if (d.value.toLowerCase() != 'either' && !have.contains(d.value.toLowerCase())) d.key == 'budget' ? 'budget ${d.value}' : d.key == 'quantity' ? 'quantity ${d.value}' : d.key == 'when' ? 'needed ${d.value.toLowerCase()}' : d.value,
  ];
  return extra.isEmpty ? item : '$item (${extra.join(', ')})';
}
