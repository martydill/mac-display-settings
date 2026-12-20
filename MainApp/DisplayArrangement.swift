import Foundation

/// Pure geometry for placing a dragged display next to the others.
enum DisplayArrangement {
    /// How close (in points) a dragged edge must be to another display's edge to line up with it.
    static let alignmentThreshold: CGFloat = 24
    /// The least length of edge two neighbouring displays must share, so they never touch only at a corner.
    static let minimumSharedEdge: CGFloat = 1

    /// Returns the origin nearest `proposed` at which a display of `size` sits flush
    /// against at least one of `others`, sharing part of an edge, and overlaps none of them.
    /// Edges line up with a neighbour's edges when they are within `alignmentThreshold`.
    /// Returns nil when no such origin exists. With no other displays, returns `proposed`, rounded.
    static func snappedOrigin(
        size: CGSize,
        proposed: CGPoint,
        others: [CGRect],
        alignmentThreshold: CGFloat = alignmentThreshold
    ) -> CGPoint? {
        let start = CGPoint(x: proposed.x.rounded(), y: proposed.y.rounded())
        guard !others.isEmpty else { return start }

        var candidates: [CGPoint] = []
        for other in others {
            let y = slide(start.y, length: size.height, alongFrom: other.minY, to: other.maxY, threshold: alignmentThreshold)
            let x = slide(start.x, length: size.width, alongFrom: other.minX, to: other.maxX, threshold: alignmentThreshold)
            candidates.append(CGPoint(x: other.minX - size.width, y: y)) // left of it
            candidates.append(CGPoint(x: other.maxX, y: y))              // right of it
            candidates.append(CGPoint(x: x, y: other.minY - size.height)) // above it
            candidates.append(CGPoint(x: x, y: other.maxY))              // below it
        }

        return candidates
            .filter { origin in
                let rect = CGRect(origin: origin, size: size)
                return !others.contains { overlaps(rect, $0) }
            }
            .min { distance($0, start) < distance($1, start) }
    }

    /// True when the rectangles share interior area. Rectangles that only touch do not overlap.
    static func overlaps(_ a: CGRect, _ b: CGRect) -> Bool {
        a.minX < b.maxX && b.minX < a.maxX && a.minY < b.maxY && b.minY < a.maxY
    }

    /// Positions a span of `length` as close to `value` as possible while sharing at least
    /// `minimumSharedEdge` with the span `lower...upper`, lining up with its ends when near.
    private static func slide(
        _ value: CGFloat,
        length: CGFloat,
        alongFrom lower: CGFloat,
        to upper: CGFloat,
        threshold: CGFloat
    ) -> CGFloat {
        let shared = min(minimumSharedEdge, length, upper - lower)
        let clamped = min(max(value, lower - length + shared), upper - shared)
        let aligned = [lower, upper - length].min { abs($0 - clamped) < abs($1 - clamped) } ?? clamped
        return abs(aligned - clamped) <= threshold ? aligned : clamped
    }

    private static func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
        hypot(a.x - b.x, a.y - b.y)
    }
}
