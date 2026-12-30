#!/usr/bin/env python3
"""Draws the picture a shared deal link (/a/<code>) shows in WhatsApp and other link previews: a business card.

Run from the repository root after changing anything below:  python3 scripts/wa-cards/link_card.py
Needs Pillow. Writes:
  apps/cleer_user/web/link-card/<VERSION>-sender.png     the card of a deal whose maker pays ("PAYING YOU THROUGH
  apps/cleer_user/web/link-card/<VERSION>-recipient.png  CLEER") or asks to be paid, with the name, item, amount and
                                                         code left blank. The link-preview function writes each deal's
                                                         own into it (amplify/functions/shared/link-card.ts).
  apps/cleer_user/web/link-card/<VERSION>-generic.png    Cleer's own card, for any link that shows nothing of its deal.
  amplify/functions/shared/link-card-glyphs.ts           the characters those parts are written in, drawn here in
                                                         Rethink Sans, so the function needs no font or image library.

Change VERSION when the cards change: the file names and the og:image address carry it, so WhatsApp fetches the new
card and a function never writes onto a card drawn for another layout.
"""
import base64, json, os, struct, unicodedata, zlib
import sys
sys.dont_write_bytecode = True  # importing generate.py leaves no __pycache__ in the repository
from PIL import Image, ImageDraw, ImageFilter
from generate import ACCENT, MUTED, NAVY, PILL_BG, PILL_DOT, PILL_TEXT, SUB, TRACK_GREY, font

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
OUT_WEB = os.path.join(ROOT, 'apps/cleer_user/web/link-card')
OUT_TS = os.path.join(ROOT, 'amplify/functions/shared/link-card-glyphs.ts')

VERSION = 'lc1'
W, H = 1200, 628
L, T, R, B = 318, 74, 1138, 556          # the card: business-card proportions
PX = L + 62                               # its text's left edge
TEXT_W = R - PX - 60                      # the widest a name or item may be
CX = PX + 360                             # the second column ("Payment")
FOOT_BG = (244, 247, 255)
WHITE = (255, 255, 255)

# Wording never says who holds the money (brand rule; CEO, 20 Dec 2026). The label and the footer follow the
# preview's og:title (shared/link-preview.ts): "<name> wants to pay you" / "<name> asked you to pay through Cleer".
VARIANTS = {
    'sender': dict(label='PAYING YOU THROUGH CLEER', footer='Tap to view and accept'),
    'recipient': dict(label='ASKING YOU TO PAY THROUGH CLEER', footer='Tap to view and pay'),
}
GENERIC = dict(label='PAY OR GET PAID THROUGH CLEER', headline='Buy and sell safely',
               sub='Open the link to see the deal', footer='Tap to view the deal')
PILL = 'Held safely until delivery'

# Where the function writes each part, and the sizes it has glyphs for (largest first: a long name shrinks).
NAME = dict(x=PX, baseline=T + 150, maxWidth=TEXT_W, color=NAVY, style='ExtraBold', sizes=[82, 70, 60, 50])
ITEM = dict(x=PX, baseline=T + 200, maxWidth=TEXT_W, color=MUTED, style='SemiBold', sizes=[30])
AMOUNT = dict(x=PX, baseline=T + 340, maxWidth=CX - PX - 24, color=NAVY, style='ExtraBold', sizes=[52, 44, 38, 32])
CODE = dict(right=R - 62, baseline=B - 37, maxWidth=300, color=MUTED, style='SemiBold', sizes=[22])

# Printable ASCII, typographic quotes and dashes, and the accented letters of Nigerian (and other) names. Rethink Sans
# has no dot-below letters (Yoruba ọ ẹ ṣ, Igbo ị ọ ụ): they are drawn as the letter with a dot under it.
ASCII = ''.join(chr(c) for c in range(32, 127))
ACCENTED = 'àáâãäèéêëìíîïòóôõöùúûüñçńÀÁÂÃÄÈÉÊËÌÍÎÏÒÓÔÕÖÙÚÛÜÑÇŃ'
DOT_BELOW = 'ọẹṣịụỌẸṢỊỤ'
TEXT_CHARS = ASCII + '’‘“”…–—' + ACCENTED + DOT_BELOW
# A name is letters, spaces and . ' ’ - (anything else and the card says "Your buyer" or "Your seller" instead).
LETTERS = ''.join(chr(c) for c in range(65, 91)) + ''.join(chr(c) for c in range(97, 123))
NAME_CHARS = ' .\'’-…' + LETTERS + ACCENTED + DOT_BELOW
AMOUNT_CHARS = '0123456789,₦'
CODE_CHARS = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ-…'


