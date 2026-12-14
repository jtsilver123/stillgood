import Foundation

struct Scope {
  var query = ""
  var range = false
  var start = Calendar.current.date(byAdding: .month, value: -1, to: Date()) ?? Date()
  var end = Date()
  static let trips = ["Paris", "London", "Rome", "Tokyo", "Japan", "Scandinavia", "Cabo"]
  static let shortcuts = ["All photos", "Last 30 days", "Last month"]
  static let months =
    "January February March April May June July August September October November December".split(
      separator: " "
    ).map(String.init)
  var suggestions: [String] {
    let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    let choices =
      Self.shortcuts + Self.trips + Self.months
      + Self.trips.flatMap { place in Self.months.map { place + " last " + $0 } }
    var seen = Set<String>()
    return Array(
      choices.filter { (q.isEmpty || $0.lowercased().hasPrefix(q)) && seen.insert($0).inserted }
        .prefix(5))
  }
  struct Filter {
    var place: String?
    var lower: Date?
    var upper: Date?
    var valid = true
    func accepts(_ date: Date?, latitude: Double?, longitude: Double?) -> Bool {
      if !valid { return false }
      if let lower, date == nil || date! < lower { return false }
      if let upper, date == nil || date! >= upper { return false }
      guard let place else { return true }
      guard let lat = latitude, let lon = longitude else { return false }
      switch place {
      case "Paris": return (48.80...48.92).contains(lat) && (2.22...2.48).contains(lon)
      case "London": return (51.28...51.70).contains(lat) && (-0.52...0.34).contains(lon)
      case "Rome": return (41.74...42.04).contains(lat) && (12.30...12.68).contains(lon)
      case "Tokyo": return (35.50...35.82).contains(lat) && (139.54...139.92).contains(lon)
      case "Japan":
        return (30...46).contains(lat) && (129...146).contains(lon)
          || (24...29).contains(lat) && (122...131).contains(lon)
      case "Cabo": return (22.7...23.5).contains(lat) && (-110.5 ... -109.3).contains(lon)
      case "Scandinavia": return (54.4...71.3).contains(lat) && (4...31).contains(lon)
      default: return false
      }
    }
  }
  func resolve(now: Date = Date()) -> Filter {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .current
    var text = query.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
    var f = Filter()
    for place in Self.trips where text.hasPrefix(place.lowercased()) {
      f.place = place
      text = String(text.dropFirst(place.count)).trimmingCharacters(in: .whitespaces)
      break
    }
    let today = calendar.startOfDay(for: now)
    if range {
      f.lower = calendar.startOfDay(for: start)
      f.upper = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: end))
      f.valid = start <= end && ["", "all photos", "trip"].contains(text)
    } else if text == "last 30 days" {
      f.lower = calendar.date(byAdding: .day, value: -29, to: today)
      f.upper = calendar.date(byAdding: .day, value: 1, to: today)
    } else if text == "last month", let m = calendar.date(byAdding: .month, value: -1, to: today),
      let span = calendar.dateInterval(of: .month, for: m)
    {
      f.lower = span.start
      f.upper = span.end
    } else if !["", "all photos", "trip"].contains(text) {
      var words = text.split(separator: " ").map(String.init)
      let last = words.first == "last"
      if last { words.removeFirst() }
      let year = calendar.component(.year, from: now)
      let explicit = words.last.flatMap { Int($0) }
      if explicit != nil { words.removeLast() }
      guard words.count <= 1, explicit != nil || !words.isEmpty else {
        f.valid = false
        return f
      }
      let month = Self.months.firstIndex {
        $0.lowercased() == words.first || String($0.lowercased().prefix(3)) == words.first
      }
      guard month != nil || words.isEmpty else {
        f.valid = false
        return f
      }
      let m = (month ?? 0) + 1
      let y = explicit ?? (year - (last && m >= calendar.component(.month, from: now) ? 1 : 0))
      guard (1900...2200).contains(y),
        let d = calendar.date(from: DateComponents(year: y, month: m, day: 1))
      else {
        f.valid = false
        return f
      }
      f.lower = d
      f.upper = calendar.date(byAdding: month == nil ? .year : .month, value: 1, to: d)
    }
    return f
  }
}
