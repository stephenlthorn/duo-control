import Foundation
import IOBluetooth
import DuoControlCore

/// The Bluetooth side: presents this Mac as a keyboard + mouse and carries reports to the phone.
final class HIDLink: NSObject, IOBluetoothL2CAPChannelDelegate {
    enum State: Equatable {
        case idle
        case connecting(String)
        case connected(String)
        case failed(String)
    }

    struct PairedDevice {
        let name: String
        let address: String
    }

    private(set) var state: State = .idle {
        didSet {
            guard state != oldValue else { return }
            Log.write("link state: \(state)")
            onStateChange?(state)
        }
    }
    var onStateChange: ((State) -> Void)?
    var isConnected: Bool { if case .connected = state { return true } else { return false } }

    private var record: IOBluetoothSDPServiceRecord?
    private var notifications: [IOBluetoothUserNotification] = []
    private var device: IOBluetoothDevice?
    private var control: IOBluetoothL2CAPChannel?
    private var interrupt: IOBluetoothL2CAPChannel?

    /// Publishes the HID service and starts listening for the phone reconnecting on its own.
    func start() -> Bool {
        record = IOBluetoothSDPServiceRecord.publishedServiceRecord(with: HIDDescriptor.serviceRecord(name: "Duo Control"))
        guard let record else {
            Log.write("publishing the HID service record FAILED")
            state = .failed("This Mac refused to publish a Bluetooth keyboard service")
            return false
        }
        Log.write("published HID service record; attributes: \(record.attributes?.keys.map { "\($0)" }.sorted() ?? [])")
        for psm in [HIDDescriptor.controlPSM, HIDDescriptor.interruptPSM] {
            let note = IOBluetoothL2CAPChannel.register(
                forChannelOpenNotifications: self,
                selector: #selector(incomingChannel(_:channel:)),
                withPSM: BluetoothL2CAPPSM(psm),
                direction: kIOBluetoothUserNotificationChannelDirectionIncoming)
            if let note { notifications.append(note) } else { Log.write("could not listen on PSM \(psm)") }
        }
        return true
    }

    func pairedDevices() -> [PairedDevice] {
        let devices = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
        return devices.compactMap { device in
            guard let address = device.addressString else { return nil }
            return PairedDevice(name: device.name ?? address, address: address)
        }
    }

    func connect(address: String) {
        disconnect()
        guard let target = IOBluetoothDevice(addressString: address) else {
            state = .failed("No Bluetooth device with address \(address)")
            return
        }
        let name = target.name ?? address
        device = target
        state = .connecting(name)
        let classResult = IOBluetoothHostController.default()?.setClassOfDevice(
            BluetoothClassOfDevice(HIDDescriptor.classOfDevice), forTimeInterval: 120)
        Log.write("announce as keyboard/mouse: \(classResult.map(Log.code) ?? "no controller")")
        open(psm: HIDDescriptor.controlPSM, on: target)
    }

    func disconnect() {
        control?.close()
        interrupt?.close()
        control = nil
        interrupt = nil
        device = nil
        if state != .idle { state = .idle }
    }

    /// Sends one input report (already including the 0xA1 header) to the phone.
    func send(_ report: [UInt8]) {
        guard isConnected, let interrupt else { return }
        write(report, to: interrupt)
    }

    private func open(psm: Int, on target: IOBluetoothDevice) {
        var channel: IOBluetoothL2CAPChannel?
        let result = target.openL2CAPChannelAsync(&channel, withPSM: BluetoothL2CAPPSM(psm), delegate: self)
        Log.write("open channel PSM \(psm): \(Log.code(result))")
        guard result == kIOReturnSuccess, let channel else {
            fail("The phone did not accept the connection (PSM \(psm), \(Log.code(result)))")
            return
        }
        assign(channel)
    }

    private func assign(_ channel: IOBluetoothL2CAPChannel) {
        if Int(channel.psm) == HIDDescriptor.controlPSM { control = channel } else { interrupt = channel }
    }

    private func fail(_ reason: String) {
        control?.close()
        interrupt?.close()
        control = nil
        interrupt = nil
        state = .failed(reason)
    }

    private func write(_ bytes: [UInt8], to channel: IOBluetoothL2CAPChannel) {
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bytes.count)
        buffer.initialize(from: bytes, count: bytes.count)
        let result = channel.writeAsync(buffer, length: UInt16(bytes.count), refcon: buffer)
        if result != kIOReturnSuccess {
            buffer.deallocate()
            Log.write("write failed on PSM \(channel.psm): \(Log.code(result))")
        }
    }

    // MARK: Channel events

    @objc private func incomingChannel(_ note: IOBluetoothUserNotification, channel: IOBluetoothL2CAPChannel) {
        Log.write("incoming channel PSM \(channel.psm) from \(channel.device?.name ?? "?")")
        channel.setDelegate(self)
        device = channel.device
        assign(channel)
        if control != nil, interrupt != nil { state = .connected(device?.name ?? "phone") }
    }

    func l2capChannelOpenComplete(_ channel: IOBluetoothL2CAPChannel!, status error: IOReturn) {
        Log.write("channel PSM \(channel.psm) open complete: \(Log.code(error))")
        guard error == kIOReturnSuccess else {
            fail("The phone did not accept the connection (PSM \(channel.psm), \(Log.code(error)))")
            return
        }
        if Int(channel.psm) == HIDDescriptor.controlPSM, interrupt == nil, let device {
            open(psm: HIDDescriptor.interruptPSM, on: device)
        } else if control != nil, interrupt != nil {
            state = .connected(device?.name ?? "phone")
        }
    }

    func l2capChannelData(_ channel: IOBluetoothL2CAPChannel!, data dataPointer: UnsafeMutableRawPointer!, length dataLength: Int) {
        let bytes = [UInt8](UnsafeRawBufferPointer(start: dataPointer, count: dataLength))
        Log.write("received on PSM \(channel.psm): \(Log.hex(bytes))")
        guard Int(channel.psm) == HIDDescriptor.controlPSM else { return }
        switch HIDControl.action(for: bytes) {
        case .reply(let reply): write(reply, to: channel)
        case .disconnect: disconnect()
        case .ignore: break
        }
    }

    func l2capChannelWriteComplete(_ channel: IOBluetoothL2CAPChannel!, refcon: UnsafeMutableRawPointer!, status error: IOReturn) {
        refcon?.deallocate()
    }

    func l2capChannelClosed(_ channel: IOBluetoothL2CAPChannel!) {
        Log.write("channel PSM \(channel.psm) closed")
        guard channel === control || channel === interrupt else { return }
        let wasConnected = isConnected
        control = nil
        interrupt = nil
        if wasConnected { state = .idle }
    }
}
