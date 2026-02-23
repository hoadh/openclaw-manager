# Design Guidelines - OpenClaw Manager

**Target:** macOS 14+ (Sonoma) | **Framework:** SwiftUI | **Style:** Native macOS

## Layout
- **Pattern:** NavigationSplitView, 2-column (sidebar + detail)
- **Window default:** 1200x800px, min 900x600px
- **Sidebar width:** 220-260px, collapsible
- **Content padding:** 20px

## Colors (System)
| Token | Light | Usage |
|-------|-------|-------|
| `accent` | `#007AFF` | Primary actions, links, selection |
| `green` | `#34C759` | Online, success, healthy |
| `red` | `#FF3B30` | Offline, error, destructive |
| `yellow` | `#FFCC00` | Connecting, warning |
| `sidebarBg` | `#F5F5F5` | Sidebar background |
| `contentBg` | `#FFFFFF` | Detail area background |
| `cardBg` | `#F9F9F9` | Card surfaces |
| `border` | `#E5E5E5` | Dividers, card borders |
| `textPrimary` | `#1D1D1F` | Headings, primary text |
| `textSecondary` | `#86868B` | Labels, secondary text |

Use SwiftUI system colors (`.blue`, `.green`, `.red`, `.yellow`) for automatic dark mode support.

## Typography
| Style | Font | Size | Weight |
|-------|------|------|--------|
| Window title | System (SF Pro) | 20px | Semibold |
| Section header | System | 13px | Semibold, uppercase, secondary color |
| Body | System | 13px | Regular |
| Caption | System | 11px | Regular, secondary color |
| Monospace | SF Mono | 12px | Regular (JSON editor, session IDs) |

Use `-apple-system, BlinkMacSystemFont` in wireframes. In SwiftUI, use `.font(.system(...))`.

## Spacing
| Token | Value | Usage |
|-------|-------|-------|
| `xs` | 4px | Inline icon gaps |
| `sm` | 8px | List item padding, compact spacing |
| `md` | 12px | Card internal padding, form gaps |
| `lg` | 16px | Section gaps |
| `xl` | 20px | Content area padding |

## Components

**Status Indicator:** 8px circle, fill color = connection state. SF Symbol: `circle.fill`.

**Host List Item:** Row with status dot + hostname + subtitle (IP/method). Selected state: accent bg + white text.

**Section Picker:** Segmented control or vertical list below host list. Items: Dashboard, Configuration, Sessions. SF Symbols: `gauge`, `gearshape`, `message`.

**Cards:** `cardBg` background, 8px corner radius, 1px `border` stroke. No drop shadow (flat macOS style).

**Form Controls:** Native SwiftUI `TextField`, `Picker`, `Toggle`, `SecureField`. Group with `Form { Section { } }`.

**Sheets:** Modal `.sheet()` modifier, 480px width max. Standard Save/Cancel button bar at bottom.

**Popovers:** `.popover()` modifier, max 280px wide. Dismiss on outside click.

**Chat Bubbles:** Outgoing = accent bg + white text, right-aligned. Incoming = `cardBg` + primary text, left-aligned. Max width 70%. 12px radius.

## Iconography
Use SF Symbols exclusively. Key icons:
- `desktopcomputer` - host
- `circle.fill` - status dot
- `gauge` - dashboard
- `gearshape` - configuration
- `message` - sessions
- `plus` - add host
- `arrow.clockwise` - reconnect
- `doc.text` - raw JSON
- `magnifyingglass` - search
- `paperplane.fill` - send message

## Interaction Patterns
- **Selection:** Single-select in host list and session list
- **Navigation:** Sidebar selection drives detail content; no back buttons
- **Destructive actions:** Require confirmation (`.confirmationDialog`)
- **Loading states:** `ProgressView()` spinner inline, never blocking
- **Empty states:** Centered illustration + message + action button

## Accessibility
- All interactive elements must be keyboard-navigable
- Minimum 4.5:1 contrast ratio for text
- VoiceOver labels on all controls
- Respect `prefers-reduced-motion` for animations
