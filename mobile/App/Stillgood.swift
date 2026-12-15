import Photos
import PhotosUI
import SwiftUI

@main struct Stillgood: App {

  var body: some Scene {
    WindowGroup {
      Gate()
    }
  }
}
struct Root: View {
  @State private var revisit: Match?
  @Environment(Studio.self) var studio
  var body: some View {
    @Bindable var s = studio
    TabView(selection: $s.tab) {
      ScanView().tabItem { Label("Scan", systemImage: "viewfinder") }.tag(SectionTab.scan)
      GroupsView().disabled(studio.scan != nil).tabItem {
        Label("Groups", systemImage: "square.grid.2x2")
      }.tag(
        SectionTab.groups)
      ConfirmView().disabled(studio.scan != nil).tabItem {
        Label("Confirm", systemImage: "checklist")
      }.badge(studio.queue.count)
        .tag(SectionTab.confirm)
    }.disabled(studio.busy)
      .fullScreenCover(item: $s.visit) { visit in ReviewView(visit: visit) }
      .sheet(
        item: $s.zoom,
        onDismiss: {
          if let group = revisit {
            revisit = nil
            studio.review(group)
          }
        }
      ) { shot in
        ZoomView(shot: shot) {
          VStack(spacing: 8) {
            if let item = studio.queue.first(where: { $0.id == shot.id }) {
              let checked = studio.selection.contains(item.id)
              Text(checked ? "Selected for deletion" : "Queued · Not selected").font(.headline)
              Button(checked ? "Deselect for deletion" : "Select for deletion") {
                if checked {
                  studio.selection.remove(item.id)
                } else {
                  studio.selection.insert(item.id)
                }
              }.buttonStyle(MainAction())
            } else {
              Label("Keeping this photo", systemImage: "checkmark.circle.fill").font(.headline)
            }
            if let group = studio.groups.first(where: {
              $0.shots.contains(where: { $0.id == shot.id })
            }) {
              Button("Revisit group") {
                revisit = group
                studio.zoom = nil
              }.frame(minHeight: 44)
            }
          }.frame(maxWidth: 580)
        }
      }
      .alert(
        "Stillgood",
        isPresented: Binding(
          get: { studio.message != nil }, set: { if !$0 { studio.message = nil } })
      ) {
        Button("OK") { studio.message = nil }
      } message: {
        Text(studio.message ?? "")
      }
      .task {
        #if DEBUG
          if ProcessInfo.processInfo.arguments.contains("--practice") { studio.sample() }
        #endif
      }
  }
}
struct ScanView: View {
  @Environment(Account.self) var account
  @State private var profileOpen = false
  @Environment(Studio.self) var studio
  @State private var places = [String]()
  @State private var confirmLibrary = false
  @State private var reset = false
  @State private var picking = false
  @State private var picked = [PhotosPickerItem]()
  @FocusState var focused: Bool
  @Environment(\.scenePhase) private var scenePhase
  @State private var limited = PHPhotoLibrary.authorizationStatus(for: .readWrite) == .limited
  private var manual: Bool { studio.profile.libraryMode == .shared }
  private var scanLabel: String {
    if manual { return "Choose personal photos" }
    if studio.scope.range
      || !studio.scope.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    {
      return "Scan matching photos"
    }
    return limited ? "Scan allowed photos" : "Scan all photos"
  }
  private func setMode(_ mode: LibraryMode?, start: Bool = false) {
    var updated = studio.profile
    updated.libraryMode = mode
    do { try studio.updateProfile(updated) } catch {
      studio.message = "Couldn’t save the library setting. Please try again."
      return
    }
    if start {
      if mode == .personal { studio.begin(ids: nil) } else if mode == .shared { picking = true }
    }
  }
  var body: some View {
    @Bindable var s = studio
    ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        HStack {
          Image("Brand").resizable().frame(width: 38, height: 38)
          Text("Stillgood").font(.system(size: 25, weight: .bold)).tracking(-1.2)
          Spacer()
          Button {
            profileOpen = true
          } label: {
            Label(
              studio.profile.references.isEmpty ? "Set my face" : studio.profile.display,
              systemImage: "person.crop.circle"
            ).font(.subheadline.bold()).lineLimit(1).frame(minHeight: 44)
          }.disabled(studio.scan != nil)
          Menu {
            Button("Reset all reviews", systemImage: "arrow.counterclockwise", role: .destructive) {
              reset = true
            }
          } label: {
            Image(systemName: "ellipsis.circle").font(.title2).frame(width: 44, height: 44)
          }.accessibilityLabel("Review settings")
        }
        if studio.scan != nil {
          VStack(alignment: .leading, spacing: 16) {
            Landscape(key: 0).frame(height: 160).clipShape(.rect(cornerRadius: 20))
            Text(studio.phase).titleStyle(27)
            if studio.total > 0 {
              ProgressView(value: Double(studio.completed), total: Double(studio.total))
              Text("\(studio.completed) of \(studio.total)").monospacedDigit()
            } else {
              ProgressView()
            }
            Text("Keep Stillgood open while iCloud loads your photos.").foregroundStyle(.secondary)
            Button("Stop scan") { studio.cancel() }.buttonStyle(.bordered)
          }.panel()
        } else {
          Text("Which photos should we sort?").titleStyle(26).fixedSize(
            horizontal: false, vertical: true)
          VStack(alignment: .leading, spacing: 12) {
            if !manual {
              HStack {
                Image(systemName: "magnifyingglass")
                TextField("Try Vietnam last October", text: $s.scope.query).focused($focused)
                  .autocorrectionDisabled().textInputAutocapitalization(.never).submitLabel(.search)
                  .onSubmit { focused = false }
                if !studio.scope.query.isEmpty || studio.scope.range {
                  Button("Clear search", systemImage: "xmark.circle.fill") {
                    studio.scope.clearSearch()
                    focused = false
                  }.labelStyle(.iconOnly).font(.title3).frame(minWidth: 44, minHeight: 44)
                }
              }.frame(minHeight: 44).padding(.horizontal, 15).padding(.vertical, 4).background(
                .white, in: .rect(cornerRadius: 16))
              let suggestions = focused ? studio.scope.suggestions(preferred: places) : []
              if focused && !suggestions.isEmpty {
                VStack(spacing: 0) {
                  ForEach(suggestions, id: \.self) { q in
                    Button {
                      studio.scope.choose(q)
                      focused = false
                    } label: {
                      HStack {
                        Text(q)
                        Spacer()
                        Image(systemName: "arrow.up.left")
                      }.frame(minHeight: 44).contentShape(Rectangle())
                    }
                  }
                }.padding(.horizontal).background(.white, in: .rect(cornerRadius: 15))
              } else if !focused {
                ScrollView(.horizontal, showsIndicators: false) {
                  HStack {
                    ForEach(Scope.shortcuts, id: \.self) { q in
                      Button(q) {
                        studio.scope.choose(q)
                        studio.scope.range = false
                      }
                      .font(.subheadline.weight(.medium)).padding(.horizontal, 13).frame(
                        minHeight: 40
                      )
                      .background(
                        (studio.scope.query.isEmpty ? "All photos" : studio.scope.query) == q
                          ? Color.mist : .white, in: Capsule())
                    }
                  }
                }
              }
              Toggle("Choose dates", isOn: $s.scope.range).tint(.pine)
                .onChange(of: studio.scope.range) { _, active in
                  if active {
                    focused = false
                    var original = studio.scope
                    original.range = false
                    let filter = original.resolve()
                    if filter.valid {
                      studio.scope.query = filter.place ?? ""
                      if let lower = filter.lower, let upper = filter.upper {
                        studio.scope.start = lower
                        studio.scope.end = upper.addingTimeInterval(-1)
                      }
                    }
                  }
                }
              if studio.scope.range {
                DatePicker("From", selection: $s.scope.start, displayedComponents: .date)
                DatePicker("Through", selection: $s.scope.end, displayedComponents: .date)
              }
              let resolved = studio.scope.resolve()
              if resolved.valid, let from = resolved.lower, let until = resolved.upper,
                !studio.scope.range
              {
                Text(
                  [
                    resolved.place,
                    from.formatted(date: .abbreviated, time: .omitted) + " – "
                      + until.addingTimeInterval(-1).formatted(date: .abbreviated, time: .omitted),
                  ].compactMap { $0 }.joined(separator: " · ")
                ).font(.footnote.bold())
              }
              if !resolved.valid && suggestions.isEmpty {
                Text(
                  studio.scope.range
                    ? "Check the dates and use only a place in the search box."
                    : "No match yet. Try a country, city or date range like Nov 9–17."
                ).font(
                  .footnote
                ).foregroundStyle(Color.ember)
              } else if resolved.valid && resolved.place != nil {
                Text(
                  "Uses approximate GPS locations. Search by date alone to include photos without a location."
                ).font(
                  .footnote)
              }
            }
            Button(scanLabel) {
              focused = false
              switch studio.profile.libraryMode {
              case .personal: studio.begin(ids: nil)
              case .shared: picking = true
              case nil: confirmLibrary = true
              }
            }.buttonStyle(MainAction()).disabled(!manual && !studio.scope.resolve().valid)
            Label(
              manual
                ? "Pick only your own photos. iCloud photos are included."
                : "Includes iCloud Photos automatically.", systemImage: "icloud"
            )
            .font(.subheadline).foregroundStyle(.secondary)
            if limited {
              Text(
                "Photos access is limited. Allow full access in Settings to scan your entire library."
              ).font(.footnote)
              Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                  UIApplication.shared.open(url)
                }
              }
            }
            Divider()
            DisclosureGroup("Scan options") {
              VStack(alignment: .leading, spacing: 12) {
                if studio.profile.libraryMode != nil {
                  Text(manual ? "Shared Library · Manual selection" : "Personal library only")
                    .bold()
                  Button("Change library setup") { setMode(nil) }
                  Text(
                    "If you join or leave a Shared Library, change this setting before scanning."
                  ).font(.footnote).foregroundStyle(.secondary)
                }
                if !manual {
                  Button("Pick individual photos…", systemImage: "photo.on.rectangle") {
                    focused = false
                    picking = true
                  }
                  Text(
                    "Manual selection ignores date and place filters. Choose only personal photos."
                  ).font(.footnote).foregroundStyle(.secondary)
                }
                Toggle("Check every original", isOn: $s.verifyAll).tint(.pine)
                Text(
                  "The standard scan compares previews and verifies likely duplicates. Checking every original may download your entire selection."
                ).font(.footnote).foregroundStyle(.secondary)
              }.padding(.top, 12)
            }
          }
          if !focused {
            Landscape(key: 0).frame(height: 104).clipShape(.rect(cornerRadius: 22))
              .accessibilityHidden(true)
          }
          Button("Try a sample review", systemImage: "play.circle") { studio.sample() }.frame(
            maxWidth: .infinity, minHeight: 44)
        }
      }.frame(maxWidth: 650).padding(20).frame(maxWidth: .infinity)
    }.background(Color.paper).scrollDismissesKeyboard(.interactively)
      .onChange(of: scenePhase, initial: true) { _, phase in
        if phase == .active {
          limited = PHPhotoLibrary.authorizationStatus(for: .readWrite) == .limited
        }
      }
      .task(id: studio.profile.allowsLibraryScan && studio.scan == nil && scenePhase == .active) {
        places = []
        guard studio.profile.allowsLibraryScan, studio.scan == nil, scenePhase == .active,
          [.authorized, .limited].contains(PHPhotoLibrary.authorizationStatus(for: .readWrite))
        else { return }
        let worker = Task.detached(priority: .utility) { () -> [String] in
          var counts = [String: Int]()
          for asset in Library.assets(ids: nil) {
            if Task.isCancelled { return [] }
            guard let point = asset.location?.coordinate else { continue }
            for label in World.shared.names(point.latitude, point.longitude) {
              counts[label, default: 0] += 1
            }
          }
          return counts.keys.sorted {
            counts[$0]! == counts[$1]! ? $0 < $1 : counts[$0]! > counts[$1]!
          }
        }
        let names = await withTaskCancellationHandler {
          await worker.value
        } onCancel: {
          worker.cancel()
        }
        if !Task.isCancelled { places = names }
      }
      .sheet(isPresented: $profileOpen) { ProfileView() }
      .onAppear {
        if account.onboarding {
          profileOpen = true
          account.onboarding = false
        }
      }
      .photosPicker(
        isPresented: $picking, selection: $picked, maxSelectionCount: nil, matching: .images,
        photoLibrary: .shared()
      )
      .onChange(of: picked) { _, items in
        if items.isEmpty { return }
        let ids = items.compactMap(\.itemIdentifier)
        picked = []
        guard ids.count == items.count else {
          studio.message = LibraryError.unavailable.localizedDescription
          return
        }
        studio.begin(ids: ids)
      }
      .alert("Do you use a Shared Photo Library?", isPresented: $confirmLibrary) {
        Button("No, scan my library") { setMode(.personal, start: true) }
        Button("Yes, pick personal photos") { setMode(.shared, start: true) }
        Button("Cancel", role: .cancel) {}
      } message: {
        Text(
          "Regular iCloud Photos is included either way. A Shared Library lets other people add or delete photos. If you use one, select only your own photos manually. We’ll remember this choice on this device."
        )
      }
      .alert("Clear every saved review?", isPresented: $reset) {
        Button("Reset reviews", role: .destructive) { studio.reset() }
        Button("Cancel", role: .cancel) {}
      } message: {
        Text(
          studio.syncEnabled
            ? "Clear decisions on this device and synced progress on all devices. Photos stays unchanged."
            : "This clears your decisions on this device. Your Photos library stays unchanged.")
      }
  }
}
struct GroupsView: View {
  @Environment(Studio.self) var studio
  var body: some View {
    @Bindable var s = studio
    let visible = studio.visible.filter { $0.shots.count >= 2 }
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text("Groups").titleStyle()
        Spacer()
        Menu {
          Button("All matches") { studio.kind = nil }
          ForEach(Kind.allCases, id: \.self) { k in Button(k.rawValue) { studio.kind = k } }
        } label: {
          Label(
            studio.kind?.rawValue ?? "All matches", systemImage: "line.3.horizontal.decrease.circle"
          ).font(.subheadline)
        }
      }
      Text(studio.info.isEmpty ? "Your comparisons will appear here." : studio.info).font(.footnote)
        .foregroundStyle(.secondary)
      if studio.syncEnabled && !studio.demo
        && (!studio.reviewedElsewhere.isEmpty || studio.skipElsewhere)
      {
        Toggle(
          "Skip reviewed elsewhere (\(studio.reviewedElsewhere.count))", isOn: $s.skipElsewhere
        )
        .font(.subheadline)
      }
      Picker("Status", selection: $s.filter) {
        ForEach(ReviewFilter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
      }.pickerStyle(.segmented)
      if visible.isEmpty {
        ContentUnavailableView {
          Label("No groups here", systemImage: "rectangle.stack")
        } description: {
          Text(
            studio.groups.isEmpty ? "Scan photos or try a sample review." : "Try another filter.")
        } actions: {
          Button("Go to Scan") { studio.tab = .scan }
        }
      } else {
        ScrollView {
          LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 154, maximum: 290), spacing: 12)], spacing: 15
          ) {
            ForEach(visible) { g in
              Button {
                studio.review(g)
              } label: {
                GroupTile(group: g)
              }
              .buttonStyle(.plain)
            }
          }.padding(.vertical, 4)
        }
        if let next = visible.first(where: { studio.choices[$0.id] == nil }) {
          Button("Review in order  ·  \(visible.filter{studio.choices[$0.id]==nil}.count) left") {
            studio.review(next, continuous: true)
          }.buttonStyle(MainAction())
        } else {
          Button("Confirm choices") { studio.tab = .confirm }.buttonStyle(MainAction())
        }
      }
    }.padding(.horizontal, 16).padding(.vertical, 10).background(Color.paper)
  }
}
struct GroupTile: View {
  @Environment(Studio.self) var studio
  let group: Match
  var body: some View {
    let choice = studio.choices[group.id]
    VStack(alignment: .leading, spacing: 8) {
      GeometryReader { g in
        HStack(spacing: 2) {
          ForEach(group.shots.prefix(2)) { shot in
            PhotoView(shot: shot).frame(width: (g.size.width - 2) / 2, height: g.size.height)
              .clipped()
          }
        }
      }.aspectRatio(1.28, contentMode: .fit).clipShape(.rect(cornerRadius: 12))
        .overlay(alignment: .bottomTrailing) {
          Text("\(group.shots.count) shots").font(.caption2.bold()).foregroundStyle(.white).padding(
            6
          ).background(.black.opacity(0.58), in: Capsule()).padding(6)
        }
      Text(group.kind.rawValue).font(.subheadline.bold())
      if choice == nil && studio.reviewedElsewhere.contains(group.id) {
        Label("Reviewed elsewhere", systemImage: "icloud").font(.caption).foregroundStyle(
          Color.pine)
      } else {
        Label(
          choice == .later
            ? "Later"
            : choice != nil ? "Reviewed" : group.suggestion == nil ? "Your call" : "Suggested pick",
          systemImage: choice == .later
            ? "clock"
            : choice != nil
              ? "checkmark.circle.fill" : group.suggestion == nil ? "circle" : "star.fill"
        )
        .font(.caption).foregroundStyle(choice == nil ? Color.secondary : Color.pine)
      }
    }.padding(8).background(.white, in: .rect(cornerRadius: 18))
      .overlay(
        RoundedRectangle(cornerRadius: 18).stroke(
          studio.focusedID == group.id ? Color.pine : .clear, lineWidth: 2))
  }
}
