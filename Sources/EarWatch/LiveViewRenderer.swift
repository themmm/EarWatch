import CoreImage
import CoreImage.CIFilterBuiltins
import EarWatchCore
import Foundation

/// The parts of `LiveViewState` the renderer needs, as a snapshot that can cross threads.
struct RenderParameters: Sendable, Equatable {
    var angleDegrees: Double
    var zoom: Double
    var isMirrored: Bool
    var brightness: Double
    var contrast: Double

    init(_ state: LiveViewState) {
        angleDegrees = state.displayAngle
        zoom = state.zoom
        isMirrored = state.isMirrored
        brightness = state.brightness
        contrast = state.contrast
    }
}

/// Renders the live view "as shown": the round field of view (as wide as the picture is tall,
/// centred, so it always lies inside the real picture), rotated, zoomed, mirrored and
/// adjusted, on a black square.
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

        let colorControls = CIFilter.colorControls()
        colorControls.inputImage = picture.clampedToExtent().transformed(by: transform).cropped(to: square)
        colorControls.brightness = Float(parameters.brightness)
        colorControls.contrast = Float(parameters.contrast)
        colorControls.saturation = 1

        let fieldOfView = CIFilter.radialGradient() // white inside the round field of view
        fieldOfView.center = CGPoint(x: side / 2, y: side / 2)
        fieldOfView.radius0 = Float(side / 2 - 1.5)
        fieldOfView.radius1 = Float(side / 2)
        fieldOfView.color0 = .white
        fieldOfView.color1 = .black

        let blend = CIFilter.blendWithMask()
        blend.inputImage = colorControls.outputImage
        blend.backgroundImage = CIImage(color: .black).cropped(to: square)
        blend.maskImage = fieldOfView.outputImage?.cropped(to: square)
        return (blend.outputImage ?? CIImage(color: .black)).cropped(to: square)
    }
}
