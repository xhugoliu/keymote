import CoreGraphics
import Foundation
import KeymoteCore

/// High-frequency (120 Hz) smooth pointer movement & smooth pixel scrolling driver.
/// Shares a single timer pipeline with acceleration curves and sub-pixel accumulation.
public final class ContinuousMotionDriver: @unchecked Sendable {
    private enum Mode {
        case pointer(Direction2D, PointerSpeedProfile)
        case scroll(ScrollDirection, ScrollSpeedProfile)
    }

    private let queue = DispatchQueue(label: "keymote.motion.driver", qos: .userInteractive)
    private let eventSource: CGEventSource?
    private var timer: DispatchSourceTimer?
    private var mode: Mode?
    private var startNs: UInt64 = 0
    private var lastTickNs: UInt64 = 0
    private var remainderX: Double = 0
    private var remainderY: Double = 0
    private var lineRemainderX: Double = 0
    private var lineRemainderY: Double = 0
    private var scrollGestureActive: Bool = false

    // 120 Hz cadence (~8.33 ms)
    private static let tickIntervalNs: UInt64 = 8_333_333

    public init() {
        self.eventSource = CGEventSource(stateID: .hidSystemState)
    }

    public func startPointer(direction: Direction2D, profile: PointerSpeedProfile) {
        queue.async { [weak self] in
            guard let self else { return }
            self.stopInternal()
            let now = MonotonicClock.nowNanoseconds()
            self.mode = .pointer(direction, profile)
            self.startNs = now
            self.lastTickNs = now
            self.remainderX = 0
            self.remainderY = 0

            if profile.initialNudgePt > 0 {
                let (vx, vy) = Self.unitVector(for: direction)
                self.moveCursor(dx: vx * profile.initialNudgePt, dy: vy * profile.initialNudgePt)
            }
            self.startTimer()
        }
    }

    public func startScroll(direction: ScrollDirection, profile: ScrollSpeedProfile) {
        queue.async { [weak self] in
            guard let self else { return }
            self.stopInternal()
            let now = MonotonicClock.nowNanoseconds()
            self.mode = .scroll(direction, profile)
            self.startNs = now
            self.lastTickNs = now
            self.remainderX = 0
            self.remainderY = 0
            self.lineRemainderX = 0
            self.lineRemainderY = 0
            self.scrollGestureActive = true

            // Emit trackpad-style `began` phase so scroll enhancers (Mos, LinearMouse, etc.)
            // pass continuous pixel gestures through 1:1 instead of treating them as mouse wheel clicks.
            let (vx, vy) = Self.scrollVector(for: direction, invert: profile.invertDirection)
            let nudgeX = profile.initialNudgePx > 0 ? Int32((vx * profile.initialNudgePx).rounded()) : 0
            let nudgeY = profile.initialNudgePx > 0 ? Int32((vy * profile.initialNudgePx).rounded()) : 0
            self.postPixelScroll(dx: nudgeX, dy: nudgeY, phase: .began)
            self.startTimer()
        }
    }

    public func stop() {
        queue.async { [weak self] in
            self?.stopInternal()
        }
    }

    private func stopInternal() {
        let wasScrolling = scrollGestureActive
        scrollGestureActive = false
        timer?.cancel()
        timer = nil
        mode = nil
        remainderX = 0
        remainderY = 0
        lineRemainderX = 0
        lineRemainderY = 0
        if wasScrolling {
            postPixelScroll(dx: 0, dy: 0, phase: .ended)
        }
    }

    private func startTimer() {
        let t = DispatchSource.makeTimerSource(flags: .strict, queue: queue)
        t.schedule(
            deadline: .now() + .nanoseconds(Int(Self.tickIntervalNs)),
            repeating: .nanoseconds(Int(Self.tickIntervalNs)),
            leeway: .milliseconds(1)
        )
        t.setEventHandler { [weak self] in
            self?.handleTick()
        }
        timer = t
        t.resume()
    }

    private func handleTick() {
        guard let mode else { return }
        let now = MonotonicClock.nowNanoseconds()
        let dt = min(0.05, Double(now >= lastTickNs ? now - lastTickNs : 0) / 1_000_000_000.0)
        lastTickNs = now
        guard dt > 0 else { return }

        let elapsed = Double(now >= startNs ? now - startNs : 0) / 1_000_000_000.0

        switch mode {
        case .pointer(let direction, let profile):
            let rampT = min(1.0, elapsed / max(0.01, profile.rampDurationSec))
            let eased = pow(rampT, max(0.1, profile.accelerationExponent))
            let speed = profile.startSpeedPtPerSec + (profile.maxSpeedPtPerSec - profile.startSpeedPtPerSec) * eased
            let (vx, vy) = Self.unitVector(for: direction)

            remainderX += vx * speed * dt
            remainderY += vy * speed * dt

            let stepX = remainderX.rounded(.towardZero)
            let stepY = remainderY.rounded(.towardZero)
            if stepX != 0 || stepY != 0 {
                remainderX -= stepX
                remainderY -= stepY
                moveCursor(dx: stepX, dy: stepY)
            }

        case .scroll(let direction, let profile):
            let rampT = min(1.0, elapsed / max(0.01, profile.rampDurationSec))
            let eased = pow(rampT, max(0.1, profile.accelerationExponent))
            let speed = profile.startSpeedPxPerSec + (profile.maxSpeedPxPerSec - profile.startSpeedPxPerSec) * eased
            let (vx, vy) = Self.scrollVector(for: direction, invert: profile.invertDirection)

            remainderX += vx * speed * dt
            remainderY += vy * speed * dt

            let stepX = Int32(remainderX.rounded(.towardZero))
            let stepY = Int32(remainderY.rounded(.towardZero))
            if stepX != 0 || stepY != 0 {
                remainderX -= Double(stepX)
                remainderY -= Double(stepY)
                postPixelScroll(dx: stepX, dy: stepY, phase: .changed)
            }
        }
    }

