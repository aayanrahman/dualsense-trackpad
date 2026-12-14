import XCTest
@testable import TrackpadCore

final class AccelerationCurveTests: XCTestCase {
    func testZeroAccelerationIsStrictlyLinear() {
        let curve = AccelerationCurve()
        XCTAssertEqual(curve.gain(forSpeedMMPerSec: 1.0, acceleration: 0.0), 1.0, accuracy: 1e-9)
        XCTAssertEqual(curve.gain(forSpeedMMPerSec: 50.0, acceleration: 0.0), 1.0, accuracy: 1e-9)
        XCTAssertEqual(curve.gain(forSpeedMMPerSec: 300.0, acceleration: 0.0), 1.0, accuracy: 1e-9)
    }

    func testDefaultAccelerationMonotonicallyIncreasesWithSpeed() {
        let curve = AccelerationCurve()
        let speeds = [1.0, 5.0, 15.0, 30.0, 60.0, 120.0, 250.0, 500.0]
        var previous = 0.0
        for s in speeds {
            let g = curve.gain(forSpeedMMPerSec: s, acceleration: 1.0)
            XCTAssertGreaterThan(g, previous, "Gain must strictly increase at speed \(s)")
            previous = g
        }
        // Slow precision movement should be damped below 1.0; fast flicks should boost well above 2.5x.
        XCTAssertLessThan(curve.gain(forSpeedMMPerSec: 3.0, acceleration: 1.0), 0.9)
        XCTAssertGreaterThan(curve.gain(forSpeedMMPerSec: 150.0, acceleration: 1.0), 3.0)
    }

    func testJitterDeadzoneSuppressesTinyNoise() {
        let curve = AccelerationCurve()
        let tiny = Vector2D(dx: 0.0001, dy: 0.0001) // ~0.005mm < 0.025mm deadzone
        let out = curve.cursorDelta(normalizedDelta: tiny, dt: 0.008, sensitivity: 1.0, acceleration: 1.0)
        XCTAssertEqual(out, .zero)
    }

    func testIsotropicPhysicalScalingAcrossPadAspectRatio() {
        let curve = AccelerationCurve()
        // Move 5mm horizontally vs 5mm vertically in the same dt.
        let dxNorm = 5.0 / DualSenseHardware.padWidthMM
        let dyNorm = 5.0 / DualSenseHardware.padHeightMM

        let outX = curve.cursorDelta(normalizedDelta: Vector2D(dx: dxNorm, dy: 0), dt: 0.05, sensitivity: 1.0, acceleration: 1.0)
        let outY = curve.cursorDelta(normalizedDelta: Vector2D(dx: 0, dy: dyNorm), dt: 0.05, sensitivity: 1.0, acceleration: 1.0)

        XCTAssertEqual(outX.dx, outY.dy, accuracy: 1e-6)
        XCTAssertEqual(outX.dy, 0, accuracy: 1e-9)
        XCTAssertEqual(outY.dx, 0, accuracy: 1e-9)
    }

    func testAbsoluteScreenMappingWithMargin() {
        let curve = AccelerationCurve()
        let center = curve.absoluteScreenPosition(padPosition: Point2D(x: 0.5, y: 0.5), margin: 0.05)
        XCTAssertEqual(center.x, 0.5, accuracy: 1e-9)
        XCTAssertEqual(center.y, 0.5, accuracy: 1e-9)

        // Inside the edge margin clamps cleanly to exact screen edges (0 and 1).
        let topLeft = curve.absoluteScreenPosition(padPosition: Point2D(x: 0.03, y: 0.02), margin: 0.05)
        XCTAssertEqual(topLeft.x, 0.0, accuracy: 1e-9)
        XCTAssertEqual(topLeft.y, 0.0, accuracy: 1e-9)

        let bottomRight = curve.absoluteScreenPosition(padPosition: Point2D(x: 0.96, y: 0.98), margin: 0.05)
        XCTAssertEqual(bottomRight.x, 1.0, accuracy: 1e-9)
        XCTAssertEqual(bottomRight.y, 1.0, accuracy: 1e-9)
    }

    func testDualSenseCoordinateConversion() {
        XCTAssertNil(TouchPoint.fromDualSense(slot: 0, rawX: 0, rawY: 0))

        let topLeft = TouchPoint.fromDualSense(slot: 0, rawX: -1.0, rawY: 1.0)
        XCTAssertEqual(topLeft?.position.x ?? -1, 0.0, accuracy: 1e-6)
        XCTAssertEqual(topLeft?.position.y ?? -1, 0.0, accuracy: 1e-6)

        let bottomRight = TouchPoint.fromDualSense(slot: 1, rawX: 1.0, rawY: -1.0)
        XCTAssertEqual(bottomRight?.slot, 1)
        XCTAssertEqual(bottomRight?.position.x ?? -1, 1.0, accuracy: 1e-6)
        XCTAssertEqual(bottomRight?.position.y ?? -1, 1.0, accuracy: 1e-6)
    }
}
