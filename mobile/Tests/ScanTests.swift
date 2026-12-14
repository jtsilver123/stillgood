import CryptoKit
import Foundation
import Photos

@main struct Tests {
  static func main() {
    precondition(ResourceSafety.eligible([.photo, .pairedVideo], live: true, burst: false))
    precondition(ResourceSafety.eligible([.photo], live: false, burst: false))
    precondition(
      !ResourceSafety.eligible([.photo, .pairedVideo, .adjustmentData], live: true, burst: false))
    precondition(!ResourceSafety.eligible([.photo, .pairedVideo], live: true, burst: true))
    precondition(!ResourceSafety.eligible([.photo], live: true, burst: false))
    print("Resource safety passed for stills, Live Photos, incomplete pairs, edits and bursts")
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let file = tmp.appendingPathComponent("cache.json")
    defer { try? FileManager.default.removeItem(at: tmp) }
    var store = PrintStore(url: file)
    var rev = ["1": "a", "2": "a", "3": "a", "4": "a", "5": "a"]
    var files = ["1": "x", "2": "y", "3": "x", "4": "z"]
    var seen = [String]()
    func go(_ keys: [String], _ cloud: Bool = false, _ cancel: Bool = false) -> ScanSummary {
      seen = []
      let signal = DispatchSemaphore(value: 0)
      var result: ScanSummary!
      let scan = DuplicateScan(
        store: store, keys: keys, cloud: cloud, revision: { rev[$0] },
        reader: { key, network, reply in
          precondition(network == cloud)
          seen.append(key)
          if cancel { return {} }
          let digest = files[key].map {
            Data(SHA256.hash(data: Data($0.utf8))).base64EncodedString()
          }
          DispatchQueue.global().asyncAfter(deadline: .now() + 0.002) {
            reply(digest.map { "99|" + $0 })
          }
          return {}
        }, progress: { tried, checked, _ in precondition(tried >= checked && tried <= keys.count) },
        done: {
          result = $0
          signal.signal()
        })
      scan.start()
      if cancel { scan.cancel() }
      precondition(signal.wait(timeout: .now() + 10) == .success)
      return result
    }
    let k = ["1", "2", "3", "4", "5"]
    var summary = go(k)
    precondition(summary.checked == 4 && summary.groups == [["1", "3"]] && summary.tried == 5)
    files["5"] = "z"
    summary = go(k, true)
    precondition(
      summary.reused == 4 && seen == ["5"] && summary.groups == [["1", "3"], ["4", "5"]])
    rev["3"] = "b"
    files["3"] = "unique"
    summary = go(k)
    precondition(seen == ["3"] && summary.groups == [["4", "5"]])
    store = PrintStore(url: file)
    files["5"] = nil
    summary = go(k)
    precondition(
      summary.reused == 5 && Set(seen) == Set(["4", "5"]) && !summary.verified.contains("5"))
    summary = go(["11", "22", "33", "44", "55"], false, true)
    precondition(summary.stopped && summary.checked == 0 && seen.count == 4)
    let stream = DigestStream()
    stream.add(Data("a".utf8))
    stream.add(Data("bc".utf8))
    precondition(
      stream.finish(nil) == Data(SHA256.hash(data: Data("abc".utf8))).base64EncodedString())
    precondition(DigestStream().finish(nil) == nil)
    let big = (100..<25100).map { String($0) }
    for key in big {
      store.values[key] = PrintEntry(
        revision: "1", digest: Data(SHA256.hash(data: Data(key.utf8))).base64EncodedString(),
        length: 99)
      rev[key] = "1"
    }
    precondition(DuplicateScan.singletons(["a": 1, "b": 2, "c": 2, "d": 0]) == ["a"])
    // File sizes make 998 originals unique. Only two need a digest.
    let ids = (0..<1000).map { "photo" + String($0) }
    let ready = DispatchSemaphore(value: 0)
    var reads = 0
    let pass = DuplicateScan(
      store: store, keys: ids, cloud: true, revision: { _ in "v1" },
      reader: { key, network, reply in
        reads += 1
        reply("4200|" + Data(SHA256.hash(data: Data("match".utf8))).base64EncodedString())
        return {}
      }, progress: { _, _, _ in },
      done: { r in
        precondition(r.groups.count == 1 && r.unique == 998 && r.checked == 1000)
        ready.signal()
      })
    for (i, id) in ids.enumerated() { pass.sizes[id] = i < 2 ? 4200 : i + 1 }
    pass.start()
    precondition(ready.wait(timeout: .now() + 10) == .success && reads == 2)
    print("1000 photos, 998 unique sizes, two file reads, one matching group")
    let t = Date()
    summary = go(big)
    precondition(summary.reused == big.count && seen.isEmpty)
    print("Synthetic 25000 cached photos, zero reads, seconds:", Date().timeIntervalSince(t))
    print("Digest, incremental scan, recheck, invalidation and stop tests passed.")
  }
}
