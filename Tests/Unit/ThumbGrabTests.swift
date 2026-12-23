import UIKit
import XCTest
@testable import Nexora

/// The invisible control around a slider's thumb.
@MainActor
final class ThumbGrabTests: XCTestCase {
    private final class FakeTouch: UITouch {
        var point = CGPoint.zero
        override func location(in view: UIView?) -> CGPoint { point }
    }

    private final class FakePan: UIPanGestureRecognizer {
        var speed = CGPoint.zero
        override func velocity(in view: UIView?) -> CGPoint { speed }
    }

    private var control: ThumbGrabControl!
    private var touch: FakeTouch!
    private var moves: [CGFloat] = []
    private var ends: [Bool] = []

    override func setUp() async throws {
        control = ThumbGrabControl(frame: CGRect(x: 0, y: 0, width: 300, height: 44))
        control.thumbCenter = 150
        touch = FakeTouch()
        moves = []
        ends = []
        control.onMove = { [weak self] center in self?.moves.append(center) }
        control.onFinish = { [weak self] completed in self?.ends.append(completed) }
    }

    private func grab(at x: CGFloat) {
        touch.point = CGPoint(x: x, y: 22)
        XCTAssertTrue(control.beginTracking(touch, with: nil))
    }

    private func nextTurn() async throws { try await Task.sleep(nanoseconds: 100_000_000) }

    func testOnlyTheThumbTakesTheFinger() {
        XCTAssertTrue(control.point(inside: CGPoint(x: 150, y: 22), with: nil))
        XCTAssertTrue(control.point(inside: CGPoint(x: 129, y: 2), with: nil))
        XCTAssertFalse(control.point(inside: CGPoint(x: 127, y: 22), with: nil))
        XCTAssertFalse(control.point(inside: CGPoint(x: 173, y: 22), with: nil))
        control.isEnabled = false
        XCTAssertFalse(control.point(inside: CGPoint(x: 150, y: 22), with: nil))
    }

    func testTheThumbKeepsItsDistanceToTheFinger() {
        grab(at: 158)
        touch.point.x = 178
        XCTAssertTrue(control.continueTracking(touch, with: nil))
        XCTAssertEqual(moves, [170])
        control.endTracking(touch, with: nil)
        XCTAssertEqual(ends, [true])
    }

    func testACancelledDragEndsOnce() async throws {
        grab(at: 150)
        control.cancelTracking(with: nil)
        try await nextTurn()
        XCTAssertEqual(ends, [false])
        XCTAssertFalse(control.continueTracking(touch, with: nil), "The finger is still down, but the drag is over")
        control.endTracking(touch, with: nil)
        XCTAssertEqual(ends, [false])
    }

    func testANewDragIsNotCancelledByTheOldOne() async throws {
        grab(at: 150)
        control.stopDrag()
        grab(at: 150)
        try await nextTurn()
        XCTAssertEqual(ends, [])
        control.endTracking(touch, with: nil)
        XCTAssertEqual(ends, [true])
    }

    func testLeavingThePageEndsTheDrag() async throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 300, height: 300))
        window.addSubview(control)
        grab(at: 150)
        control.removeFromSuperview()
        try await nextTurn()
        XCTAssertEqual(ends, [false])
    }

    func testThePageMayOnlyScrollWhileTheThumbIsFree() {
        let pan = FakePan()
        pan.speed = CGPoint(x: 10, y: 200)
        XCTAssertTrue(control.gestureRecognizerShouldBegin(pan))
        pan.speed = CGPoint(x: 200, y: 10)
        XCTAssertFalse(control.gestureRecognizerShouldBegin(pan))
        grab(at: 150)
        pan.speed = CGPoint(x: 10, y: 200)
        XCTAssertFalse(control.gestureRecognizerShouldBegin(pan))
    }
}
