import Testing
@testable import KeymoteCore

@Suite("RC003 HID 报文解析与边沿追踪")
struct RC003ReportParserTests {
    @Test("兼容 7 字节带 ReportID 与 6 字节纯载荷解析")
    func parsesPrefixedAndRawReports() {
        let prefixed = RC003ReportParser.parse(
            reportID: 1,
            bytes: [0x01, 0x3E, 0x00, 0x00, 0x00, 0x00, 0x00]
        )
        #expect(prefixed.keys == [.voice])
        #expect(prefixed.unknownUsages.isEmpty)

        let raw6 = RC003ReportParser.parse(
            reportID: 1,
            bytes: [0xF1, 0x00, 0x80, 0x00, 0x00, 0x00]
        )
        #expect(raw6.keys == [.back, .volUp])
        #expect(raw6.unknownUsages.isEmpty)
    }

    @Test("忽略非键盘 ReportID 并记录未知 Usage")
    func ignoresVendorReportsAndTracksUnknown() {
        let vendor = RC003ReportParser.parse(reportID: 6, bytes: Array(repeating: 0xAA, count: 120))
        #expect(vendor.keys.isEmpty)
        #expect(vendor.unknownUsages.isEmpty)

        let unknown = RC003ReportParser.parse(reportID: 1, bytes: [0x01, 0xFE, 0x00, 0x00, 0x00, 0x00, 0x00])
        #expect(unknown.keys.isEmpty)
        #expect(unknown.unknownUsages == [0x00FE])
    }

    @Test("HIDEdgeTracker 换键时先发 up 再发 down，断连复位释放全部按键")
    func edgeTrackerOrderAndReset() {
        var tracker = HIDEdgeTracker()

        let e1 = tracker.update(keys: [.up], timestampNs: 100)
        #expect(e1 == [PhysicalKeyEdge(key: .up, kind: .down, timestampNs: 100)])

        let e2 = tracker.update(keys: [.up], timestampNs: 110)
        #expect(e2.isEmpty)

        let e3 = tracker.update(keys: [.down], timestampNs: 200)
        #expect(e3 == [
            PhysicalKeyEdge(key: .up, kind: .up, timestampNs: 200),
            PhysicalKeyEdge(key: .down, kind: .down, timestampNs: 200),
        ])

        let e4 = tracker.reset(timestampNs: 300)
        #expect(e4 == [PhysicalKeyEdge(key: .down, kind: .up, timestampNs: 300)])
        #expect(tracker.currentlyPressed.isEmpty)
    }
}
