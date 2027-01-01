import LectureKit
import SwiftUI

/// The app shell.
///
/// Two surfaces, one state object. The menu bar exists because starting a
/// recording has to be one click while you are sitting down as class begins —
/// hunting for a window is exactly when you miss the first minute.
/// Owns the one session, so that it can be asked about before the app quits.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let session = SessionModel()

    func applicationWillFinishLaunching(_ notification: Notification) {
        // The palette is dark only, so system light mode would draw dark-on-dark
        // placeholders and controls. Set on the app so windows, sheets, alerts
        // and the popover all follow.
        NSApp.appearance = NSAppearance(named: .darkAqua)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Here rather than in a view: the snapshot tool mounts the views, and
        // must never pick up a real recording.
        Task { await session.recover() }

        NotificationCenter.default.addObserver(
            self, selector: #selector(letSheetsQuit),
            name: NSWindow.willBeginSheetNotification, object: nil)
    }

    /// AppKit ignores Quit while a sheet is up, which left the first-run screen no
    /// way out of the app. `applicationShouldTerminate` still guards a recording.
    @objc private func letSheetsQuit() {
        for window in NSApp.windows { window.preventsApplicationTerminationWhenModal = false }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let warning = session.quitWarning else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "Quit Onote?"
        alert.informativeText = warning
        alert.addButton(withTitle: "Keep Going")
        alert.addButton(withTitle: "Quit")
        NSApp.activate()
        return alert.runModal() == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
    }
}

@main
struct OnoteApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    private var session: SessionModel { delegate.session }

    var body: some Scene {
        Window("Onote", id: "main") {
            RootView()
                .environment(session)
                .frame(minWidth: 880, minHeight: 560)
        }
        .windowToolbarStyle(.unified(showsTitle: false))
        .defaultSize(width: 1080, height: 720)
        // Start and stop live in the popover, which is reachable by pointer and
        // by Control-F8 but by no shortcut. A menu item gives the capture flow a
        // keyboard path from the window, where the popover is not on screen at
        // all, and puts it in the Help menu's search index.
        .commands {
            CommandGroup(after: .newItem) {
                Button(session.phase == .recording ? "Stop & Write" : "Start Recording") {
                    session.toggle()
                }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(session.phase.isBusy)
            }
        }

        // The Settings scene, so ⌘, and the app menu both reach it the way they
        // reach it in every other Mac app. `SettingsView` supplies its own
        // scrolling and its own board ground; the window is just the frame.
        // `SwiftUI.Settings` qualified: LectureKit exports a `Settings` model and
        // an unqualified `Settings { }` here resolves to that struct, which fails
        // with "a 'some' type must specify only Any, AnyObject, protocols" —
        // an error that names the scene and not the collision causing it.
        SwiftUI.Settings {
            SettingsView()
                .environment(session)
                .frame(minWidth: 640, minHeight: 480)
        }

        MenuBarExtra {
            MenuBarView()
                .environment(session)
        } label: {
            // A template image so macOS tints it for light/dark menu bars.
            //
            // The design asks for the active course's plate here, as the sidebar
            // does, and it is not reachable from these assets. A menu bar item is
            // a monochrome alpha mask at 18pt, and a Köhler plate is a dense
            // colour illustration filling its frame: the same thing that defeated
            // `luminanceToAlpha` in `SidebarView.silhouette` defeats it harder at
            // a tenth the size. The sidebar could fall back to showing the plate
            // itself; the menu bar cannot, because tinting a photograph to a
            // single channel is a blot. It stays an SF Symbol until there is
            // per-course line art drawn for it.
            Label(session.menuBarTitle, systemImage: session.menuBarSymbol)
                // `menuBarTitle` is empty except while recording or writing, so
                // without this the app's primary control announces as its raw
                // glyph ("leaf", "record circle fill") or as nothing at all.
                .accessibilityLabel("Onote, \(session.stateWord)")
        }
        .menuBarExtraStyle(.window)
    }
}
