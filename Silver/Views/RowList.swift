import SwiftUI

/// A long scrolling list without any decoration of its own. Use this for rows
/// of different heights: a lazy stack sometimes never settles on where to put
/// those, which freezes the app.
struct RowList<Rows: View>: View {
    @ViewBuilder let rows: () -> Rows

    var body: some View {
        #if os(macOS)
        List { plainRows }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .environment(\.defaultMinListRowHeight, 1)
        #else
        List { plainRows.buttonStyle(.borderless) } // Otherwise a row acts as one button.
            .listStyle(.plain)
            .environment(\.defaultMinListRowHeight, 1)
        #endif
    }

    private var plainRows: some View {
        Group(content: rows)
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }
}
