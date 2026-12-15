import CryptoKit
import Foundation

struct Print: Codable {
  let rgb: [UInt8]
  let hash: UInt64
  let detail: Double
  init(rgb: [UInt8]) {
    self.rgb = rgb
    precondition(rgb.count == 16 * 16 * 3)
    var gray = [Int]()
    for i in stride(from: 0, to: rgb.count, by: 3) {
      gray.append((Int(rgb[i]) + 2 * Int(rgb[i + 1]) + Int(rgb[i + 2])) / 4)
    }
    var bits: UInt64 = 0
    var score = 0
    for i in 0..<64 {
      let pos = (i / 8) * 32 + (i % 8) * 2
      if gray[pos] > gray[pos + 1] { bits |= 1 << i }
    }
    for i in 17..<239 where i % 16 != 0 && i % 16 != 15 {
      score += abs(gray[i] * 4 - gray[i + 1] - gray[i - 1] - gray[i + 16] - gray[i - 16])
    }
    hash = bits
    detail = Double(score) / 196
  }
  func distance(_ other: Print) -> Double {
    guard rgb.count == 768, other.rgb.count == rgb.count else { return 255 }
    var sum = 0
    for i in rgb.indices {
      sum += abs(Int(rgb[i]) - Int(other.rgb[i]))
      if sum > 768 * 35 { return 255 }
    }
    return Double(sum) / 768
  }
}
struct Shot: Identifiable {
  let id: String
  let revision: String
  let date: Date?
  let width, height: Int
  let favorite, live, locked: Bool
  var print: Print?
  var bytes = 0
  var demo: Int?
  var mp: Double { Double(width) * Double(height) / 1e6 }
  var isMe = false
  var protected: Bool { locked || favorite || isMe }
  var score: Double {
    (favorite ? 1000.0 : 0) + (live ? 40.0 : 0) + min(36, mp) + min(12, (print?.detail ?? 0) / 10)
  }
}
enum Kind: String, CaseIterable, Codable {
  case exact = "Exact stills"
  case visual = "Visual matches"
  case similar = "Similar photos"
}
struct Match: Identifiable {
  let kind: Kind
  let shots: [Shot]
  let id: String
  init(_ kind: Kind, _ items: [Shot]) {
    self.kind = kind
    shots = items.sorted { $0.score == $1.score ? $0.id < $1.id : $0.score > $1.score }
    let token =
      kind.rawValue + items.map { $0.id + "@" + $0.revision }.sorted().joined(separator: "|")
    id = SHA256.hash(data: Data(token.utf8)).map { String(format: "%02x", $0) }.joined()
  }
  var suggestion: (high: Bool, reason: String)? {
    guard shots.count > 1 else { return nil }
    let a = shots[0]
    let b = shots[1]
    if a.favorite && !b.favorite { return (true, "You marked this one as a favorite in Photos.") }
    if a.live && !b.live { return (true, "This version includes motion and sound.") }
    if kind == .exact { return (true, "The original still files match byte for byte.") }
    if a.mp > b.mp * 1.18 {
      return (kind == .visual && a.mp > b.mp * 2, "More resolution gives you room to crop.")
    }
    if (a.print?.detail ?? 0) > (b.print?.detail ?? 0) * 1.25 + 3 {
      return (false, "This preview shows more edge detail.")
    }
    return nil
  }
  func extras(keeping id: String) -> [Shot] {
    guard let keeper = shots.first(where: { $0.id == id }), !keeper.locked else { return [] }
    return shots.filter { $0.id != id && !$0.protected && (!$0.live || keeper.live) }
  }
  var canRepeat: Bool {
    shots.count == 2 && suggestion?.high == true && !shots.contains { $0.live || $0.protected }
  }
}
enum Matcher {
  static func group(_ shots: [Shot], exact: [[String]] = []) -> [Match] {
    let byID = Dictionary(uniqueKeysWithValues: shots.map { ($0.id, $0) })
    var used = Set<String>()
    var result = [Match]()
    for ids in exact {
      let members = ids.compactMap { byID[$0] }.filter { !used.contains($0.id) }
      if members.count > 1 {
        result.append(Match(.exact, members))
        used.formUnion(members.map(\.id))
      }
    }
    let pool = shots.filter { !used.contains($0.id) && $0.print != nil }
    var bins = [Int: [Int]]()
    var clusters = [Int: [Shot]]()
    for (i, x) in pool.enumerated() {
      guard let f = x.print else { continue }
      var candidates = Set<Int>()
      let bands = (0..<4).map { Int((f.hash >> ($0 * 16)) & 65535) + $0 * 65536 }
      for band in bands { candidates.formUnion((bins[band] ?? []).suffix(24)) }
      candidates.formUnion(max(0, i - 6)..<i)
      let match = candidates.sorted(by: >).first { j in
        let y = pool[j]
        guard clusters[j] != nil, let p = y.print,
          abs(
            Double(x.width) / Double(max(1, x.height)) - Double(y.width) / Double(max(1, y.height)))
            < 0.025,
          (f.hash ^ p.hash).nonzeroBitCount <= 10
        else { return false }
        return f.distance(p) < 4.0
      }
      if let j = match {
        clusters[j]?.append(x)
      } else {
        clusters[i] = [x]
        for band in bands { bins[band, default: []].append(i) }
      }
    }
    for i in clusters.keys.sorted() {
      guard let members = clusters[i], members.count > 1 else { continue }
      result.append(Match(.visual, members))
      used.formUnion(members.map(\.id))
    }
    // Look past intervening shots, but anchor each set to prevent drift.
    var runs = [[Shot]]()
    for shot in pool where !used.contains(shot.id) {
      guard let date = shot.date, let f = shot.print else { continue }
      var best: Int?
      var score = Double.infinity
      for i in runs.indices.suffix(12) {
        guard runs[i].count < 30, let first = runs[i].first, let start = first.date,
          let anchor = first.print, let last = runs[i].last, let previous = last.print
        else { continue }
        let gap = abs(start.timeIntervalSince(date))
        guard gap <= 90 else { continue }
        let distance = f.distance(anchor)
        let rapid =
          gap <= 20 && abs((last.date ?? start).timeIntervalSince(date)) <= 10
          && (shot.width > shot.height) == (first.width > first.height)
        guard distance <= 22 || (rapid && distance <= 34 && f.distance(previous) <= 30) else {
          continue
        }
        if distance < score {
          score = distance
          best = i
        }
      }
      if let best { runs[best].append(shot) } else { runs.append([shot]) }
    }
    for run in runs where run.count > 1 { result.append(Match(.similar, run)) }
    return result
  }
}
enum Decision: Codable, Equatable {
  case keep(String)
  case all, later
}
struct QueueEntry: Identifiable {
  let match: Match
  let keeper: Shot
  let shot: Shot
  var id: String { shot.id }
}
func queueFor(_ groups: [Match], _ choices: [String: Decision]) -> [QueueEntry] {
  groups.flatMap { group -> [QueueEntry] in
    guard case .keep(let id) = choices[group.id],
      let keeper = group.shots.first(where: { $0.id == id })
    else { return [] }
    return group.extras(keeping: id).map { QueueEntry(match: group, keeper: keeper, shot: $0) }
  }
}
