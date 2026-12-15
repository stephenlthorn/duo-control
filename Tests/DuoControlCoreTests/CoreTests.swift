import Testing
@testable import DuoControlCore

@Suite struct HIDReportTests {
    @Test func keyboardReportHasHeaderIDModifiersAndSixSlots() {
        let state = KeyboardState().withModifiers(0x02).pressing(0x04).pressing(0x05)
        #expect(HIDReports.keyboard(state) == [0xA1, 1, 0x02, 0, 0x04, 0x05, 0, 0, 0, 0])
    }

    @Test func releasingAKeyClearsOnlyThatKey() {
        let state = KeyboardState().pressing(0x04).pressing(0x05).releasing(0x04)
        #expect(state.keys == [0x05])
    }

    @Test func seventhKeyIsIgnoredAndRepeatsAreNotDuplicated() {
        let six = (4...9).reduce(KeyboardState()) { $0.pressing(UInt8($1)) }
        #expect(six.pressing(0x20).keys.count == 6)
        #expect(six.pressing(0x04) == six)
    }

    @Test func smallMouseMoveIsOneSignedReport() {
        #expect(HIDReports.mouse(buttons: 1, dx: -3, dy: 5) == [[0xA1, 2, 1, 0xFD, 5, 0]])
    }

    @Test func largeMouseMoveIsSplitAndSumsToTheOriginal() {
        let reports = HIDReports.mouse(buttons: 0, dx: 300, dy: -130, wheel: 1)
        let dx = reports.map { Int(Int8(bitPattern: $0[3])) }.reduce(0, +)
        let dy = reports.map { Int(Int8(bitPattern: $0[4])) }.reduce(0, +)
        let wheel = reports.map { Int(Int8(bitPattern: $0[5])) }.reduce(0, +)
        #expect(reports.count == 3)
        #expect(dx == 300 && dy == -130 && wheel == 1)
    }

    @Test func controlChannelRequestsGetTheRightReplies() {
        #expect(HIDControl.action(for: [0x71]) == .reply([0x00]))   // SET_PROTOCOL
        #expect(HIDControl.action(for: [0x52, 0x01, 0x02]) == .reply([0x00])) // SET_REPORT (LEDs)
        #expect(HIDControl.action(for: [0x15]) == .disconnect)      // virtual cable unplug
        #expect(HIDControl.action(for: []) == .ignore)
    }

    @Test func descriptorDeclaresBothReports() {
        #expect(HIDDescriptor.report.first == 0x05 && HIDDescriptor.report.last == 0xC0)
        let record = HIDDescriptor.serviceRecord(name: "x")
        #expect(record["0206 - HIDDescriptorList"] != nil)
    }
}

@Suite struct KeyMapTests {
    @Test func lettersDigitsAndArrowsMap() {
        #expect(KeyMap.usage(forKeyCode: 0) == 0x04)   // a
        #expect(KeyMap.usage(forKeyCode: 18) == 0x1E)  // 1
        #expect(KeyMap.usage(forKeyCode: 36) == 0x28)  // return
        #expect(KeyMap.usage(forKeyCode: 123) == 0x50) // left arrow
        #expect(KeyMap.usage(forKeyCode: 63) == nil)   // fn
    }

    @Test func sidedModifierFlagsMapToSidedBits() {
        #expect(KeyMap.modifiers(fromFlags: 0x100000 | 0x08) == 0x08) // left cmd
        #expect(KeyMap.modifiers(fromFlags: 0x100000 | 0x10) == 0x80) // right cmd
        #expect(KeyMap.modifiers(fromFlags: 0x020000 | 0x02 | 0x040000 | 0x2000) == 0x12) // lshift + rctrl
    }

    @Test func genericFlagWithoutSideAssumesLeftAndNoFlagsMeansNone() {
        #expect(KeyMap.modifiers(fromFlags: 0x080000) == 0x04)
        #expect(KeyMap.modifiers(fromFlags: 0) == 0)
        #expect(KeyMap.modifiers(fromFlags: 0x08) == 0) // stale side bit without the generic flag
    }
}

@Suite struct EdgeTrackerTests {
    let settings = EdgeTracker.Settings(enterPush: 40, exitPush: 60, phoneSpan: 500)

    @Test func pushingAgainstTheEdgeCrossesOver() {
        let tracker = EdgeTracker(edge: .right, settings: settings)
        let pushed = tracker.localMove(atEdge: true, dx: 25, dy: 0)
        #expect(pushed.mode == .local)
        #expect(pushed.localMove(atEdge: true, dx: 25, dy: 0).mode == .remote)
    }

    @Test func movingAwayFromTheEdgeResetsThePush() {
        let tracker = EdgeTracker(edge: .right, settings: settings)
            .localMove(atEdge: true, dx: 30, dy: 0)
            .localMove(atEdge: false, dx: -5, dy: 0)
            .localMove(atEdge: true, dx: 30, dy: 0)
        #expect(tracker.mode == .local)
    }

    @Test func eachEdgeUsesItsOwnDirection() {
        #expect(EdgeTracker(edge: .left, settings: settings).localMove(atEdge: true, dx: -50, dy: 0).mode == .remote)
        #expect(EdgeTracker(edge: .top, settings: settings).localMove(atEdge: true, dx: 0, dy: -50).mode == .remote)
        #expect(EdgeTracker(edge: .bottom, settings: settings).localMove(atEdge: true, dx: 0, dy: 50).mode == .remote)
        #expect(EdgeTracker(edge: .left, settings: settings).localMove(atEdge: true, dx: 50, dy: 0).mode == .local)
    }

    @Test func pushingBackPastThePhoneEdgeReturns() {
        let remote = EdgeTracker(edge: .right, settings: settings).enteringRemote().remoteMove(dx: 100, dy: 0)
        #expect(remote.mode == .remote && remote.depth == 100)
        #expect(remote.remoteMove(dx: -120, dy: 0).mode == .remote)
        #expect(remote.remoteMove(dx: -160, dy: 0).mode == .local)
    }

    @Test func depthStopsAtThePhoneFarEdge() {
        let remote = EdgeTracker(edge: .right, settings: settings).enteringRemote().remoteMove(dx: 5000, dy: 0)
        #expect(remote.depth == 500)
    }
}
