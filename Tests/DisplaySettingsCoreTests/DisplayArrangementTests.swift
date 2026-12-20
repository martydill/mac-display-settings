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
