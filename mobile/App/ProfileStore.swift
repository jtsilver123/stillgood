import CryptoKit
import Foundation

enum LibraryMode: String, Codable {
  case personal, shared
}
struct FaceProfile: Codable, Equatable {
  var name = ""
  var references: [Data] = []
  var confirmed: Set<String> = []
  var libraryMode: LibraryMode?
  var allowsLibraryScan: Bool { libraryMode == .personal }
  var display: String { name.isEmpty ? "Me" : name }
  mutating func removeFaces() {
    references = []
    confirmed = []
  }
}

struct ProfileStore {
  let folder: URL
  init(
    user: String?,
    base: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
  ) {
    let key =
      user.map { SHA256.hash(data: Data($0.utf8)).map { String(format: "%02x", $0) }.joined() }
      ?? "guest"
    folder = base.appendingPathComponent("Stillgood/Profiles/" + key, isDirectory: true)
  }
  var choices: URL { folder.appendingPathComponent("choices.json") }
  var profile: URL { folder.appendingPathComponent("profile.json") }
  func prepare() throws {
    try FileManager.default.createDirectory(
      at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    var dir = folder
    try dir.setResourceValues(values)
  }
  func write(_ face: FaceProfile) throws {
    try prepare()
    try JSONEncoder().encode(face).write(to: profile, options: [.atomic, .completeFileProtection])
  }
  func read() throws -> FaceProfile {
    guard FileManager.default.fileExists(atPath: profile.path) else { return FaceProfile() }
    return try JSONDecoder().decode(FaceProfile.self, from: Data(contentsOf: profile))
  }
  func erase() throws {
    if FileManager.default.fileExists(atPath: folder.path) {
      try FileManager.default.removeItem(at: folder)
    }
  }
}
