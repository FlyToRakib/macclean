---
name: product-hunt-media-assets
description: Produce every image a Product Hunt launch of any product needs — the required 240x240 square logo, the 1270x760 gallery images, the video and demo links, and the three launch banners (coming soon, live, rank) in square, landscape and vertical — clean, minimal, high contrast, on a field lit by the product's own colour with the Product Hunt badge as the hero — built on a specified design system rather than improvised. Use when preparing, regenerating or checking Product Hunt launch media, when asked what size a Product Hunt logo, thumbnail, screenshot, gallery image or launch-day share banner has to be, or when a launch needs its screenshots, promo graphics or upvote banners made.
---

# Product Hunt Media Assets Skill

**Reusable workflow for producing the logo, the gallery images, the video
and demo links, and the three launch banners — for any product.**

> **Purpose:** media only. This skill covers the pictures: the square logo,
> the gallery images, the two link fields beside them, and the three launch
> banners that carry the launch off Product Hunt — *coming soon*, *live*
> and *rank*. It does not write the name, tagline, description, launch
> tags or the maker comment.
>
> **Important:** this is a process, not a template pack. Never carry a
> headline, a claim, a screenshot, a metric or a brand colour over from
> another product. Every asset must come from the target product's own
> shipped interface and its own verified facts.

---

## 1. The specification

Verified on **2026-12-09** against Product Hunt's own help article
*"4. Build your product page"* (written 2026-11-01) and against the live
submission form's own `accept` list.

| Asset | Required? | Size | Formats | Max file size |
|---|---|---|---|---|
| **Logo** | **Required** | **240 × 240 px**, square | JPG, PNG, GIF (animated allowed) | **2 MB** |
| **Gallery images** | **At least 1 required**, 3 or more recommended | **1270 × 760 px** (≈ 5:3) | PNG, JPG, GIF, WebP — **no SVG** | not published; keep each under 2 MB |
| **Video** | Optional, recommended | — | a link (YouTube or Loom) | — |
| **Demo** | Optional, recommended | — | a link to a clickable walkthrough | — |

Facts worth knowing before you design anything:

- The logo is what people see **next to your launch on the leaderboard**, at
  a fraction of 240 px. It is the one image that decides whether anyone
  clicks.
- An **animated GIF logo only plays on hover**, so its first frame has to
  work as a still on its own.
- Gallery images must **show the product in use** — Product Hunt says so in
  as many words: screenshots of the core flow, a before-and-after, or a
  short GIF of the key moment. A gallery of logo variations is a wasted
  gallery.