    private func moveCursor(dx: Double, dy: Double) {
        let current = CGEvent(source: nil)?.location ?? .zero
        let target = clampToOnlineDisplays(CGPoint(x: current.x + dx, y: current.y + dy))

        guard let event = CGEvent(
            mouseEventSource: eventSource,
            mouseType: .mouseMoved,
            mouseCursorPosition: target,
            mouseButton: .left
        ) else { return }

        event.setDoubleValueField(.mouseEventDeltaX, value: target.x - current.x)
        event.setDoubleValueField(.mouseEventDeltaY, value: target.y - current.y)
        event.post(tap: .cghidEventTap)
    }

    private func postPixelScroll(dx: Int32, dy: Int32, phase: CGScrollPhase) {
        if phase == .changed && dx == 0 && dy == 0 { return }

        // Accumulate integer line deltas (1 line per 10 px) so CoreGraphics does not clamp
        // every 1-2 px 120 Hz frame up to deltaAxis1 = 1 (which causes runaway scrolling).
        lineRemainderY += Double(dy) / 10.0
        lineRemainderX += Double(dx) / 10.0
        let lineDeltaY = Int64(lineRemainderY.rounded(.towardZero))
        let lineDeltaX = Int64(lineRemainderX.rounded(.towardZero))
        lineRemainderY -= Double(lineDeltaY)
        lineRemainderX -= Double(lineDeltaX)

        guard let event = CGEvent(
            scrollWheelEvent2Source: eventSource,
            units: .pixel,
            wheelCount: 2,
            wheel1: dy,
            wheel2: dx,
            wheel3: 0
        ) else { return }

        event.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: lineDeltaY)
        event.setIntegerValueField(.scrollWheelEventDeltaAxis2, value: lineDeltaX)
        event.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: Int64(dy))
        event.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: Int64(dx))
        event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: Double(dy) / 10.0)
        event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: Double(dx) / 10.0)
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        event.setIntegerValueField(.scrollWheelEventScrollPhase, value: Int64(phase.rawValue))
        event.setIntegerValueField(.scrollWheelEventMomentumPhase, value: 0)

        // Post at session tap to bypass macOS raw HID scroll-wheel acceleration amplification.
        event.post(tap: .cgSessionEventTap)
    }

    private func clampToOnlineDisplays(_ point: CGPoint) -> CGPoint {
        var displayCount: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &displayCount) == .success, displayCount > 0 else {
            return point
        }
        var displays = Array(repeating: CGDirectDisplayID(0), count: Int(displayCount))
        guard CGGetOnlineDisplayList(displayCount, &displays, &displayCount) == .success else {
            return point
        }

        let boundsList = displays.prefix(Int(displayCount)).map { CGDisplayBounds($0) }
        for rect in boundsList where rect.contains(point) {
            return point
        }

        // Clamp to the nearest display rectangle so multi-monitor boundaries stay traversable without escaping off-screen.
        var bestPoint = point
        var bestDistSq = Double.greatestFiniteMagnitude
        for rect in boundsList {
            let maxX = max(rect.minX, rect.maxX - 1)
            let maxY = max(rect.minY, rect.maxY - 1)
            let cx = min(max(point.x, rect.minX), maxX)
            let cy = min(max(point.y, rect.minY), maxY)
            let ddx = point.x - cx
            let ddy = point.y - cy
            let distSq = ddx * ddx + ddy * ddy
            if distSq < bestDistSq {
                bestDistSq = distSq
                bestPoint = CGPoint(x: cx, y: cy)
            }
        }
        return bestPoint
    }

    private static func unitVector(for direction: Direction2D) -> (Double, Double) {
        switch direction {
        case .up: return (0, -1)
        case .down: return (0, 1)
        case .left: return (-1, 0)
        case .right: return (1, 0)
        }
    }

    private static func scrollVector(for direction: ScrollDirection, invert: Bool) -> (Double, Double) {
        let sign = invert ? -1.0 : 1.0
        switch direction {
        case .up: return (0, 1.0 * sign)
        case .down: return (0, -1.0 * sign)
        case .left: return (1.0 * sign, 0)
        case .right: return (-1.0 * sign, 0)
        }
    }
}
