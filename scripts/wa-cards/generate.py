#!/usr/bin/env python3
"""Draws Cleer's WhatsApp deal cards (design: the "Deal created" card, WA-Chat-*).

Run from the repository root after changing a stage below:  python3 scripts/wa-cards/generate.py
Needs Pillow. Writes:
  apps/cleer_user/web/wa/base/<stage>.png   the card with the deal amount left blank. The wa-card function draws
                                            each deal's own amount into it (amplify/functions/shared/wa-card.ts).
  apps/cleer_user/web/wa/wa-<stage>.png     the same card without an amount, sent when the drawn card isn't set up.
  amplify/functions/shared/wa-card-glyphs.ts the amount's characters, drawn here in Rethink Sans so the function
                                            needs no font or image library.

background.png is the design's background and logo with its words taken off (rebuilt from the earlier exported cards).
"""
import base64, json, os, zlib
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
FONTS = os.path.join(ROOT, 'packages/cleer_ui/assets/fonts/Rethink_Sans/RethinkSans-')
OUT_WEB = os.path.join(ROOT, 'apps/cleer_user/web/wa')
OUT_TS = os.path.join(ROOT, 'amplify/functions/shared/wa-card-glyphs.ts')

W, H = 1200, 628
NAVY = (8, 19, 122)
ACCENT = (88, 170, 252)
SUB = (210, 212, 232)
MUTED = (107, 111, 147)
TRACK_GREY = (230, 232, 242)
TRACK_LABEL = (154, 157, 184)
PILL_BG = (234, 243, 255)
PILL_DOT = (47, 134, 246)
PILL_TEXT = (11, 61, 145)

def font(style, size):
    return ImageFont.truetype(f'{FONTS}{style}.ttf', size)

# Every deal card. lines: the headline's lines. step: how far the tracker is (0 Created … 3 Released).
STAGES = {
    'created': dict(label='DEAL CREATED', lines=['Your deal is ready'],
                    sub='We’ve sent it to the other person. We’ll update you here.',
                    pill='Waiting for the other side', step=0, badge='Protected by Cleer'),
    # The deal was made but not sent to anyone: the maker shares the link.
    'shared': dict(label='DEAL CREATED', lines=['Your deal is ready'],
                   sub='Share the deal link with the other person. We’ll update you here.',
                   pill='Waiting for the other side', step=0, badge='Protected by Cleer'),
    'pay': dict(label='SECURE PAYMENT', lines=['Your money stays', 'protected'],
                sub='It is held safely, not sent to the seller, until you confirm delivery.',
                pill='Pay through Cleer', step=0, badge='Card · Transfer · USSD'),
    'paid': dict(label='PAYMENT SECURED', lines=['Your money is', 'held safely'],
                 sub='Nothing is released until delivery is confirmed.',
                 pill='Held safely', step=1, badge='Protected by Cleer'),
    'release': dict(label='CONFIRM DELIVERY', lines=['Got your order?', 'Release safely'],
                    sub='Only release when everything arrived as agreed.',
                    pill='Ready to release', step=2, badge='PIN protected'),
    'released': dict(label='PAYMENT RELEASED', lines=['Deal complete'],
                     sub='The payment is on its way to the seller. Thanks for using Cleer.',
                     pill='Released to the seller', step=3, badge='Protected by Cleer'),
    # The other side's cards (deal alerts and the invite): a deal someone sent you, paid for you, on its way, paid out.
    'received': dict(label='NEW DEAL', lines=['You have a new deal'],
                     sub='Open it to check the details. The payment is held safely until delivery.',
                     pill='Waiting for you', step=0, badge='Protected by Cleer'),
    'funded': dict(label='PAYMENT SECURED', lines=['The buyer has paid'],
                   sub='It’s held safely. Send the item now, and you’re paid when they confirm.',
                   pill='Held safely', step=1, badge='Protected by Cleer'),
    'onway': dict(label='ON ITS WAY', lines=['Your item is', 'on its way'],
                  sub='Check it when it arrives, then confirm delivery.',
                  pill='On its way', step=1, badge='Protected by Cleer'),
    'earned': dict(label='PAYMENT RELEASED', lines=['You’ve been paid'],
                   sub='The buyer confirmed delivery. Your payment is on its way to your bank.',
                   pill='Released to you', step=3, badge='Protected by Cleer'),
}
# The welcome card (first message to a new number): not a deal stage, drawn with a sample amount.
# Wording never says who holds the money (brand rule; CEO, 20 Dec 2026).
WELCOME = dict(label='CLEER ON WHATSAPP', lines=['Buy and sell safely', 'with anyone'],
               sub='The payment is held safely until the buyer confirms delivery.',
               pill='Held safely until delivery', step=1, badge='Protected payments')
