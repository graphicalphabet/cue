import AppKit
import Carbon
import Combine
import ServiceManagement
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private var controller: PrompterController!
    private var hotKeys: HotKeys!
    private var settingsWindow: NSWindow?
    private var cancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        controller = PrompterController()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            if let image = NSImage(systemSymbolName: "text.alignleft", accessibilityDescription: "Cue") {
                image.isTemplate = true
                button.image = image
            } else {
                button.title = "Cue"
            }
        }
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        hotKeys = HotKeys()
        registerHotKeys()

        AppSettings.shared.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                MainActor.assumeIsolated { self?.controller.applySettings() }
            }
            .store(in: &cancellables)

        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.controller.applySettings() }
        }

        controller.show()
    }

    // MARK: - Hot keys

    private func registerHotKeys() {
        let m = controlKey | optionKey
        hotKeys.register(kVK_Return, m) { [weak self] in self?.controller.togglePlay() }
        hotKeys.register(kVK_ANSI_P, m) { [weak self] in self?.controller.toggleWindow() }
        hotKeys.register(kVK_ANSI_R, m) { [weak self] in self?.controller.restart() }
        hotKeys.register(kVK_ANSI_V, m) { [weak self] in self?.controller.toggleMode() }
        hotKeys.register(kVK_UpArrow, m) { [weak self] in self?.controller.changeSpeed(by: 10) }
        hotKeys.register(kVK_DownArrow, m) { [weak self] in self?.controller.changeSpeed(by: -10) }
        hotKeys.register(kVK_LeftArrow, m) { [weak self] in self?.controller.moveLine(-1) }
        hotKeys.register(kVK_RightArrow, m) { [weak self] in self?.controller.moveLine(1) }
    }

    // MARK: - Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let s = AppSettings.shared
        let up = Self.key(NSUpArrowFunctionKey)
        let down = Self.key(NSDownArrowFunctionKey)

        add(menu, controller.isVisible ? "Hide Prompter" : "Show Prompter", #selector(toggleWindow), key: "p")
        add(menu, controller.playing ? "Pause" : "Play", #selector(togglePlay), key: "\r")
        add(menu, "Back to the Top", #selector(restart), key: "r")
        menu.addItem(.separator())

        add(menu, "Constant Speed", #selector(setConstant), on: s.scrollMode == .constant)
        add(menu, "Follow My Voice", #selector(setVoice), key: "v", on: s.scrollMode == .voice)
        let speed = add(menu, "Speed: \(Int(s.wpm)) wpm", nil)
        speed.isEnabled = false
        add(menu, "Faster", #selector(faster), key: up)
        add(menu, "Slower", #selector(slower), key: down)
        menu.addItem(.separator())

        let scriptsItem = NSMenuItem(title: "Scripts", action: nil, keyEquivalent: "")
        let scripts = NSMenu()
        let urls = controller.store.scripts()
        if urls.isEmpty {
            let none = NSMenuItem(title: "No scripts yet", action: nil, keyEquivalent: "")
            none.isEnabled = false
            scripts.addItem(none)
        }
        for url in urls {
            let item = NSMenuItem(title: url.deletingPathExtension().lastPathComponent, action: #selector(openScript(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = url
            item.state = url == controller.currentURL ? .on : .off
            scripts.addItem(item)
        }
        scripts.addItem(.separator())
        add(scripts, "New Script", #selector(newScript))
        add(scripts, "New Script from Clipboard", #selector(newScriptFromClipboard))
        add(scripts, "Open Scripts Folder", #selector(openFolder))
        scriptsItem.submenu = scripts
        menu.addItem(scriptsItem)
        let edit = add(menu, "Edit Current Script", #selector(editScript))
        edit.isEnabled = controller.currentURL != nil
        menu.addItem(.separator())

        let displayItem = NSMenuItem(title: "Display", action: nil, keyEquivalent: "")
        let display = NSMenu()
        add(display, DisplayMode.notch.label, #selector(setNotch), on: s.displayMode == .notch)
        add(display, DisplayMode.floating.label, #selector(setFloating), on: s.displayMode == .floating)
        display.addItem(.separator())
        add(display, "Mirror Text", #selector(toggleMirror), on: s.mirror)
        add(display, "Hide from Screen Sharing", #selector(toggleCapture), on: s.hideFromCapture)
        displayItem.submenu = display
        menu.addItem(displayItem)

        add(menu, "Settings…", #selector(openSettings), key: ",", mods: [.command])
        add(menu, "Open at Login", #selector(toggleLogin), on: SMAppService.mainApp.status == .enabled)
        menu.addItem(.separator())
        add(menu, "Quit Cue", #selector(quit), key: "q", mods: [.command])
    }

    @discardableResult
    private func add(_ menu: NSMenu, _ title: String, _ action: Selector?, key: String = "",
                     mods: NSEvent.ModifierFlags = [.control, .option], on: Bool? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        if !key.isEmpty { item.keyEquivalentModifierMask = mods }
        if let on { item.state = on ? .on : .off }
        menu.addItem(item)
        return item
    }

    private static func key(_ functionKey: Int) -> String {
        String(utf16CodeUnits: [unichar(functionKey)], count: 1)
    }

    // MARK: - Actions

    @objc private func toggleWindow() { controller.toggleWindow() }
    @objc private func togglePlay() { controller.togglePlay() }
    @objc private func restart() { controller.restart() }
    @objc private func setConstant() { AppSettings.shared.scrollMode = .constant }
    @objc private func setVoice() { AppSettings.shared.scrollMode = .voice }
    @objc private func faster() { controller.changeSpeed(by: 10) }
    @objc private func slower() { controller.changeSpeed(by: -10) }
    @objc private func setNotch() { AppSettings.shared.displayMode = .notch }
    @objc private func setFloating() { AppSettings.shared.displayMode = .floating }
    @objc private func toggleMirror() { AppSettings.shared.mirror.toggle() }
    @objc private func toggleCapture() { AppSettings.shared.hideFromCapture.toggle() }
    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func openScript(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        controller.open(url)
        controller.show()
    }

    @objc private func newScript() {
        let url = controller.store.create(text: "# New script\n\nStart writing here. Save the file and Cue updates straight away.\n")
        controller.open(url)
        controller.show()
        openInEditor(url)
    }

    @objc private func newScriptFromClipboard() {
        guard let text = NSPasteboard.general.string(forType: .string),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            NSSound.beep()
            return
        }
        let url = controller.store.create(text: text)
        controller.open(url)
        controller.show()
    }

    @objc private func openFolder() {
        _ = NSWorkspace.shared.open(controller.store.folder)
    }

    @objc private func editScript() {
        guard let url = controller.currentURL else { return }
        openInEditor(url)
    }

    private func openInEditor(_ url: URL) {
        if NSWorkspace.shared.urlForApplication(toOpen: url) != nil {
            _ = NSWorkspace.shared.open(url)
        } else {
            let textEdit = URL(fileURLWithPath: "/System/Applications/TextEdit.app")
            NSWorkspace.shared.open([url], withApplicationAt: textEdit, configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil)
        }
    }

    @objc private func openSettings() {
        if settingsWindow == nil {
            let host = NSHostingController(rootView: SettingsView(s: AppSettings.shared))
            let window = NSWindow(contentViewController: host)
            window.title = "Cue Settings"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            NSSound.beep()
        }
    }
}
