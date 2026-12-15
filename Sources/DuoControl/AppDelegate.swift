import AppKit
import ApplicationServices
import DuoControlCore

/// Menu bar app: pick the phone, pick the edge, see whether the pointer is on the Mac or the phone.
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private enum Key {
        static let edge = "edge"
        static let device = "deviceAddress"
        static let sensitivity = "sensitivity"
    }

    private let link = HIDLink()
    private lazy var capture = InputCapture(edge: savedEdge)
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let defaults = UserDefaults.standard
    private var captureRunning = false

    private var savedEdge: Edge {
        Edge(rawValue: defaults.string(forKey: Key.edge) ?? "") ?? .right
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Log.write("Duo Control starting")
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        refreshTitle()

        link.onStateChange = { [weak self] state in
            if case .connected = state {} else { self?.capture.linkDropped() }
            self?.refreshTitle()
        }
        capture.send = { [weak self] report in self?.link.send(report) }
        capture.canCross = { [weak self] in self?.link.isConnected ?? false }
        capture.onModeChange = { [weak self] _ in self?.refreshTitle() }
        let sensitivity = defaults.double(forKey: Key.sensitivity)
        capture.sensitivity = sensitivity > 0 ? sensitivity : 1.0

        _ = link.start()
        startCaptureIfAllowed(prompt: true)
        if let address = defaults.string(forKey: Key.device) { link.connect(address: address) }
    }

    private func startCaptureIfAllowed(prompt: Bool) {
        guard !captureRunning else { return }
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: prompt] as CFDictionary
        guard AXIsProcessTrustedWithOptions(options) else {
            Log.write("waiting for Accessibility permission")
            return
        }
        captureRunning = capture.start()
        Log.write("input capture running: \(captureRunning)")
    }

    private func refreshTitle() {
        let symbol: String
        if capture.isRemote { symbol = "iphone.radiowaves.left.and.right" }
        else if link.isConnected { symbol = "iphone" }
        else { symbol = "iphone.slash" }
        statusItem.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Duo Control")
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        startCaptureIfAllowed(prompt: false)
        menu.removeAllItems()
        menu.addItem(disabled(statusLine()))
        if !captureRunning {
            menu.addItem(disabled("Needs Accessibility permission (System Settings > Privacy & Security)"))
        }
        menu.addItem(.separator())

        let devices = NSMenuItem(title: "Connect to", action: nil, keyEquivalent: "")
        devices.submenu = NSMenu()
        let paired = link.pairedDevices()
        if paired.isEmpty { devices.submenu?.addItem(disabled("Pair your iPhone in System Settings > Bluetooth first")) }
        for device in paired {
            let item = NSMenuItem(title: device.name, action: #selector(connectDevice(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = device.address
            item.state = defaults.string(forKey: Key.device) == device.address ? .on : .off
            devices.submenu?.addItem(item)
        }
        menu.addItem(devices)
        menu.addItem(action("Disconnect", #selector(disconnect)))

        let edges = NSMenuItem(title: "Phone sits on the", action: nil, keyEquivalent: "")
        edges.submenu = NSMenu()
        for edge in Edge.allCases {
            let item = NSMenuItem(title: edge.rawValue.capitalized, action: #selector(chooseEdge(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = edge.rawValue
            item.state = capture.tracker.edge == edge ? .on : .off
            edges.submenu?.addItem(item)
        }
        menu.addItem(edges)
        menu.addItem(.separator())
        menu.addItem(action(capture.isRemote ? "Bring pointer back to Mac  (⌃⌥⌘D)" : "Send pointer to phone  (⌃⌥⌘D)", #selector(toggle)))
        menu.addItem(action("Show log", #selector(showLog)))
        menu.addItem(.separator())
        menu.addItem(action("Quit Duo Control", #selector(quit)))
    }

    private func statusLine() -> String {
        switch link.state {
        case .idle: return "Not connected"
        case .connecting(let name): return "Connecting to \(name)…"
        case .connected(let name): return capture.isRemote ? "Controlling \(name)" : "Connected to \(name)"
        case .failed(let reason): return reason
        }
    }

    private func disabled(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    private func action(_ title: String, _ selector: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: selector, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func connectDevice(_ sender: NSMenuItem) {
        guard let address = sender.representedObject as? String else { return }
        defaults.set(address, forKey: Key.device)
        link.connect(address: address)
    }

    @objc private func disconnect() {
        defaults.removeObject(forKey: Key.device)
        link.disconnect()
    }

    @objc private func chooseEdge(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let edge = Edge(rawValue: raw) else { return }
        defaults.set(raw, forKey: Key.edge)
        capture.setEdge(edge)
    }

    @objc private func toggle() { capture.toggle() }
    @objc private func showLog() { NSWorkspace.shared.open(Log.fileURL) }
    @objc private func quit() {
        capture.linkDropped()
        link.disconnect()
        NSApp.terminate(nil)
    }
}
