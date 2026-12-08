import 'package:cleer/domain/policies/find_request.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/common/flow_page.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/storefront/find/find_widgets.dart';
import 'package:cleer/ui/storefront/widgets/ng_places.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';

/// The radius chips Find-Edit offers: the two smallest of Find's radii, as the design shows.
List<int> findEditRadii(List<int> all) => all.take(2).toList();

/// Find-Edit and Find-Edit-Service: one form to change what the buyer wants. A product has item, type, where
/// (within 5 km, within 10 km, anywhere in the city) and budget; a job has the job, parts and labour or labour
/// only, where, when (today or tomorrow, this week, a date) and budget. "Show results" returns the new request.
class FindEditScreen extends HookWidget {
  const FindEditScreen({super.key, required this.initial, required this.radii});

  final FindRequest initial;

  /// Find's radius chips (nearbyRadiiKm).
  final List<int> radii;

  static Future<FindRequest?> open(BuildContext context, FindRequest initial, List<int> radii) =>
      Navigator.of(context).push<FindRequest>(MaterialPageRoute(builder: (_) => FindEditScreen(initial: initial, radii: radii)));

  @override
  Widget build(BuildContext context) {
    final service = initial.isService;
    final item = useTextEditingController(text: initial.item);
    final type = useTextEditingController(text: initial.type);
    final where = useTextEditingController(text: initial.where);
    final budget = useTextEditingController(text: initial.budget?.toString() ?? '');
    useListenable(item);
    useListenable(where);
    final radius = useState<int?>(initial.radiusKm);
    final wholeArea = useState(initial.wholeArea);
    final includes = useState(initial.includes);
    final when = useState(initial.when);
    final date = useState<DateTime?>(initial.date);
    final city = parentCity(where.text) ?? (placeNamed(where.text)?.name ?? '');
    final chips = {...findEditRadii(radii), ?radius.value}.toList()..sort();

    Future<void> pickDate() async {
      final today = DateUtils.dateOnly(DateTime.now());
      final picked = await showDatePicker(context: context, firstDate: today, lastDate: today.add(const Duration(days: 90)), initialDate: date.value ?? today);
      if (picked == null) return;
      date.value = picked;
      when.value = JobWhen.date;
    }

    void show() {
      final b = int.tryParse(budget.text);
      Navigator.of(context).pop(initial.copyWith(
        item: item.text.trim(),
        type: type.text.trim(),
        where: where.text.trim(),
        radiusKm: () => wholeArea.value ? null : radius.value,
        wholeArea: wholeArea.value,
        budget: () => b != null && b > 0 ? b : null,
        includes: includes.value,
        when: when.value,
        date: () => when.value == JobWhen.date ? date.value : null,
      ));
    }

    return FlowPage(
      title: service ? tr.buy2FindEditServiceTitle : tr.buy2FindEditTitle,
      primaryKey: const Key('find-edit-show'),
      primaryLabel: tr.buy2ShowResults,
      onPrimary: item.text.trim().length < 2 ? null : show,
      children: [
        FlowHeading(service ? tr.buy2FindEditServiceHeading : tr.buy2FindEditHeading, sub: tr.buy2FindEditSub),
        FlowLabel(service ? tr.buy2LineJob : tr.buy2LineItem),
        TextField(key: const Key('find-edit-item'), controller: item, maxLength: 100, decoration: const InputDecoration(counterText: '')),
        const Gap(12),
        if (service) ...[
          KitChips(children: [
            for (final i in JobIncludes.values)
              KitChip(key: Key('find-edit-includes-${i.name}'), label: findIncludesText(i), selected: includes.value == i, onTap: () => includes.value = i),
          ]),
          const Gap(12),
        ] else ...[
          FlowLabel(tr.buy2LineType),
          TextField(key: const Key('find-edit-type'), controller: type, maxLength: 60, decoration: InputDecoration(counterText: '', hintText: tr.buy2TypeHint)),
          const Gap(12),
        ],
        FlowLabel(tr.buy2LineWhere),
        TextField(key: const Key('find-edit-where'), controller: where, maxLength: 60, textCapitalization: TextCapitalization.words, decoration: InputDecoration(counterText: '', hintText: tr.buy2WhereHint)),
        const Gap(8),
        if (service)
          KitChips(children: [
            KitChip(key: const Key('find-edit-when-soon'), label: tr.buy2WhenSoon, selected: when.value == JobWhen.soon, onTap: () => when.value = JobWhen.soon),
            KitChip(key: const Key('find-edit-when-week'), label: tr.buy2WhenThisWeek, selected: when.value == JobWhen.thisWeek, onTap: () => when.value = JobWhen.thisWeek),
            KitChip(
              key: const Key('find-edit-when-date'),
              label: when.value == JobWhen.date && date.value != null ? findWhenText(FindRequest(when: JobWhen.date, date: date.value)) : tr.buy2WhenPickDate,
              selected: when.value == JobWhen.date,
              onTap: pickDate,
            ),
          ])
        else
          KitChips(children: [
            for (final km in chips)
              KitChip(
                key: Key('find-edit-km-$km'),
                label: tr.buy2FindWithinKm(km),
                selected: !wholeArea.value && radius.value == km,
                onTap: () {
                  radius.value = km;
                  wholeArea.value = false;
                },
              ),
            if (city.isNotEmpty)
              KitChip(key: const Key('find-edit-anywhere'), label: tr.buy2FindAnywhereIn(city), selected: wholeArea.value, onTap: () => wholeArea.value = true),
          ]),
        const Gap(12),
        FlowLabel(tr.buy2BudgetLabel),
        TextField(
          key: const Key('find-edit-budget'),
          controller: budget,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(9)],
          decoration: InputDecoration(prefixText: '₦ ', hintText: tr.buy2BudgetHint),
        ),
      ],
    );
  }
}
