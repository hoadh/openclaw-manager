import SwiftUI

struct SidebarView: View {
    @Environment(AppViewModel.self) private var appViewModel

    var body: some View {
        @Bindable var vm = appViewModel
        List(selection: $vm.selectedHostID) {
            Section("Hosts") {
                if vm.hostStore.hosts.isEmpty {
                    Text("No hosts configured")
                        .foregroundStyle(.secondary)
                        .font(.callout)
                } else {
                    ForEach(vm.hostStore.hosts) { host in
                        HostRowView(host: host)
                            .tag(host.id)
                            .contextMenu {
                                Button("Connect") { vm.connect(hostID: host.id) }
                                Button("Disconnect") { vm.disconnect(hostID: host.id) }
                                Divider()
                                Button("Edit...") { vm.editingHost = host }
                                Button("Delete", role: .destructive) {
                                    Task { await vm.hostStore.deleteHost(host) }
                                }
                            }
                    }
                }
            }

            Section("Sections") {
                ForEach(SidebarSection.allCases) { section in
                    Label(section.rawValue, systemImage: section.systemImage)
                        .tag(section)
                        .onTapGesture { vm.selectedSection = section }
                        .foregroundStyle(vm.selectedSection == section ? .primary : .secondary)
                }
            }
        }
        .listStyle(.sidebar)
        .navigationSplitViewColumnWidth(min: 200, ideal: 240, max: 320)
        .toolbar {
            ToolbarItem {
                Button(action: { vm.showingAddHost = true }) {
                    Label("Add Host", systemImage: "plus")
                }
            }
        }
    }
}

struct HostRowView: View {
    let host: Host
    @Environment(AppViewModel.self) private var appViewModel

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(appViewModel.connectionState(for: host.id).color)
                .frame(width: 8, height: 8)

            VStack(alignment: .leading, spacing: 2) {
                Text(host.name)
                    .font(.body)
                    .lineLimit(1)
                Text("\(host.hostname) via \(host.connectionMethod.rawValue)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }
}
