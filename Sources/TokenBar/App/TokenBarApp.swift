import AppKit
import Foundation

@MainActor
final class TokenBarAppDelegate: NSObject, NSApplicationDelegate {
    private var viewModel: AppViewModel?
    private var statusBarController: StatusBarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Ensure accessory policy even when launched via `swift run` without an .app bundle.
        NSApp.setActivationPolicy(.accessory)
        installEditMainMenu()

        do {
            let vm = try AppViewModel()
            let controller = StatusBarController(viewModel: vm)
            self.viewModel = vm
            self.statusBarController = controller
            vm.bootstrap()
        } catch {
            let alert = NSAlert()
            alert.alertStyle = .critical
            alert.messageText = "TokenBar 初始化失败"
            alert.informativeText = error.localizedDescription
            alert.runModal()
            NSApp.terminate(nil)
        }
    }

    /// Accessory (LSUIElement) apps must still register a standard Edit menu so Cmd+C/V/X/A/Z work in TextFields.
    private func installEditMainMenu() {
        let mainMenu = NSMenu()
        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)
        NSApp.mainMenu = mainMenu
    }
}

@main
enum TokenBarMain {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = TokenBarAppDelegate()
        app.delegate = delegate
        app.run()
    }
}
