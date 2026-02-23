# Design Guidelines & Wireframes - OpenClaw Manager

**Date:** 2026-02-23 | **Status:** Complete

## Deliverables

### 1. Design Guidelines
- **File:** `/docs/design-guidelines.md` (89 lines)
- Covers: layout, colors, typography, spacing, components, iconography, interactions, accessibility
- Uses macOS system colors mapped to SwiftUI equivalents
- SF Symbols icon set for all iconography

### 2. Wireframes (5 files + shared CSS)

| File | View | Key Components |
|------|------|----------------|
| `index.html` | Navigation hub | Links to all wireframes |
| `dashboard.html` | Main dashboard | Gateway status card, 4 metric cards, channel list, connection popover |
| `configuration.html` | Config editor | 5 expandable sections (Channels, Models, Agents, Sessions, ACL), Raw JSON toggle with working switch |
| `sessions.html` | Session browser | Session list with search/filter, chat conversation with bubbles, send message input |
| `add-host.html` | Add host modal | Connection method picker (SSH/Direct/Tailscale), form fields, test connection with animated result |
| `shared.css` | Shared styles | All common macOS-native styles, reusable component classes |

### 3. Design Decisions

- **Sidebar structure:** Host list on top, section picker on bottom -- mirrors Xcode/System Settings pattern where primary navigation is contextual to selected item
- **Session view uses 3-panel layout:** Sidebar + session list + chat detail, similar to Messages.app
- **Configuration uses expandable sections** (DisclosureGroup) rather than tabs -- reduces click depth, shows all sections at a glance
- **Connection method picker** uses card-style radio group rather than dropdown -- makes the 3 options visually distinct and scannable
- **Chat bubbles** follow iMessage convention: blue outgoing, gray incoming
- **Raw JSON toggle** enables power users to edit config directly; form view is default for discoverability

### 4. SwiftUI Implementation Notes

Annotations embedded in wireframe HTML comments map to SwiftUI patterns:
- `NavigationSplitView` for 2-column layout
- `DisclosureGroup` for expandable config sections
- `.sheet()` modifier for Add Host modal
- `.popover()` modifier for connection status
- `Form { Section { } }` for config form controls
- `@Observable` state drives all reactive updates
- `ScrollView + LazyVStack` for chat messages with alignment

## File Structure

```
docs/
  design-guidelines.md        # Design tokens & patterns
  wireframes/
    index.html                 # Wireframe navigation
    dashboard.html             # Dashboard view
    configuration.html         # Configuration editor
    sessions.html              # Sessions & chat
    add-host.html              # Add/edit host modal
    shared.css                 # Shared macOS-native styles
```
