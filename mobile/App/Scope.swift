import Foundation

struct Scope {
  var query = ""
  var range = false
  var start = Calendar.current.date(byAdding: .month, value: -1, to: Date()) ?? Date()
  var end = Date()
  static let trips = ["Paris", "London", "Rome", "Tokyo", "Japan", "Scandinavia", "Cabo"]
  private static let names: [String: String] = {
    var result = World.shared.labels
    for trip in trips { result[World.key(trip)] = trip }
    for word in months + [
      "may", "last", "this", "photos", "all", "today", "yesterday", "from", "in", "to", "of",
      "trip",
    ] { result.removeValue(forKey: World.key(word)) }
    return result
  }()
  private static let ordered = (trips + World.shared.countries + World.shared.cities).map {
    ($0, World.key($0))
  }
  private static func location(_ words: [String]) -> (String, Range<Int>)? {
    guard !words.isEmpty, words.count <= 24 else { return nil }
    for length in stride(from: min(8, words.count), through: 1, by: -1) {
      for i in 0...(words.count - length) {
        let span = i..<(i + length)
        if let place = names[words[span].joined(separator: " ")] { return (place, span) }
      }
    }
    return nil
  }
  static let shortcuts = ["All photos", "Last 30 days", "Last month"]
  static let months =
    "January February March April May June July August September October November December".split(
      separator: " "
    ).map(String.init)
  mutating func clearSearch() {
    self = Scope()
  }
  mutating func choose(_ text: String) {
    query = text == "All photos" ? "" : text
    if range && Self.names[World.key(text)] == nil { range = false }
  }
  private var tokens: [String] {
    World.key(query).replacingOccurrences(of: "–", with: "-").replacingOccurrences(
      of: "—", with: "-"
    ).split { $0.isWhitespace || ",.".contains($0) }.map(String.init)
  }
  var suggestions: [String] { suggestions(preferred: []) }
  func suggestions(preferred: [String]) -> [String] {
    let q = tokens
    guard !q.isEmpty else { return Array(((range ? [] : Self.shortcuts) + preferred).prefix(5)) }
    var choices = preferred.filter { World.key($0).hasPrefix(q.joined(separator: " ")) }.prefix(4)
      .map { $0 }
    choices +=
      Self.trips + Self.shortcuts + ["Today", "Yesterday", "This month", "This year", "Last year"]
      + Self.months
    let typed = q.joined(separator: " ")
    var added = Set(choices)
    for (place, key) in Self.ordered where key.hasPrefix(typed) && added.insert(place).inserted {
      choices.append(place)
      if choices.count >= 36 { break }
    }
    if let (place, _) = Self.location(q) {
      let dates =
        Self.months + Self.months.map { "last " + $0 } + [
          "last month", "last year", "last 30 days",
        ]
      choices += dates.map { place + " " + $0 }
      if q.last == place.lowercased() && q.count > 1 {
        choices += dates.map { $0.capitalized + " " + place }
      }
    }
    let matches = choices.filter { candidate in
      let parts = World.key(candidate).split(separator: " ")
      if World.key(candidate).hasPrefix(typed) { return true }
      return q.count == parts.count && zip(q, parts).allSatisfy { $1.hasPrefix($0) }
    }
    if !matches.isEmpty {
      var seen = Set<String>()
      return Array(matches.filter { seen.insert($0).inserted }.prefix(4))
    }
    // Only suggest spelling changes. Never broaden a scan automatically.
    for (index, word) in q.enumerated() where word.count >= 4 {
      for name in Self.trips + Self.months + World.shared.countries {
        let key = name.lowercased()
        guard key != word, abs(key.count - word.count) <= 1 else { continue }
        let shorter = word.count <= key.count ? word : key
        let longer = word.count <= key.count ? key : word
        let common = zip(shorter, longer).prefix { $0 == $1 }.count
        let similar =
          shorter.count == longer.count
          ? shorter.dropFirst(common + 1) == longer.dropFirst(common + 1)
            || (shorter.dropFirst(common).prefix(2).elementsEqual(
              longer.dropFirst(common).prefix(2).reversed())
              && shorter.dropFirst(common + 2) == longer.dropFirst(common + 2))
          : shorter.dropFirst(common) == longer.dropFirst(common + 1)
        if similar {
          var fixed = q
          fixed[index] = name
          let suggestion = fixed.joined(separator: " ")
          if Scope(query: suggestion).resolve().valid { return [suggestion] }
        }
      }
    }
    return []
  }

