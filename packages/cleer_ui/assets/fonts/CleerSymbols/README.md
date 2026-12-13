# CleerSymbols

Six characters that the app's font (Rethink Sans) does not have: ₦ ✓ ★ ▲ ▼ ✕.

Without them, the web app fetches extra fonts from Google's servers the first time one of these characters is drawn
(the naira sign is on almost every screen), which costs customers data and shows an empty box until the font arrives.
With this small font bundled in the app, nothing is fetched.

The glyphs are taken from DejaVu Sans (Regular and Bold) and the font is renamed, as its licence requires. The line
metrics are copied from Rethink Sans so that a line containing ₦ is exactly as tall as one without.

Licence: DejaVu Fonts (Bitstream Vera licence; DejaVu changes are in the public domain).
Fonts are (c) Bitstream. DejaVu changes are in public domain. Glyphs imported from Arev fonts are (c) Tavmjong Bah.
Permission is granted, free of charge, to use, copy, merge, publish and distribute the Font Software, and to modify
it provided the modified fonts are renamed to names not containing the words "Bitstream" or "Vera".
Full text: https://dejavu-fonts.github.io/License.html

Rebuilt with fontTools (`pyftsubset`) from DejaVuSans.ttf and DejaVuSans-Bold.ttf for the six code points
U+20A6 U+2713 U+2605 U+25B2 U+25BC U+2715.
