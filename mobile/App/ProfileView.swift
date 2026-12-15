import PhotosUI
import SwiftUI

struct ProfileView: View {
  @Environment(Account.self) var account
  @Environment(Studio.self) var studio
  @Environment(\.dismiss) var dismiss
  @State private var name = ""
  @State private var item: PhotosPickerItem?
  @State private var faces = [Data]()
  @State private var busy = false
  @State private var error: String?
  @State private var erase = false
  @State private var clear = false
  func save(_ value: FaceProfile) {
    do {
      try studio.updateProfile(value)
      faces = []
      error = nil
    } catch { self.error = "Couldn’t save. Please try again." }
  }
  func portrait(_ data: Data) -> some View {
    Image(uiImage: UIImage(data: data) ?? UIImage()).resizable().scaledToFill().frame(
      width: 78, height: 78
    ).clipShape(Circle())
  }
  var body: some View {
    NavigationStack {
      Form {
        Section("My profile") {
          TextField("Your name (optional)", text: $name).textContentType(.nickname)
          if name != studio.profile.name {
            Button("Save name") {
              var p = studio.profile
              p.name = String(name.prefix(40)).trimmingCharacters(in: .whitespacesAndNewlines)
              name = p.name
              save(p)
            }
          }
        }
        Section {
          if !studio.profile.references.isEmpty {
            HStack { ForEach(studio.profile.references, id: \.self) { portrait($0) } }
          }
          if studio.profile.references.count < 3 {
            PhotosPicker(selection: $item, matching: .images) {
              Label("Choose a photo of yourself", systemImage: "person.crop.square.badge.plus")
            }.disabled(busy)
          }
          if busy { ProgressView("Looking for faces…") }
          if !faces.isEmpty {
            Text("Tap your face to save it").bold()
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 82))]) {
              ForEach(faces.indices, id: \.self) { i in
                Button {
                  var p = studio.profile
                  guard !p.references.contains(faces[i]), p.references.count < 3 else {
                    error = "Choose a different photo."
                    return
                  }
                  p.references.append(faces[i])
                  save(p)
                } label: {
                  portrait(faces[i])
                }.buttonStyle(.plain).accessibilityLabel("Save face \(i+1) as me")
              }
            }
          }
          if let error { Text(error).foregroundStyle(Color.ember) }
          if !studio.profile.references.isEmpty {
            Button("Clear face data", role: .destructive) { clear = true }
          }
        } header: {
          Text("My face")
        } footer: {
          Text(
            "Choose up to three reference photos. Only the face crops you tap are saved on this device. Similarity is a hint. Confirm each match in Review to protect it."
          )
        }
        Section {
          if studio.sync != nil {
            Toggle(
              "Sync review progress with iCloud",
              isOn: Binding(get: { studio.syncEnabled }, set: { studio.setSync($0) }))
            if studio.syncEnabled {
              Toggle(
                "Open the grid after scanning",
                isOn: Binding(get: { studio.prefersGrid }, set: { studio.setGrid($0) }))
            }
            Text(studio.syncStatus).font(.caption).foregroundStyle(.secondary)
            Text(
              "Shares reviewed photo markers and the grid setting. Photos, faces, names and choices stay out of progress sync. Disabling sync leaves existing markers in iCloud."
            ).font(.footnote).foregroundStyle(.secondary)
          }
        }
        Section {
          Button(account.appleID == nil ? "Return to sign in" : "Sign out") { account.signOut() }
          Button("Erase this local profile", role: .destructive) { erase = true }
          if let message = account.error { Text(message) }
        } footer: {
          Text(
            "Your drafts stay on this device. Erasing a profile leaves Photos untouched. Scan fingerprints stay in the app’s device cache."
          )
        }
      }.navigationTitle("Profile").toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") {
            var p = studio.profile
            p.name = String(name.prefix(40)).trimmingCharacters(in: .whitespacesAndNewlines)
            if p != studio.profile {
              save(p)
              if p != studio.profile { return }
            }
            dismiss()
          }
        }
      }
      .onAppear { name = studio.profile.name }
      .confirmationDialog(
        studio.syncEnabled
          ? "Erase this device’s profile, face data and drafts, and clear synced review progress?"
          : "Erase this profile, face data and review drafts on this device?", isPresented: $erase,
        titleVisibility: .visible
      ) { Button("Erase profile", role: .destructive) { account.signOut(erase: true) } }
      .confirmationDialog(
        "Remove face references and confirmed tags?", isPresented: $clear, titleVisibility: .visible
      ) {
        Button("Clear face data", role: .destructive) {
          var p = studio.profile
          p.removeFaces()
          save(p)
        }
      }
      .task(id: item) {
        guard let item else { return }
        busy = true
        faces = []
        error = nil
        defer {
          busy = false
          self.item = nil
        }
        do {
          guard let data = try await item.loadTransferable(type: Data.self) else {
            throw CocoaError(.fileReadUnknown)
          }
          let found = try await Task.detached { try FaceTools.candidates(data) }.value
          try Task.checkCancellation()
          faces = found
          if faces.isEmpty { error = "No clear face found. Try a closer portrait." }
        } catch {
          if !Task.isCancelled { self.error = "Couldn’t read this photo. Try another one." }
        }
      }
    }
  }
}
