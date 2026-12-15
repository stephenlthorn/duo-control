import AppKit

let arguments = CommandLine.arguments
let app = NSApplication.shared
let delegate: NSApplicationDelegate
if let index = arguments.firstIndex(of: "--probe") {
    let address = arguments.indices.contains(index + 1) ? arguments[index + 1] : nil
    delegate = Probe(address: address)
} else {
    delegate = AppDelegate()
}
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
