import CoreGraphics
import KeymoteMac
import Testing

@Suite("CGEventKeySynthesizer 网格指针平滑滑行路径")
struct GridPointerGlideTests {
    @Test("极短距离（< 4pt）直接一步落点，无多余插值帧")
    func microMoveLandsDirectly() {
        let start = CGPoint(x: 100, y: 200)
        let end = CGPoint(x: 102, y: 201)
        let points = CGEventKeySynthesizer.smoothGlideWaypoints(from: start, to: end)
        #expect(points == [end])
    }

    @Test("中长距离按三次 ease-out 单调减速滑行并精确落至目标点")
    func longMoveEasesOutMonotonicallyToExactTarget() {
        let start = CGPoint(x: 120, y: 180)
        let end = CGPoint(x: 1120, y: 680)
        let points = CGEventKeySynthesizer.smoothGlideWaypoints(from: start, to: end)

        #expect(points.count >= 8 && points.count <= 18)
        #expect(points.last == end)

        // Verify monotonic progress and strictly decelerating step deltas (ease-out)
        var prev = start
        var prevDelta = CGFloat.greatestFiniteMagnitude
        for pt in points {
            let stepDist = hypot(pt.x - prev.x, pt.y - prev.y)
            #expect(stepDist > 0)
            #expect(stepDist <= prevDelta + 0.001)
            #expect(pt.x >= prev.x && pt.x <= end.x)
            #expect(pt.y >= prev.y && pt.y <= end.y)
            prevDelta = stepDist
            prev = pt
        }
    }
}
