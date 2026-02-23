---
title: "Phase 7 - Polish & Distribution"
status: pending
priority: P2
effort: 4h
---

# Phase 7: Polish & Distribution

> **Context:** [plan.md](./plan.md) | **Prev:** [Phase 6](./phase-06-session-chat.md)

## Overview

Final polish: app icon, menu bar extras, keyboard shortcuts, error handling improvements, DMG packaging, Developer ID code signing, and Apple notarization for direct distribution.

## Key Insights

- Non-App Store distribution requires Developer ID + notarization (not Mac App Store certificate)
- DMG is simplest distribution format for macOS (drag-to-Applications)
- `create-dmg` or `hdiutil` for DMG creation
- Notarization via `notarytool` (replaces deprecated `altool`)
- Menu bar integration: optional status item showing connected host count
- Keyboard shortcuts: Cmd+N (new host), Cmd+1/2/3 (switch sections), Cmd+R (refresh), Cmd+S (apply config)

## Requirements

- App icon (1024x1024 AppIcon set)
- Standard macOS menu bar items (File, Edit, View, Window, Help)
- Keyboard shortcuts for common actions
- Global error handling (alert/toast for network errors)
- DMG installer with background image + Applications symlink
- Code signed with Developer ID
- Notarized for Gatekeeper bypass
- Proper Info.plist metadata (version, bundle ID, minimum OS)

## Architecture & Code Structure

```
OpenClawManager/
├── Assets.xcassets/
│   ├── AppIcon.appiconset/             # App icon (1024x1024 source)
│   └── AccentColor.colorset/
├── App/
│   ├── OpenClawManagerApp.swift         # Updated: menu commands + MenuBarExtra
│   └── AppCommands.swift                # Custom menu bar commands
├── Views/
│   └── Shared/
│       ├── ErrorBanner.swift            # Dismissable error banner
│       └── ToastOverlay.swift           # Transient success/error toast
├── Info.plist
├── OpenClawManager.entitlements
└── Scripts/
    ├── build-release.sh                 # Build + archive + sign
    ├── create-dmg.sh                    # DMG packaging
    └── notarize.sh                      # Notarization submission + stapling
```

## Implementation Steps

### Step 1: App commands and keyboard shortcuts

**File: `App/AppCommands.swift`**

```swift
import SwiftUI

struct AppCommands: Commands {
    @Environment(AppViewModel.self) private var appViewModel

    var body: some Commands {
        // Replace default "New" with "New Host"
        CommandGroup(replacing: .newItem) {
            Button("New Host...") {
                NotificationCenter.default.post(name: .showAddHost, object: nil)
            }
            .keyboardShortcut("n", modifiers: .command)
        }

        // View menu: section switching
        CommandMenu("Navigate") {
            Button("Dashboard") { appViewModel.selectedSection = .dashboard }
                .keyboardShortcut("1", modifiers: .command)
            Button("Configuration") { appViewModel.selectedSection = .configuration }
                .keyboardShortcut("2", modifiers: .command)
            Button("Sessions") { appViewModel.selectedSection = .sessions }
                .keyboardShortcut("3", modifiers: .command)
            Divider()
            Button("Refresh") {
                NotificationCenter.default.post(name: .refreshData, object: nil)
            }
            .keyboardShortcut("r", modifiers: .command)
        }

        // Connection menu
        CommandMenu("Connection") {
            Button("Connect") {
                NotificationCenter.default.post(name: .connectHost, object: nil)
            }
            .keyboardShortcut("k", modifiers: .command)
            Button("Disconnect") {
                NotificationCenter.default.post(name: .disconnectHost, object: nil)
            }
            .keyboardShortcut("k", modifiers: [.command, .shift])
        }
    }
}

extension Notification.Name {
    static let showAddHost = Notification.Name("showAddHost")
    static let refreshData = Notification.Name("refreshData")
    static let connectHost = Notification.Name("connectHost")
    static let disconnectHost = Notification.Name("disconnectHost")
}
```

### Step 2: Updated app entry with commands

**File: `OpenClawManagerApp.swift` (updated)**

```swift
@main
struct OpenClawManagerApp: App {
    @State private var appViewModel = AppViewModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(appViewModel)
        }
        .defaultSize(width: 1000, height: 700)
        .commands {
            AppCommands()
        }
    }
}
```

### Step 3: Error handling overlay

**File: `Views/Shared/ErrorBanner.swift`**

```swift
import SwiftUI

struct ErrorBanner: View {
    let message: String
    let onDismiss: () -> Void

    var body: some View {
        HStack {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.yellow)
            Text(message)
                .font(.callout)
            Spacer()
            Button(action: onDismiss) {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(10)
        .background(.red.opacity(0.1))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .padding(.horizontal)
    }
}
```

### Step 4: Entitlements

**File: `OpenClawManager.entitlements`**

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>com.apple.security.app-sandbox</key>
    <false/>
    <key>com.apple.security.network.client</key>
    <true/>
</dict>
</plist>
```

Sandbox disabled; network client entitlement retained for clarity.

### Step 5: Info.plist

```xml
<key>CFBundleName</key>
<string>OpenClaw Manager</string>
<key>CFBundleIdentifier</key>
<string>com.openclaw.manager</string>
<key>CFBundleVersion</key>
<string>1</string>
<key>CFBundleShortVersionString</key>
<string>1.0.0</string>
<key>LSMinimumSystemVersion</key>
<string>14.0</string>
<key>LSApplicationCategoryType</key>
<string>public.app-category.developer-tools</string>
```

### Step 6: Build and archive script

**File: `Scripts/build-release.sh`**

```bash
#!/bin/bash
set -euo pipefail

