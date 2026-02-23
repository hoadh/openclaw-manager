import SwiftUI

@main
struct OpenClawManagerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var appViewModel = AppViewModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(appViewModel)
        }
        .defaultSize(width: 1100, height: 750)
    }
}

/// Ensures the app activates as a foreground GUI application (required for SPM executables)
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }
}

struct ContentView: View {
    @Environment(AppViewModel.self) private var appViewModel

    var body: some View {
        NavigationSplitView {
            SidebarView()
        } detail: {
            ContentRouterView()
        }
        .sheet(isPresented: Binding(
            get: { appViewModel.showingAddHost },
            set: { appViewModel.showingAddHost = $0 }
        )) {
            AddHostSheet()
                .environment(appViewModel)
        }
        .sheet(item: Binding(
            get: { appViewModel.editingHost },
            set: { appViewModel.editingHost = $0 }
        )) { host in
            AddHostSheet(editingHost: host)
                .environment(appViewModel)
        }
        .alert("Error", isPresented: Binding(
            get: { appViewModel.errorMessage != nil },
            set: { if !$0 { appViewModel.errorMessage = nil } }
        )) {
            Button("OK") { appViewModel.errorMessage = nil }
        } message: {
            if let msg = appViewModel.errorMessage {
                Text(msg)
            }
        }
    }
}