WELCOME_AMOUNT = '450,000'
STEPS = ['Created', 'Paid', 'Delivered', 'Released']

PANEL = (736, 132, 1136, 425)          # left, top, right, bottom
PANEL_SHORT = (736, 165, 1136, 392)    # without the amount row
AMOUNT = dict(x=767, baseline=248, maxWidth=338, color=NAVY)
AMOUNT_SIZES = [47, 40, 34, 28]
AMOUNT_CHARS = '0123456789,'

def cap_top(f):
    return f.getbbox('H', anchor='ls')[1]  # negative: cap height above the baseline

def text_at_cap(d, x, top, text, f, fill, tracking=0):
    """Draws [text] with its capital letters' tops at [top]."""
    base = top - cap_top(f)
    if not tracking:
        d.text((x, base), text, font=f, fill=fill, anchor='ls'); return
    # Letter by letter, keeping the font's own spacing between each pair, plus [tracking].
    for i, ch in enumerate(text):
        d.text((x + f.getlength(text[:i]) + tracking * i, base), ch, font=f, fill=fill, anchor='ls')

def wrap(text, f, width):
    lines, line = [], ''
    for word in text.split(' '):
        test = f'{line} {word}'.strip()
        if f.getlength(test) <= width or not line: line = test
        else: lines.append(line); line = word
    return lines + [line]

def rounded(d, box, r, fill=None, outline=None, width=1):
    d.rounded_rectangle(box, r, fill=fill, outline=outline, width=width)

def card(stage, with_amount):
    s = stage if isinstance(stage, dict) else STAGES[stage]
    im = Image.open(os.path.join(os.path.dirname(__file__), 'background.png')).convert('RGB')
    # Left: label, headline, the line under it, and the badge.
    over = Image.new('RGBA', (W, H), (0, 0, 0, 0)); d = ImageDraw.Draw(over)
    text_at_cap(d, 74, 180, s['label'], font('Bold', 26), ACCENT, tracking=2.9)
    head = font('ExtraBold', 70)
    for i, line in enumerate(s['lines']):
        text_at_cap(d, 71, 231 + 78 * i, line, head, (255, 255, 255))
    sub = font('SemiBold', 31.5)
    top = 231 + 78 * (len(s['lines']) - 1) + 96
    for i, line in enumerate(wrap(s['sub'], sub, 585)):
        text_at_cap(d, 73, top + 43 * i, line, sub, SUB)
    bf = font('Bold', 26)
    bw = 23 + 24 + 9 + int(bf.getlength(s['badge'])) + 24
    rounded(d, (72, 512, 72 + bw, 571), 29.5, fill=ACCENT + (36,), outline=ACCENT + (120,), width=1)
    d.ellipse((95, 531, 119, 555), fill=ACCENT)
    d.line([(101.5, 543.5), (105.5, 547.5), (113, 538.5)], fill=NAVY, width=3, joint='curve')
    text_at_cap(d, 128, 534, s['badge'], bf, ACCENT)
    im = Image.alpha_composite(im.convert('RGBA'), over)

    # Right: the white panel and its shadow.
    l, t, r, b = PANEL if with_amount else PANEL_SHORT
    shadow = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle((l + 6, t + 18, r - 6, b + 22), 28, fill=(2, 6, 40, 150))
    im = Image.alpha_composite(im, shadow.filter(ImageFilter.GaussianBlur(22)))
    d = ImageDraw.Draw(im)
    rounded(d, (l, t, r, b), 28, fill=(255, 255, 255))
    text_at_cap(d, 767, t + 36, 'Deal amount' if with_amount else 'Deal status', font('SemiBold', 21), MUTED)
    y = t + 147 if with_amount else t + 80   # top of the status pill
    pf = font('Bold', 21)
    pw = 16 + 9 + 12 + int(pf.getlength(s['pill'])) + 17
    rounded(d, (766, y, 766 + pw, y + 46), 23, fill=PILL_BG)
    d.ellipse((782, y + 19, 790, y + 27), fill=PILL_DOT)
    text_at_cap(d, 799, y + 15, s['pill'], pf, PILL_TEXT)
    # Tracker: labels spread across the panel, each with its dot above it; done steps in blue.
    lf = font('Bold', 15.5)
    widths = [lf.getlength(x) for x in STEPS]
    gap = (1104 - 766 - sum(widths)) / 3
    xs, x = [], 766.0
    for w in widths: xs.append(x); x += w + gap
    cy = y + 81.5
    d.rectangle((778, cy - 1.5, 1094, cy + 1.5), fill=TRACK_GREY)
    for i, (lx, w) in enumerate(zip(xs, widths)):
        cx, done = lx + w / 2, i <= s['step']
        ring = ACCENT if done else TRACK_GREY
        d.ellipse((cx - 11.5, cy - 11.5, cx + 11.5, cy + 11.5), fill=(255, 255, 255), outline=ring, width=2)
        d.ellipse((cx - 6.5, cy - 6.5, cx + 6.5, cy + 6.5), fill=ring)
        text_at_cap(d, lx, cy + 23.5, STEPS[i], lf, NAVY if done else TRACK_LABEL)
    return im.convert('RGB')

