import AppKit
import Darwin
import SwiftUI
import TokenBarCore

@MainActor
final class StatusBarController: NSObject, NSPopoverDelegate {
    private let viewModel: AppViewModel
    private let statusItem: NSStatusItem
    private let popover: NSPopover
    private var teardownWorkItem: DispatchWorkItem?
    private var eventMonitor: Any?
    private var localClickMonitor: Any?
    private var hasPendingStatusBarUpdate: Bool = false

    init(viewModel: AppViewModel) {
        self.viewModel = viewModel
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.popover = NSPopover()
        super.init()

        configureStatusItem()
        configurePopover()

        viewModel.onStatusBarNeedsUpdate = { [weak self] in
            self?.updateStatusButton()
        }
        updateStatusButton()
    }

    private func configureStatusItem() {
        guard let button = statusItem.button else { return }
        if let image = NSImage(
            systemSymbolName: "gauge.with.dots.needle.67percent",
            accessibilityDescription: "TokenBar"
        ) {
            image.isTemplate = true
            button.image = image
            button.imagePosition = .imageLeading
        }
        button.target = self
        button.action = #selector(handleStatusButtonClick(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    private func configurePopover() {
        popover.contentSize = NSSize(width: 448, height: 590)
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
    }

    func updateStatusButton(forceImmediate: Bool = false) {
        // Defer resizing the NSStatusItem while the popover is visible so changing
        // status bar display mode never makes the open popover jump horizontally.
        if popover.isShown && !forceImmediate {
            hasPendingStatusBarUpdate = true
            return
        }
        hasPendingStatusBarUpdate = false

        guard let button = statusItem.button else { return }
        let title = viewModel.statusBarTitleText()
        if title.isEmpty {
            button.attributedTitle = NSAttributedString(string: "")
        } else {
            let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize - 1, weight: .medium)
            button.attributedTitle = NSAttributedString(
                string: title,
                attributes: [.font: font]
            )
        }
        let tokensText = UsageFormatters.formatTokensExact(viewModel.todayTotals.totalTokens)
        let costText = UsageFormatters.formatCostUSD(viewModel.todayTotals.costUSD)
        button.toolTip = "TokenBar · 今日 \(tokensText) tokens (\(costText))"
    }

    @objc private func handleStatusButtonClick(_ sender: AnyObject?) {
        guard let event = NSApp.currentEvent else {
            togglePopover()
            return
        }
        if event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            showContextMenu()
        } else {
            togglePopover()
        }
    }

    func togglePopover() {
        if popover.isShown {
            closePopover()
        } else {
            showPopover()
        }
    }

    private func showPopover() {
        teardownWorkItem?.cancel()
        teardownWorkItem = nil

        if popover.contentViewController == nil {
            let rootView = PopoverRootView(viewModel: viewModel)
            let hosting = NSHostingController(rootView: rootView)
            hosting.sizingOptions = []
            hosting.preferredContentSize = NSSize(width: 448, height: 590)
            popover.contentViewController = hosting
        }

        guard let button = statusItem.button else { return }
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        if let window = popover.contentViewController?.view.window {
            window.initialFirstResponder = nil
            window.makeKey()
            window.makeFirstResponder(nil)
            // Clear first responder again after SwiftUI's initial layout pass so search TextField isn't auto-focused.
            DispatchQueue.main.async { [weak window] in
                window?.makeFirstResponder(nil)
            }
        }
        viewModel.popoverDidOpen()
        startOutsideClickMonitor()
    }

    private func closePopover() {
        popover.performClose(nil)
    }

    func popoverDidShow(_ notification: Notification) {
        popover.contentViewController?.view.window?.makeFirstResponder(nil)
    }

    func popoverDidClose(_ notification: Notification) {
        stopOutsideClickMonitor()
        if hasPendingStatusBarUpdate {
            updateStatusButton(forceImmediate: true)
        }
        // Release SwiftUI hosting view hierarchy & reclaim malloc pages shortly after closing.
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.popover.isShown else { return }
            self.popover.contentViewController = nil
            self.viewModel.releaseTransientViewMemory()
            malloc_zone_pressure_relief(nil, 0)
        }
        teardownWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 8, execute: work)
    }

    private func startOutsideClickMonitor() {
        stopOutsideClickMonitor()
        eventMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor [weak self] in
                if self?.popover.isShown == true {
                    self?.closePopover()
                }
            }
        }
        // When clicking anywhere inside the popover outside a text input, resign TextField focus cleanly.
        localClickMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            guard let self,
                  self.popover.isShown,
                  let popoverWindow = self.popover.contentViewController?.view.window,
                  event.window === popoverWindow else {
                return event
            }
            if popoverWindow.firstResponder is NSTextView {
                let hitView = popoverWindow.contentView?.hitTest(event.locationInWindow)
                if !Self.isTextInputView(hitView) {
                    popoverWindow.makeFirstResponder(nil)
                }
            }
            return event
        }
    }

    private func stopOutsideClickMonitor() {
        if let eventMonitor {
            NSEvent.removeMonitor(eventMonitor)
            self.eventMonitor = nil
        }
        if let localClickMonitor {
            NSEvent.removeMonitor(localClickMonitor)
            self.localClickMonitor = nil
        }
    }

    private static func isTextInputView(_ view: NSView?) -> Bool {
        var cursor = view
        while let current = cursor {
            if current is NSTextField || current is NSTextView {
                return true
            }
            cursor = current.superview
        }
        return false
    }

    private func showContextMenu() {
        let menu = NSMenu()

        let openItem = NSMenuItem(title: "打开 TokenBar 面板", action: #selector(menuOpenPopover), keyEquivalent: "")
        openItem.target = self
        menu.addItem(openItem)

        menu.addItem(.separator())

        let refreshItem = NSMenuItem(title: "立即同步最近数据", action: #selector(menuRefreshDelta), keyEquivalent: "r")
        refreshItem.target = self
        menu.addItem(refreshItem)

        let fullSyncItem = NSMenuItem(title: "全量重同步历史数据", action: #selector(menuFullResync), keyEquivalent: "")
        fullSyncItem.target = self
        menu.addItem(fullSyncItem)

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(title: "偏好设置与自定义单价…", action: #selector(menuOpenSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "退出 TokenBar", action: #selector(menuQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func menuOpenPopover() {
        showPopover()
    }

    @objc private func menuRefreshDelta() {
        Task { await viewModel.syncIfNeeded(forceFull: false, ignoreDirtyCheck: true) }
    }

    @objc private func menuFullResync() {
        Task { await viewModel.syncIfNeeded(forceFull: true, ignoreDirtyCheck: true) }
    }

    @objc private func menuOpenSettings() {
        viewModel.screen = .settings()
        showPopover()
    }

    @objc private func menuQuit() {
        NSApp.terminate(nil)
    }
}
