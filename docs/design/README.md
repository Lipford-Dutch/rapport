# rapport assets

Built 2026-12-03 against main@2c9df9c (plans only, no code yet). Review in the
rapport design system first.

| Here | Goes to (in the repo) |
|---|---|
| `DESIGN.md` | `docs/DESIGN.md`, with a line for it under Pointers in `AGENTS.md`, written like the other pointers there |
| `DESIGN.md` section 7 | `app/assets/stylesheets/tokens.css` at M0 |
| `components.css` | `app/assets/stylesheets/`, split by area as milestones build each part (it has no hex values; colors come from `tokens.css`) |
| `fonts/HankenGrotesk-Variable.woff2`, `fonts/OFL.txt` | `app/assets/fonts/`. Latin subset, weights 100 to 900 |
| `icons/*.svg`, `icons/LICENSE` | `app/assets/images/icons/`, rendered inline by an `icon` helper so `currentColor` works. Lucide 0.460.0, ISC |
| `app-icon/icon.svg`, `app-icon/icon.png` | `public/icon.svg`, `public/icon.png` (replace the Rails defaults) |
| `app-icon/icon-192.png`, `icon-maskable.png`, `apple-touch-icon.png` | `public/`, for the web app manifest |
| `logo/rapport-mark.svg` | Inline before the wordmark in the sidebar, 24px, `fill` set to `var(--brand)` |
| `logo/rapport-logo.svg`, `-on-dark` | Sign-in page, README |
| `logo/rapport-mark-white.svg` | On a brand fill |

No icon here is specific to one trade, and a pack ships no icons.
