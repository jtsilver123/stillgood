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
      .sheet(item: $s.zoom) { ZoomView(shot: $0) }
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
  @State private var confirmLibrary = false
  @State private var reset = false
  @State private var picking = false
  @State private var picked = [PhotosPickerItem]()
  @FocusState var focused: Bool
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
          if !focused {
            Landscape(key: 0).frame(height: 124).clipShape(.rect(cornerRadius: 22))
              .accessibilityHidden(true)
            Text("Which photos should we sort?").titleStyle(35).fixedSize(
              horizontal: false, vertical: true)
          }
          VStack(alignment: .leading, spacing: 12) {
            HStack {
              Image(systemName: "magnifyingglass")
              TextField("Paris last May", text: $s.scope.query).focused($focused)
                .autocorrectionDisabled().submitLabel(.done)
              if !studio.scope.query.isEmpty {
                Button("Clear", systemImage: "xmark.circle.fill") { studio.scope.query = "" }
                  .labelStyle(.iconOnly)
              }
            }.padding(15).background(.white, in: .rect(cornerRadius: 16))
            if focused {
              VStack(spacing: 0) {
                ForEach(studio.scope.suggestions, id: \.self) { q in
                  Button {
                    studio.scope.query = q
                    focused = false
                  } label: {
                    HStack {
                      Text(q)
                      Spacer()
                      Image(systemName: "arrow.up.left")
                    }.frame(minHeight: 44)
                  }
                }
              }.padding(.horizontal).background(.white, in: .rect(cornerRadius: 15))
            } else {
              ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                  ForEach(Scope.shortcuts, id: \.self) { q in
                    Button(q) {
                      studio.scope.query = q == "All photos" ? "" : q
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
            if studio.scope.range {
              DatePicker("From", selection: $s.scope.start, displayedComponents: .date)
              DatePicker("Through", selection: $s.scope.end, displayedComponents: .date)
            }
            if !studio.scope.resolve().valid {
              Text("Choose a suggested trip, month or year. Use one date range at a time.").font(
                .footnote
              ).foregroundStyle(Color.ember)
            } else if studio.scope.resolve().place != nil {
              Text("Approximate GPS region. Use dates alone to include untagged photos.").font(
                .footnote)
            }
            DisclosureGroup("Scan options") {
              Toggle("Check every original", isOn: $s.verifyAll).tint(.pine)
              Text(
                "By default, compare all previews and verify likely copies. Checking every original can download your entire selection from iCloud."
              ).font(.footnote).foregroundStyle(.secondary)
            }
          }
          Button(
            studio.scope.query.isEmpty && !studio.scope.range
              ? "Scan all personal photos" : "Scan matching photos"
          ) {
            focused = false
            if studio.personalOnly { studio.begin(ids: nil) } else { confirmLibrary = true }
          }.buttonStyle(MainAction()).disabled(!studio.scope.resolve().valid)
          VStack(alignment: .leading, spacing: 8) {
            Text("Using iCloud Shared Library?").bold()
            Text(
              "Pick only personal photos below. This scans exactly what you pick, regardless of the search above."
            ).font(.footnote).foregroundStyle(.secondary)
            Button("Choose personal photos…", systemImage: "photo.on.rectangle") { picking = true }
              .frame(minHeight: 44)
          }.panel()
          Button("Try a sample review", systemImage: "play.circle") { studio.sample() }.frame(
            maxWidth: .infinity, minHeight: 44)
        }
      }.frame(maxWidth: 650).padding(20).frame(maxWidth: .infinity)
    }.background(Color.paper).scrollDismissesKeyboard(.interactively)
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
      .alert("Personal library only?", isPresented: $confirmLibrary) {
        Button("I don’t use Shared Library") {
          studio.personalOnly = true
          studio.begin(ids: nil)
        }
        Button("Choose personal photos") { picking = true }
        Button("Cancel", role: .cancel) {}
      } message: {
        Text(
          "A library scan may include iCloud Shared Library photos. If you use Shared Library, choose personal photos manually. Shared Albums and hidden photos are excluded."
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
