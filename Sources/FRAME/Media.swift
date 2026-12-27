import AVFoundation
import CoreImage
import ImageIO
import Photos
import UniformTypeIdentifiers

struct Edit { var crop = CGRect(x: 0, y: 0, width: 1, height: 1); var bright = 0.0, contrast = 1.0, saturation = 1.0
    func apply(_ input: CIImage) -> CIImage {
        let e = input.extent
        let r = CGRect(x: e.minX + crop.minX * e.width, y: e.minY + (1 - crop.maxY) * e.height,
                       width: floor(crop.width * e.width / 2) * 2, height: floor(crop.height * e.height / 2) * 2).integral
        return input.cropped(to: r).transformed(by: .init(translationX: -r.minX, y: -r.minY))
            .applyingFilter("CIColorControls", parameters: ["inputBrightness": bright, "inputContrast": contrast, "inputSaturation": saturation])
    }
}

final class Source {
    var duration = 0.0
    private var gif: [(Double, CGImage)] = []
    private var generator: AVAssetImageGenerator?
    init(url: URL) async throws {
        if url.pathExtension.lowercased() == "gif" {
            guard let s = CGImageSourceCreateWithURL(url as CFURL, nil) else { throw CocoaError(.fileReadCorruptFile) }
            for i in 0..<CGImageSourceGetCount(s) {
                guard let img = CGImageSourceCreateImageAtIndex(s, i, nil) else { continue }
                let p = CGImageSourceCopyPropertiesAtIndex(s, i, nil) as? [CFString: Any]
                let g = p?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
                let d = g?[kCGImagePropertyGIFUnclampedDelayTime] as? Double ?? 0.1
                gif.append((duration, img)); duration += d < 0.02 ? 0.1 : d
            }
            if gif.isEmpty { throw CocoaError(.fileReadCorruptFile) }
        } else {
            let a = AVURLAsset(url: url)
            duration = try await a.load(.duration).seconds
            let g = AVAssetImageGenerator(asset: a)
            g.appliesPreferredTrackTransform = true
            g.requestedTimeToleranceBefore = .zero; g.requestedTimeToleranceAfter = .zero
            generator = g
        }
    }
    func frame(_ t: Double) async throws -> CGImage {
        if let g = generator {
            return try await g.image(at: CMTime(seconds: min(t, max(0, duration - 0.05)), preferredTimescale: 600)).image
        }
        return (gif.last { $0.0 <= t + 0.001 } ?? gif[0]).1
    }
}

enum LivePhoto {
    static func export(_ src: Source, edit: Edit, start: Double, end: Double, still: Double, fps: Int32 = 30) async throws {
        guard await PHPhotoLibrary.requestAuthorization(for: .addOnly) == .authorized else { throw CocoaError(.userCancelled) }
        let id = UUID().uuidString, ci = CIContext()
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(id)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let photo = dir.appendingPathComponent("photo.jpg"), movie = dir.appendingPathComponent("video.mov")

        // Still: asset identifier lives in Apple maker note key "17"
        let key = edit.apply(CIImage(cgImage: try await src.frame(still)))
        guard let cg = ci.createCGImage(key, from: key.extent),
              let dst = CGImageDestinationCreateWithURL(photo as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { throw CocoaError(.fileWriteUnknown) }
        CGImageDestinationAddImage(dst, cg, [kCGImagePropertyMakerAppleDictionary: ["17": id], kCGImageDestinationLossyCompressionQuality: 0.95] as CFDictionary)
        guard CGImageDestinationFinalize(dst) else { throw CocoaError(.fileWriteUnknown) }

        // Movie: same identifier, plus a timed still-image-time track
        let w = try AVAssetWriter(outputURL: movie, fileType: .mov)
        let meta = AVMutableMetadataItem()
        meta.keySpace = .quickTimeMetadata; meta.key = "com.apple.quicktime.content.identifier" as NSString
        meta.value = id as NSString; meta.dataType = "com.apple.metadata.datatype.UTF-8"
        w.metadata = [meta]
        let video = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: Int(key.extent.width), AVVideoHeightKey: Int(key.extent.height)])
        let pixels = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Int(key.extent.width), kCVPixelBufferHeightKey as String: Int(key.extent.height)])
        let stillKey = "com.apple.quicktime.still-image-time"
        var desc: CMFormatDescription?
        CMMetadataFormatDescriptionCreateWithMetadataSpecifications(allocator: nil, metadataType: kCMMetadataFormatType_Boxed,
            metadataSpecifications: [[kCMMetadataFormatDescriptionMetadataSpecificationKey_Identifier as String: "mdta/" + stillKey,
              kCMMetadataFormatDescriptionMetadataSpecificationKey_DataType as String: "com.apple.metadata.datatype.int8"]] as CFArray,
            formatDescriptionOut: &desc)
        let timed = AVAssetWriterInput(mediaType: .metadata, outputSettings: nil, sourceFormatHint: desc)
        let marks = AVAssetWriterInputMetadataAdaptor(assetWriterInput: timed)
        w.add(video); w.add(timed)
        guard w.startWriting() else { throw w.error ?? CocoaError(.fileWriteUnknown) }
        w.startSession(atSourceTime: .zero)

        let mark = AVMutableMetadataItem()
        mark.keySpace = .quickTimeMetadata; mark.key = stillKey as NSString
        mark.value = 0 as NSNumber; mark.dataType = "com.apple.metadata.datatype.int8"
        marks.append(AVTimedMetadataGroup(items: [mark], timeRange: CMTimeRange(
            start: CMTime(seconds: still - start, preferredTimescale: 600), duration: CMTime(value: 1, timescale: 600))))
        timed.markAsFinished()

        for i in 0..<max(1, Int((end - start) * Double(fps))) {
            let image = edit.apply(CIImage(cgImage: try await src.frame(start + Double(i) / Double(fps))))
            while !video.isReadyForMoreMediaData {
                if w.status == .failed { throw w.error! }
                try await Task.sleep(nanoseconds: 5_000_000)
            }
            var buffer: CVPixelBuffer?
            guard let pool = pixels.pixelBufferPool else { throw CocoaError(.fileWriteUnknown) }
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
            guard let b = buffer else { throw CocoaError(.fileWriteOutOfSpace) }
            ci.render(image, to: b)
            guard pixels.append(b, withPresentationTime: CMTime(value: Int64(i), timescale: fps)) else { throw w.error ?? CocoaError(.fileWriteUnknown) }
        }
        video.markAsFinished()
        await w.finishWriting()
        if let e = w.error { throw e }

        try await PHPhotoLibrary.shared().performChanges {
            let r = PHAssetCreationRequest.forAsset()
            r.addResource(with: .photo, fileURL: photo, options: nil)
            r.addResource(with: .pairedVideo, fileURL: movie, options: nil)
        }
    }
}