  private static func daySpan(_ text: String, calendar: Calendar, now: Date) -> DateInterval? {
    let year = calendar.component(.year, from: now)
    func endpoint(_ input: String, inheriting month: Int? = nil) -> (
      month: Int, day: Int, year: Int?
    )? {
      let words = input.split(whereSeparator: { $0.isWhitespace || $0 == "/" }).map(String.init)
      if words.count == 1, let month, let day = Int(words[0]) { return (month, day, nil) }
      guard (2...3).contains(words.count), let day = Int(words[1]) else { return nil }
      let m =
        Self.months.firstIndex {
          $0.lowercased() == words[0] || $0.lowercased().prefix(3) == words[0]
        }.map { $0 + 1 } ?? Int(words[0])
      guard let m, words.count == 2 || (words[2].count == 4 && Int(words[2]) != nil) else {
        return nil
      }
      return (m, day, words.count == 3 ? Int(words[2]) : nil)
    }
    func makeDate(_ y: Int, _ m: Int, _ d: Int) -> Date? {
      guard (1900...2200).contains(y), (1...12).contains(m), (1...31).contains(d),
        let date = calendar.date(from: DateComponents(year: y, month: m, day: d)),
        calendar.component(.day, from: date) == d
      else { return nil }
      return date
    }
    let normalized = text.replacingOccurrences(of: " through ", with: "-").replacingOccurrences(
      of: " to ", with: "-")
    let halves = normalized.components(separatedBy: "-")
    guard halves.count <= 2, let first = endpoint(halves[0]) else { return nil }
    var last = first
    if halves.count == 2 {
      var rest = halves[1].trimmingCharacters(in: .whitespaces)
      let words = rest.split(separator: " ")
      if words.count == 2, words[1].count == 4, Int(words[0]) != nil {
        rest = "\(first.month) " + rest
      }
      guard let end = endpoint(rest, inheriting: first.month) else { return nil }
      last = end
    }
    let crosses = last.month < first.month
    let y1 = first.year ?? last.year.map { $0 - (crosses ? 1 : 0) } ?? year
    let y2 = last.year ?? y1 + (crosses ? 1 : 0)
    guard let start = makeDate(y1, first.month, first.day),
      let end = makeDate(y2, last.month, last.day), start <= end,
      let upper = calendar.date(byAdding: .day, value: 1, to: end)
    else { return nil }
    return DateInterval(start: start, end: upper)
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
      default: return World.shared.names(lat, lon).contains(place)
      }
    }
  }
  func resolve(now: Date = Date()) -> Filter {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .current
    var parts = tokens
    var f = Filter()
    if let (place, span) = Self.location(parts) {
      f.place = place
      let i = span.lowerBound
      parts.removeSubrange(span)
      if i > 0 && ["in", "to", "from", "of"].contains(parts[i - 1]) { parts.remove(at: i - 1) }
      parts.removeAll { ["in", "trip", "photos", "of"].contains($0) }
    }
    if parts.first == "from" && parts.contains("to") { parts.removeFirst() }
    let text = parts.joined(separator: " ")
    let today = calendar.startOfDay(for: now)
    if range {
      f.lower = calendar.startOfDay(for: start)
      f.upper = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: end))
      f.valid =
        calendar.startOfDay(for: start) <= calendar.startOfDay(for: end)
        && ["", "all photos"].contains(text)
    } else if ["today", "yesterday"].contains(text) {
      f.lower = calendar.date(byAdding: .day, value: text == "today" ? 0 : -1, to: today)
      f.upper = f.lower.flatMap { calendar.date(byAdding: .day, value: 1, to: $0) }
    } else if ["this year", "last year", "this month"].contains(text) {
      let component: Calendar.Component = text == "this month" ? .month : .year
      let span = calendar.dateInterval(of: component, for: today)!
      f.lower =
        text == "last year" ? calendar.date(byAdding: .year, value: -1, to: span.start) : span.start
      f.upper = text == "last year" ? span.start : span.end
    } else if text == "last 30 days" {
      f.lower = calendar.date(byAdding: .day, value: -29, to: today)
      f.upper = calendar.date(byAdding: .day, value: 1, to: today)
    } else if text == "last month", let m = calendar.date(byAdding: .month, value: -1, to: today),
      let span = calendar.dateInterval(of: .month, for: m)
    {
      f.lower = span.start
      f.upper = span.end
    } else if let span = Self.daySpan(text, calendar: calendar, now: now) {
      f.lower = span.start
      f.upper = span.end
    } else if !["", "all photos"].contains(text) {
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
