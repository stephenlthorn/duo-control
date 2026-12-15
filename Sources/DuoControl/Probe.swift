import AppKit
import IOBluetooth
import DuoControlCore

/// Self-test: `--probe` checks this Mac can publish the keyboard service and lists paired devices;
/// with no address it then waits for the phone to connect; `--probe <address>` instead connects, types "hi" and nudges the pointer. Results go to the log.
final class Probe: NSObject, NSApplicationDelegate {
    private let link = HIDLink()
    private let address: String?

    init(address: String?) { self.address = address }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Log.write("=== probe start ===")
        guard link.start() else { return finish("RESULT: cannot publish HID service") }
        for device in link.pairedDevices() { Log.write("paired device: \(device.name) [\(device.address)]") }
        link.onStateChange = { [weak self] state in
            switch state {
            case .connected: self?.demo()
            case .failed(let reason): self?.finish("RESULT: connection failed: \(reason)")
            default: break
            }
        }
        if let address {
            link.connect(address: address)
            DispatchQueue.main.asyncAfter(deadline: .now() + 25) { [weak self] in self?.finish("RESULT: timed out waiting for the phone") }
        } else {
            // Listen mode: keep announcing as a keyboard and wait for the phone to connect to us.
            Log.write("listening for the phone to connect (180 s)")
            announce()
            DispatchQueue.main.asyncAfter(deadline: .now() + 180) { [weak self] in self?.finish("RESULT: phone never connected") }
        }
    }

    private func announce() {
        guard !link.isConnected else { return }
        let result = IOBluetoothHostController.default()?.setClassOfDevice(
            BluetoothClassOfDevice(HIDDescriptor.classOfDevice), forTimeInterval: 30)
        let actual = IOBluetoothHostController.default()?.classOfDevice() ?? 0
        Log.write("announce as keyboard/mouse: \(result.map(Log.code) ?? "no controller"); class of device now \(String(format: "0x%06x", actual))")
        DispatchQueue.main.asyncAfter(deadline: .now() + 25) { [weak self] in self?.announce() }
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
