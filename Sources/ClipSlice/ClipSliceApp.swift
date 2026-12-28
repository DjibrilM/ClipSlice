import AppKit
import SwiftUI

final class ClipSliceAppDelegate: NSObject, NSApplicationDelegate {
    var onOpenFiles: (([URL]) -> Void)?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        onOpenFiles?(urls)
    }
}

@main
struct ClipSliceApp: App {
    @NSApplicationDelegateAdaptor(ClipSliceAppDelegate.self) private var appDelegate
    @StateObject private var store = ClipSliceStore()

    var body: some Scene {
        WindowGroup("ClipSlice", id: "main") {
            ContentView(store: store)
                .onAppear {
                    appDelegate.onOpenFiles = { urls in
                        if let first = urls.first {
                            Task { @MainActor in
                                store.loadVideo(url: first)
                            }
                        }
                    }
                }
                .onOpenURL { url in
                    store.loadVideo(url: url)
                }
        }
        .windowToolbarStyle(.unified)
        .defaultSize(width: 1040, height: 700)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Open Video…") {
                    store.pickVideoFile()
                }
                .keyboardShortcut("o", modifiers: .command)

                Button("Choose Destination Folder…") {
                    store.pickDestinationFolder()
                }
                .keyboardShortcut("d", modifiers: [.command, .shift])

                Divider()

                Button("Reveal Output Folder in Finder") {
                    store.revealDestinationInFinder()
                }
                .keyboardShortcut("r", modifiers: .command)
            }
        }

        // Native macOS Status Bar Widget showing live progress right in the menu bar
        MenuBarExtra {
            MenuBarStatusView(store: store)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: store.isSplitting ? "scissors.circle.fill" : "scissors")
                if store.isSplitting {
                    Text("\(store.progressPercent)%")
                        .monospacedDigit()
                }
            }
        }
        .menuBarExtraStyle(.window)
    }
}
