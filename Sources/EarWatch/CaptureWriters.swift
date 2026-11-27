import AVFoundation
import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum PhotoWriter {
    /// Writes a rendered ("as shown") image as JPEG.
    static func write(_ image: CGImage, to url: URL) throws {
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
        else { throw CaptureError.cannotWrite(url) }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw CaptureError.cannotWrite(url) }
    }

    /// Writes the ear camera's JPEG bytes unchanged ("original").
    static func write(_ jpeg: Data, to url: URL) throws {
        try jpeg.write(to: url, options: .withoutOverwriting)
    }
}

enum CaptureError: LocalizedError {
    case cannotWrite(URL)
    case noPicture

    var errorDescription: String? {
        switch self {
        case .cannotWrite(let url): "Could not save to \(url.deletingLastPathComponent().path)."
        case .noPicture: "There is no picture to save yet."
        }
    }
}

/// Writes an MP4 (H.264) from frames rendered by Core Image. Not thread-safe: use from one queue.
final class RecordingWriter {
    let url: URL
    private let writer: AVAssetWriter
    private let input: AVAssetWriterInput
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private let size: CGSize
    private var firstFrameTime: ContinuousClock.Instant?
    private var lastPresentationTime: CMTime = .invalid
    private(set) var frameCount = 0

    init(url: URL, size: CGSize) throws {
        self.url = url
        self.size = size
        writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: Int(size.width),
            AVVideoHeightKey: Int(size.height),
        ])
        input.expectsMediaDataInRealTime = true
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Int(size.width),
            kCVPixelBufferHeightKey as String: Int(size.height),
        ])
        guard writer.canAdd(input) else { throw CaptureError.cannotWrite(url) }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? CaptureError.cannotWrite(url) }
        writer.startSession(atSourceTime: .zero)
    }

    /// Appends `image` (extent at the origin, `size` large) at the time it arrived.
    func append(_ image: CIImage, at time: ContinuousClock.Instant, context: CIContext) {
        let start = firstFrameTime ?? time
        firstFrameTime = start
        let presentationTime = CMTime(seconds: (time - start).inSeconds, preferredTimescale: 600)
        guard presentationTime > lastPresentationTime || !lastPresentationTime.isValid,
              input.isReadyForMoreMediaData,
              let pool = adaptor.pixelBufferPool
        else { return }
        var buffer: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
        guard let buffer else { return }
        let scaled = image.transformed(by: CGAffineTransform(
            scaleX: size.width / image.extent.width, y: size.height / image.extent.height))
        context.render(scaled, to: buffer, bounds: CGRect(origin: .zero, size: size), colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        if adaptor.append(buffer, withPresentationTime: presentationTime) {
            lastPresentationTime = presentationTime
            frameCount += 1
        }
    }

    func finish(completion: @escaping @Sendable (Result<URL, Error>) -> Void) {
        input.markAsFinished()
        // The writer is only touched again in its own completion handler.
        nonisolated(unsafe) let writer = writer
        let url = url, hasFrames = frameCount > 0
        guard hasFrames else {
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: url)
            return completion(.failure(CaptureError.noPicture))
        }
        writer.finishWriting {
            if writer.status == .completed {
                completion(.success(url))
            } else {
                completion(.failure(writer.error ?? CaptureError.cannotWrite(url)))
            }
        }
    }
}