def naira_sign(size):
    """₦: Rethink Sans has no naira sign, so it is its N with the two bars through it."""
    f = font('ExtraBold', size)
    adv = f.getlength('N')
    pad = round(size * 0.07)
    im = Image.new('L', (int(adv) + 2 * pad + 4, size * 2), 0)
    d = ImageDraw.Draw(im)
    base = size * 1.4
    d.text((pad, base), 'N', font=f, fill=255, anchor='ls')
    cap = -f.getbbox('N', anchor='ls')[1]
    bar = max(2, round(size * 0.075))
    left, right = pad - round(size * 0.07), pad + f.getbbox('N', anchor='ls')[2] + round(size * 0.07)
    for frac in (0.40, 0.60):
        yy = base - cap * frac
        d.rectangle((left, yy - bar / 2, right, yy + bar / 2), fill=255)
    return im, base, adv + 2 * pad

def glyphs():
    sizes = []
    for size in AMOUNT_SIZES:
        f = font('ExtraBold', size)
        chars = {}
        for ch in AMOUNT_CHARS:
            im = Image.new('L', (size * 2, size * 2), 0)
            base = size * 1.4
            ImageDraw.Draw(im).text((0, base), ch, font=f, fill=255, anchor='ls')
            chars[ch] = (im, base, f.getlength(ch))
        chars['₦'] = naira_sign(size)
        out = {}
        for ch, (im, base, adv) in chars.items():
            box = im.getbbox()
            crop = im.crop(box)
            out[ch] = dict(w=crop.width, h=crop.height, x=box[0], y=round(box[1] - base), adv=round(adv, 2),
                           a=base64.b64encode(zlib.compress(crop.tobytes(), 9)).decode())
        sizes.append(dict(size=size, chars=out))
    return sizes

def welcome():
    im = card(WELCOME, True)
    size = AMOUNT_SIZES[0]
    sign, base, adv = naira_sign(size)
    x, y = AMOUNT['x'], AMOUNT['baseline']
    im.paste(Image.new('RGB', sign.size, NAVY), (x, round(y - base)), sign)
    ImageDraw.Draw(im).text((x + adv, y), WELCOME_AMOUNT, font=font('ExtraBold', size), fill=NAVY, anchor='ls')
    return im

def main():
    os.makedirs(os.path.join(OUT_WEB, 'base'), exist_ok=True)
    welcome().save(os.path.join(OUT_WEB, 'wa-welcome.png'), optimize=True)
    for stage in STAGES:
        card(stage, True).save(os.path.join(OUT_WEB, 'base', f'{stage}.png'), optimize=True)
        card(stage, False).save(os.path.join(OUT_WEB, f'wa-{stage}.png'), optimize=True)
    data = dict(amount=AMOUNT, sizes=glyphs())
    with open(OUT_TS, 'w') as fh:
        fh.write('// Generated by scripts/wa-cards/generate.py: the deal amount\'s characters in Rethink Sans ExtraBold, as\n')
        fh.write('// zlib-compressed 8-bit coverage masks. x/y: where the mask sits from the pen position on the baseline.\n')
        fh.write('/* eslint-disable */\n')
        fh.write(f'export const WA_CARD_STAGES = {json.dumps(list(STAGES))} as const;\n')
        fh.write(f'export const WA_CARD_GLYPHS = {json.dumps(data, ensure_ascii=False)} as const;\n')

if __name__ == '__main__':
    main()
