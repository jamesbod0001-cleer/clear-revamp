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

  /// What the buyer said about the item, by detail key (model, size, colour, condition, budget, …).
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

/// Everything Ava needs from outside, so the conversation can be tested without a mic, a server or a speaker.
class AvaDeps {
  const AvaDeps({required this.mic, required this.turn, required this.preview, required this.speak, required this.stopSpeaking, required this.hasArea, required this.errorText, this.place = placeNamed});
  final VoiceMic mic;

  /// One turn on the server: what the buyer just said ([audio]) or typed ([text]), plus the conversation so far.
  /// Returns `{text, unsure, product, city, details, reply, chips, said, asked}`: [reply] is Ava's one follow-up, or null
  /// when she has what she needs.
  final Future<Map<dynamic, dynamic>> Function({String? audio, String? text, required Map<String, dynamic> state}) turn;

  /// The words so far, while the buyer is still speaking. Empty when unavailable.
  final Future<String> Function(String audio) preview;

  /// Says a line out loud and finishes when it has been said (at once when Ava's voice is off). [audio] is the line
  /// already spoken by the server (base64 MP3), when it sent one.
  final Future<void> Function(String text, [String? audio]) speak;
  final Future<void> Function() stopSpeaking;

  /// True when Find a product already knows where to look.
  final Future<bool> Function() hasArea;
  final String Function(Object error) errorText;
  final NgPlace? Function(String name) place;
}

enum AvaStage { starting, listening, thinking, asking, done, failed }

/// The words Ava shows and says on her own. Her follow-up questions come from the server, in the buyer's own way of speaking.
class AvaLines {
  static const hello = 'Hi, I’m Ava. What are you looking for?';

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

/// Ava's side of a spoken search: listen, show the words as they come, and either search straight away or ask one
/// natural follow-up first. Every turn is one server call that hears the words and decides; the app keeps no script.
class AvaSession extends ChangeNotifier {
  AvaSession(this.deps, {this.greet = false, this.previewEvery = const Duration(milliseconds: 1500)});
  final AvaDeps deps;

  /// First use: Ava says who she is before listening.
  final bool greet;
  final Duration previewEvery;

  static const maxPreviews = 6;

  /// A backstop only: the server decides how many follow-ups Ava asks (one at most today).
  static const maxQuestions = 3;

  AvaStage stage = AvaStage.starting;

  /// The buyer's words: live while they speak, then what was heard.
  String words = '';

  /// Ava's current question, or null while she waits for the first request.
  String? question;
  List<String> chips = const [];

  /// Offered while Ava asks where to look, so the buyer can pick the area from the list instead.
  bool offerPickArea = false;
  String? note;
  AvaResult? result;

  int _run = 0;
  bool _closed = false;
  Timer? _previewTimer;
  int _previews = 0;
  bool _previewing = false;
  int _questions = 0;
  late final Future<bool> _areaKnown = _knowsArea();

  /// The conversation so far, as the server last returned it.
  String _product = '';
  String? _city;
  Map<String, String> _details = const {};
  List<String> _said = const [];
  List<String> _asked = const [];

  bool get listening => stage == AvaStage.listening;
  String get expecting => question == null ? 'product' : (offerPickArea ? 'place' : 'answer');

  void _set(AvaStage s) {
    if (_closed) return;
    stage = s;
    notifyListeners();
  }

  Future<bool> _knowsArea() async {
    try {
      return await deps.hasArea();
    } catch (_) {
      return false;
    }
  }

  Future<void> start() {
    // Checked alongside the first words, not after them, so it never adds to the wait.
    unawaited(_areaKnown);
    return greet ? _ask(AvaLines.hello) : _listen();
  }

  Future<void> _ask(String q, {List<String> chips = const [], String? audio}) async {
    final run = ++_run;
    _stopPreviews();
    if (deps.mic.isRecording) await deps.mic.stop();
    question = q;
    this.chips = chips;
    words = '';
    _set(AvaStage.asking);
    // Ava finishes speaking before the mic opens, so she never records her own voice.
    try {
      await deps.speak(q, audio);
    } catch (_) {/* The question is on screen either way. */}
    if (_closed || run != _run) return;
    await _listen(run: run);
  }

