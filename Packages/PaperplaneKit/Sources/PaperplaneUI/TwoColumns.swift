import SwiftUI

/// A list beside the selected item. iPhone and iPad use the system split view, which collapses on narrow screens. On
/// the Mac a split view nested in the app's sidebar pushes the detail out of the window, so two plain panes are used.
public struct TwoColumns<Sidebar: View, Detail: View>: View {
    private let sidebar: Sidebar
    private let detail: Detail

    public init(@ViewBuilder sidebar: () -> Sidebar, @ViewBuilder detail: () -> Detail) {
        self.sidebar = sidebar()
        self.detail = detail()
    }

    public var body: some View {
        #if os(macOS)
            HStack(spacing: 0) {
                sidebar.frame(width: 300)
                Divider()
                detail.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        #else
            NavigationSplitView {
                sidebar.navigationSplitViewColumnWidth(min: 300, ideal: 360)
            } detail: {
                detail
            }
        #endif
    }
}

extension View {
    /// A row that selects `value` in a two column list.
    public func selectionRow<Value: Hashable>(_ value: Value) -> some View {
        #if os(macOS)
            tag(value)
        #else
            NavigationLink(value: value) { self }
        #endif
    }
}
