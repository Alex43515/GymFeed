import AVFoundation
import CoreImage
import Foundation

/// Joins short pieces of videos the way the video plugin does and prints the
/// colour in the middle of each piece, raw from the decoder and through Core
/// Image. An empty picture is dark green.
final class Look: NSObject, AVVideoCompositing {
  nonisolated(unsafe) static var seen: [(Double, String)] = []
  static let lock = NSLock()
  static let context = CIContext(options: [
    .workingColorSpace: NSNull(), .outputColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
  ])
  var sourcePixelBufferAttributes: [String: any Sendable]? = [
    kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA)
  ]
  var requiredPixelBufferAttributesForRenderContext: [String: any Sendable] = [
    kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA)
  ]
  func renderContextChanged(_ c: AVVideoCompositionRenderContext) {}
  func startRequest(_ r: AVAsynchronousVideoCompositionRequest) {
    let source = r.sourceTrackIDs.lazy.compactMap { r.sourceFrame(byTrackID: $0.int32Value) }.first
    let out = r.renderContext.newPixelBuffer()!
    var text = "none"
    if let source {
      let image = CIImage(cvPixelBuffer: source)
      Look.context.render(image, to: out)
      text = "raw \(middle(source)) ci \(middle(out, of: source)) \(CVPixelBufferGetWidth(source))x\(CVPixelBufferGetHeight(source))"
    }
    Look.lock.lock()
    Look.seen.append((r.compositionTime.seconds, text))
    Look.lock.unlock()
    r.finish(withComposedVideoFrame: out)
  }
}

func middle(_ b: CVPixelBuffer, of size: CVPixelBuffer? = nil) -> String {
  CVPixelBufferLockBaseAddress(b, .readOnly)
  defer { CVPixelBufferUnlockBaseAddress(b, .readOnly) }
  guard let base = CVPixelBufferGetBaseAddress(b) else { return "?" }
  let h = CVPixelBufferGetHeight(b)
  let x = min(CVPixelBufferGetWidth(b), CVPixelBufferGetWidth(size ?? b)) / 2
  let y = size == nil ? h / 2 : max(0, h - CVPixelBufferGetHeight(size!) / 2 - 1)
  let p = base.advanced(by: y * CVPixelBufferGetBytesPerRow(b) + x * 4)
    .assumingMemoryBound(to: UInt8.self)
  return "(\(p[2]),\(p[1]),\(p[0]))"
}

func join(_ name: String, _ files: [String], separate: Bool, in folder: String) async {
  do {
    let whole = AVMutableComposition()
    let piece = CMTime(value: 15, timescale: 30)
    var track: AVMutableCompositionTrack?
    var orders: [AVMutableVideoCompositionInstruction] = []
    var at = CMTime.zero
    var assets: [AVURLAsset] = []
    for file in files {
      let asset = AVURLAsset(url: URL(fileURLWithPath: "\(folder)/\(file).mp4"))
      assets.append(asset)
      let video = try await asset.loadTracks(withMediaType: .video)[0]
      if separate || track == nil {
        track = whole.addMutableTrack(
          withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)
      }
      try track!.insertTimeRange(CMTimeRange(start: .zero, duration: piece), of: video, at: at)
      let order = AVMutableVideoCompositionInstruction()
      order.timeRange = CMTimeRange(start: at, duration: piece)
      order.layerInstructions = [AVMutableVideoCompositionLayerInstruction(assetTrack: track!)]
      orders.append(order)
      at = at + piece
    }
    let picture = AVMutableVideoComposition()
    picture.customVideoCompositorClass = Look.self
    picture.renderSize = CGSize(width: 960, height: 960)
    picture.frameDuration = CMTime(value: 1, timescale: 30)
    picture.instructions = orders
    let reader = try AVAssetReader(asset: whole)
    let output = AVAssetReaderVideoCompositionOutput(
      videoTracks: try await whole.loadTracks(withMediaType: .video),
      videoSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
    output.videoComposition = picture
    reader.add(output)
    Look.seen = []
    reader.startReading()
    while output.copyNextSampleBuffer() != nil {}
    if let error = reader.error { print("PROBE \(name): ERROR \(error)") }
    for (index, file) in files.enumerated() {
      let time = (Double(index) + 0.5) * piece.seconds
      let best = Look.seen.min { abs($0.0 - time) < abs($1.0 - time) }
      print("PROBE \(name) [\(index) \(file)] \(best?.1 ?? "no picture")")
    }
  } catch { print("PROBE \(name): FAILED \(error)") }
}

@main struct Probe {
  static func main() async {
    setvbuf(stdout, nil, _IOLBF, 0)
    let folder = CommandLine.arguments[1]
    let kinds = CommandLine.arguments.dropFirst(2)
    for kind in kinds {
      await join("alone", [kind], separate: false, in: folder)
      await join("joined", ["source", kind, "source"], separate: false, in: folder)
      await join("separate", ["source", kind, "source"], separate: true, in: folder)
    }
    print("PROBE DONE")
  }
}
