# Duo Control design

## Intent

Move the Mac's pointer off a screen edge onto an iPhone Duo and keep using the same mouse and keyboard there, like Universal Control does for an iPad.

## Goals

- Pointer, clicks, scrolling and typing follow the pointer across a chosen screen edge.
- A way back: push back across the edge, or a hotkey (⌃⌥⌘D).
- Nothing to install on the phone.

## Non-goals

- Dragging files between devices (private to Apple's Universal Control).
- Clipboard sync (Universal Clipboard already does it).
- Showing the phone's screen on the Mac.

## Approaches

1. **Mac acts as a classic Bluetooth keyboard + mouse (chosen).** iOS already accepts Bluetooth keyboards and mice system-wide. Risk: depends on IOBluetooth letting the Mac publish a HID service and the phone accepting it.
2. **iPhone companion app receiving events over the network.** Rejected: iOS gives apps no way to move a system pointer or type into other apps.
3. **Bluetooth Low Energy HID.** Rejected: macOS refuses to publish the HID service (0x1812) through Core Bluetooth.
4. **External hardware dongle that the Mac drives as a USB/Bluetooth HID bridge.** Works for certain, but needs extra hardware. Kept as the fallback if approach 1 is blocked.

## Shape

- `DuoControlCore` holds everything that can be tested without hardware: the HID descriptor and service record, report encoding, Mac key code to HID usage mapping, and the edge-crossing tracker.
- `HIDLink` publishes the service, opens the HID control (PSM 17) and interrupt (PSM 19) channels to the paired phone, answers control requests and writes reports.
- `InputCapture` is a session event tap. In local mode it only watches for a push against the chosen edge. In remote mode it swallows events and turns them into reports.
- The phone's pointer position is not known to the Mac. The tracker estimates how far the pointer has travelled into the phone and returns after a firm push back past the near edge.

## Open risks

- Whether current macOS still allows classic HID device emulation.
- Whether the iPhone Duo shows a native pointer or only the AssistiveTouch one.
- Hiding the Mac pointer from a background app uses a private WindowServer call.
