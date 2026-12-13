#!/usr/bin/env python3
"""Measures every design board against the code and rewrites the status table in docs/DESIGN-REBUILD-PLAN.md.

    python3 scripts/design-audit.py <folder holding the design's *.dc.html boards> [--write]

Without --write it only prints the totals. With --write it updates the plan's table and section counts and writes
docs/DESIGN-AUDIT.md, which lists for each board the wording the product does not have.

What it measures, per board:
  wording  the share of the board's sentences that exist in the product: app strings (the three app_en/ui_en .arb
           files), Dart source and the server's TypeScript. Sample data (names, amounts, dates, places) is set aside.
  home     the share of the board's sentences used from one folder of code, which shows a page was built for it.

What it cannot measure: layout, spacing, colour and behaviour. A board it calls "In code" has a page carrying its
wording; whether that page is laid out as drawn is checked when the page is rebuilt to the board.

A status is never lowered by this script: a board someone marked "In code" stays so, and its differences are listed.
"""
import collections, glob, html, json, os, re, subprocess, sys

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PLAN = os.path.join(REPO, 'docs/DESIGN-REBUILD-PLAN.md')
AUDIT = os.path.join(REPO, 'docs/DESIGN-AUDIT.md')
ARBS = ['apps/cleer_user/lib/ui/core/localization/arb/app_en.arb', 'apps/cleer_admin/lib/l10n/app_en.arb', 'packages/cleer_ui/lib/l10n/arb/ui_en.arb']
DART_ROOTS = ['apps/cleer_user/lib', 'apps/cleer_admin/lib', 'packages/cleer_core/lib', 'packages/cleer_ui/lib']

# In code: at least this share of the wording exists, and at least this share is used from one folder.
DONE_WORDING, DONE_HOME = 90, 0.5
# New: less than this share exists, or less than NEW_SPREAD of it with no folder using a quarter of the board.
NEW_WORDING, NEW_SPREAD, NEW_HOME = 40, 70, 0.25

# The design's sample people, places, things and dates. They are data, not wording.
SAMPLE = (r"\b(adaeze|okafor|tunde|adeyemi|kemi|bello|bisi|ade|musa|ibrahim|emeka|sani|ngozi|chidi|amaka|chinedu|funke|yusuf|halima|folasade|tobi|sunny"
          r"|ikeja|lagos|yaba|kano|abuja|lekki|surulere|ibadan|enugu|london|houston|toronto|iphone 1[23]|sofa set|ankara"
          r"|jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec|mon|tue|wed|thu|fri|sat|sun|monday|tuesday|wednesday|thursday|friday|saturday|sunday"
          r"|today|yesterday|tomorrow|access bank|zenith bank|gtbank|kuda|opay|tecno spark|tecno camon|gig logistics|dhl)\b")
NOISE = re.compile(r'\[[^\]]{2,40}\]|\b[\w.-]+\.(?:com|ng|app)(?:/[\w/.-]*)?|[₦$£€]?\d[\d,.:]*\s?(?:am|pm|%|k|m|km|h|min|mins|days?|hours?)?\b|#\w+|••••|\+\d[\d ]+|' + SAMPLE)


def norm(text):
    text = html.unescape(text)
    for a, b in (('’', "'"), ('‘', "'"), ('“', '"'), ('”', '"'), (' ', ' '), ('–', '-'), ('—', '-')):
        text = text.replace(a, b)
    return re.sub(r'\s+', ' ', text).strip().lower()


def words(text):
    return re.findall(r'[a-z]{2,}', text)


def read(path):
    with open(path, errors='ignore') as f:
        return f.read()


def dart_files(root):
    for f in glob.glob(os.path.join(REPO, root, '**/*.dart'), recursive=True):
        if not (f.endswith('.g.dart') or f.endswith('.freezed.dart') or '/generated/' in f):
            yield f


