import Foundation

// Natural Earth, public domain. No photo coordinates leave this device.
final class World: @unchecked Sendable {
  static let shared = World()
  private struct Region: Decodable {
    let name: String
    let rings: [[Int]]
  }
  private struct City: Decodable {
    let name: String
    let lat, lon: Double
    let pop: Int
  }
  private struct Atlas: Decodable {
    let regions: [Region]
    let cities: [City]
  }
  private var cells = [Int: [Region]]()
  private var towns = [Int: [City]]()
  private(set) var labels = [String: String]()
  private(set) var countries = [String]()
  private(set) var cities = [String]()
  static func key(_ s: String) -> String {
    s.folding(
      options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX")
    ).lowercased().replacingOccurrences(of: "đ", with: "d")
  }
  private func key(_ x: Int, _ y: Int) -> Int { y * 512 + x }
  private init() {
    guard let url = Bundle.main.url(forResource: "World", withExtension: "json"),
      let data = try? Data(contentsOf: url),
      let atlas = try? JSONDecoder().decode(Atlas.self, from: data)
    else { return }
    for r in atlas.regions {
      guard let outer = r.rings.first, !outer.isEmpty else { continue }
      let xs = stride(from: 0, to: outer.count, by: 2).map { Int(floor(Double(outer[$0]) / 10000)) }
      let ys = stride(from: 1, to: outer.count, by: 2).map { Int(floor(Double(outer[$0]) / 10000)) }
      for y in ys.min()!...ys.max()! {
        for x in xs.min()!...xs.max()! { cells[key(x, y), default: []].append(r) }
      }
      labels[Self.key(r.name)] = r.name
    }
    countries = Set(labels.values).sorted()
    for c in atlas.cities.sorted(by: { $0.pop > $1.pop }) {
      towns[key(Int(floor(c.lon)), Int(floor(c.lat))), default: []].append(c)
      if labels[Self.key(c.name)] == nil {
        cities.append(c.name)
        labels[Self.key(c.name)] = c.name
      }
    }
    for (alias, name) in [
      "usa": "United States of America", "us": "United States of America",
      "united states": "United States of America", "uk": "United Kingdom", "nyc": "New York",
      "viet nam": "Vietnam", "ha noi": "Hanoi",
    ] {
      if let label = labels[Self.key(name)] { labels[alias] = label }
    }
  }
  private func inside(_ ring: [Int], _ x: Double, _ y: Double) -> Bool {
    var odd = false
    var j = ring.count - 2
    for i in stride(from: 0, to: ring.count, by: 2) {
      let a = Double(ring[i + 1])
      let b = Double(ring[j + 1])
      if (a > y) != (b > y), x < Double(ring[i]) + Double(ring[j] - ring[i]) * (y - a) / (b - a) {
        odd.toggle()
      }
      j = i
    }
    return odd
  }
  func names(_ lat: Double, _ lon: Double) -> [String] {
    guard (-90...90).contains(lat), (-180...180).contains(lon) else { return [] }
    let x = Int(floor(lon))
    let y = Int(floor(lat))
    var result = [String]()
    if let region = cells[key(x, y)]?.first(where: { r in
      r.rings.reduce(false) { $0 != inside($1, lon * 10000, lat * 10000) }
    }) {
      result.append(region.name)
    }
    let scale = cos(lat * .pi / 180)
    var nearest = Double.infinity
    var name: String?
    for i in x - 1...x + 1 {
      for j in y - 1...y + 1 {
        for town in towns[key(i, j)] ?? [] {
          let d = 111.2 * hypot(lat - town.lat, (lon - town.lon) * scale)
          let radius = town.pop > 1_000_000 ? 32.0 : town.pop > 100000 ? 20.0 : 12.0
          if d <= radius && d < nearest {
            nearest = d
            name = town.name
          }
        }
      }
    }
    if let name, !result.contains(name) { result.append(name) }
    return result
  }
}
