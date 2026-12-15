import AppKit
import DuoControlCore

/// Self-test: `--probe` checks this Mac can publish the keyboard service and lists paired devices;
/// `--probe <address>` also connects, types "hi" and nudges the pointer. Results go to the log.
final class Probe: NSObject, NSApplicationDelegate {
    private let link = HIDLink()
    private let address: String?

    init(address: String?) { self.address = address }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Log.write("=== probe start ===")
        guard link.start() else { return finish("RESULT: cannot publish HID service") }
        for device in link.pairedDevices() { Log.write("paired device: \(device.name) [\(device.address)]") }
        guard let address else { return finish("RESULT: service published; no device address given") }

        link.onStateChange = { [weak self] state in
            switch state {
            case .connected: self?.demo()
            case .failed(let reason): self?.finish("RESULT: connection failed: \(reason)")
            default: break
            }
        }
        link.connect(address: address)
        DispatchQueue.main.asyncAfter(deadline: .now() + 25) { [weak self] in self?.finish("RESULT: timed out waiting for the phone") }
    }

    private func demo() {
        Log.write("connected; typing \"hi\" and moving the pointer")
        let steps: [[UInt8]] = [
            HIDReports.keyboard(KeyboardState().pressing(0x0B)), HIDReports.keyboard(KeyboardState()),
            HIDReports.keyboard(KeyboardState().pressing(0x0C)), HIDReports.keyboard(KeyboardState()),
        ] + (0..<20).flatMap { _ in HIDReports.mouse(buttons: 0, dx: 10, dy: 6) }
        for (index, report) in steps.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1 + Double(index) * 0.05) { [weak self] in self?.link.send(report) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in self?.finish("RESULT: connected and sent test input") }
    }

    private func finish(_ result: String) {
        Log.write(result)
        Log.write("=== probe end ===")
        link.disconnect()
        exit(0)
    }
}