class Product:
    """Everything the product can say, and where each app string is used."""

    def __init__(self):
        self.strings = []  # (app, key, normalised text without its placeholders, text as written)
        for arb in ARBS:
            app = 'admin' if 'cleer_admin' in arb else 'ui' if 'cleer_ui' in arb else 'user'
            for key, value in json.load(open(os.path.join(REPO, arb))).items():
                if not key.startswith('@') and isinstance(value, str):
                    self.strings.append((app, key, norm(re.sub(r'\{[^{}]*\}', ' ', value)), value))
        self.exact = collections.defaultdict(list)
        for app, key, plain, _ in self.strings:
            self.exact[plain].append((app, key))
        # Strings with values in them: the literal text as written, with gaps where the values go.
        self.patterns, pieces_seen = [], set()
        for app, key, _, value in self.strings:
            if '{' not in value:
                continue
            if re.search(r'\b(plural|select)\b', value):
                for piece in re.split(r'\{[^{}]*\}|[{}]|\b(?:plural|select|other|=\d+|one)\b,?', value):
                    piece = norm(piece).strip(' ,')
                    if len(piece) >= 8:
                        pieces_seen.add(piece)
                continue
            parts = re.split(r'\{[^{}]*\}', value)
            literal = [norm(p) for p in parts]
            if sum(len(p) for p in literal) >= 5:
                pieces_seen.update(p for p in literal if len(p) >= 8)
                pattern = '.{1,80}?'.join(re.escape(norm('x' + p + 'x')[1:-1]) for p in parts)
                self.patterns.append((max(literal, key=len).strip(), re.compile(pattern), (app, key)))
        self.pieces = sorted(pieces_seen, key=len, reverse=True)
        self.server = {}
        self.used_in = collections.defaultdict(set)
        quoted = re.compile(r"""'((?:[^'\\\n]|\\.){12,400})'|"((?:[^"\\\n]|\\.){12,400})"|`((?:[^`\\]|\\.){12,600})`""")
        for f in glob.glob(os.path.join(REPO, 'amplify/**/*.ts'), recursive=True):
            if '.test.' in f or 'node_modules' in f:
                continue
            name, raw = os.path.relpath(f, REPO), read(f)
            self.server[name] = norm(raw)
            self.used_in[('server', name)].add(name)
            # The server's messages with values in them: 'Cleer job {ref}: your fee is secured.'
            for groups in quoted.findall(raw):
                text = next(g for g in groups if g).replace("\\'", "'").replace('\\n', ' ')
                if '{' not in text:
                    continue
                parts = re.split(r'\$?\{[^{}]*\}', text)
                literal = [norm(p) for p in parts]
                if sum(len(p) for p in literal) >= 10:
                    self.patterns.append((max(literal, key=len).strip(), re.compile('.{1,80}?'.join(re.escape(norm('x' + p + 'x')[1:-1]) for p in parts)), ('server', name)))
        dart = '\n'.join(norm(read(f)) for root in DART_ROOTS for f in dart_files(root))
        self.everything = '\n'.join(p for _, _, p, _ in self.strings) + '\n' + '\n'.join(self.server.values()) + '\n' + dart
        for root, app in (('apps/cleer_user/lib', 'user'), ('apps/cleer_admin/lib', 'admin'), ('packages/cleer_ui/lib', 'ui')):
            for f in dart_files(root):
                if '/localization/' in f or '/l10n/' in f:
                    continue
                for key in set(re.findall(r'\b(?:tr|l10n|t|loc|strings)\.(\w+)', read(f))):
                    self.used_in[(app, key)].add(os.path.relpath(f, REPO))

    def name_index(self, names):
        """Which source files name which boards (in a comment or a key), most telling sign of a board's own page."""
        index = collections.defaultdict(list)
        sources = [f for root in DART_ROOTS for f in dart_files(root)] + [os.path.join(REPO, f) for f in self.server]
        for f in sources:
            for token in set(re.findall(r'\b[A-Z][A-Za-z0-9]*(?:-[A-Za-z0-9]+)+\b', read(f))) & names:
                index[token].append(os.path.relpath(f, REPO))
        return index

    def _has(self, part):
        """True: the product says this. False: it does not. None: nothing but sample data."""
        if part in self.everything:
            return True
        if any(anchor and anchor in part and pattern.fullmatch(part) for anchor, pattern, _ in self.patterns):
            return True
        rest = [p.strip(' ,.·:-()✓…"×→') for p in NOISE.sub('\x00', part).split('\x00')]
        real = [p for p in rest if len(words(p)) >= 2]
        if not real:
            solo = [p for p in rest if len(words(p)) == 1 and len(p) >= 4]
            if not solo:
                return None
            return all(re.search(r'\b' + re.escape(p) + r'\b', self.everything) for p in solo)
        if all(p in self.everything for p in real):
            return True
        covered, left = 0, part
        for piece in self.pieces:
            if piece in left:
                covered += len(piece)
                left = left.replace(piece, ' ', 1)
                if covered >= 0.7 * len(part):
                    return True
        return False

    def has(self, line):
        whole = self._has(line)
        if whole is not False:
            return whole
        parts = [p.strip() for p in line.split(' · ') if p.strip()]
        if len(parts) > 1:
            each = [self._has(p) for p in parts]
            if all(e is not False for e in each):
                return None if all(e is None for e in each) else True
        return False

    def files(self, line):
        found = set()
        for part in [line] + [p.strip() for p in line.split(' · ') if p.strip()]:
            keys = self.exact.get(part) or [k for anchor, pattern, k in self.patterns if anchor and anchor in part and pattern.fullmatch(part)]
            if not keys and len(part) >= 10:
                keys = [(app, key) for app, key, plain, _ in self.strings if part in plain][:6]
            for key in keys:
                found |= self.used_in.get(key, set())
        if not found and len(line) >= 12:
            found = {f for f, text in self.server.items() if line in text}
        return found


