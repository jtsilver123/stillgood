import Foundation

@main struct Checks {
  static func main() throws {
    let now = Calendar.current.date(from: DateComponents(year: 2020, month: 6, day: 1))!
    let may = Calendar.current.date(from: DateComponents(year: 2020, month: 5, day: 1))!
    let q = Scope(query: "paris last May").resolve(now: now)
    precondition(q.accepts(may, latitude: 48.86, longitude: 2.35))
    precondition(!q.accepts(may, latitude: nil, longitude: nil))
    precondition(!q.accepts(now, latitude: 48.86, longitude: 2.35))
    precondition(!Scope(query: "invalid").resolve().valid)
    precondition(
      Scope(query: "Last month").resolve(now: now).accepts(may, latitude: nil, longitude: nil))
    var search = Scope(query: "Japan   Nov")
    precondition(search.suggestions.contains("Japan November"))
    precondition(
      Scope(query: "Nov 2019 in Japan").resolve(now: now).lower
        == Scope(query: "Japan last November").resolve(now: now).lower)
    precondition(Scope(query: "Japan last November").resolve(now: now).place == "Japan")
    precondition(!Scope(query: "JapanXYZ").resolve().valid)
    search.range = true
    search.choose("Last month")
    precondition(!search.range)
    search.range = true
    search.clearSearch()
    precondition(
      !search.range && search.query.isEmpty
        && search.resolve().accepts(nil, latitude: nil, longitude: nil))
    print("Search suggestions, month, location and clear passed")
    func shot(
      _ id: String, _ gray: UInt8, live: Bool = false, fav: Bool = false, lock: Bool = false
    ) -> Shot {
      Shot(
        id: id, revision: id, date: now, width: id == "a" ? 4000 : 1200,
        height: id == "a" ? 3000 : 900, favorite: fav, live: live, locked: lock,
        print: Print(rgb: Array(repeating: gray, count: 768)))
    }
    let a = shot("a", 13)
    let b = shot("b", 14)
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let user = ProfileStore(user: "one", base: folder)
    let second = ProfileStore(user: "two", base: folder)
    let guest = ProfileStore(user: nil, base: folder)
    var profile = FaceProfile(name: "A", references: [Data([1])], confirmed: ["b"])
    let legacy = try JSONDecoder().decode(
      FaceProfile.self, from: Data(#"{"name":"A","references":[],"confirmed":[]}"#.utf8))
    precondition(!legacy.allowsLibraryScan && legacy.libraryMode == nil)
    profile.libraryMode = .shared
    try user.write(profile)
    let shared = try user.read()
    precondition(!shared.allowsLibraryScan && shared.libraryMode == .shared)
    profile.libraryMode = .personal
    try user.write(profile)
    let personal = try user.read()
    precondition(personal.allowsLibraryScan)
    print("First use, shared guard and remembered personal library passed")
    try guest.write(FaceProfile(name: "G"))
    let stored = try user.read()
    let blank = try second.read()
    precondition(
      stored == profile && blank == FaceProfile() && user.choices != guest.choices
        && user.choices != second.choices)
    var tagged = b
    tagged.isMe = stored.confirmed.contains(b.id)
    for kind in Kind.allCases {
      let g = Match(kind, [a, tagged])
      precondition(!g.canRepeat && queueFor([g], [g.id: .keep(a.id)]).isEmpty)
    }
    profile.removeFaces()
    precondition(profile.references.isEmpty && profile.confirmed.isEmpty)
    try user.erase()
    let empty = try user.read()
    let remaining = try guest.read()
    precondition(empty == FaceProfile() && remaining.name == "G")
    print("Profile isolation, erasure and face protections passed")
    let c = shot("c", 50)
    let d = shot("d", 66)
    let e = shot("e", 180)
    let groups = Matcher.group([a, b, c, d, e])
    precondition(groups.map(\.kind) == [.visual, .similar])
    let exact = Matcher.group([a, b, c, d, e], exact: [["a", "b"]])
    precondition(exact.map(\.kind) == [.exact, .similar])
    let chosen = groups[0]
    precondition(chosen.canRepeat && chosen.shots.first?.id == "a")
    precondition(queueFor(groups, [chosen.id: .keep("a")]).map(\.id) == ["b"])
    precondition(queueFor(groups, [chosen.id: .keep("missing")]).isEmpty)
    precondition(queueFor(groups, [chosen.id: .later]).isEmpty)
    precondition(queueFor(groups, [chosen.id: .all]).isEmpty)
    for x in [shot("x", 13, live: true), shot("x", 13, fav: true), shot("x", 13, lock: true)] {
      let group = Match(.exact, [a, x])
      precondition(group.extras(keeping: a.id).isEmpty && !group.canRepeat)
    }
    precondition(Match(.visual, [a, b]).id == Match(.visual, [b, a]).id)
    precondition(Match(.exact, [b, c]).extras(keeping: "x").isEmpty)
    print("Mobile grouping, date filters, recommendation, keeper and safety checks passed")
  }
}
