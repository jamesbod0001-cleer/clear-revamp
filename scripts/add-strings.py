#!/usr/bin/env python3
"""Adds or updates English strings in the customer app's app_en.arb.

    python3 scripts/add-strings.py strings.json

strings.json is {"key": "Text with {name} placeholders"}. Placeholders are typed String unless the
name is count/n/minutes/hours/days (int). Run `flutter gen-l10n` in apps/cleer_user afterwards.
"""
import json, re, sys, collections

ARB = 'apps/cleer_user/lib/ui/core/localization/arb/app_en.arb'
INTS = {'count', 'n', 'minutes', 'hours', 'days'}

def main():
    new = json.load(open(sys.argv[1]), object_pairs_hook=collections.OrderedDict)
    arb = json.load(open(ARB), object_pairs_hook=collections.OrderedDict)
    added = changed = 0
    for key, text in new.items():
        if not re.fullmatch(r'[a-z][A-Za-z0-9]*', key):
            sys.exit(f'bad key: {key}')
        if key in arb:
            changed += arb[key] != text
        else:
            added += 1
        arb[key] = text
        names = list(dict.fromkeys(re.findall(r'\{([a-zA-Z][A-Za-z0-9]*)[,}]', text)))
        meta = '@' + key
        if names:
            arb[meta] = {'placeholders': {n: {'type': 'int' if n in INTS else 'String'} for n in names}}
        elif meta in arb:
            del arb[meta]
    json.dump(arb, open(ARB, 'w'), ensure_ascii=False, indent=2)
    open(ARB, 'a').write('\n')
    print(f'{added} added, {changed} changed')

main()
