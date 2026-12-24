import SwiftUI

struct SidebarView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        @Bindable var state = appState
        List(selection: Binding<SidebarSection?>(
            get: { state.selectedSection },
            set: { if let newValue = $0 { state.selectedSection = newValue } }
        )) {
            ForEach(SidebarSection.allCases) { section in
                Label(section.rawValue, systemImage: section.systemImage)
                    .tag(section)
                    .badge(badgeCount(for: section))
                    .accessibilityLabel(section.rawValue)
            }
        }
        .listStyle(.sidebar)
        .navigationSplitViewColumnWidth(min: 170, ideal: 195, max: 240)
    }

    private func badgeCount(for section: SidebarSection) -> Int {
        switch section {
        case .queue: return appState.snapshot.remainingCount
        case .history: return appState.historyEntries.count
        default: return 0
        }
    }
}
