import ImageIO
import UIKit
import Vision

enum FaceHint: Equatable { case none, check, possible, unavailable }
enum FaceTools {
  static func thumbnail(_ data: Data) -> CGImage? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    return CGImageSourceCreateThumbnailAtIndex(
      source, 0,
      [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 1800,
      ] as CFDictionary)
  }
  static func crops(_ image: CGImage) throws -> [Data] {
    let request = VNDetectFaceRectanglesRequest()
    try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
    let frame = CGRect(x: 0, y: 0, width: image.width, height: image.height)
    return (request.results ?? []).sorted { $0.boundingBox.width > $1.boundingBox.width }.prefix(24)
      .compactMap { obs in
        let r = VNImageRectForNormalizedRect(obs.boundingBox, image.width, image.height)
        let edge = max(r.width, r.height) * 1.28
        let rect = CGRect(
          x: r.midX - edge / 2, y: frame.height - r.midY - edge / 2, width: edge, height: edge
        ).integral.intersection(frame)
        guard rect.width > 38, rect.height > 38, let crop = image.cropping(to: rect) else {
          return nil
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let side: CGFloat = 224
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format)
          .jpegData(withCompressionQuality: 0.85) { _ in
            UIImage(cgImage: crop).draw(in: CGRect(x: 0, y: 0, width: side, height: side))
          }
      }
  }
  static func candidates(_ data: Data) throws -> [Data] {
    guard let image = thumbnail(data) else { throw CocoaError(.fileReadCorruptFile) }
    return try crops(image)
  }
  static func descriptor(_ data: Data) throws -> VNFeaturePrintObservation? {
    let request = VNGenerateImageFeaturePrintRequest()
    request.revision = VNGenerateImageFeaturePrintRequestRevision2
    try VNImageRequestHandler(data: data, options: [:]).perform([request])
    return request.results?.first as? VNFeaturePrintObservation
  }
  // Generic visual similarity is only a cue to ask the reviewer. It cannot establish identity.
  static func hint(_ image: UIImage, references: [Data]) -> FaceHint {
    guard !references.isEmpty else { return .none }
    guard let data = image.jpegData(compressionQuality: 0.86), let scene = thumbnail(data) else {
      return .unavailable
    }
    do {
      let faces = try crops(scene)
      guard !faces.isEmpty else { return .none }
      let refs = try references.compactMap { try descriptor($0) }
      for face in faces {
        guard let print = try descriptor(face) else { continue }
        for ref in refs {
          var d: Float = 0
          try ref.computeDistance(&d, to: print)
          if d.isFinite && d < 0.44 { return .possible }
        }
      }
      return .check
    } catch { return .unavailable }
  }
}
