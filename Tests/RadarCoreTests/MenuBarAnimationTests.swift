import XCTest

@testable import RadarCore

final class MenuBarAnimationTests: XCTestCase {
    func testLandingRequiresAPreviousResetIDToChange() {
        XCTAssertFalse(MenuBarAnimation.didLand(previousID: nil, currentID: nil))
        XCTAssertFalse(MenuBarAnimation.didLand(previousID: nil, currentID: "r1"))
        XCTAssertFalse(MenuBarAnimation.didLand(previousID: "r1", currentID: "r1"))
        XCTAssertFalse(MenuBarAnimation.didLand(previousID: "r1", currentID: nil))
        XCTAssertTrue(MenuBarAnimation.didLand(previousID: "r1", currentID: "r2"))
    }

    func testSweepAngleRunsSmoothlyThroughOneFullTurn() {
        XCTAssertEqual(MenuBarAnimation.sweepAngle(progress: 0), 0, accuracy: 1e-9)
        XCTAssertEqual(MenuBarAnimation.sweepAngle(progress: 0.5), .pi, accuracy: 1e-9)
        XCTAssertEqual(MenuBarAnimation.sweepAngle(progress: 1), 2 * .pi, accuracy: 1e-9)

        var previous = 0.0
        for step in 1...20 {
            let angle = MenuBarAnimation.sweepAngle(progress: Double(step) / 20)
            XCTAssertGreaterThan(angle, previous)
            previous = angle
        }
    }

    func testBounceScaleStartsAndEndsAtIdentity() {
        XCTAssertEqual(MenuBarAnimation.bounceScale(progress: 0), 1, accuracy: 1e-9)
        XCTAssertGreaterThan(MenuBarAnimation.bounceScale(progress: 0.2), 1.05)
        XCTAssertLessThan(MenuBarAnimation.bounceScale(progress: 0.75), 1.0)
        XCTAssertEqual(MenuBarAnimation.bounceScale(progress: 1), 1, accuracy: 1e-9)
    }

    func testImminentOpacitiesLightFromCentreOutWhileKeepingNeedleLit() {
        let s0 = MenuBarAnimation.imminentOpacities(step: 0)
        let s1 = MenuBarAnimation.imminentOpacities(step: 1)
        let s2 = MenuBarAnimation.imminentOpacities(step: 2)
        let s3 = MenuBarAnimation.imminentOpacities(step: 3)

        XCTAssertEqual(s0.dot, 1)
        XCTAssertLessThan(s0.inner, 1)
        XCTAssertLessThan(s0.outer, 1)
        XCTAssertEqual(s0.needle, 1)

        XCTAssertEqual(s1.inner, 1)
        XCTAssertEqual(s2.outer, 1)
        XCTAssertEqual(s3, .full)
        XCTAssertEqual(MenuBarAnimation.imminentOpacities(step: 4), s0)
    }

    func testHourglassRestsThenTurnsHalfwayAround() {
        XCTAssertEqual(MenuBarAnimation.hourglassAngle(elapsed: 0), 0, accuracy: 1e-9)
        XCTAssertEqual(MenuBarAnimation.hourglassAngle(elapsed: 1.4), 0, accuracy: 1e-9)
        XCTAssertEqual(MenuBarAnimation.hourglassAngle(elapsed: 1.75), .pi / 2, accuracy: 1e-9)
        XCTAssertEqual(MenuBarAnimation.hourglassAngle(elapsed: 1.999), .pi, accuracy: 1e-4)
        XCTAssertEqual(MenuBarAnimation.hourglassAngle(elapsed: 2.1), 0, accuracy: 1e-9)
    }
}
