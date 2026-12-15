import Foundation

/// The HID identity the Mac presents to the phone: one keyboard and one mouse.
public enum HIDDescriptor {
    public static let keyboardReportID: UInt8 = 1
    public static let mouseReportID: UInt8 = 2

    /// USB HID report descriptor: keyboard (report 1) + 3-button mouse with wheel (report 2).
    public static let report: [UInt8] = [
        // Keyboard
        0x05, 0x01, 0x09, 0x06, 0xA1, 0x01, 0x85, keyboardReportID,
        0x05, 0x07, 0x19, 0xE0, 0x29, 0xE7, 0x15, 0x00, 0x25, 0x01,
        0x75, 0x01, 0x95, 0x08, 0x81, 0x02,             // 8 modifier bits
        0x95, 0x01, 0x75, 0x08, 0x81, 0x01,             // reserved byte
        0x95, 0x05, 0x75, 0x01, 0x05, 0x08, 0x19, 0x01, 0x29, 0x05, 0x91, 0x02, // 5 LEDs
        0x95, 0x01, 0x75, 0x03, 0x91, 0x01,             // LED padding
        0x95, 0x06, 0x75, 0x08, 0x15, 0x00, 0x26, 0xFF, 0x00,
        0x05, 0x07, 0x19, 0x00, 0x29, 0xFF, 0x81, 0x00, // 6 key slots
        0xC0,
        // Mouse
        0x05, 0x01, 0x09, 0x02, 0xA1, 0x01, 0x85, mouseReportID,
        0x09, 0x01, 0xA1, 0x00,
        0x05, 0x09, 0x19, 0x01, 0x29, 0x03, 0x15, 0x00, 0x25, 0x01,
        0x95, 0x03, 0x75, 0x01, 0x81, 0x02,             // 3 buttons
        0x95, 0x01, 0x75, 0x05, 0x81, 0x01,             // padding
        0x05, 0x01, 0x09, 0x30, 0x09, 0x31, 0x09, 0x38,
        0x15, 0x81, 0x25, 0x7F, 0x75, 0x08, 0x95, 0x03, 0x81, 0x06, // dx, dy, wheel
        0xC0, 0xC0,
    ]

    public static let controlPSM = 17
    public static let interruptPSM = 19

    /// Bluetooth class of device: Peripheral, keyboard + pointing combo.
    public static let classOfDevice: UInt32 = 0x0025C0

    private static func uuid16(_ value: UInt16) -> Data {
        Data([UInt8(value >> 8), UInt8(value & 0xFF)])
    }

    /// Service record in the dictionary format IOBluetooth publishes.
    public static func serviceRecord(name: String) -> [String: Any] {
        let l2cap = uuid16(0x0100)
        let hidp = uuid16(0x0011)
        let hidService = uuid16(0x1124)
        return [
            "0001 - ServiceClassIDList": [hidService],
            "0004 - ProtocolDescriptorList": [[l2cap, controlPSM], [hidp]],
            "0005 - BrowseGroupList": [uuid16(0x1002)],
            "0006 - LanguageBaseAttributeIDList": [25966, 106, 256],
            "0009 - BluetoothProfileDescriptorList": [[hidService, 0x0101]],
            "000D - AdditionalProtocolDescriptorLists": [[[l2cap, interruptPSM], [hidp]]],
            "0100 - ServiceName": name,
            "0101 - ServiceDescription": "Keyboard and mouse",
            "0102 - ProviderName": "Duo Control",
            "0201 - HIDParserVersion": 0x0111,
            "0202 - HIDDeviceSubclass": 0xC0,
            "0203 - HIDCountryCode": 33,
            "0204 - HIDVirtualCable": true,
            "0205 - HIDReconnectInitiate": true,
            "0206 - HIDDescriptorList": [[
                ["DataElementType": 1, "DataElementSize": 1, "DataElementValue": 0x22],
                ["DataElementType": 4, "DataElementValue": Data(report)],
            ]],
            "0207 - HIDLANGIDBaseList": [[1033, 256]],
            "020E - HIDBootDevice": true,
        ]
    }
}
