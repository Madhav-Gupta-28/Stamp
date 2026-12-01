# Brand

| File | What it is | Where it goes |
| --- | --- | --- |
| `x-avatar.png` | **400×400**, navy field, white mark | **X profile picture.** X crops to a circle; the mark's furthest point is 125px from centre, leaving 75px of clearance inside the inscribed circle |
| `x-header.png` | **1500×500** | **X header.** The bottom-left is deliberately empty, because X overlays the avatar there |
| `stamp-badge.svg` | the mark on its own navy field | **README.** Legible on any background — see the note in the file for why `stamp-mark.svg` is not |
| `stamp-mark.svg` | monoline, `currentColor` | inside the site, where `currentColor` inherits |
| `logo-256.png` | **256×256**, navy field, white mark | **Hackathon submission form**, which specifies 256×256 and at most 10 MB. Rendered from `x-avatar.svg` at 256 rather than resampled from the 400×400 avatar, so the geometry is the SVG's and not an interpolation |
| `favicon.svg` | small-size geometry | inlined into `site/index.html` as a data URI |
| `x-avatar.svg`, `x-header.html` | the sources the two PNGs are rendered from | re-render with the command below |

## The mark

A payoff curve pressed into a DIP package: flat at the floor, a corner at the strike, then
falling as `K/S` and **shallowing** toward its asymptote. It is the function Stamp settles, not
a decoration — `dw/dS` is steepest at the knee (−2.0e-5 at K) and shallows monotonically
(−0.22e-5 at 3K), so the curve must flatten and must not end in a vertical drop.

The header plots the real thing: `w = min(S, K)/S` for K = 50,000, computed at 241 points, the
same function the netlist evaluates. The marked values agree with the live simulator —
$60,000 → 0.8333, $80,000 → 0.6250.

Colours are the site's own tokens: `--accent #1d3f7a`, `--ink #121820`, `--paper #e8eaed`.

## Re-rendering the PNGs

```sh
CH="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
"$CH" --headless --disable-gpu --hide-scrollbars --force-device-scale-factor=1 \
  --window-size=400,400 --virtual-time-budget=3000 \
  --screenshot=brand/x-avatar.png brand/x-avatar.svg
"$CH" --headless --disable-gpu --hide-scrollbars --force-device-scale-factor=1 \
  --window-size=1500,500 --virtual-time-budget=6000 \
  --screenshot=brand/x-header.png brand/x-header.html
```

`x-header.html` pulls IBM Plex from Google Fonts, so render it online or the type falls back.
