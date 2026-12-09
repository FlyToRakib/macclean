# MacClean: Product Hunt media manifest

Built on 2026-12-09 with `docs/marketing/phlisting/media/build-assets.mjs`, following
[product-hunt-media-assets-skill.md](../product-hunt-media-assets-skill.md): gallery §4.3 and
launch banners §6. Its §1 sizes were verified on 2026-12-09; I did not re-check them against the
live editor.

## Files

| File | Shows | Goes in |
|---|---|---|
| `logo-240x240.png` | The app icon's gradient and sparkles mark, full-bleed, opaque | **Logo** box |
| `gallery-01-hook-1270x760.png` | "Free up Mac space, *safely*" over Clean Up, 23.35 GB of caches ticked | **Images**, 1st (also the link preview) |
| `gallery-02-core-flow-1270x760.png` | "See what *fills your disk*": Storage Map, categories and Home treemap | **Images**, 2nd |
| `gallery-03-payoff-1270x760.png` | "Find the *big files* you forgot": Large Files, two ticked | **Images**, 3rd |
| `gallery-04-difference-1270x760.png` | "Duplicates matched *by contents*": groups with Keep | **Images**, 4th |
| `gallery-05-control-1270x760.png` | "Nothing moves *without asking you*": the Move to Trash confirmation | **Images**, 5th |
| `gallery-06-start-1270x760.png` | "Free, open source, *no network*": the Welcome sheet | **Images**, 6th |
| `social-coming-soon-{1x1,16x9,9x16}.png` | COMING SOON · "Launching on *Product Hunt*" · badge "Get notified on", date panel | Posting, the week before |
| `social-live-{1x1,16x9,9x16}.png` | LAUNCH DAY · "We're live on *Product Hunt*" · promise · badge "Upvote us on", vote count | Posting, launch day |
| `social-rank-*` | **Not made.** §6.6: no rank banner until there is a real result | — |

*Italics* mark the one coral phrase. The upload order is the number prefix.

## Design values used

- **Product hue:** H 200, S 42%. The mark is a gradient from teal (H 175) to blue (H 219), as in
  `scripts/make-icon.swift`; 200 is its midpoint, and S is capped at 42% as §6.3 says.
- **Field:** the §6.3 near-black field, product-coloured glow, 64 px grid masked to the glow, and
  6% grain. The app's screens are dark, so the gallery uses the dark field too, with
  `01 / 06` slide numbers.
- **Type:** Inter 400–800 with `ss01` and `cv11` on, from local `@fontsource/inter` files. The
  build fails if Inter has not loaded before the screenshot.
- **Badge, chip, lockup, sizes, shapes, vertical safe zone (270 top, 360 bottom):** as specified
  in §6.4–§6.7.

### Two departures from the skill, both for its own contrast rule

1. **Glow size.** §6.3 writes `ellipse 860px 600px`. In CSS those are radii, which makes a
   1720 × 1200 glow that covers the whole square banner and pushes the headline to 13.5:1 and the
   coral to 4.4:1, under the §6.2 floor. The build treats 860 × 600 as the glow's full size.
2. **Glow position.** It is centred on the badge as laid out, not at a fixed 50% 66% / 75% 52%.
   §6.3 says the glow sits "behind the badge", and a fixed percentage drifts off it in some shapes.

## Verified, by the build script

- Every file's pixel size, PNG format, non-zero size, and under 2 MB for the logo and gallery.
- Gallery headlines are 7 words or fewer and supporting lines 15 or fewer.
- Contrast is measured on every render against the lightest field pixels behind the text:
  - headline white: at least 17.9:1 (needs 15:1)
  - coral phrase: at least 6.0:1 (needs 5:1)
- `PH_HUE_TEST=1` rendered the whole banner set in a green (H 145) and a purple (H 270) as well.
  Every check passed, and I looked at them side by side.
- Logo: 240 × 240, no alpha channel, and still readable at 40 × 40.

## Where the screens come from

Every UI pixel is the shipped `build/MacClean.app` (1.0.0, commit 9d06d66), running against a
**fictional home folder** made by `media/seed-demo-home.sh`. No real user data, paths or accounts
appear. Disk totals and the `/Applications` size are the capture Mac's real disk, which is not
personal. Screens were captured in dark mode at 2× as four JPEG tiles each
(`media/captures/`), so they carry light JPEG compression. The selections shown are real app
states; nothing was moved or deleted.

## Rebuild

```bash
cd docs/marketing/phlisting/media && npm install && npm run build
```

Add launch facts as they exist; anything not set stays off the banners:

```bash
PH_LAUNCH_DATE=2026-12-15 PH_LAUNCH_TIME="12:01 AM" PH_UPCOMING_URL=... npm run build   # before launch
PH_LAUNCH_URL=... PH_VOTES=412 npm run build                                          # launch day
PH_LAUNCH_URL=... PH_VOTES=980 PH_RANK=4 PH_RANK_PERIOD=Day npm run build             # adds social-rank-*
```

To re-capture the screens, see the comments at the top of `seed-demo-home.sh` and
`build-assets.mjs`. Run the app with `CFFIXED_USER_HOME=/Users/Shared/Home`, using a copy with its
own bundle ID if another MacClean is open, and delete `/Users/Shared/Home` (about 3.3 GB)
afterwards.

## Needs confirmation

- **Launch date, time and links.** None given. The coming-soon badge shows `DATE / TBC`, the
  sub-line falls back to the promise, the vote count shows `—`, and no banner carries a link.
  Re-run with the `PH_*` values before posting.
- **The drawn Product Hunt badge.** §6.5 has the badge drawn (coral P disc, "Product Hunt"), but
  §10 of the same file calls the official badge from your launch page "the one legitimate use".
  Decide which rule wins before posting.
- **"Open source"** on slide 6 is true only if `github.com/FlyToRakib/macclean` is public on launch
  day.
- **Notarization.** 1.0.0 isn't notarized, so macOS blocks the first launch. Say so in the
  description, or notarize first.
- **Video and demo links** have not been made.
- **`banner.js`.** The skill says a reference `banner.js` ships beside it; there isn't one in the
  repo. The banners were built from the written §6 instead.
