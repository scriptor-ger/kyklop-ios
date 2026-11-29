// Map camera: zoom, free rotation and view center expressed as one affine transform.

import SwiftUI

/// Describes which part of the map is visible and converts between map pixels and screen points.
nonisolated struct MapCamera: Equatable, Animatable {
    /// Screen points per map pixel.
    var scale: CGFloat = 1
    /// Rotation in radians, positive clockwise.
    var rotation: CGFloat = 0
    /// Map pixel at the center of the viewport.
    var center: CGPoint = .zero

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(AnimatablePair(scale, rotation), AnimatablePair(center.x, center.y)) }
        set {
            scale = newValue.first.first
            rotation = newValue.first.second
            center = CGPoint(x: newValue.second.first, y: newValue.second.second)
        }
    }

    /// Transform from map pixels to screen points of a viewport of size `size`.
    func transform(in size: CGSize) -> CGAffineTransform {
        CGAffineTransform(translationX: size.width / 2, y: size.height / 2)
            .rotated(by: rotation)
            .scaledBy(x: scale, y: scale)
            .translatedBy(x: -center.x, y: -center.y)
    }

    func screenPoint(_ mapPoint: CGPoint, in size: CGSize) -> CGPoint {
        mapPoint.applying(transform(in: size))
    }

    func mapPoint(_ screenPoint: CGPoint, in size: CGSize) -> CGPoint {
        screenPoint.applying(transform(in: size).inverted())
    }

    /// Converts a translation in screen points to map pixels, taking the rotation into account.
    func mapVector(fromScreenVector vector: CGSize) -> CGSize {
        let dx = vector.width / max(scale, 0.0001)
        let dy = vector.height / max(scale, 0.0001)
        let cosine = cos(-rotation), sine = sin(-rotation)
        return CGSize(width: dx * cosine - dy * sine, height: dx * sine + dy * cosine)
    }

    /// Moves the center so that `mapPoint` ends up at `screenPoint`.
    mutating func anchor(_ mapPoint: CGPoint, to screenPoint: CGPoint, in size: CGSize) {
        let dx = (screenPoint.x - size.width / 2) / max(scale, 0.0001)
        let dy = (screenPoint.y - size.height / 2) / max(scale, 0.0001)
        let cosine = cos(-rotation), sine = sin(-rotation)
        center = CGPoint(
            x: mapPoint.x - (dx * cosine - dy * sine),
            y: mapPoint.y - (dx * sine + dy * cosine)
        )
    }

    /// Camera that fits `bounds` completely into the viewport with some margin.
    static func fitting(_ bounds: CGRect, in size: CGSize, rotation: CGFloat, margin: CGFloat = 0.9) -> MapCamera {
        let cosine = abs(cos(rotation)), sine = abs(sin(rotation))
        let rotatedWidth = max(1, bounds.width * cosine + bounds.height * sine)
        let rotatedHeight = max(1, bounds.width * sine + bounds.height * cosine)
        let scale = min(size.width / rotatedWidth, size.height / rotatedHeight) * margin
        return MapCamera(
            scale: max(scale, 0.01),
            rotation: rotation,
            center: CGPoint(x: bounds.midX, y: bounds.midY)
        )
    }

    /// Normalizes a rotation to (-π, π].
    static func normalizedRotation(_ rotation: CGFloat) -> CGFloat {
        var value = rotation.truncatingRemainder(dividingBy: 2 * .pi)
        if value <= -.pi { value += 2 * .pi }
        if value > .pi { value -= 2 * .pi }
        return value
    }

    /// Guards against NaN and infinity, which gestures occasionally produce.
    var isValid: Bool {
        scale.isFinite && scale > 0 && rotation.isFinite && center.x.isFinite && center.y.isFinite
    }

    /// Moves the map on screen by `vector` points.
    mutating func translate(byScreenVector vector: CGSize) {
        let delta = mapVector(fromScreenVector: vector)
        center = CGPoint(x: center.x - delta.width, y: center.y - delta.height)
    }

    /// How far `bounds` is moved on screen beyond its allowed position.
    /// Any position is allowed in which no outer edge of `bounds` lies inside `frame`.
    /// If the map is smaller than `frame` along an axis, only the centered position is allowed there.
    func overscroll(of bounds: CGRect, beyond frame: CGRect, in size: CGSize) -> CGSize {
        guard !bounds.isNull, !bounds.isEmpty, !frame.isNull else { return .zero }
        let onScreen = bounds.applying(transform(in: size))
        func axis(_ minValue: CGFloat, _ length: CGFloat, _ frameMin: CGFloat, _ frameLength: CGFloat) -> CGFloat {
            if length < frameLength {
                return minValue - (frameMin + (frameLength - length) / 2)
            }
            let lowest = frameMin + frameLength - length
            return minValue - min(max(minValue, lowest), frameMin)
        }
        return CGSize(
            width: axis(onScreen.minX, onScreen.width, frame.minX, frame.width),
            height: axis(onScreen.minY, onScreen.height, frame.minY, frame.height)
        )
    }

    /// Whether both cameras show practically the same view: within 2 % zoom, 0.01 rad rotation
    /// and 2 screen points of offset.
    func isClose(to other: MapCamera) -> Bool {
        abs(scale - other.scale) / max(other.scale, 0.0001) < 0.02
            && abs(Self.normalizedRotation(rotation - other.rotation)) < 0.01
            && abs(center.x - other.center.x) * scale < 2
            && abs(center.y - other.center.y) * scale < 2
    }
}
