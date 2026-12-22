import Foundation

/// Pure geometry for placing a dragged display next to the others.
enum DisplayArrangement {
    /// How close (in points) a dragged edge must be to another display's edge to line up with it.
    static let alignmentThreshold: CGFloat = 24
    /// The least length of edge two neighbouring displays must share, so they never touch only at a corner.
    static let minimumSharedEdge: CGFloat = 1

    /// Returns the origin nearest `proposed` at which a display of `size` sits flush
    /// against at least one of `others`, sharing part of an edge, and overlaps none of them.
    /// Edges line up with a neighbour's edges when they are within `alignmentThreshold`,
    /// so the result may be up to that much further away than the very nearest origin.
    /// Returns nil when no such origin exists. With no other displays, returns `proposed`, rounded.
    static func snappedOrigin(
        size: CGSize,
        proposed: CGPoint,
        others: [CGRect],
        alignmentThreshold: CGFloat = alignmentThreshold
    ) -> CGPoint? {
        let start = CGPoint(x: proposed.x.rounded(), y: proposed.y.rounded())
        guard !others.isEmpty else { return start }

        func isFree(_ origin: CGPoint) -> Bool {
            let rect = CGRect(origin: origin, size: size)
            return !others.contains { overlaps(rect, $0) }
        }

        // Where the display comes to rest against any display it slides into, in each direction.
        let xStops = others.flatMap { [$0.minX - size.width, $0.maxX] }
        let yStops = others.flatMap { [$0.minY - size.height, $0.maxY] }

        var candidates: [CGPoint] = []
        for other in others {
            for x in [other.minX - size.width, other.maxX] { // left and right of it
                candidates += positions(
                    near: start.y, length: size.height, alongFrom: other.minY, to: other.maxY,
                    stops: yStops, threshold: alignmentThreshold
                ) { isFree(CGPoint(x: x, y: $0)) }.map { CGPoint(x: x, y: $0) }
            }
            for y in [other.minY - size.height, other.maxY] { // above and below it
                candidates += positions(
                    near: start.x, length: size.width, alongFrom: other.minX, to: other.maxX,
                    stops: xStops, threshold: alignmentThreshold
                ) { isFree(CGPoint(x: $0, y: y)) }.map { CGPoint(x: $0, y: y) }
            }
        }

        return candidates.min { distance($0, start) < distance($1, start) }
    }

    /// True when the rectangles share interior area. Rectangles that only touch do not overlap.
    static func overlaps(_ a: CGRect, _ b: CGRect) -> Bool {
        a.minX < b.maxX && b.minX < a.maxX && a.minY < b.maxY && b.minY < a.maxY
    }

    /// The free positions worth considering for a span of `length` that shares at least
    /// `minimumSharedEdge` with the span `lower...upper`: the one closest to `value`, lined up
    /// with the span's ends when near, and each of `stops`, for when another display is in the way.
    private static func positions(
        near value: CGFloat,
        length: CGFloat,
        alongFrom lower: CGFloat,
        to upper: CGFloat,
        stops: [CGFloat],
        threshold: CGFloat,
        isFree: (CGFloat) -> Bool
    ) -> [CGFloat] {
        let shared = min(minimumSharedEdge, length, upper - lower)
        let lowest = lower - length + shared
        let highest = upper - shared

        let clamped = min(max(value, lowest), highest)
        let aligned = [lower, upper - length].min { abs($0 - clamped) < abs($1 - clamped) } ?? clamped
        let closest = abs(aligned - clamped) <= threshold && isFree(aligned) ? aligned : clamped

        return ([closest] + stops.filter { $0 >= lowest && $0 <= highest }).filter(isFree)
    }

    private static func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
        hypot(a.x - b.x, a.y - b.y)
    }
}