def board_lines(path):
    """A board's sentences, as a person reads them: one per element, icons and scripts left out."""
    page = read(path)
    body = page[page.find('<body'):] if '<body' in page else page
    body = re.sub(r'<(svg|script|style)\b.*?</\1>', ' ', body, flags=re.S)
    body = re.sub(r'</?(b|strong|em|i|u)\b[^>]*>', '', body)
    lines = []
    for raw in re.sub(r'<[^>]+>', '\n', body).split('\n'):
        line = norm(raw)
        if len(words(line)) >= 2 and len(line) >= 8 and line not in lines:
            lines.append(line)
    return lines


def measure(product, path):
    present, missing, by_file, by_folder = [], [], collections.Counter(), collections.Counter()
    for line in board_lines(path):
        got = product.has(line)
        if got is None:
            continue
        (present if got else missing).append(line)
        if got:
            files = product.files(line)
            by_file.update(files)
            by_folder.update({os.path.dirname(f) for f in files})
    total = len(present) + len(missing)
    return {
        'total': total, 'present': len(present), 'missing': missing,
        'wording': round(100 * len(present) / total) if total else 0,
        'home': (by_folder.most_common(1)[0][1] / total) if by_folder and total else 0,
        'files': by_file,
    }


def own_file(m, named):
    """The board's page: a file that names the board, else the file most of its sentences come from."""
    if named:
        return max(named, key=lambda f: (m['files'].get(f, 0), -len(f)))
    if m['files'] and m['home'] >= 0.4:
        return m['files'].most_common(1)[0][0]
    return None


def measured_status(m, named):
    if m['wording'] >= DONE_WORDING and m['home'] >= DONE_HOME:
        return 'In code'
    if m['wording'] < NEW_WORDING or (m['wording'] < NEW_SPREAD and m['home'] < NEW_HOME):
        # Code that names the board was written for it, however far its wording still is.
        return 'Partly in code' if named else 'New'
    return 'Partly in code'


RANK = {'New': 0, 'Partly in code': 1, 'In code': 2}


