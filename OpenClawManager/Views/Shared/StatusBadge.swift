import SwiftUI

struct StatusBadge: View {
    let status: String
    let color: Color

    var body: some View {
        Text(status)
            .font(.caption)
            .fontWeight(.medium)
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(color.opacity(0.15))
            .foregroundStyle(color)
            .clipShape(Capsule())
    }
}

struct ConnectionStatusBadge: View {
    let state: ConnectionState

    var body: some View {
        StatusBadge(status: state.label, color: state.color)
    }
}
