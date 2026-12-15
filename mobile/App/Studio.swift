import Photos
import PhotosUI
import SwiftUI

enum SectionTab: Hashable { case scan, groups, confirm }
enum ReviewFilter: String, CaseIterable {
  case all = "All"
  case open = "To review"
  case later = "Later"
  case done = "Reviewed"
}
struct Visit: Identifiable {
  let id: String
  let continuous: Bool
}
@MainActor @Observable final class Studio {
  var tab = SectionTab.scan
  var scope = Scope()
  var verifyAll = false
  var demo = false
  var groups = [Match]()
  var assets = [String: PHAsset]()
  var choices = [String: Decision]()
  var selection = Set<String>()
  var history = [(String, Decision?)]()
  var scan: ScanJob?
  var phase = ""
  var completed = 0
  var total = 0
  var info = ""
  var message: String?
  var busy = false
  var visit: Visit?
  var zoom: Shot?
  var kind: Kind?
  var filter = ReviewFilter.all
  var deleted = 0
  var focusedID: String?
  var personalOnly = false
  var startTime: Date?
  var elapsed: TimeInterval = 0

  let store: ProfileStore
  var profile: FaceProfile

  let sync: ReviewSync?
  private(set) var syncEnabled = false
  private(set) var prefersGrid = true
  private(set) var syncStatus = ""
  private(set) var reviewedElsewhere = Set<String>()
  var skipElsewhere = false
  @ObservationIgnored private var mapping: Task<Void, Never>?
  @ObservationIgnored private var tokens = [String: String]()
  @ObservationIgnored private var pendingReviews = Set<String>()
  @ObservationIgnored private var publishing = false
  @ObservationIgnored private var touched = Set<String>()
  init(store: ProfileStore, profile: FaceProfile, user: String? = nil) {
    self.store = store
    self.profile = profile
    sync = user.flatMap { $0.isEmpty ? nil : ReviewSync(user: $0) }
    sync?.onChange = { [weak self] in
      guard let self, !self.publishing else { return }
      self.refreshSync()
    }
    refreshSync()
  }
  func setSync(_ value: Bool) {
    guard let sync else { return }
    sync.setEnabled(value)
    if syncEnabled { mapProgress() }
  }
  func setGrid(_ value: Bool) {
    guard let sync, syncEnabled else { return }
    sync.prefersGrid = value
  }
  func closeSession(erase: Bool = false) {
    cancel()
    sync?.onChange = nil
    cancelProgress()
    if erase, let sync, sync.enabled {
      sync.clearProgress()
      sync.setEnabled(false)
    }
  }
  private func cancelProgress() {
    mapping?.cancel()
    mapping = nil
    tokens = [:]
    pendingReviews = []
    reviewedElsewhere = []
  }
  private func refreshSync() {
    guard let sync else { return }
    syncEnabled = sync.enabled
    syncStatus = sync.status
    prefersGrid = sync.enabled ? sync.prefersGrid : true
    guard syncEnabled else {
      cancelProgress()
      skipElsewhere = false
      return
    }
    guard !demo else { return }
    reviewedElsewhere = Set(
      groups.compactMap { g -> String? in
        guard g.shots.count > 1, choices[g.id] == nil, !touched.contains(g.id),
          g.shots.allSatisfy({ shot in
            guard let token = tokens[shot.id] else { return false }
            return sync.contains(token)
          })
        else { return nil }
        return g.id
      })
  }
  private func mapProgress() {
    guard !demo, syncEnabled, !groups.isEmpty else { return }
    mapping?.cancel()
    let ids = groups.flatMap { $0.shots.map(\.id) }.filter { assets[$0] != nil }
    mapping = Task { [weak self] in
      let worker = Task.detached(priority: .utility) { () -> [String: String] in
        var result = [String: String]()
        for start in stride(from: 0, to: ids.count, by: 250) {
          guard !Task.isCancelled else { return [:] }
          let batch = Array(ids[start..<min(start + 250, ids.count)])
          let mapped = PHPhotoLibrary.shared().cloudIdentifierMappings(forLocalIdentifiers: batch)
          for (id, entry) in mapped {
            if let token = (try? entry.get())?.stringValue, !token.isEmpty { result[id] = token }
          }
        }
        return result
      }
      let mapped = await withTaskCancellationHandler(
        operation: { await worker.value }, onCancel: { worker.cancel() })
      guard !Task.isCancelled, let self, self.syncEnabled, !self.demo else { return }
      self.tokens = mapped
      self.mapping = nil
      self.publishPending()
      self.refreshSync()
    }
  }
  private func publishPending() {
    guard !demo, let sync, sync.enabled, mapping == nil, !pendingReviews.isEmpty else { return }
    let reviewed = groups.filter {
      pendingReviews.contains($0.id) && choices[$0.id] != nil && choices[$0.id] != .later
    }
    pendingReviews = []
    let ids = reviewed.flatMap { $0.shots.compactMap { tokens[$0.id] } }
    if !ids.isEmpty {
      publishing = true
      sync.record(ids)
      publishing = false
    }
    syncStatus = sync.status
  }
  var records: URL { store.choices }
  func tagged(_ group: Match) -> Match {
    Match(
      group.kind,
      group.shots.map { shot in
        var x = shot
        x.isMe = profile.confirmed.contains(x.id)
        return x
      })
  }
  func updateProfile(_ value: FaceProfile) throws {
    let changes = profile.confirmed.symmetricDifference(value.confirmed)
    if !changes.isEmpty && !demo {
      var revised = choices
      for g in groups where g.shots.contains(where: { changes.contains($0.id) }) {
        revised[g.id] = nil
        touched.insert(g.id)
        pendingReviews.remove(g.id)
        reviewedElsewhere.remove(g.id)
      }
      try store.prepare()
      try JSONEncoder().encode(revised).write(
        to: records, options: [.atomic, .completeFileProtection])
      choices = revised
      history = []
      selection = []
    }
    try store.write(value)
    profile = value
    if !demo && !changes.isEmpty { groups = groups.map(tagged) }
  }
  var backlog: [Match] { groups.filter { choices[$0.id] == nil } }
  var queue: [QueueEntry] { queueFor(groups, choices) }
  var keepers: [Shot] {
    groups.flatMap { g -> [Shot] in
      switch choices[g.id] {
      case .all: return g.shots
      case .keep(let key):
        let extra = Set(g.extras(keeping: key).map(\.id))
        return g.shots.filter { !extra.contains($0.id) }
      default: return []
      }
    }
  }
  var visible: [Match] {
    groups.filter { g in
      if let kind, kind != g.kind { return false }
      if skipElsewhere && reviewedElsewhere.contains(g.id) { return false }
      switch filter {
      case .all: return true
      case .open: return choices[g.id] == nil
      case .later: return choices[g.id] == .later
      case .done: return choices[g.id] != nil && choices[g.id] != .later
      }
    }
  }
  func clock(_ on: Bool) {
    if let startTime { elapsed += Date().timeIntervalSince(startTime) }
    startTime = on ? Date() : nil
  }
  func read() -> [String: Decision] {
    (try? JSONDecoder().decode([String: Decision].self, from: Data(contentsOf: records))) ?? [:]
  }
  func save() {
    if demo { return }
    do {
      try store.prepare()
      try JSONEncoder().encode(choices).write(
        to: records, options: [.atomic, .completeFileProtection])
    } catch { message = "Couldn’t save this draft. Keep the app open." }
  }
  func reset() {
    cancel()
    if FileManager.default.fileExists(atPath: records.path) {
      do { try FileManager.default.removeItem(at: records) } catch {
        message = error.localizedDescription
        return
      }
    }
    if syncEnabled { sync?.clearProgress() }
    load([], sample: false)
    tab = .scan
    scope = Scope()
    info = ""
    personalOnly = false
  }
  func load(_ matches: [Match], sample: Bool) {
    cancelProgress()
    touched = []
    skipElsewhere = false
    demo = sample
    groups = sample ? matches : matches.map(tagged)
    choices = sample ? [:] : read()
    assets = [:]
    selection = []
    history = []
    kind = nil
    filter = .all
    focusedID = nil
    deleted = 0
    elapsed = 0
    startTime = nil
    tab = .groups
  }
  func sample() {
    let sets = (0..<8).map { i -> Match in
      let photos = (0..<(i % 3 == 2 ? 3 : 2)).map { j in
        Shot(
          id: "demo-\(i)-\(j)", revision: "sample", date: nil, width: j == 0 ? 4032 : 2016,
          height: j == 0 ? 3024 : 1512, favorite: false, live: false, locked: false,
          demo: i * 10 + (i % 3 == 1 ? 0 : j))
      }
      return Match(i % 3 == 0 ? .visual : i % 3 == 1 ? .exact : .similar, photos)
    }
    load(sets, sample: true)
    info = "Practice • 8 groups of illustrations • Photos stays untouched"
  }
  func cancel() {
    scan?.cancel()
    scan = nil
  }
  func begin(ids: [String]?) {
    guard scan == nil, !busy, ids != nil || personalOnly else { return }
    let filter = ids == nil ? scope.resolve() : Scope.Filter()
    guard filter.valid else {
      message = "Use a suggested location, a month and year, or the date picker."
      return
    }
    let job = ScanJob()
    let full = verifyAll
    phase = "Opening Photos"
    completed = 0
    total = 0
    scan = job
    Task {
      let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
      guard scan === job else { return }
      guard status == .authorized || status == .limited else {
        scan = nil
        message = LibraryError.unavailable.localizedDescription
        return
      }
      do {
        let result = try await job.run(ids: ids, filter: filter, full: full) { name, n, cap in
          Task { @MainActor in
            guard self.scan === job else { return }
            self.phase = name
            self.completed = n
            self.total = cap
          }
        }
        guard scan === job else { return }
        scan = nil
        load(result.groups, sample: false)
        assets = result.assets
        mapProgress()
        if !prefersGrid, tab == .groups, let first = backlog.first {
          review(first, continuous: true)
        }
        info =
          "\(result.previews) of \(result.count) previews • \(result.originals) originals checked"
          + (status == .limited ? " • Limited access" : "")
      } catch {
        if scan === job {
          scan = nil
          message = error.localizedDescription
        }
      }
    }
  }
  func review(_ group: Match, continuous: Bool = false) {
    guard scan == nil, !busy else { return }
    focusedID = group.id
    visit = Visit(id: group.id, continuous: continuous)
  }
  func decide(_ group: Match, _ decision: Decision) {
    history.append((group.id, choices[group.id]))
    choices[group.id] = decision
    if !demo && syncEnabled {
      touched.insert(group.id)
      reviewedElsewhere.remove(group.id)
      if decision == .later {
        pendingReviews.remove(group.id)
      } else {
        pendingReviews.insert(group.id)
      }
      publishPending()
    }
    selection.subtract(group.shots.map(\.id))
    save()
  }
  func undo() {
    guard let (id, d) = history.popLast() else { return }
    choices[id] = d
    pendingReviews.remove(id)
    touched.insert(id)
    selection = []
    focusedID = id
    save()
  }
  func removeSelected() {
    guard scan == nil, !busy else { return }
    let entries = queue.filter { selection.contains($0.id) }
    guard !entries.isEmpty, entries.count == selection.count else { return }
    busy = true
    Task {
      defer { busy = false }
      do {
        if !demo { try await Library.remove(entries) }
        let gone = Set(entries.map(\.id))
        var updated = [Match]()
        for g in groups {
          let rest = g.shots.filter { !gone.contains($0.id) }
          if rest.count == g.shots.count {
            updated.append(g)
            continue
          }
          if rest.count >= 2 {
            let revised = Match(g.kind, rest)
            choices[revised.id] = choices[g.id]
            updated.append(revised)
          } else if let survivor = rest.first {
            let single = Match(g.kind, [survivor])
            choices[single.id] = .all
            updated.append(single)
          }
          choices[g.id] = nil
        }
        for id in gone { assets[id] = nil }
        groups = updated
        selection = []
        history = []
        deleted += gone.count
        save()
      } catch { message = error.localizedDescription }
    }
  }
  func addAlbum() {
    guard scan == nil, !demo, !busy else { return }
    let ids = keepers.map(\.id)
    busy = true
    Task {
      defer { busy = false }
      do {
        try await Library.album(ids)
        message = "Created Stillgood · Keep in Photos."
      } catch { message = error.localizedDescription }
    }
  }
}
