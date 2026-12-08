import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/domain/providers/v6/v6_providers.dart';
import 'package:cleer_core/data/countries.dart';
import 'package:cleer_core/data/nigerian_banks.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';

/// v6 · F4/F5 searchable pickers (design: country field + list; bank field + list; popular chips).
const _ink = AppColors.grey1000, _muted = AppColors.grey600, _navy = AppColors.secondary, _line = AppColors.outline, _div = AppColors.surfaceSoft;

class PickerField extends StatelessWidget {
  const PickerField({super.key, required this.leading, required this.title, this.subtitle, required this.onTap});
  final Widget leading;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          height: 52,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10), border: Border.all(color: _navy, width: 1.5)),
          child: Row(children: [
            leading,
            const SizedBox(width: 10),
            Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: _ink)),
              if (subtitle != null) Text(subtitle!, style: const TextStyle(fontSize: 11, color: _muted)),
            ])),
            PhosphorIcon(PhosphorIconsBold.caretDown, size: 16, color: AppColors.brandDeep),
          ]),
        ),
      );
}

class PopularChips<T> extends StatelessWidget {
  const PopularChips({super.key, required this.items, required this.label, required this.selected, required this.onPick});
  final List<T> items;
  final String Function(T) label;
  final bool Function(T) selected;
  final ValueChanged<T> onPick;

  @override
  Widget build(BuildContext context) => Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text(tr.popular, style: TextStyle(fontSize: 11, color: AppColors.grey500)),
        for (final i in items)
          ChoiceChip(
            label: Text(label(i)), selected: selected(i), onSelected: (_) => onPick(i), showCheckmark: false,
            labelStyle: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: selected(i) ? Colors.white : _ink),
            selectedColor: _navy, backgroundColor: Colors.white, side: BorderSide(color: selected(i) ? _navy : _line),
            shape: const StadiumBorder(), visualDensity: VisualDensity.compact,
          ),
      ]);
}

Future<T?> _searchSheet<T>(BuildContext context, {required String hint, required List<T> Function(String q) search, required Widget Function(T) row, required int total}) {
  return showModalBottomSheet<T>(
    context: context, isScrollControlled: true, useSafeArea: true, backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (_) => _SearchSheet<T>(hint: hint, search: search, row: row),
  );
}

class _SearchSheet<T> extends HookWidget {
  const _SearchSheet({required this.hint, required this.search, required this.row});
  final String hint;
  final List<T> Function(String) search;
  final Widget Function(T) row;

  @override
  Widget build(BuildContext context) {
    final q = useTextEditingController();
    useListenable(q);
    final hits = search(q.text);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .75,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Row(children: [
              PhosphorIcon(PhosphorIconsRegular.magnifyingGlass, color: AppColors.grey400),
              const SizedBox(width: 8),
              Expanded(child: TextField(controller: q, autofocus: true, decoration: InputDecoration(hintText: hint, border: InputBorder.none))),
              Text('${hits.length} found', style: const TextStyle(fontSize: 11, color: AppColors.grey400)),
            ]),
          ),
          const Divider(height: 1, color: _div),
          Expanded(
            child: hits.isEmpty
                ? Center(child: Padding(padding: EdgeInsets.all(24), child: Text(tr.nothingMatchesThat, style: TextStyle(color: _muted))))
                : ListView.separated(itemCount: hits.length, separatorBuilder: (_, __) => const Divider(height: 1, color: _div), itemBuilder: (_, i) => InkWell(onTap: () => Navigator.pop(context, hits[i]), child: row(hits[i]))),
          ),
        ]),
      ),
    );
  }
}

Future<Country?> showCountryPicker(BuildContext context, {bool includeNigeria = false}) => _searchSheet<Country>(
      context, hint: tr.searchCountryOrCodeEG, search: (q) {
        const nigeria = Country('NG', 'Nigeria', '+234', 'Lagos', 1);
        final query = q.trim().toLowerCase();
        return [
          if (includeNigeria && (query.isEmpty || 'nigeria'.contains(query) || query == 'ng' || '+234'.startsWith(query) || '234'.startsWith(query))) nigeria,
          ...searchCountries(q),
        ];
      }, total: countries.length + (includeNigeria ? 1 : 0),
      row: (c) => Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12), child: Row(children: [
        Text(c.flag, style: const TextStyle(fontSize: 20)), const SizedBox(width: 10),
        Expanded(child: Text(c.name, style: const TextStyle(fontSize: 14, color: _ink))),
        Text(c.dial, style: const TextStyle(fontSize: 13, color: _muted)),
      ])),
    );

Future<NgBank?> showBankPicker(BuildContext context, WidgetRef ref) async {
  final all = await ref.read(banksProvider.future);
  if (!context.mounted) return null;
  return _searchSheet<NgBank>(
    context, hint: tr.searchBankEGWemaOr, search: (q) => searchBanks(all, q), total: all.length,
    row: (b) => Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12), child: Row(children: [
      Expanded(child: Text(b.name, style: const TextStyle(fontSize: 14, color: _ink))),
      const SizedBox(width: 8),
      Text(b.type, style: const TextStyle(fontSize: 11, color: _muted)),
    ])),
  );
}

/// Country field + popular chips (abroad sign-up).
class CountryField extends StatelessWidget {
  const CountryField({super.key, required this.iso, required this.onChanged});
  final String iso;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = countryByIso(iso);
    final popular = popularCountryIsos.map(countryByIso).toList();
    String short(Country x) => const {'GB': 'UK', 'US': 'USA', 'AE': 'UAE'}[x.iso] ?? x.name;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PickerField(
        leading: Text(c.flag, style: const TextStyle(fontSize: 22)), title: c.name, subtitle: c.dial,
        onTap: () async { final p = await showCountryPicker(context); if (p != null) onChanged(p.iso); },
      ),
      const SizedBox(height: 8),
      PopularChips<Country>(items: popular, label: (x) => '${x.flag} ${short(x)}', selected: (x) => x.iso == iso, onPick: (x) => onChanged(x.iso)),
    ]);
  }
}

/// Bank field + popular chips (bank check, payout bank).
class BankField extends ConsumerWidget {
  const BankField({super.key, required this.bank, required this.onChanged});
  final NgBank? bank;
  final ValueChanged<NgBank> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(banksProvider).value ?? fallbackNigerianBanks;
    final popular = [for (final s in popularBankShorts) ...all.where((b) => b.short == s).take(1)];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PickerField(
        leading: PhosphorIcon(PhosphorIconsDuotone.bank, color: _navy, size: 22),
        title: bank?.name ?? tr.chooseYourBank, subtitle: bank?.type ?? tr.nigerianBanks('${all.length}'),
        onTap: () async { final b = await showBankPicker(context, ref); if (b != null) onChanged(b); },
      ),
      const SizedBox(height: 8),
      PopularChips<NgBank>(items: popular, label: (b) => b.short, selected: (b) => b.name == bank?.name, onPick: onChanged),
    ]);
  }
}
