import CoreLocation
import Photos
import UIKit

enum LibraryError: LocalizedError {
  case changed, unavailable, empty, partial
  var errorDescription: String? {
    switch self {
    case .changed:
      return "A photo changed, was removed or is protected. Scan again to check the selection."
    case .unavailable: return "Allow access to the selected photos in Settings, then retry."
    case .empty:
      return "No personal photos matched. Try a wider date range or remove the place filter."
    case .partial:
      return
        "Some selected photos are unavailable. Allow access to those photos or choose a smaller set."
    }
  }
}
enum Library {
  static func assets(ids: [String]?) -> [PHAsset] {
    let options = PHFetchOptions()
    options.includeAssetSourceTypes = [.typeUserLibrary]
    options.includeHiddenAssets = false
    options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
    let fetch =
      ids.map { PHAsset.fetchAssets(withLocalIdentifiers: $0, options: options) }
      ?? PHAsset.fetchAssets(with: .image, options: options)
    var result = [PHAsset]()
    fetch.enumerateObjects { a, _, _ in
      if a.sourceType == .typeUserLibrary && !a.isHidden && a.mediaType == .image {
        result.append(a)
      }
    }
    return result
  }
  static func image(_ asset: PHAsset, edge: Int) -> UIImage? {
    // Called only from worker queues. A synchronous request here limits iCloud concurrency.
    let options = PHImageRequestOptions()
    options.deliveryMode = .highQualityFormat
    options.isNetworkAccessAllowed = true
    options.isSynchronous = true
    options.resizeMode = .fast
    var answer: UIImage?
    PHImageManager.default().requestImage(
      for: asset, targetSize: CGSize(width: edge, height: edge), contentMode: .aspectFit,
      options: options
    ) { img, info in
      if info?[PHImageResultIsDegradedKey] as? Bool != true { answer = img }
    }
    return answer
  }
  static func fingerprint(_ asset: PHAsset) -> Print? {
    guard let image = image(asset, edge: 160) else { return nil }
    var bytes = [UInt8](repeating: 0, count: 1024)
    let ok = bytes.withUnsafeMutableBytes { buffer -> Bool in
      guard
        let ctx = CGContext(
          data: buffer.baseAddress, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 64,
          space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { return false }
      ctx.interpolationQuality = .high
      UIGraphicsPushContext(ctx)
      image.draw(in: CGRect(x: 0, y: 0, width: 16, height: 16))
      UIGraphicsPopContext()
      return true
    }
    guard ok else { return nil }
    var rgb = [UInt8]()
    rgb.reserveCapacity(768)
    for i in stride(from: 0, to: 1024, by: 4) { rgb.append(contentsOf: bytes[i...i + 2]) }
    return Print(rgb: rgb)
  }
  static func remove(_ entries: [QueueEntry]) async throws {
    guard !entries.isEmpty else { return }
    let ids = Set(entries.map(\.id))
    let all = Array(ids.union(entries.map { $0.keeper.id }))
    let fresh = Dictionary(uniqueKeysWithValues: assets(ids: all).map { ($0.localIdentifier, $0) })
    var targets = [PHAsset]()
    for entry in entries {
      let shot = entry.shot
      let keeper = entry.keeper
      guard !ids.contains(keeper.id),
        entry.match.extras(keeping: keeper.id).contains(where: { $0.id == shot.id }),
        let a = fresh[shot.id], let b = fresh[keeper.id],
        DuplicateScan.version(a) == shot.revision, DuplicateScan.version(b) == keeper.revision,
        !a.isFavorite, a.canPerform(.delete),
        ResourceSafety.unedited(a, PHAssetResource.assetResources(for: a)),
        ResourceSafety.unedited(b, PHAssetResource.assetResources(for: b)),
        !a.mediaSubtypes.contains(.photoLive) || b.mediaSubtypes.contains(.photoLive)
      else { throw LibraryError.changed }
      targets.append(a)
    }
    guard targets.count == ids.count else { throw LibraryError.changed }
    let payload = targets
    try await PHPhotoLibrary.shared().performChanges {
      PHAssetChangeRequest.deleteAssets(payload as NSArray)
    }
  }
  static func album(_ ids: [String]) async throws {
    let items = assets(ids: ids)
    guard !items.isEmpty, items.count == ids.count else { throw LibraryError.changed }
    try await PHPhotoLibrary.shared().performChanges {
      let album = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(
        withTitle: "Stillgood · Keep")
      album.addAssets(items as NSArray)
    }
  }
}
struct Findings {
  let groups: [Match]
  let count, previews, originals: Int
  let assets: [String: PHAsset]
}
final class ScanJob: @unchecked Sendable {
  private let lock = NSLock()
  private var stopped = false
  private var scan: DuplicateScan?
  private let sizes = SizePass()
  private var canceled: Bool { lock.withLock { stopped } }
  func cancel() {
    let job = lock.withLock {
      stopped = true
      return scan
    }
    job?.cancel()
    sizes.cancel()
  }
  struct Cached: Codable {
    let version: String
    let fingerprint: Print
  }
  func run(
    ids: [String]?, filter: Scope.Filter, full: Bool, update: @escaping (String, Int, Int) -> Void
  ) async throws -> Findings {
    let available = Library.assets(ids: ids)
    if let ids, available.count != Set(ids).count { throw LibraryError.partial }
    let subset = available.filter {
      filter.accepts(
        $0.creationDate, latitude: $0.location?.coordinate.latitude,
        longitude: $0.location?.coordinate.longitude)
    }
    guard !subset.isEmpty else { throw LibraryError.empty }
    let assets = Dictionary(uniqueKeysWithValues: subset.map { ($0.localIdentifier, $0) })
    let url = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("stillgood-mobile-prints.json")
    var cache =
      (try? JSONDecoder().decode([String: Cached].self, from: Data(contentsOf: url))) ?? [:]
    var shots = [Shot]()
    var done = 0
    update("Comparing previews", 0, subset.count)
    let prior = cache
    DispatchQueue.concurrentPerform(iterations: 4) { lane in
      for i in stride(from: lane, to: subset.count, by: 4) {
        if self.canceled { break }
        autoreleasepool {
          let a = subset[i]
          let id = a.localIdentifier
          let revision = DuplicateScan.version(a)
          let fp =
            revision != nil && prior[id]?.version == revision
            ? prior[id]?.fingerprint : Library.fingerprint(a)
          let resources = PHAssetResource.assetResources(for: a)
          let shot = Shot(
            id: id, revision: revision ?? "", date: a.creationDate, width: a.pixelWidth,
            height: a.pixelHeight, favorite: a.isFavorite,
            live: a.mediaSubtypes.contains(.photoLive),
            locked: revision == nil || fp == nil || !ResourceSafety.unedited(a, resources),
            print: fp)
          self.lock.withLock {
            shots.append(shot)
            if let fp, let revision { cache[id] = Cached(version: revision, fingerprint: fp) }
            done += 1
            if done % 12 == 0 || done == subset.count {
              update("Comparing previews", done, subset.count)
            }
          }
        }
      }
    }
    if let data = try? JSONEncoder().encode(cache) {
      try? data.write(to: url, options: [.atomic, .completeFileProtection])
    }
    guard !canceled else { throw CancellationError() }
    shots.sort { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
    let candidates =
      full ? shots : Matcher.group(shots).filter { $0.kind == .visual }.flatMap(\.shots)
    let keys = candidates.map(\.id)
    let store = PrintStore()
    var originals = 0
    var exact = [[String]]()
    if !keys.isEmpty {
      let lengths: [String: Int] = await withCheckedContinuation { cont in
        sizes.run(
          keys: keys, assets: assets, progress: { update("Checking file sizes", $0, keys.count) }
        ) { values, _, _ in cont.resume(returning: values) }
      }
      guard !canceled else { throw CancellationError() }
      let report: ScanSummary = await withCheckedContinuation { cont in
        let work = DuplicateScan(
          store: store, keys: keys, cloud: true, revision: { DuplicateScan.version(assets[$0]) },
          reader: { id, cloud, reply in
            DuplicateScan.read(assets[id], cloud: cloud, completion: reply)
          },
          progress: { n, _, _ in update("Checking originals", n, keys.count) },
          done: { cont.resume(returning: $0) })
        work.sizes = lengths
        self.lock.withLock {
          self.scan = work
          work.start()
          if self.stopped { work.cancel() }
        }
      }
      guard !canceled else { throw CancellationError() }
      originals = report.completed.count
      exact = report.groups.filter { Set($0).isSubset(of: report.verified) }
      for i in shots.indices {
        let key = shots[i].id
        shots[i].bytes = lengths[key] ?? store.values[key]?.length ?? 0
      }
    }
    let groups = Matcher.group(shots, exact: exact)
    return Findings(
      groups: groups, count: shots.count, previews: shots.filter { $0.print != nil }.count,
      originals: originals, assets: assets)
  }
}