  Future<void> _listen({int? run}) async {
    final mine = run ?? ++_run;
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
    _set(AvaStage.thinking);
    final audio = await deps.mic.stop();
    if (_closed || run != _run) return;
    if (audio == null) return _silence();
    await _turn(run, audio: audio);
  }

  /// Nothing was said. After a follow-up Ava searches with what she has instead of stopping.
  void _silence() {
    if (_product.isNotEmpty) return _done();
    note = AvaLines.heardNothing;
    _set(AvaStage.failed);
  }

  /// An answer typed, or picked from the chips, in place of speaking.
  Future<void> answer(String text) async {
    final t = text.trim();
    if (t.isEmpty || _closed || stage == AvaStage.thinking || stage == AvaStage.done) return;
    final run = ++_run;
    _stopPreviews();
    unawaited(deps.stopSpeaking());
    if (deps.mic.isRecording) await deps.mic.stop();
    if (_closed || run != _run) return;
    words = t;
    _set(AvaStage.thinking);
    await _turn(run, text: t);
  }

  Future<void> _turn(int run, {String? audio, String? text}) async {
    final areaKnown = await _areaKnown;
    if (_closed || run != _run) return;
    Map<dynamic, dynamic> r;
    try {
      r = await deps.turn(audio: audio, text: text, state: {
        'product': _product,
        'city': _city,
        'details': _details,
        'said': _said,
        'asked': _asked,
        'areaKnown': areaKnown,
      });
    } catch (e) {
      if (_closed || run != _run) return;
      // A typed request doesn't need the server to be understood: search for the words as they are.
      if (text != null && _product.isEmpty) {
        _product = text;
        return _done();
      }
      if (_product.isNotEmpty) return _done();
      note = deps.errorText(e);
      return _set(AvaStage.failed);
    }
    if (_closed || run != _run) return;
    final heard = '${r['text'] ?? ''}'.trim();
    if (heard.isEmpty) return _silence();
    words = heard;
    final product = '${r['product'] ?? ''}'.trim();
    if (product.isEmpty && _product.isEmpty) {
      note = AvaLines.notClear;
      return _set(AvaStage.failed);
    }
    if (product.isNotEmpty) _product = product;
    final city = (r['city'] as String?)?.trim();
    if (city != null && city.isNotEmpty) _city = city;
    if (r['details'] is Map) _details = {for (final d in (r['details'] as Map).entries) if (d.value is String && '${d.value}'.trim().isNotEmpty) '${d.key}': '${d.value}'.trim()};
    if (r['said'] is List) _said = [for (final s in r['said'] as List) '$s'];
    if (r['asked'] is List) _asked = [for (final s in r['asked'] as List) '$s'];
    final reply = (r['reply'] as String?)?.trim() ?? '';
    if (reply.isNotEmpty && _questions < maxQuestions) {
      _questions++;
      offerPickArea = !areaKnown && _city == null;
      final voice = r['voice'];
      return _ask(reply, chips: [for (final c in r['chips'] as List? ?? const []) '$c'], audio: voice is String && voice.isNotEmpty ? voice : null);
    }
    // Speech the server wasn't sure of, that Ava never said back to the buyer, goes in the search box to check.
    _done(unsure: r['unsure'] == true && _questions == 0);
  }

  /// Ava has what she needs: hand it to Find a product.
  void _done({bool unsure = false}) {
    final city = _city;
    final place = city == null ? null : deps.place(city);
    // Speech-to-text mishears place names ("Lekki" came back as "lucky"), so an unlisted one is shown to check.
    if (city != null && place == null) return _finishWith(typedArea: city, needsEdit: true, note: AvaLines.checkPlace(city));
    if (unsure) return _finishWith(place: place, needsEdit: true, note: AvaLines.checkHeard);
    if (place != null) return _finishWith(place: place);
    unawaited(_areaKnown.then((known) {
      if (!_closed) _finishWith(pickArea: !known);
    }));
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

  void _finishWith({NgPlace? place, String? typedArea, bool needsEdit = false, bool pickArea = false, String? note}) {
    if (stage == AvaStage.done) return;
    _stopPreviews();
    result = AvaResult(product: _product, details: Map.unmodifiable(_details), place: place, typedArea: typedArea, needsEdit: needsEdit, pickArea: pickArea, note: note);
    _set(AvaStage.done);
  }

  /// Try again after a failure (no mic, nothing heard).
  Future<void> retry() => _listen();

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
