# Duo Control

Use your Mac's mouse and keyboard on an iPhone by pushing the pointer off the edge of the screen, the way Universal Control works with an iPad.

> **Status: blocked on current macOS.** Tested on macOS 26.4 (M1 MacBook Pro) with an iPhone: the phone never connects. See [Does it work?](#does-it-work).

## How it works

iOS does not let an app move a system pointer or type into other apps, so there is no iPhone app. Instead the Mac presents itself to the phone as an ordinary Bluetooth keyboard and mouse:

1. A menu bar app publishes a Bluetooth HID (keyboard + mouse) service and connects to your already-paired iPhone.
2. It watches the Mac's pointer. Push against the edge where the phone sits and the Mac's pointer freezes and hides.
3. From then on mouse movement, clicks, scrolling and typing are sent to the phone as HID reports.
4. Push back past the phone's near edge, or press ⌃⌥⌘D, to return to the Mac.

Copy and paste between the devices is already handled by Apple's Universal Clipboard. Dragging files across is not possible this way.

## Build and run

Requires macOS 13+ and Xcode command line tools.

```bash
./scripts/bundle.sh
```

```bash
open "build/Duo Control.app"
```

On first launch macOS asks for **Bluetooth** and **Accessibility** permission. Then, from the phone icon in the menu bar, choose your iPhone under **Connect to** and pick which side it sits on.

On the iPhone, a pointer appears when a mouse is connected and **Settings > Accessibility > Touch > AssistiveTouch** is on.

## Does it work?

Run the self-test, which publishes the service, connects, types "hi" and nudges the pointer:

```bash
open -n "build/Duo Control.app" --args --probe AA-BB-CC-DD-EE-FF
```

Results are written to `~/Library/Logs/DuoControl/duo-control.log`. Running `--probe` with no address lists paired devices and their addresses.

### Findings on macOS 26.4 (M1 MacBook Pro, December 2026)

- Publishing the HID service record **works**.
- Changing the Bluetooth class of device **does not**: `setClassOfDevice` returns success, but `classOfDevice()` reads back `0x000000` and the Mac keeps announcing itself as a computer.
- Because of that, the iPhone never lists the Mac as a keyboard or mouse, and the Mac opening the HID control channel (PSM 17) to the phone times out.

So a Mac alone can no longer pose as a Bluetooth keyboard and mouse to an iPhone. This matches an earlier open-source project that reported the same technique stopped working in macOS Catalina. The likely way forward is a small USB-to-Bluetooth HID dongle that the Mac drives; contributions welcome.

## Layout

- `Sources/DuoControlCore`: HID descriptor and reports, key mapping, edge-crossing logic (pure Swift, unit tested)
- `Sources/DuoControl`: menu bar app, Bluetooth link, input capture, self-test
- `Tests/DuoControlCoreTests`: `swift test`
- `docs/design.md`: the design and the alternatives considered

## License

MIT
