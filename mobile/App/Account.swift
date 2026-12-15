import AuthenticationServices
import Security
import SwiftUI

// Only the opaque Apple user ID persists. No password, email, token or authorization code is stored.
enum SessionKey {
  static var query: [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "app.stillgood.ios.session", kSecAttrAccount as String: "current",
    ]
  }
  static func read() -> String? {
    var q = query
    q[kSecReturnData as String] = true
    var payload: CFTypeRef?
    guard SecItemCopyMatching(q as CFDictionary, &payload) == errSecSuccess,
      let data = payload as? Data
    else { return nil }
    return String(data: data, encoding: .utf8)
  }
  static func clear() -> Bool {
    let s = SecItemDelete(query as CFDictionary)
    return s == errSecSuccess || s == errSecItemNotFound
  }
  static func save(_ id: String) -> Bool {
    guard clear() else { return false }
    var q = query
    q[kSecValueData as String] = Data(id.utf8)
    q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
    return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
  }
}

@MainActor @Observable final class Account {
  var studio: Studio?
  var error: String?
  var checking = true
  var appleID: String?
  var onboarding = false
  private var request: String?
  private var generation = UUID()
  func open(_ id: String?) {
    generation = UUID()
    let store = ProfileStore(user: id)
    do {
      let profile = try store.read()
      studio?.closeSession()
      appleID = id
      studio = Studio(store: store, profile: profile, user: id)
      onboarding = id != nil && profile.references.isEmpty
      error = nil
    } catch { self.error = "Couldn’t open your local profile. Unlock your device and retry." }
    checking = false
  }
  func signOut(erase: Bool = false, revoked: Bool = false) {
    if appleID != nil && !SessionKey.clear() && !revoked {
      error = "Couldn’t close the session. Please retry."
      return
    }
    if erase {
      do { try studio?.store.erase() } catch {
        self.error = "Couldn’t erase your local profile."
        return
      }
    }
    generation = UUID()
    studio?.closeSession(erase: erase)
    studio = nil
    appleID = nil
    error = nil
    checking = false
    request = nil
  }
  func start(_ auth: ASAuthorizationAppleIDRequest) {
    let state = UUID().uuidString
    request = state
    auth.state = state
    auth.requestedScopes = []
  }
  func finish(_ result: Result<ASAuthorization, Error>) {
    defer { request = nil }
    do {
      let response = try result.get()
      guard let credential = response.credential as? ASAuthorizationAppleIDCredential,
        let request, credential.state == request, !credential.user.isEmpty
      else {
        error = "Couldn’t verify this response. Try signing in again."
        return
      }
      guard SessionKey.save(credential.user) else {
        error = "Couldn’t save a secure session on this device."
        return
      }
      open(credential.user)
    } catch let e as ASAuthorizationError where e.code == .canceled { error = nil } catch {
      self.error = "Apple sign-in couldn’t finish. Try again or use this device without an account."
    }
  }
  func restore() {
    if studio != nil { return }
    #if DEBUG
      if ProcessInfo.processInfo.arguments.contains("--practice") {
        open(nil)
        return
      }
    #endif
    guard let id = SessionKey.read() else {
      checking = false
      return
    }
    verify(id)
  }
  func verify(_ id: String) {
    let stamp = generation
    ASAuthorizationAppleIDProvider().getCredentialState(forUserID: id) { state, failure in
      Task { @MainActor in
        guard stamp == self.generation else { return }
        self.checking = false
        if failure != nil {
          if self.studio == nil {
            self.error = "Apple couldn’t verify this session. Sign in again when connected."
          }
          return
        }
        if state == .authorized {
          if self.studio == nil { self.open(id) }
        } else {
          self.signOut(revoked: true)
          _ = SessionKey.clear()
          self.error = "Please sign in again to reopen your profile."
        }
      }
    }
  }
}

struct Welcome: View {
  @Environment(Account.self) var account
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 20) {
        HStack {
          Image("Brand").resizable().frame(width: 44, height: 44)
          Text("Stillgood").font(.title.bold()).tracking(-1)
        }
        Landscape(key: 0).aspectRatio(1.55, contentMode: .fit).clipShape(.rect(cornerRadius: 26))
        Text("Keep the good ones.").titleStyle(38).fixedSize(horizontal: false, vertical: true)
        Text(
          "Compare similar shots, pick your favorites and review every removal before it reaches Photos."
        ).foregroundStyle(.secondary)
        if let e = account.error { Text(e).font(.footnote).foregroundStyle(Color.ember) }
        SignInWithAppleButton(
          .signIn, onRequest: { account.start($0) }, onCompletion: { account.finish($0) }
        )
        .signInWithAppleButtonStyle(.black).frame(height: 54).clipShape(.rect(cornerRadius: 15))
        Button("Continue without signing in") { account.open(nil) }.frame(
          maxWidth: .infinity, minHeight: 44)
        Label(
          "Face setup is optional. Profiles and drafts stay on this device.", systemImage: "lock"
        ).font(.footnote).foregroundStyle(.secondary)
      }.frame(maxWidth: 480).padding(26).frame(maxWidth: .infinity)
    }.background(Color.paper)
  }
}
struct Gate: View {
  @State private var account = Account()
  @Environment(\.scenePhase) var scene
  var body: some View {
    Group {
      if let studio = account.studio {
        Root().environment(studio).id(ObjectIdentifier(studio))
      } else if account.checking {
        ProgressView("Opening Stillgood…")
      } else {
        Welcome()
      }
    }.environment(account).tint(.pine).preferredColorScheme(.light)
      .task { account.restore() }
      .onChange(of: scene) { _, v in
        if v == .active, let id = account.appleID { account.verify(id) }
      }
      .onReceive(
        NotificationCenter.default.publisher(
          for: ASAuthorizationAppleIDProvider.credentialRevokedNotification)
      ) { _ in
        if account.appleID != nil { account.signOut(revoked: true) }
      }
  }
}
