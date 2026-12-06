# Website

The marketing page for the app: one static page, no build step, no
dependencies, no requests to anyone else's servers.

```
website/
  index.html        the page (all copy lives here)
  css/tokens.css    brand tokens: the only file to change for a new look
  css/site.css      layout and components, written against the tokens
  js/site.js        light/dark toggle and the reader demo (optional)
  tools/bundle.py   joins everything into one file for previews
```

Preview it: `python3 -m http.server -d website 8000`, then open
http://localhost:8000. One-file copy: `python3 website/tools/bundle.py out.html`.

**It is not published anywhere yet.** The Pages workflow publishes `web/`
only (the tracker sign-in page). Where this goes (address, domain) is
John's call.

## Changing the look

The design is expected to change once the logo is final, so everything
visual is a token in `css/tokens.css`:

1. **Brand**: the four palette colors, the font stacks, radii and widths.
2. **Roles**: ground, text, rules, accent, button, headline emphasis, and the
   colors of the drawn devices and pages. Dark is the default; the two light
   blocks (system setting and the page's own toggle) must stay identical.

The values follow the app's color tokens (project files
`design/colors/tokens.json`, brandSurfaces set), so the site and the app
change together: violet marks what you can tap, orange is the accent.

`site.css` names roles only, never a brand color or a literal color. To
re-skin: edit the brand values, then check each role still passes contrast
(body text 4.5:1, large text and control borders 3:1) in dark and light.
Soft Violet on Deep Midnight is 4.3:1, so it is used for graphics, not for
body-size text.

No gradients (John, 2026-12-04: they read as "gamer-y"). Flat brand colors
only: violet for things you can tap, orange for reading progress and small
accents.

The logo is the final v6.40 Medium set. Take every file from the untouched
handoff zip (project files `design/logo/handoff-zips/Ato_logo_v6_40_handoff.zip`,
folder `v6_40/Medium/`), not from `design/logo/ato-brand-package/files/`: the
project-files mount adds a C2PA block to images saved there. Guide:
`design/logo/ato-brand-package/BRAND_GUIDE.md`. `brand/` keeps version-free
names, so a new logo version replaces file contents and nothing else changes:

| `brand/` file | From the zip |
|---|---|
| `Ato_Mark_ato_only.svg`, `Ato_Mark_ato_only_LIGHT.svg` | `brand/Ato_Mark_ato_only(_LIGHT)_v6_40.svg` |
| `Ato_Wordmark.svg`, `Ato_Wordmark_LIGHT.svg` | `brand/Ato_Wordmark(_LIGHT)_v6_40.svg` |
| `favicon.ico`, `favicon.svg`, `favicon-16.png`, `favicon-32.png`, `apple-touch-icon.png` | `web/` (same names) |

Header: `Ato_Mark_ato_only` at 35 px tall; footer: `Ato_Wordmark` at 64 px
(56 px minimum); `_LIGHT` files on the light theme. No hover effect on the
logo; focus is a 2 px outline in the link colour. Ship
`brand/FONT_LICENSE_Zen_Kaku_Gothic_New_OFL.txt` with the logo files (READER is
Zen Kaku Gothic New; the "ato" lettering is John's own and needs no credit).

Icons are Panel glyphs, our own set (project files `design/icons/panel-v2-violet/`):
24 px grid, 2 px square-ended strokes, mitred joins, drawn inline at 22 px in
the link violet. The theme switch uses `panel-brightness`. Panel keeps
chevrons as system marks in the app, so the page-turn chevrons are drawn here
with Panel's arrowhead construction (45° arms, as in `panel-undo`). Never use
SF Symbols or a third-party icon set on the site.

Type: DM Serif Display for headings, Zen Kaku Gothic New for text, both
SIL OFL 1.1, self-hosted in `fonts/` as subsets (Latin plus the few Japanese
characters on the page). If new non-Latin characters are added to the page,
rebuild the subsets with `pyftsubset` from the Google Fonts sources.

## Content rules

- Feature claims come from `docs/features/features.csv`. Only shipped
  features are stated as present; open, planned and not-planned rows go in
  the Roadmap section. Update the page when a feature PR changes the story.
- Every device and page on the site is drawn in CSS. No screenshots until
  John says "release ready", no real manga covers or titles, and nothing
  AI-generated, ever.
- The one Japanese sample line is the opening of 吾輩は猫である (Natsume
  Sōseki, 1905), public domain.
- No real logos of other products; server names appear as text.
- No analytics, cookies, web fonts or third-party scripts. The only thing
  stored is the reader's light/dark choice, in their own browser.

## Checks before changing it

Phone (390 px) and desktop (1280 px), dark and light, no sideways scroll;
keyboard: Tab reaches every control with a visible focus ring, arrow keys
turn pages while the demo controls have focus; the page reads fully with
JavaScript off (the demo controls and theme button only appear with it).
