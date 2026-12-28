import SwiftUI

struct ContentView: View {
    @ObservedObject var store: ClipSliceStore

    var body: some View {
        StudioWorkspaceView(store: store)
            .frame(minWidth: 900, idealWidth: 1160, maxWidth: .infinity, minHeight: 620, idealHeight: 740, maxHeight: .infinity)
            .background(TactilePalette.background)
    }
}
