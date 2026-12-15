import CryptoKit
import Foundation

// Review hints only. Never encode a keeper, removal decision or local asset ID.
struct MarkerBucket {
  static let width = 16
  static let limit = 800
  private(set) var ordered: [Data] = []
  private var unique = Set<Data>()
  init(_ raw: Data = Data()) {
    guard raw.count % Self.width == 0 else { return }
    for start in stride(
      from: max(0, raw.count - Self.limit * Self.width), to: raw.count, by: Self.width)
    {
      let part = raw.subdata(in: start..<(start + Self.width))
      if unique.insert(part).inserted { ordered.append(part) }
    }
  }
  func contains(_ value: Data) -> Bool { unique.contains(value) }
  mutating func add(_ value: Data) -> Bool {
    guard value.count == Self.width, unique.insert(value).inserted else { return false }
    ordered.append(value)
    if ordered.count > Self.limit { unique.remove(ordered.removeFirst()) }
    return true
  }
  var data: Data { ordered.reduce(into: Data()) { $0.append($1) } }
}

@MainActor final class ReviewSync {
  private let cloud = NSUbiquitousKeyValueStore.default
  private let local = UserDefaults.standard
  private let prefix: String
  private var observer: NSObjectProtocol?
  private var accountObserver: NSObjectProtocol?
  private var cache = [String: MarkerBucket]()
  private var problem: String?
  private var epoch: String
  private let buckets = 48
  var onChange: (() -> Void)?
  private static func digest(_ value: String) -> Data {
    Data(SHA256.hash(data: Data(value.utf8)).prefix(16))
  }
  init(user: String) {
    precondition(!user.isEmpty)
    prefix = "sg2." + Self.digest(user).map { String(format: "%02x", $0) }.joined() + "."
    epoch = "initial"
    observer = NotificationCenter.default.addObserver(
      forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: cloud,
      queue: .main
    ) { [weak self] note in
      let reason = note.userInfo?[NSUbiquitousKeyValueStoreChangeReasonKey] as? Int
      Task { @MainActor in self?.refresh(reason) }
    }
    accountObserver = NotificationCenter.default.addObserver(
      forName: .NSUbiquityIdentityDidChange, object: nil, queue: .main
    ) { [weak self] _ in
      Task { @MainActor in self?.refresh(NSUbiquitousKeyValueStoreAccountChange) }
    }
    if enabled { start() }
  }
  deinit {
    if let observer { NotificationCenter.default.removeObserver(observer) }
    if let accountObserver { NotificationCenter.default.removeObserver(accountObserver) }
  }
  var enabled: Bool { local.bool(forKey: prefix + "on") }
  var status: String {
    if let problem { return problem }
    if !enabled { return "Sync off on this device" }
    return
      "Sync on · Use the same iCloud and Stillgood accounts on each device. Updates may take time."
  }
  private func start() {
    epoch = cloud.string(forKey: prefix + "reset") ?? "initial"
    if !cloud.synchronize() { problem = "Can’t reach iCloud. Check your iCloud account." }
  }
  func setEnabled(_ value: Bool) {
    local.set(value, forKey: prefix + "on")
    cache.removeAll()
    problem = nil
    if value { start() }
    onChange?()
  }
  private func refresh(_ reason: Int?) {
    guard enabled else { return }
    cache.removeAll()
    problem = nil
    if reason == NSUbiquitousKeyValueStoreAccountChange {
      local.set(false, forKey: prefix + "on")
      problem = "iCloud account changed. Enable sync again to continue."
    } else if reason == NSUbiquitousKeyValueStoreQuotaViolationChange {
      problem = "iCloud sync storage full. Review progress may be incomplete."
    } else {
      epoch = cloud.string(forKey: prefix + "reset") ?? "initial"
    }
    onChange?()
  }
  var prefersGrid: Bool {
    get { enabled ? (cloud.object(forKey: prefix + "grid") as? Bool ?? true) : (local.object(forKey: prefix + "localGrid") as? Bool ?? true) }
    set {
      if enabled {
        cloud.set(newValue, forKey: prefix + "grid")
      } else {
        local.set(newValue, forKey: prefix + "localGrid")
      }
      onChange?()
    }
  }
  private func key(_ index: Int) -> String { prefix + "m." + epoch + "." + String(index) }
  private func load(_ name: String) -> MarkerBucket {
    if let existing = cache[name] { return existing }
    let value = MarkerBucket(cloud.data(forKey: name) ?? Data())
    cache[name] = value
    return value
  }
  func contains(_ token: String) -> Bool {
    guard enabled, !token.isEmpty else { return false }
    let value = Self.digest(prefix + token)
    return load(key(Int(value[0]) % buckets)).contains(value)
  }
  func record(_ tokens: [String]) {
    guard enabled else { return }
    var touched = Set<String>()
    for token in tokens where !token.isEmpty {
      let value = Self.digest(prefix + token)
      let name = key(Int(value[0]) % buckets)
      if cache[name] == nil { _ = load(name) }
      if cache[name]?.add(value) == true { touched.insert(name) }
    }
    for name in touched { if let bucket = cache[name] { cloud.set(bucket.data, forKey: name) } }
    if !touched.isEmpty { onChange?() }
  }
  func clearProgress() {
    guard enabled else { return }
    let oldKeys = cloud.dictionaryRepresentation.keys.filter { $0.hasPrefix(prefix + "m.") }
    epoch = UUID().uuidString
    cloud.set(epoch, forKey: prefix + "reset")
    for key in oldKeys { cloud.removeObject(forKey: key) }
    cache.removeAll()
    onChange?()
  }
}
