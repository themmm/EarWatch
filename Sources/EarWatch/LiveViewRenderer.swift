import CoreImage
import CoreImage.CIFilterBuiltins
import EarWatchCore
import Foundation

/// The parts of `LiveViewState` the renderer needs, as a snapshot that can cross threads.
struct RenderParameters: Sendable, Equatable {
    var angleDegrees: Double
    var zoom: Double
    var isMirrored: Bool
    var isAutoEnhanced: Bool

    init(_ state: LiveViewState) {
        angleDegrees = state.displayAngle
        zoom = state.zoom
        isMirrored = state.isMirrored
        isAutoEnhanced = state.isAutoEnhanced
    }
}

/// Renders the live view "as shown": the round field of view (as wide as the picture is tall,
/// centred, so it always lies inside the real picture), rotated, zoomed and mirrored, on a
/// black square. Auto enhance is applied beforehand by `AutoEnhancer`.
struct LiveViewRenderer {
    /// Side of the rendered square in pixels (the field of view is 480 camera pixels).
    static let outputSide: CGFloat = 960

    func decode(_ jpeg: Data) -> CIImage? {
        guard let image = CIImage(data: jpeg), !image.extent.isEmpty else { return nil }
        // Put the picture's origin at (0, 0).
        return image.transformed(by: CGAffineTransform(translationX: -image.extent.minX, y: -image.extent.minY))
    }

    func asShown(_ picture: CIImage, _ parameters: RenderParameters) -> CIImage {
        let side = Self.outputSide
        let extent = picture.extent
        let fieldOfViewDiameter = min(extent.width, extent.height)
        let scale = side / fieldOfViewDiameter
        let radians = parameters.angleDegrees * .pi / 180 // Core Image is y-up: positive = counter-clockwise.

        let transform = CGAffineTransform(translationX: -extent.midX, y: -extent.midY)
            .concatenating(CGAffineTransform(scaleX: parameters.zoom, y: parameters.zoom))
            .concatenating(CGAffineTransform(rotationAngle: radians))
            .concatenating(CGAffineTransform(scaleX: parameters.isMirrored ? -scale : scale, y: scale))
            .concatenating(CGAffineTransform(translationX: side / 2, y: side / 2))
        let square = CGRect(x: 0, y: 0, width: side, height: side)

        let fieldOfView = CIFilter.radialGradient() // white inside the round field of view
        fieldOfView.center = CGPoint(x: side / 2, y: side / 2)
        fieldOfView.radius0 = Float(side / 2 - 1.5)
        fieldOfView.radius1 = Float(side / 2)
        fieldOfView.color0 = .white
        fieldOfView.color1 = .black

        let blend = CIFilter.blendWithMask()
        blend.inputImage = picture.clampedToExtent().transformed(by: transform).cropped(to: square)
        blend.backgroundImage = CIImage(color: .black).cropped(to: square)
        blend.maskImage = fieldOfView.outputImage?.cropped(to: square)
        return (blend.outputImage ?? CIImage(color: .black)).cropped(to: square)
    }
}

/// Auto enhance: Core Image's automatic tone and colour correction. Analysing a picture is
/// too slow to do for every frame and would make the live view flicker, so the analysis is
/// redone only every few frames and its corrections are reused in between.
/// Not thread-safe: use from one queue.
final class AutoEnhancer {
    static let framesPerAnalysis = 8

    private var filters: [CIFilter] = []
    private var framesSinceAnalysis = framesPerAnalysis

    func apply(to picture: CIImage) -> CIImage {
        if framesSinceAnalysis >= Self.framesPerAnalysis {
            filters = picture.autoAdjustmentFilters(options: [.redEye: false])
            framesSinceAnalysis = 0
        }
        framesSinceAnalysis += 1
        return filters.reduce(picture) { image, filter in
            filter.setValue(image, forKey: kCIInputImageKey)
            return filter.outputImage ?? image
        }.cropped(to: picture.extent)
    }
}
