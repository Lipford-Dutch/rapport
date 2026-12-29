# rapport design assets

Staged raw assets for the rapport design system (`docs/DESIGN.md`, updated
2026-12-03 before M0). Once M0 generates the Rails app, install each asset at
its target path below.

| Staged source | Rails target path | Milestone / notes |
|---|---|---|
| none (see `docs/DESIGN.md` §7) | `app/assets/stylesheets/tokens.css` | M0. Source of truth for color, type, spacing, radius, and motion tokens (light and dark). |
| `docs/design/components.css` | `app/assets/stylesheets/` (split by area) | M0–M5. Base, buttons, forms, and shell at M0–M1; stage bar, composer, timeline, deal board, and tasks at M2; grouped custom fields at M3; saved views and pack preview at M4; CSV import stepper at M5. Zero hex colors; every color comes from `tokens.css`. |
| `docs/design/fonts/HankenGrotesk-Variable.woff2`, `docs/design/fonts/OFL.txt` | `app/assets/fonts/` | M0. Self-hosted Hanken Grotesk variable font (Latin subset, weights 100–900, SIL OFL). |
| `docs/design/icons/*.svg`, `docs/design/icons/LICENSE` | `app/assets/images/icons/` | M0. Lucide 0.460.0 (ISC), rendered inline via an `icon` helper so `currentColor` works. |
| `docs/design/app-icon/icon.svg`, `docs/design/app-icon/icon.png` | `public/icon.svg`, `public/icon.png` | M0. Replaces the Rails default app icons. |
| `docs/design/app-icon/icon-192.png`, `icon-maskable.png`, `apple-touch-icon.png` | `public/` | M0. Web app manifest and touch icons. |
| `docs/design/logo/rapport-mark.svg`, `rapport-mark-on-dark.svg`, `rapport-mark-white.svg` | `app/assets/images/logo/` | M1. `rapport-mark.svg` renders inline before the sidebar wordmark at 24px (`fill: var(--brand)`); `rapport-mark-white.svg` sits on brand fills. |
| `docs/design/logo/rapport-logo.svg`, `rapport-logo-on-dark.svg` | `app/assets/images/logo/` | M1. Sign-in and first-run owner setup screens (`rapport-logo-on-dark.svg` in dark theme), plus repository README. |

No asset or style here is specific to one trade, and a pack ships no icons or
stylesheets.
