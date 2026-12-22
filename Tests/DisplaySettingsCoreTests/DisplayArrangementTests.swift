import Foundation
import XCTest
@testable import DisplaySettingsCore

final class DisplayArrangementTests: XCTestCase {
    private let main = CGRect(x: 0, y: 0, width: 1920, height: 1080)
    private let size = CGSize(width: 1440, height: 900)

    private func snap(_ proposed: CGPoint, others: [CGRect]? = nil) -> CGPoint? {
        DisplayArrangement.snappedOrigin(size: size, proposed: proposed, others: others ?? [main])
    }

    private func assertAttached(_ origin: CGPoint?, to others: [CGRect], file: StaticString = #filePath, line: UInt = #line) {
        guard let origin else { return XCTFail("No origin", file: file, line: line) }
        let rect = CGRect(origin: origin, size: size)
        for other in others {
            XCTAssertFalse(DisplayArrangement.overlaps(rect, other), "\(rect) overlaps \(other)", file: file, line: line)
        }
        let touches = others.contains { other in
            let sharesVerticalEdge = (rect.maxX == other.minX || rect.minX == other.maxX)
                && min(rect.maxY, other.maxY) - max(rect.minY, other.minY) > 0
            let sharesHorizontalEdge = (rect.maxY == other.minY || rect.minY == other.maxY)
                && min(rect.maxX, other.maxX) - max(rect.minX, other.minX) > 0
            return sharesVerticalEdge || sharesHorizontalEdge
        }
        XCTAssertTrue(touches, "\(rect) shares no edge with \(others)", file: file, line: line)
    }

    func testWithNoOtherDisplaysReturnsRoundedProposal() {
        XCTAssertEqual(snap(CGPoint(x: 10.4, y: -3.6), others: []), CGPoint(x: 10, y: -4))
    }

    func testOverlappingDropMovesFlushToNearestSide() {
        // Dropped mostly to the right of main but overlapping it by 100 points.
        XCTAssertEqual(snap(CGPoint(x: 1820, y: 300)), CGPoint(x: 1920, y: 300))
    }

    func testDetachedDropIsPulledBackAgainstNearestSide() {
        // Dropped with a gap below main.
        let result = snap(CGPoint(x: 200, y: 1400))
        XCTAssertEqual(result, CGPoint(x: 200, y: 1080))
        assertAttached(result, to: [main])
    }

    func testAlignsWithNeighbourEdgeWithinThreshold() {
        XCTAssertEqual(snap(CGPoint(x: 1925, y: 15)), CGPoint(x: 1920, y: 0))
        // Bottom edges line up: 1080 - 900 = 180.
        XCTAssertEqual(snap(CGPoint(x: 1925, y: 170)), CGPoint(x: 1920, y: 180))
    }

    func testDoesNotAlignBeyondThreshold() {
        XCTAssertEqual(snap(CGPoint(x: 1925, y: 60)), CGPoint(x: 1920, y: 60))
    }

    func testDiagonalDropSharesAnEdgeNotJustACorner() {
        // Up and to the left of main's top-left corner.
        let result = snap(CGPoint(x: -1500, y: -1000))
        assertAttached(result, to: [main])
    }

    func testNeverOverlapsAThirdDisplay() {
        let right = CGRect(x: 1920, y: 0, width: 1920, height: 1080)
        let others = [main, right]
        // Dropped straddling the seam between main and the right display.
        let result = snap(CGPoint(x: 1500, y: 500), others: others)
        assertAttached(result, to: others)
    }

    func testSettlesInCornerBetweenTwoDisplays() {
        // Above main there is room to the left of the raised right-hand display, but only by sliding left.
        let raised = CGRect(x: 1920, y: -400, width: 2560, height: 1440)
        XCTAssertEqual(snap(CGPoint(x: 566, y: -368), others: [main, raised]), CGPoint(x: 480, y: -900))
    }

    func testStaysNearTheDropAcrossManyDrops() {
        // Any free origin flush with a display is a possible answer; none may be much nearer than the one chosen.
        let raised = CGRect(x: 1920, y: -400, width: 2560, height: 1440)
        let others = [main, raised]
        var flush: [CGPoint] = []
        for other in others {
            for y in stride(from: other.minY - size.height + 1, to: other.maxY, by: 1) {
                flush += [CGPoint(x: other.minX - size.width, y: y), CGPoint(x: other.maxX, y: y)]
            }
            for x in stride(from: other.minX - size.width + 1, to: other.maxX, by: 1) {
                flush += [CGPoint(x: x, y: other.minY - size.height), CGPoint(x: x, y: other.maxY)]
            }
        }
        flush = flush.filter { origin in
            !others.contains { DisplayArrangement.overlaps(CGRect(origin: origin, size: size), $0) }
        }
        for x in stride(from: CGFloat(-2000), through: 4500, by: 650) {
            for y in stride(from: CGFloat(-2000), through: 2000, by: 410) {
                let drop = CGPoint(x: x, y: y)
                guard let result = snap(drop, others: others) else { return XCTFail("No origin for \(drop)") }
                let nearest = flush.map { hypot($0.x - x, $0.y - y) }.min() ?? 0
                XCTAssertLessThanOrEqual(
                    hypot(result.x - x, result.y - y), nearest + DisplayArrangement.alignmentThreshold, "\(drop)"
                )
            }
        }
    }

    func testResultAlwaysValidAcrossManyDrops() {
        let above = CGRect(x: 300, y: -1080, width: 1920, height: 1080)
        let others = [main, above]
        for x in stride(from: -4000, through: 4000, by: 370) {
            for y in stride(from: -3000, through: 3000, by: 290) {
                assertAttached(snap(CGPoint(x: x, y: y), others: others), to: others)
            }
        }
    }

    func testOverlapsTreatsTouchingRectsAsSeparate() {
        let right = CGRect(x: 1920, y: 0, width: 100, height: 100)
        XCTAssertFalse(DisplayArrangement.overlaps(main, right))
        XCTAssertTrue(DisplayArrangement.overlaps(main, right.offsetBy(dx: -1, dy: 0)))
    }
}
