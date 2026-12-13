# Design System Audit — 13 December 2026

Scope: `apps/cleer_user/lib`, `apps/cleer_admin/lib`, `packages/cleer_ui/lib`. Generated, l10n and token files excluded (426 files).
Method: static search (grep and file reads). Screens were not rendered and the Flutter tests were not run.
Score: 48/100 (a judgement, not a formula).

## Summary

| Item | Result |
|------|--------|
| Components reviewed | 43 shared files in `cleer_ui`, plus the 14-component admin kit (`apps/cleer_admin/lib/ui/widgets/kit.dart`) |
| Issues found | 14 |
| Strongest area | Colour: tokens are widely used |
| Weakest areas | Spacing, type scale, component states, documentation |

## Naming consistency

| Issue | Where | Recommendation |
|-------|-------|----------------|
| Hex-named colour tokens such as `cFFE9EBEF` (24 of them) | `packages/cleer_ui/lib/themes/tokens/app_colors.dart`; used by the overview chart | Name by role: `chartGrid`, `chartSeries1` |
| Mixed spelling: `grey1000` and `grayComponent` | `AppColors` | Use one spelling (grey) |
| `secondary` holds navy, used as ink only (158 uses) | `AppColors` | Rename to `ink` or `navy` to match the theme rule |
| `brand` (royal blue) and `primary` (mint) named by colour, not role | Button and theme tokens | Name by role (for example `actionFill`), and document it |
| `on_navy.dart` and `on_mint.dart` both exist | `packages/cleer_ui/lib/widgets/` | Keep one. The theme note says the mint name is historic |

## Token coverage

| Category | Defined | Hardcoded values found |
|----------|---------|------------------------|
| Colours | 150 `AppColors` tokens, 2,264 uses (about 89% adoption) | 274 raw `Colors.white`, `transparent`, `red`, `black`; 5 `Color(0x…)` literals (4 in `overview_page.dart`) |
| Typography | Type scale in `type_scales.dart`; `t(size, weight, colour)` helper | About 600 `fontSize:` literals. The `t()` helper accepts raw sizes, so the scale is not enforced. Sizes in use include 11, 11.5, 12, 12.5, 13, 13.5, 14, 15 and 16 |
| Font families | `RethinkSans` token | 1 hardcoded `'Roboto'` (`apps/cleer_user/lib/ui/storefront/widgets/nearby_storefronts_screen.dart:681`); 3 `'JetBrains Mono'`; 5 `'monospace'` |
| Spacing | Dimension tokens (`_AppSize`, s0 to s56 and above); about 180 token references | About 1,490 numeric `EdgeInsets` and `SizedBox` literals (413 and 1,075). Token adoption is roughly 11% |
| Radius | No radius scale checked | 602 numeric `BorderRadius.circular` values |

## Component completeness

| Component | States | Variants | Docs | Score |
|-----------|--------|----------|------|-------|
| PrimaryButton (`widgets/buttons/primary_button.dart`) | No loading state; disabled and error present | Partial | 2 doc lines | 5/10 |
| CustomTextFormField | Error present; disabled only partly | Yes | 1 doc line | 6/10 |
| CustomSwitch | No disabled state | No | None | 3/10 |
| AppEmptyState / AppErrorState | Error only | No | None | 4/10 |
| Admin kit (14 components) | Each has its own states | Yes | 14 doc lines, no per-component guidance | 5/10 |

Across the shared components there are no `Semantics` wrappers. No admin test imports the kit. The screenshot harness in `apps/cleer_admin/tool/` is the only visual check.

## Priority actions

1. **Enforce the type scale.** Change `t()` to accept only scale tokens, then map the half-point sizes (11.5, 12.5, 13.5) to the nearest step. This is the largest source of drift.
2. **Add a loading state to `PrimaryButton`, and `Semantics` to it and to the admin kit.** Submit buttons without a spinner invite double taps, which matters on money flows.
3. **Bring the admin overview onto the kit.** `overview_page.dart` does not import `kit.dart`, which breaks the admin design standard. Move its four `Color(0x…)` series colours into a chart palette token at the same time.

Lower priority: rename the hex and grey/gray tokens; replace raw `Colors.white` with a token; add a lint for raw `fontSize` and `EdgeInsets` numbers; add golden tests for the kit.