- The **first gallery image is the one that travels** — it is what appears
  in the link preview when the launch is shared. Make slide 1 stand alone
  with no other slide beside it. *(Observed on live launches, not stated in
  Product Hunt's help article — check it on the day.)*
- The launch editor accepts up to **8 gallery images**. *(Observed in the
  editor; not a published number.)*
- Product Hunt's own "make it stand out" list asks for **3 or more images**
  and **a video or a demo**. Required gets you live; this gets you read.
- These numbers move. Re-check §11 before a launch you care about.
- The three **launch banners** are not Product Hunt fields and nothing above
  applies to them. Their sizes, palette and full design system are in §6.

### 1.1 Inputs this skill needs before it can start

Ask for whatever is missing, and do not invent any of it:

1. Product name, and the URL people will actually use.
2. Where the interface runs — a local dev server, a staging URL, a desktop
   build, a CLI, or a physical product with photographs.
3. Brand colours (hex), the typeface, and the logo source file at the
   highest resolution available.
4. The three true things the product does, in the maker's own words.
5. Whether anything in the product is beta, paid, planned or waitlisted.
6. Safe demo data: fictional names, fictional companies, fictional numbers.
7. Whether light or dark is the product's primary appearance.
8. For the launch banners: the launch date and time if they are fixed, the
   upcoming-page link, and the launch link — or a clear note that one of them
   does not exist yet, so no banner goes out carrying a dead URL.

---

## 2. Operating principles

1. **Capture the shipped interface.** Every pixel of product UI in the
   gallery must come from a real, running build — the one people will get.
   Never mock up a screen that does not exist, never add a button, a chart
   or a result the product cannot produce.
2. **Demo data is fictional and obviously harmless.** No real customer
   names, no real emails, no API keys, no tokens, no private URLs, no
   internal hostnames, no real revenue. Seed it deliberately and keep the
   seed in the repository so every re-run looks the same.
3. **No claim on an image that is not true in the product.** That includes
   "#1", "the best", star ratings, user counts, press logos, testimonials
   and award badges.
4. **No borrowed marks.** No competitor logos, no stock photo you do not
   have a licence for, no icon set outside its licence. The Product Hunt
   mark appears on the launch banners only to say *where* the launch is —
   never to suggest endorsement or an award that has not been won.
5. **One idea per image.** A gallery slide that needs a paragraph has
   failed.
6. **Legible at the size it is shown.** The logo gets checked at 40 px, a
   gallery slide at phone width. Check at those sizes, not at 100%.
7. **Deterministic production.** Assets come out of a script that can be
   run again and produce the same files. A hand-edited asset is an asset
   nobody can rebuild when the UI changes.
8. **Say what is unverified.** Anything you could not confirm gets labelled
   *Needs confirmation* and goes to the maker as a question, not a guess.
9. **Follow the design system, do not improvise one.** §6 specifies the
   field, the colour roles, the layout and every component down to the
   shadow. Taste is for the words, not for adding objects. Clean, minimal
   and high contrast means nothing decorative on the field — and still
   never flat: the field always carries the product's light.

---

## 3. The logo

**Canvas: 240 × 240 px, square. Export: 24-bit PNG. Budget: under 2 MB
(a real one lands near 10 KB).**

Design brief:

- Use the product's actual mark. If there is only a wordmark, build a
  square lock-up from its first letter or its symbol — do not squash the
  wordmark into a square.
- Put the mark on an **opaque** tile in a brand colour. A transparent logo
  disappears against one of the two card backgrounds a reader might have.
- Give the mark **10–15% padding** on all sides so it is not clipped by the
  rounded corner Product Hunt draws over it.
- Strong contrast, flat shapes, no gradients that turn to mud at 40 px, no
  thin strokes under 3 px at 240 px.
- **No screenshot, no dense text, no tagline, no browser chrome, no fake
  badge** in the logo.

Verification, every time:

- Exactly 240 × 240, square, not 239 or 241.
- Downscale a copy to 40 × 40 and look at it. If you cannot tell what it
  is, it is not finished.
- View it on `#ffffff` and on `#0c0e12`.
- If animated: the first frame alone has to read, because that is the frame
  almost everyone sees.

---

## 4. The gallery

**Canvas: 1270 × 760 px each. Aim for 5 or 6 images. Order matters.**

A gallery is a sequence, not an album. Each slide earns the next one.

| # | Slide | What it carries |
|---|---|---|
| 1 | **The hook** | What this is, in one line, over the one screen that proves it. This is also the social preview — it must stand alone. |
| 2 | **The core flow** | The main job, mid-action. The real screen where the work happens. |
| 3 | **The payoff** | The finished result the product produces. The after, not the before. |
| 4 | **The difference** | The one thing competitors do not do — shown, not asserted. |
| 5 | **Control and trust** | Settings, keys, privacy, where the data lives, what the user approves. |
| 6 | **How to start** | What is needed to use it, and what it costs, truthfully. |

Drop slides rather than pad: 4 strong slides beat 8 with filler. If a slide
cannot be made from a real screen, cut it.

### 4.1 Rules for every slide

- Headline: **7 words or fewer**, sentence case, no full stop.
- Supporting line: **15 words or fewer**, one line. Optional.
- Smallest type on the slide: **28 px** at 1270 × 760. Below that it is
  gone on a phone.
- **64 px safe margin** on all four sides. Nothing meaningful inside it.
- One background treatment, one type scale, one accent colour across the
  whole set. A gallery that changes style per slide reads as borrowed.
- Product UI goes in at its **real aspect ratio**. Never stretch, rotate,
  skew or blur a screenshot to fill a gap.
- No arrows, circles or callouts unless one is doing real explanatory work.
- Every slide readable in light and dark surroundings — the image is fixed,
  the page around it is not.

### 4.2 Geometry for a 1270 × 760 slide

A set of numbers that works, if you need somewhere to start:

| Element | Value |
|---|---|
| Canvas | 1270 × 760 px |
| Capture and compose at | 2540 × 1520 px, then downscale (device scale factor 2) |
| Safe margin | 64 px |
| Headline | 56 px / 1.1, weight 700, letter-spacing −0.02em |
| Supporting line | 28 px / 1.45, muted colour |
| Gap, headline block to UI panel | 40 px |
| UI panel | max 1142 px wide, corner radius 14 px, 1 px border, soft shadow |
| Panel offset | bleed the panel off one edge instead of shrinking it, when the UI is dense |

### 4.3 The gallery's visual system

A screenshot pasted on a grey rectangle is not a gallery slide. Use the same
field as the launch banners in §6, so the gallery, the banners and the launch
read as one piece of work:

- **Background**: the §6.3 field from the product's own hue, with the glow
  placed behind the UI panel. Where the product is light rather than dark,
  invert it — `#F7F8FA` base, the same single glow at a third of the
  strength — and keep the same geometry.
- **Grid and grain**: both, at the same strengths as §6.3.
- **Headline**: white, 56 px, weight 800, tracking −0.03em, one line, with at
  most one phrase in coral. Never a gradient through the type.
- **The UI panel** is the subject, so give it the full lift:
  `border-radius: 14px`, a 1 px border at 10% white, and
  `box-shadow: 0 28px 60px rgba(0,0,0,.45)`.
- **No ornaments.** Nothing sits on the field but the headline and the panel.
- **Slide numbers**: a small `02 / 06` in the top-right corner at 50% white
  gives the set a spine and tells a reader there is more to swipe.

The one rule that outranks the rest: **the screenshot keeps its real pixels.**
The design happens around the capture, never on top of it.

---

## 5. How to actually produce them

Compose the slides **in HTML and CSS at the exact pixel size and screenshot
them with a headless browser**. No image editor, no manual export, and the
whole set rebuilds in seconds when the UI changes.

1. **Seed the product** with the fictional demo data, through its normal
   interface or a fixtures file. Commit the seed.
2. **Capture the real screens** with Playwright at a fixed viewport and
   `deviceScaleFactor: 2`, one PNG per screen, into a temp folder.
3. **Compose each slide** as a small HTML page: background, headline,
   supporting line, and the captured screen inside the panel. Pull colours
   and type from the product's own design tokens so the slides and the
   product cannot argue.
4. **Screenshot the composition** at exactly 1270 × 760 (clip to the
   element, not the viewport).
5. **Render the logo** the same way, at 240 × 240.
6. **Verify every file** with a script, not with your eyes: dimensions,
   format, byte size, and that nothing is 0 bytes.
7. **Write the manifest** — one table of file, what it shows, which field
   it goes in, and what was verified.

A starting point for steps 2 and 4:

```js
// node assets.js  —  produces every launch asset into ./assets
import { chromium } from 'playwright';
import fs from 'node:fs';

const OUT = 'assets';
const SCREENS = [
  { file: 'app-main.png',     url: 'http://localhost:3000/' },
  { file: 'app-settings.png', url: 'http://localhost:3000/settings' },
];

fs.mkdirSync(OUT, { recursive: true });
const browser = await chromium.launch();

// 1. Real UI, captured at 2x so it survives the downscale.
const page = await browser.newPage({
  viewport: { width: 1280, height: 800 },
  deviceScaleFactor: 2,
});
for (const s of SCREENS) {
  await page.goto(s.url, { waitUntil: 'networkidle' });
  await page.screenshot({ path: `${OUT}/${s.file}` });
}

// 2. Compose a 1270x760 slide around one of those captures.
const slide = (headline, sub, shot) => `
  <div id="slide" style="
    width:1270px; height:760px; box-sizing:border-box; padding:64px;
    display:flex; flex-direction:column; gap:40px; overflow:hidden;
    background:#f6f7f9; color:#111725;
    font:16px/1.5 ui-sans-serif, system-ui, 'Segoe UI', Roboto, Arial, sans-serif;">
    <div>
      <div style="font-size:56px; line-height:1.1; font-weight:700; letter-spacing:-.02em">${headline}</div>
      <div style="font-size:28px; line-height:1.45; color:#5b6675; margin-top:12px">${sub}</div>
    </div>
    <img src="${shot}" style="
      width:1142px; border:1px solid #e3e7ee; border-radius:14px;
      box-shadow:0 18px 44px rgba(17,23,37,.14)">
  </div>`;

const compose = await browser.newPage({ viewport: { width: 1270, height: 760 } });
await compose.setContent(slide('Your headline here', 'One supporting line, fifteen words at most.', `file://${process.cwd()}/${OUT}/app-main.png`));
await compose.locator('#slide').screenshot({ path: `${OUT}/gallery-01-hook-1270x760.png` });

await browser.close();
```

Keep the same script honest about its output — re-running it must overwrite
the same filenames, never accumulate `final-v3-new.png`.

The launch banners in §6 are produced the same way, and a working
implementation of them ships beside this file as **`banner.js`**: set the
values in its `CONFIG` — name, brand colour, mark, promise, link, date — or
pass `--config product.json`, and it writes all nine banners. Read it before
building your own; it is the design system in executable form, and it
already solves the parts that are easy to get wrong (the font swap, the
field derived from the hue, the headline measure, the vertical safe zone).

### 5.1 Filenames to deliver

```
assets/
  logo-240x240.png
  gallery-01-hook-1270x760.png
  gallery-02-core-flow-1270x760.png
  gallery-03-payoff-1270x760.png
  gallery-04-difference-1270x760.png
  gallery-05-control-1270x760.png
  gallery-06-start-1270x760.png
  social-coming-soon-1x1.png
  social-coming-soon-16x9.png
  social-live-1x1.png
  social-live-16x9.png
  social-rank-1x1.png
  social-rank-16x9.png
  MEDIA-MANIFEST.md
```

The number prefix is the upload order, and the upload order is the story
order. Do not shuffle them at the last minute. The `social-*` files are the
launch banners from §6; add `-9x16` versions of any of them when the launch
needs stories.

---

## 6. The launch banners

Three pictures that are not Product Hunt fields and are never uploaded to the
launch page. They go on X, LinkedIn, Instagram, Slack, Discord and in email,
and they are what most people will actually see of the launch.

| Banner | When it posts | Its one job |
|---|---|---|
| **Coming soon** | the week before, up to launch eve | make people want to be told the moment it is live |
| **Live** | launch morning, re-shared through the day | make the upvote the obvious next click |
| **Rank** | once the result is in | state the result and thank the people who voted |

**The standard is clean, minimal, high contrast.** A dark field lit by the
product's own colour, white type with one phrase in Product Hunt coral, and
the Product Hunt badge as the hero object. Nothing decorative. A banner is
finished when nothing more can be removed, and it must still never be flat:
the field always has light in it.

A runnable reference implementation ships beside this file as `banner.js`:
one config object at the top, nine PNGs out (three moments × three shapes).
Every value below is what it uses.

### 6.1 Sizes

| Shape | Size | Where it goes | Layout |
|---|---|---|---|
| Square | **1080 × 1080** | Instagram feed, LinkedIn, Facebook — **required** | stack |
| Landscape | **1600 × 900** | X, Slack, Discord, email, link previews — **required** | split |
| Vertical | **1080 × 1920** | Stories, Reels, Shorts, TikTok — when those are planned | stack |

Each shape is laid out on its own, never cropped from another. On the
vertical, Stories, Reels and TikTok draw their own interface over the **top
270 px and bottom 360 px**: nothing — not the name, not the link — goes there.

### 6.2 Colour: two sources, strict roles

Every colour on a banner comes from exactly one of two places, and each
source has one job.

**Product Hunt's colours — identical for every product:**

| Token | Value | Used for |
|---|---|---|
| `coral` | **#FF6154** | the one highlighted phrase, the P disc, the upvote triangle, the status dot |
| `tint` | **#FFF1EF** | the badge's right-hand panel |
| `tint-line` | **#F6D9D4** | the divider inside the badge |
| `ink` | **#0B0F19** | text on the white badge |
| `label` | **#8A90A0** | the small caps label on the badge |
| white | **#FFFFFF** | headline; 64% white for the sub-line; 50% for the link |

**The product's colour — taken from its mark:**

- It **lights the field**: the tint of the near-black background and the one
  glow behind the hero. That is what makes ten launches look like ten
  different products instead of ten copies of one poster.
- It **is never used as text.** A product colour as text on a field tinted
  with that same colour sinks into itself — purple "Live Now" on a purple
  field is the classic failure.
- The **mark keeps its real colours**, untouched, at the top of the banner.
  Purple stays purple, green stays green.
- A grey, black or white mark has no hue to give: use a cool slate,
  `H = 228, S = 20%`.

**Contrast floor, checked on every render:** headline white on the field
15:1 or better; coral on the field 5:1 or better; nothing that carries
meaning under 4.5:1. The field is kept at 5–9% lightness precisely so these
hold for every hue.

### 6.3 The field

Take the hue **H** and saturation **S** of the product's mark (S capped at
42%). Then:

```css
#banner {
  background:
    /* one glow of the product's colour, behind the hero */
    radial-gradient(ellipse 860px 600px at 50% 66%, hsla(H 88% 58% / .34), transparent 70%),
    /* the field itself: near-black, a breath of the hue, lifted at the top */
    radial-gradient(ellipse 130% 85% at 50% 0%, hsl(H S+6% 9%), hsl(H S% 5%) 72%);
}
```

The glow sits at **50% 66%** in the stack layouts (behind the badge) and
**75% 52%** in the split (behind the badge on the right).

Two quiet layers on top, both required:

- **A fine grid** — 1 px lines at 5.5% white on a 64 px pitch, masked with a
  radial fade from the glow so it is only visible near the hero. It gives the
  field structure without adding an object.
- **Grain** — an SVG `feTurbulence` noise tile at 6% opacity, `overlay`
  blend. A large gradient bands on a phone screen without it.

**What does not go on the field, ever:** confetti, hearts, sparkles, arrows,
ghosted icons, a second glow in another colour, a coral floor glow. Each of
these was tried and each produced a defect: ornaments collide with type in
one shape or another, a coral glow turns muddy brown on green and blue
fields, and an arrow or icon in a fixed colour fails on half the hues.

### 6.4 Layout

Five elements, always in this order, nothing else on the banner:

1. **Lockup** — the product's mark and its name.
2. **Status chip** — where the launch is in time.
3. **Headline** — with exactly one phrase in coral.
4. **Sub-line** — one line of support.
5. **The Product Hunt badge** — the hero object.

Plus the launch link, small, at the foot.

**Stack** (square and vertical): everything centred on one axis. Lockup
pinned to the top padding, link pinned to the bottom, and the block of
status, headline, sub-line and badge centred vertically between them.

**Split** (landscape): a two-column grid, `1fr auto`. Lockup top-left, link
bottom-left, status/headline/sub-line centred in the left column, and the
badge alone in the right column, vertically centred, with the glow behind it.
The badge sets its own width; the copy takes what is left.

| Shape | Scale `s` | Padding |
|---|---|---|
| 1080 × 1080 | 1 | 84 px top/bottom, 80 px sides |
| 1600 × 900 | 1 | 88 px top/bottom, 104 px sides, 72 px column gap |
| 1080 × 1920 | 1.3 | **270 px top, 360 px bottom** (the safe zone), 104 px sides |

Every length in §6.5 is written for the 1080 square and multiplied by `s`.

### 6.5 Components

**Lockup.** The mark at 56 × 56 with a 13 px corner radius, 16 px gap, the
name in white at 34 px, weight 700, tracking −0.02em.

**Status chip.** A pill: 7% white fill, 1 px border at 14% white, padding
10 px 20 px 10 px 16 px. Inside, a 10 px coral dot with a soft coral halo,
then the status in capitals at 19 px, weight 600, tracking +0.16em, 90%
white. 30 px below it, the headline.

**Headline.** 84 px (80 px in the split), weight 800, line-height 1.05,
tracking −0.03em, white, `text-wrap: balance`. Maximum measure **780 px**
(620 px in the split), so the same headline breaks at the same place in every
shape and for every product: *Launching on / Product Hunt*,
*#7 Product / of the Day*. Exactly **one phrase** is coral — the name of the
place or the result. Never a gradient through the type: it loses contrast at
the very word that matters.

**Sub-line.** 28 px, weight 400, line-height 1.4, 64% white, balanced,
20 px below the headline. One line in the square; may balance onto two in
the split.

**The Product Hunt badge** — the hero, and the only white object on the
banner:

- 700 × 150 px, white, 22 px radius, `max-width: 100%`.
- Shadow: a 1 px ring at 10% white, `0 30px 70px -8px rgba(0,0,0,.7)`, and
  a 120 px glow in the product's colour at 12%.
- **Left:** the Product Hunt mark — coral disc, white P — at 78 px, 20 px
  gap, then two lines: a small caps label (15 px, 700, +0.16em, `label`) and
  **Product Hunt** (42 px, 800, −0.025em, `ink`).
- **Right:** a 168 px panel in `tint` with a 1 px `tint-line` divider. It
  shows either the upvote triangle (30 × 26, coral, softened corners) over
  the vote count (42 px, 800, `ink`), or, before launch, the month in coral
  caps (17 px) over the day (48 px, 800).

**Link.** 22 px, weight 500, 50% white, at the foot.

### 6.6 The three moments

Status, headline, sub-line and badge label must each say **something
different**. "Live now" on the chip, "We're live" in the headline and "Live
on" on the badge is the same sentence three times.

| | Status chip | Headline (coral in brackets) | Sub-line | Badge label | Badge right |
|---|---|---|---|---|---|
| **Coming soon** | COMING SOON | Launching on [Product Hunt] | date · time, PT | GET NOTIFIED ON | month / day |
| **Live** | LAUNCH DAY | We're live on [Product Hunt] | the product's promise, ≤ 7 words | UPVOTE US ON | ▲ votes |
| **Rank** | FINAL RESULTS | [#7] Product of the Day | Thank you to everyone who upvoted *Name*. | FEATURED ON | ▲ votes |

The vote count and the rank are the real ones. Before there are any, the
count shows an em dash, and the rank banner is not made at all. "Product of
the Day" is only written when the product placed in the day's ranking; a
weekly or monthly result uses those words instead.

### 6.7 Type

One family: **Inter**, weights 400–800, with `ss01` and `cv11` on. Load it
with `display=block` and wait for `document.fonts.ready` before the
screenshot, or a fallback face ships unnoticed. If the product's own brand
typeface is a clean grotesk, it may replace Inter; nothing else changes.

| Role | Size (square) | Weight | Tracking |
|---|---|---|---|
| Headline | 84 px | 800 | −0.03em |
| Badge name | 42 px | 800 | −0.025em |
| Vote count / day | 42 / 48 px | 800 | −0.02em |
| Product name | 34 px | 700 | −0.02em |
| Sub-line | 28 px | 400 | 0 |
| Link | 22 px | 500 | +0.01em |
| Status chip | 19 px | 600, caps | +0.16em |
| Badge label | 15 px | 700, caps | +0.16em |

The badge label is the only text allowed below 19 px, and the badge must
read without it.

### 6.8 Producing them

Same method as §5: compose in HTML and CSS at the exact pixel size,
screenshot the element, never the viewport. One command rebuilds all nine.

```js
for (const moment of ['coming-soon', 'live', 'rank']) {
  for (const [name, shape] of Object.entries(SHAPES)) {
    const page = await browser.newPage({ viewport: { width: shape.w, height: shape.h } });
    await page.setContent(banner(config, moment, name));   // one template, two layouts
    await page.evaluate(() => document.fonts.ready);       // never shoot mid font-swap
    await page.locator('#banner').screenshot({ path: `${OUT}/social-${moment}-${name}.png` });
    await page.close();
  }
}
```

Adapting it to a product is a handful of values: its name, its brand colour,
its mark, its one-line promise, the launch link, the date and, later, the
real votes and rank. Everything else is the system and stays put — which is
exactly why a set made this way looks consistent from one launch to the next
and still unmistakably belongs to each product.

**Before calling the set done, render it for at least two other hues** —
say a green and a purple — and look at all of them side by side. A rule that
only works for one colour is not a rule.

---

## 7. Video and demo

Both are optional and both move a launch more than a sixth gallery slide.

- **Video** — a link, not an upload. 30 to 90 seconds, the product doing
  the thing in the first 10. A clean screen recording with a human voice
  beats a produced trailer. No intro bumper. Captions, because most people
  watch it muted.
- **Demo** — a link to a clickable walkthrough, so someone can try the
  interface without signing up.

Check both links in a signed-out, cookie-free window before launch day. A
video set to Unlisted is fine; one set to Private is a dead field.

---

## 8. Quality control, before anything is uploaded

Dimensions and files

- [ ] Logo is exactly 240 × 240, square, under 2 MB, JPG/PNG/GIF.
- [ ] Every gallery image is exactly 1270 × 760.
- [ ] No SVG anywhere. No PDF. No 0-byte or truncated file.
- [ ] At least 1 gallery image, 3 or more if you want the strong page.
- [ ] 8 gallery images or fewer.
- [ ] Each banner exists at 1080 × 1080 and 1600 × 900, laid out rather than
      cropped from another, with the vertical where stories are planned.

Content

- [ ] Every screen is from the shipped build, at its true aspect ratio.
- [ ] Every claim on every image is true of the product today.
- [ ] Beta, paid or planned features are labelled as such.
- [ ] No real personal data, customer data, email addresses, API keys,
      tokens or internal URLs in any capture.
- [ ] No competitor marks, no borrowed stock art, no invented badges or
      ratings. No award is claimed that has not been won.
- [ ] Slide 1 makes sense entirely on its own.
- [ ] The banners read as one set: same field, same type scale, same badge —
      only the status, the headline, the sub-line and the badge's right
      panel differ.
- [ ] Status chip, headline and badge label each say something different.
- [ ] Nothing on the field but the five elements and the link: no confetti,
      hearts, sparkles, arrows or ghost icons.
- [ ] The product's colour appears only in its mark, the field tint and the
      glow — never as text.
- [ ] The mark is in its real brand colours, unaltered.
- [ ] The same headline breaks at the same place in every shape.
- [ ] Vertical: the name and the link sit inside the safe zone — 270 px
      clear at the top, 360 px at the bottom.
- [ ] The vote count and the rank are the real ones, or absent.
- [ ] The live banner's link opens the launch page in a signed-out window,
      and the coming-soon banner carries no link that is still a 404.

Legibility

- [ ] Logo still readable at 40 × 40, on white and on near-black.
- [ ] Smallest type on any slide is 28 px or larger.
- [ ] Every slide checked at phone width, not only at full size.
- [ ] Banner headlines readable in a phone timeline, around 380 px wide,
      and nothing that matters sits outside the centre 1200 × 628.
- [ ] Headline white on the field at 15:1 or better, coral at 5:1 or better.
- [ ] Spelling and the product's own capitalisation checked on every image.

Rebuildability

- [ ] One command regenerates every asset.
- [ ] Demo-data seed is committed.
- [ ] `MEDIA-MANIFEST.md` lists each file, what it shows and where it goes.

---

## 9. Where each file goes in the launch editor

| Field in the editor | File |
|---|---|
| **Logo** box, next to the product name | `logo-240x240.png` |
| **Add images** (launch media) | `gallery-01…` through `gallery-06…`, **in that order** |
| **Add video** | the video link |
| **Add demo** | the demo link |
| *(nowhere — they are for posting)* | `social-coming-soon-*`, `social-live-*`, `social-rank-*` |

Product Hunt will not let a launch be scheduled until the logo and at least
one gallery image are in place, along with the name, tagline, description,
launch tags and your maker/hunter role.

If you are uploading through automation rather than by hand: in the live
form both uploaders are unnamed `input[type="file"]` elements, and the only
thing separating them is `multiple` — the gallery input has it, the logo
input does not. Match on that, set the files on the input directly, and
never click the upload area: the whole region sits under an invisible file
input and a click opens a native file dialog that blocks the page.

---

## 10. What this skill will not do

- Invent a feature, a screen, a metric, a rating or a testimonial.
- Reuse another product's assets, headlines or screenshots.
- Dress a mock-up as a real interface.
- Put a competitor's mark into an asset, or arrange Product Hunt's branding
  to suggest an endorsement, a ranking or an award that was not given. The
  official badge from your own launch page, used unmodified on a share
  banner, is the one legitimate use.
- Claim an asset was verified when it was not.

---

## 11. Re-check these before a launch you care about

Product Hunt changes the editor and these numbers with it. Before trusting
the table in §1, open:

- Product Hunt Help Center, *Launch Guide* → **"4. Build your product
  page"** — the logo and gallery sizes, the required list and the
  "make it stand out" list come from here.
- The **live submission editor itself** — the one source that cannot be out
  of date. The uploader's own `accept` attribute is the real format list.

Then change §1, change the date on it, and say in your handover which
numbers you confirmed and when.