def card(variant):
    """The blank card: frame, fixed words and the left column, with the deal's own parts left empty."""
    im = Image.open(os.path.join(os.path.dirname(__file__), 'background.png')).convert('RGBA')
    shadow = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle((L + 6, T + 18, R + 6, B + 18), 34, fill=(0, 0, 20, 150))
    im.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(22)))

    face = Image.new('RGBA', (W, H), (0, 0, 0, 0)); d = ImageDraw.Draw(face)
    d.rectangle((L, T, R, B), fill=WHITE)
    generic = variant == 'generic'
    v = GENERIC if generic else VARIANTS[variant]
    d.text((PX, T + 58), v['label'], font=font('Bold', 21), fill=PILL_TEXT, anchor='ls')
    d.line([(PX, T + 238), (R - 62, T + 238)], fill=TRACK_GREY, width=2)
    pill_x = PX if generic else CX
    if generic:
        size = next(s for s in NAME['sizes'] if font('ExtraBold', s).getlength(v['headline']) <= TEXT_W)
        d.text((PX, NAME['baseline']), v['headline'], font=font('ExtraBold', size), fill=NAVY, anchor='ls')
        d.text((PX, ITEM['baseline']), v['sub'], font=font('SemiBold', 30), fill=MUTED, anchor='ls')
    else:
        d.text((PX, T + 282), 'Deal amount', font=font('SemiBold', 22), fill=MUTED, anchor='ls')
    d.text((pill_x, T + 282), 'Payment', font=font('SemiBold', 22), fill=MUTED, anchor='ls')
    pf = font('Bold', 24)
    d.rounded_rectangle((pill_x, T + 302, pill_x + pf.getlength(PILL) + 64, T + 350), 24, fill=PILL_BG)
    d.ellipse((pill_x + 20, T + 320, pill_x + 32, T + 332), fill=PILL_DOT)
    d.text((pill_x + 44, T + 335), PILL, font=pf, fill=PILL_TEXT, anchor='ls')
    # The footer band and the accent down the left edge, both cut to the card's rounded corners below.
    d.rectangle((L, B - 92, R, B), fill=FOOT_BG)
    d.line([(L, B - 92), (R, B - 92)], fill=TRACK_GREY, width=2)
    d.rectangle((L, T, L + 14, B), fill=ACCENT)
    d.text((PX, B - 36), v['footer'], font=font('Bold', 26), fill=NAVY, anchor='ls')
    mask = Image.new('L', (W, H), 0)
    ImageDraw.Draw(mask).rounded_rectangle((L, T, R, B), 34, fill=255)
    im.paste(face, (0, 0), mask)

    # Left, under the logo.
    d = ImageDraw.Draw(im)
    d.text((74, 300), 'Protected', font=font('ExtraBold', 40), fill=WHITE, anchor='ls')
    d.text((74, 348), 'by Cleer', font=font('ExtraBold', 40), fill=ACCENT, anchor='ls')
    d.text((74, 400), 'Paid only when', font=font('SemiBold', 24), fill=SUB, anchor='ls')
    d.text((74, 432), 'delivery is confirmed', font=font('SemiBold', 24), fill=SUB, anchor='ls')
    return im.convert('RGB')


def naira(f, size, im, x, base):
    """₦: Rethink Sans has none, so it is its N with two bars through it (as the approved card). Returns the advance."""
    d = ImageDraw.Draw(im)
    d.text((x, base), 'N', font=f, fill=255, anchor='ls')
    box = f.getbbox('N', anchor='ls')
    cap, bar, ext = -box[1], max(2, round(size / 13)), round(size / 13)
    for frac in (0.40, 0.60):
        yy = base - cap * frac
        d.rectangle((x - ext, yy - bar / 2, x + box[2] + ext, yy + bar / 2), fill=255)
    return f.getlength('N') + round(size * 6 / 52)