def kept_status(old, measured):
    """Never lowered: what a person recorded stands, and the measurement can only raise it."""
    base = 'In code' if old.startswith('In code') else 'Partly in code' if old.startswith('Partly') else 'New'
    if RANK[measured] > RANK[base]:
        return measured
    return old


def short(path):
    return path.replace('apps/cleer_user/lib/ui/', '') if path else None


def main():
    args = [a for a in sys.argv[1:] if not a.startswith('--')]
    if len(args) != 1 or not os.path.isdir(args[0]):
        sys.exit(__doc__)
    design, write = args[0], '--write' in sys.argv
    product = Product()
    plan = read(PLAN).split('\n')
    out, audit, section, counts, section_line = [], [], None, None, None
    totals = collections.Counter()
    on_canvas = {f[:-8] for f in os.listdir(design) if f.endswith('.dc.html')}
    named = product.name_index(on_canvas)
    listed = set()

    def close_section():
        if section_line is not None:
            out[section_line] = f"{counts['In code']} in code, {counts['Partly in code']} partly, {counts['New']} new."

    total_line = None
    for line in plan:
        if line.startswith('By that count: '):
            total_line = len(out)
        if line.startswith('### '):
            close_section()
            section, counts, section_line = line[4:], collections.Counter(), None
            audit.append(f'\n## {section}\n')
        elif section and section_line is None and re.fullmatch(r'\d+ in code, \d+ partly, \d+ new\.', line):
            section_line = len(out)
        elif section and line.startswith('| ') and not line.startswith('| Design') and not line.startswith('|---'):
            name, title, old, file = [c.strip() for c in line.strip('|').split('|')][:4]
            listed.add(name)
            path = os.path.join(design, name + '.dc.html')
            if not os.path.exists(path):
                audit.append(f'- **{name}** ({title}): no longer on the canvas.')
                out.append(line)
                continue
            m = measure(product, path)
            status = kept_status(old, measured_status(m, named.get(name)))
            base = 'In code' if status.startswith('In code') else 'Partly in code' if status.startswith('Partly') else 'New'
            counts[base] += 1
            totals[base] += 1
            own = own_file(m, named.get(name))
            if file in ('—', '-', '') and base != 'New' and own:
                file = f"`{short(own)}`"
            line = f'| {name} | {title} | {status} | {file} |'
            note = f"- **{name}** ({title}): {status}. {m['present']} of {m['total']} sentences are in the product"
            note += f", {round(100 * m['home'])}% from one folder." if m['total'] else '.'
            audit.append(note)
            for sentence in m['missing']:
                audit.append(f'  - not in the product: “{sentence}”')
        out.append(line)
    close_section()

    print(f"{sum(totals.values())} boards: {totals['In code']} in code, {totals['Partly in code']} partly, {totals['New']} new.")
    unlisted = sorted(on_canvas - listed)
    if unlisted:
        print('On the canvas but not in the plan:', ', '.join(unlisted))
    if not write:
        return
    if total_line is not None:
        out[total_line] = f"By that count: {totals['In code']} screens are in code, {totals['Partly in code']} partly, {totals['New']} new."
    with open(PLAN, 'w') as f:
        f.write('\n'.join(out))
    head = [
        '# Design audit', '',
        'Written by `scripts/design-audit.py`. For each board: its status, how many of its sentences exist in the product, and',
        'the sentences that do not. Sentences are compared in lower case with sample data (names, amounts, dates) set aside.',
        'A sentence listed here is either missing or worded differently in the product. Layout is not measured.', '',
        f"{sum(totals.values())} boards: {totals['In code']} in code, {totals['Partly in code']} partly, {totals['New']} new.",
    ]
    if unlisted:
        head += ['', 'On the canvas but not in the plan: ' + ', '.join(unlisted) + '.']
    with open(AUDIT, 'w') as f:
        f.write('\n'.join(head + audit) + '\n')


if __name__ == '__main__':
    main()