SCHEME="OpenClawManager"
ARCHIVE_PATH="build/OpenClawManager.xcarchive"
EXPORT_PATH="build/export"
TEAM_ID="${TEAM_ID:?Set TEAM_ID env var}"

# Clean build
xcodebuild clean -scheme "$SCHEME" -configuration Release

# Archive
xcodebuild archive \
    -scheme "$SCHEME" \
    -configuration Release \
    -archivePath "$ARCHIVE_PATH" \
    DEVELOPMENT_TEAM="$TEAM_ID" \
    CODE_SIGN_IDENTITY="Developer ID Application"

# Export
xcodebuild -exportArchive \
    -archivePath "$ARCHIVE_PATH" \
    -exportPath "$EXPORT_PATH" \
    -exportOptionsPlist ExportOptions.plist

echo "Exported to $EXPORT_PATH"
```

### Step 7: DMG creation script

**File: `Scripts/create-dmg.sh`**

```bash
#!/bin/bash
set -euo pipefail

APP_PATH="build/export/OpenClaw Manager.app"
DMG_NAME="OpenClawManager-$(defaults read "$APP_PATH/Contents/Info" CFBundleShortVersionString).dmg"
DMG_PATH="build/$DMG_NAME"

# Create DMG with Applications symlink
hdiutil create -volname "OpenClaw Manager" \
    -srcfolder "$APP_PATH" \
    -ov -format UDZO \
    "$DMG_PATH"

# For prettier DMG with background + positioning, use create-dmg tool:
# npx create-dmg "$APP_PATH" build/ --overwrite

echo "DMG created: $DMG_PATH"
```

### Step 8: Notarization script

**File: `Scripts/notarize.sh`**

```bash
#!/bin/bash
set -euo pipefail

DMG_PATH="${1:?Usage: notarize.sh <dmg-path>}"
APPLE_ID="${APPLE_ID:?Set APPLE_ID env var}"
TEAM_ID="${TEAM_ID:?Set TEAM_ID env var}"
KEYCHAIN_PROFILE="${KEYCHAIN_PROFILE:-notarization}"

# Submit for notarization
xcrun notarytool submit "$DMG_PATH" \
    --apple-id "$APPLE_ID" \
    --team-id "$TEAM_ID" \
    --keychain-profile "$KEYCHAIN_PROFILE" \
    --wait

# Staple
xcrun stapler staple "$DMG_PATH"

echo "Notarized and stapled: $DMG_PATH"
```

Pre-requisite: Store credentials via `xcrun notarytool store-credentials notarization --apple-id ... --team-id ... --password ...`

### Step 9: App icon

- Create 1024x1024 PNG with OpenClaw branding (claw/gateway motif)
- Generate AppIcon.appiconset with all required sizes via `iconutil` or asset catalog
- Place in `Assets.xcassets/AppIcon.appiconset/`

### Step 10: Final error handling pass

- Wrap all async calls in views with do/catch
- Surface errors via ErrorBanner at top of detail view
- Connection errors shown in sidebar via HostRowView status
- Network timeout messages user-friendly (not raw URLError)

## Todo Checklist

- [ ] Create `AppCommands` with keyboard shortcuts
- [ ] Add commands to app Scene
- [ ] Build `ErrorBanner` component
- [ ] Build `ToastOverlay` for transient notifications
- [ ] Add error handling to all view models (user-friendly messages)
- [ ] Create app icon (1024x1024 source + asset catalog)
- [ ] Configure `Info.plist` (bundle ID, version, category)
- [ ] Configure `OpenClawManager.entitlements` (sandbox disabled)
- [ ] Write `build-release.sh` (archive + export)
- [ ] Write `create-dmg.sh` (DMG packaging)
- [ ] Write `notarize.sh` (notarytool + stapler)
- [ ] Create `ExportOptions.plist` for Developer ID export
- [ ] Test: full build -> archive -> sign -> DMG -> notarize flow
- [ ] Test: DMG opens, drag-to-Applications works
- [ ] Test: Gatekeeper accepts notarized app
- [ ] Test: all keyboard shortcuts functional
- [ ] Final pass: remove debug prints, clean warnings

## Success Criteria

- App has proper icon displayed in Dock and Finder
- All keyboard shortcuts work (Cmd+N, Cmd+1/2/3, Cmd+R, Cmd+S, Cmd+K)
- Errors display as banners (not crashes or silent failures)
- DMG installs cleanly via drag-to-Applications
- Gatekeeper allows launch without security warnings
- No compiler warnings in Release build

## Risk Assessment

| Risk | Impact | Mitigation |
|------|--------|------------|
| Developer ID certificate not available | Blocker | Must be enrolled in Apple Developer Program ($99/yr) |
| Notarization rejects unsigned frameworks | Medium | Ensure all code signed; no unsigned dylibs |
| DMG layout differs across macOS versions | Low | Use simple layout (app + Applications symlink) |
| Hardened Runtime breaks SSH Process spawning | Medium | Test with hardened runtime enabled; may need `com.apple.security.cs.allow-unsigned-executable-memory` |

## Security Considerations

- Hardened Runtime enabled (required for notarization)
- No embedded credentials in binary
- App-specific password for notarization stored in Keychain (not in scripts)
- Remove all NSLog/print of sensitive data before release
- Consider `com.apple.security.cs.disable-library-validation` only if loading external plugins

## Unresolved Questions

- Will hardened runtime + non-sandboxed entitlements pass notarization? (Likely yes for Developer ID, but test early.)
- App-specific password vs API key for notarytool? (Both work; API key recommended for CI.)