def dot_below(f, size, im, x, base, ch):
    """A letter with a dot under it (ọ, ẹ, ṣ, ị, ụ and capitals): the letter, and the font's full stop under its middle."""
    letter = unicodedata.normalize('NFD', ch)[0]
    d = ImageDraw.Draw(im)
    d.text((x, base), letter, font=f, fill=255, anchor='ls')
    lb, db = f.getbbox(letter, anchor='ls'), f.getbbox('.', anchor='ls')
    mid = x + (lb[0] + lb[2]) / 2 - (db[0] + db[2]) / 2
    d.text((mid, base - db[1] + size * 0.08), '.', font=f, fill=255, anchor='ls')
    return f.getlength(letter)


def atlas(style, size, chars):
    """Every character of one size in one zlib stream: per character [w, h, x, y] (bytes) and its advance in 1/16 px
    (16 bits), then each one's coverage mask, 16 levels (0-15) a byte, row by row. x/y: where the mask sits from the pen
    position on the baseline."""
    f = font(style, size)
    pad, base = size, size * 2
    head, masks = bytearray(), bytearray()
    for ch in chars:
        im = Image.new('L', (size * 4, size * 3), 0)
        if ch == '₦':
            adv = naira(f, size, im, pad, base)
        elif ch in DOT_BELOW:
            adv = dot_below(f, size, im, pad, base, ch)
        else:
            ImageDraw.Draw(im).text((pad, base), ch, font=f, fill=255, anchor='ls')
            adv = f.getlength(ch)
        box = im.getbbox()
        if box:
            crop = im.crop(box)
            head += struct.pack('>BBbbH', crop.width, crop.height, box[0] - pad, round(box[1] - base), round(adv * 16))
            masks += bytes((v * 15 + 127) // 255 for v in crop.tobytes())
        else:  # a space: nothing to draw, only its width
            head += struct.pack('>BBbbH', 0, 0, 0, 0, round(adv * 16))
    return dict(size=size, chars=chars, z=base64.b64encode(zlib.compress(bytes(head + masks), 9)).decode())


def spot(part, chars):
    out = {k: v for k, v in part.items() if k not in ('style', 'sizes')}
    out['sizes'] = [atlas(part['style'], s, chars) for s in part['sizes']]
    return out


def main():
    os.makedirs(OUT_WEB, exist_ok=True)
    for variant in [*VARIANTS, 'generic']:
        card(variant).save(os.path.join(OUT_WEB, f'{VERSION}-{variant}.png'), optimize=True)
    data = dict(name=spot(NAME, NAME_CHARS), item=spot(ITEM, TEXT_CHARS), amount=spot(AMOUNT, AMOUNT_CHARS),
                code=spot(CODE, CODE_CHARS))
    with open(OUT_TS, 'w') as fh:
        fh.write('// Generated by scripts/wa-cards/link_card.py: the characters a shared deal link\'s card is written in, in\n')
        fh.write('// Rethink Sans. Per size, one zlib stream: for each of chars [w, h, x, y] and its advance in 1/16 px, then the\n')
        fh.write('// coverage masks in 16 levels (see atlas() in the script).\n')
        fh.write('/* eslint-disable */\n')
        fh.write('export type LinkCardAtlas = { size: number; chars: string; z: string };\n')
        fh.write('export type LinkCardSpot = { x?: number; right?: number; baseline: number; maxWidth: number; '
                 'color: number[]; sizes: LinkCardAtlas[] };\n')
        fh.write(f'export const LINK_CARD_VERSION = {json.dumps(VERSION)};\n')
        fh.write('export const LINK_CARD_GLYPHS: Record<\'name\' | \'item\' | \'amount\' | \'code\', LinkCardSpot> = '
                 f'{json.dumps(data, ensure_ascii=False, separators=(",", ":"))};\n')


if __name__ == '__main__':
    main()
