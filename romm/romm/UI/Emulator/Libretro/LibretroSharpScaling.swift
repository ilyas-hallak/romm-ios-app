import CoreGraphics

/// Sizes for the sharp bilinear picture: the drawable matches the area the
/// picture really covers on screen, and each axis is prescaled by the largest
/// whole number that still fits, only the remainder is smoothed.
enum LibretroSharpScaling {
    /// The largest `aspectRatio` (width / height) rectangle inside `bounds`,
    /// in pixels. Falls back to `source` while the view has no size yet.
    static func targetSize(bounds: CGSize, scale: CGFloat, aspectRatio: CGFloat, source: CGSize) -> CGSize {
        let width = bounds.width * scale
        let height = bounds.height * scale
        guard width >= 1, height >= 1, aspectRatio.isFinite, aspectRatio > 0 else { return source }
        if width / height > aspectRatio {
            return CGSize(width: (height * aspectRatio).rounded(), height: height.rounded())
        }
        return CGSize(width: width.rounded(), height: (width / aspectRatio).rounded())
    }

    /// Whole-number factor per axis, never below 1 (a smaller target only
    /// gets the smoothing).
    static func prescale(source: Int, target: Int) -> Int {
        guard source > 0 else { return 1 }
        return max(1, target / source)
    }
}
