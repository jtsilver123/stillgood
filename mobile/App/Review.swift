import SwiftUI

struct ReviewView: View {
  @Environment(Studio.self) var studio
  @Environment(\.dismiss) var dismiss
  @Environment(\.scenePhase) var scene
  let visit: Visit
  @State var current: String
  @State var hints = [String: FaceHint]()
  func repeatable(_ g: Match) -> Bool {
    g.canRepeat
      && (studio.demo || studio.profile.references.isEmpty
        || g.shots.allSatisfy { hints[$0.id] == FaceHint.none })
  }
  @State var selected: String?
  @State var loaded = Set<String>()
  @State var zoom: Shot?
  @State private var enlargedID: String?
  @State private var pendingChoice: Decision?
  private func finishZoom(_ decision: Decision) {
    pendingChoice = decision
    zoom = nil
  }
  @State var holding = false
  @State var advanced = false
  @State var repeatTask: Task<Void, Never>?
  init(visit: Visit) {
    self.visit = visit
    _current = State(initialValue: visit.id)
  }
  var group: Match? { studio.groups.first { $0.id == current } }
  func prepare(_ g: Match) {
    current = g.id
    studio.focusedID = current
    loaded = []
    hints = [:]
    if case .keep(let id) = studio.choices[g.id] {
      selected = id
    } else if studio.choices[g.id] == nil && g.suggestion != nil {
      selected = g.shots[0].id
    } else {
      selected = nil
    }
  }
  func commit(_ decision: Decision) {
    guard let g = group else { return }
    studio.decide(g, decision)
    if visit.continuous, let next = studio.visible.first(where: { studio.choices[$0.id] == nil }) {
      prepare(next)
    } else {
      stop()
      dismiss()
    }
  }
  func stop() {
    repeatTask?.cancel()
    repeatTask = nil
    holding = false
  }
  func press() {
    guard !holding, visit.continuous, group.map(repeatable) == true,
      selected == group?.shots.first?.id
    else { return }
    holding = true
    advanced = false
    repeatTask = Task { @MainActor in
      try? await Task.sleep(for: .milliseconds(680))
      while !Task.isCancelled && holding && scene == .active && zoom == nil {
        guard let g = group, repeatable(g), selected == g.shots.first?.id, let selected else {
          return
        }
        if g.shots.allSatisfy({ loaded.contains($0.id) }) {
          advanced = true
          commit(.keep(selected))
        }
        try? await Task.sleep(for: .milliseconds(750))
      }
    }
  }
  var body: some View {
    VStack(spacing: 14) {
      HStack {
        Button("Groups", systemImage: "chevron.left") {
          stop()
          dismiss()
        }
        Spacer()
        if let g = group { Text(g.kind.rawValue).font(.subheadline.bold()) }
        Spacer()
        Button("Undo", systemImage: "arrow.uturn.backward") {
          stop()
          studio.undo()
          if let id = studio.focusedID, let previous = studio.groups.first(where: { $0.id == id }) {
            prepare(previous)
          }
        }.labelStyle(.iconOnly).disabled(studio.history.isEmpty)
      }.frame(minHeight: 44)
      if let g = group {
        let ready = g.shots.allSatisfy { loaded.contains($0.id) }
        let extras = selected.map { g.extras(keeping: $0) } ?? []
        let first = selected == g.shots[0].id
        ScrollView {
          VStack(alignment: .leading, spacing: 15) {
            Text("Which would you keep?").titleStyle(29)
            Text("Tap a photo to choose. Tap the expand icon to zoom.").font(.subheadline)
              .foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
              ForEach(Array(g.shots.enumerated()), id: \.element.id) { idx, shot in
                let chosen = selected == shot.id
                VStack(spacing: 8) {
                  Button {
                    selected = shot.id
                  } label: {
                    PhotoView(
                      shot: shot, large: true, fit: true,
                      loaded: { ok in
                        if ok && current == g.id { loaded.insert(shot.id) }
                      }, faceCheck: { h in if current == g.id { hints[shot.id] = h } }
                    )
                    .frame(height: g.shots.count == 2 ? 245 : 156).frame(maxWidth: .infinity)
                    .background(Color.black.opacity(0.9)).clipShape(.rect(cornerRadius: 14))
                    .overlay(alignment: .topLeading) {
                      if idx == 0 && g.suggestion != nil {
                        Text("Top pick").font(.caption.bold()).padding(7).background(
                          Color.mist, in: Capsule()
                        ).padding(8)
                      }
                    }
                    .overlay(alignment: .bottomLeading) {
                      if shot.protected || shot.live {
                        Text(shot.favorite ? "Favorite" : shot.locked ? "Protected" : "Live").font(
                          .caption.bold()
                        ).foregroundStyle(.white).padding(6).background(
                          .black.opacity(0.55), in: Capsule()
                        ).padding(6)
                      }
                    }
                  }.accessibilityLabel("Choose photo \(idx+1)")
                    .overlay(alignment: .topTrailing) {
                      Button {
                        stop()
                        enlargedID = shot.id
                        zoom = shot
                      } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right").foregroundStyle(
                          .white
                        ).padding(10).background(.black.opacity(0.58), in: Circle()).frame(
                          width: 48, height: 48)
                      }.accessibilityLabel("Enlarge photo \(idx+1)")
                    }
                  Button {
                    selected = shot.id
                  } label: {
                    Label(
                      chosen ? "Keeper" : "Keep #\(idx+1)",
                      systemImage: chosen ? "checkmark.circle.fill" : "circle"
                    ).bold()
                  }
                  Text(String(format: "%.1f MP", shot.mp)).font(.caption)
                  if !studio.demo && !studio.profile.references.isEmpty {
                    FaceFlag(shot: shot, hint: hints[shot.id]) {
                      stop()
                      selected = shot.id
                    }
                  }
                }.padding(5).padding(.bottom, 4)
                  .background(chosen ? Color.mist : .white, in: .rect(cornerRadius: 18))
                  .overlay(
                    RoundedRectangle(cornerRadius: 18).stroke(
                      chosen ? Color.pine : .clear, lineWidth: 2))
              }
            }.id(g.id)
            if let suggestion = g.suggestion, first {
              VStack(alignment: .leading, spacing: 5) {
                Text(suggestion.high ? "High confidence" : "Medium confidence").font(
                  .subheadline.bold())
                Text(suggestion.reason).font(.subheadline)
              }
            } else {
              Text(selected == nil ? "Close call. Choose one or keep them all." : "Your choice")
                .bold()
            }
            if extras.contains(where: { $0.live }) {
              Text("Live Photo clips and sound can differ.").font(.footnote)
            }
            if !ready { Text("View every preview before queuing extras.").font(.footnote) }
          }.padding(3)
        }
        Button {
          let didRepeat = advanced
          stop()
          advanced = false
          if ready && !didRepeat, let selected { commit(.keep(selected)) }
        } label: {
          Text(
            holding && advanced
              ? "Release to pause"
              : extras.isEmpty
                ? "Save · Keep all"
                : "Keep \(g.shots.count-extras.count) · Queue \(extras.count) for deletion")
        }.buttonStyle(MainAction()).disabled(!holding && (selected == nil || !ready))
          .simultaneousGesture(
            DragGesture(minimumDistance: 0).onChanged { _ in press() }.onEnded { _ in stop() })
        if visit.continuous {
          Text(
            !studio.profile.references.isEmpty && !studio.demo
              ? "Hold pauses for detected faces. Check each one."
              : "Hold for high-confidence still pairs. Release to pause."
          ).font(.caption)
            .foregroundStyle(.secondary)
        }
        HStack {
          Button("Keep all") { commit(.all) }
          Spacer()
          Button("Decide later") { commit(.later) }
        }.font(.headline).frame(minHeight: 40)
      }
    }.frame(maxWidth: 760).padding().frame(maxWidth: .infinity).background(Color.paper)
      .onAppear {
        if let group { prepare(group) }
        studio.clock(true)
      }
      .onDisappear {
        stop()
        studio.clock(false)
      }
      .onChange(of: scene) { _, new in
        stop()
        studio.clock(new == .active)
      }
      .sensoryFeedback(.selection, trigger: selected)
      .sheet(
        item: $zoom,
        onDismiss: {
          if let choice = pendingChoice {
            pendingChoice = nil
            commit(choice)
          }
        }
      ) { initial in
        if let g = group,
          let index = g.shots.firstIndex(where: { $0.id == (enlargedID ?? initial.id) })
        {
          let shot = g.shots[index]
          let extras = g.extras(keeping: shot.id)
          let ready = g.shots.allSatisfy { loaded.contains($0.id) }
          ZoomView(shot: shot) {
            VStack(spacing: 6) {
              HStack {
                Button {
                  enlargedID = g.shots[index - 1].id
                } label: {
                  Image(systemName: "chevron.left").frame(width: 44, height: 44)
                }.accessibilityLabel("Previous photo").disabled(index == 0)
                Spacer()
                VStack {
                  Text("Photo \(index+1) of \(g.shots.count)").font(.headline)
                  if index == 0, let suggestion = g.suggestion {
                    Text(
                      suggestion.high
                        ? "Top pick · High confidence" : "Top pick · Medium confidence"
                    ).font(.caption.bold())
                  }
                }
                Spacer()
                Button {
                  enlargedID = g.shots[index + 1].id
                } label: {
                  Image(systemName: "chevron.right").frame(width: 44, height: 44)
                }.accessibilityLabel("Next photo").disabled(index + 1 == g.shots.count)
              }
              if !ready {
                Text("View every preview in the group before queuing extras.").font(.caption)
              } else if extras.isEmpty {
                Text("The other photos are protected.").font(.caption)
              } else {
                if extras.contains(where: { $0.live }) {
                  Text("Live Photo clips and sound can differ.").font(.caption)
                }
                if g.shots.count > extras.count + 1 {
                  Text("Protected photos also stay.").font(.caption)
                }
                Button("Keep this · Queue \(extras.count) for deletion") {
                  finishZoom(.keep(shot.id))
                }.buttonStyle(MainAction())
              }
              HStack {
                Button("Keep all") { finishZoom(.all) }
                Spacer()
                Button("Decide later") { finishZoom(.later) }
              }.font(.headline).frame(minHeight: 44)
            }.frame(maxWidth: 580)
          }
        }
      }
  }
}

struct ConfirmView: View {
  @Environment(Studio.self) var studio
  @State var keeps = false
  @State var confirm = false
  @State var album = false
  var body: some View {
    let queue = studio.queue
    let keepers = studio.keepers
    let chosen = queue.filter { studio.selection.contains($0.id) }
    let bytes = chosen.map { $0.shot.bytes }.reduce(0, +)
    VStack(alignment: .leading, spacing: 12) {
      Text(studio.demo ? "Practice review" : "Your choices").titleStyle()
      Text(
        "\(queue.count+keepers.count) reviewed in \(Int(studio.elapsed)/60)m \(Int(studio.elapsed)%60)s • \(studio.deleted) \(studio.demo ? "simulated":"deleted")"
      ).font(.subheadline)
      Picker("View", selection: $keeps) {
        Text("To delete · \(queue.count)").tag(false)
        Text("Keep · \(keepers.count)").tag(true)
      }.pickerStyle(.segmented)
      if keeps {
        Text("Keepers stay in Photos automatically.").font(.subheadline)
        ScrollView {
          LazyVGrid(columns: [GridItem(.adaptive(minimum: 108))]) {
            ForEach(keepers) { shot in
              Button {
                studio.zoom = shot
              } label: {
                PhotoView(shot: shot).frame(height: 120).clipShape(.rect(cornerRadius: 12))
              }
            }
          }
        }
        if !studio.demo && !keepers.isEmpty {
          Button("Create a Keep album…") { album = true }.buttonStyle(.bordered)
        }
      } else if queue.isEmpty {
        ContentUnavailableView(
          "Nothing queued", systemImage: "checkmark.circle",
          description: Text("Choose keepers in Groups. Your photos stay put until you confirm."))
        Button("View groups") { studio.tab = .groups }.buttonStyle(MainAction())
      } else {
        HStack {
          Button("Select all \(queue.count)") { studio.selection = Set(queue.map(\.id)) }
          Spacer()
          Button("Clear") { studio.selection = [] }
        }.frame(minHeight: 36)
        ScrollView {
          LazyVStack(spacing: 10) {
            ForEach(queue) { item in
              HStack {
                Button {
                  if !studio.selection.insert(item.id).inserted { studio.selection.remove(item.id) }
                } label: {
                  Image(
                    systemName: studio.selection.contains(item.id)
                      ? "checkmark.circle.fill" : "circle"
                  ).font(.title2).frame(width: 36, height: 60)
                }.accessibilityLabel("Toggle deletion selection")
                Button {
                  studio.zoom = item.shot
                } label: {
                  PhotoView(shot: item.shot).frame(width: 66, height: 78).clipShape(
                    .rect(cornerRadius: 9))
                }
                VStack(alignment: .leading, spacing: 4) {
                  Text(item.match.kind.rawValue).bold()
                  Text(item.shot.live ? "Live Photo" : "Still photo").font(.caption)
                  Button("Revisit") { studio.review(item.match) }.font(.caption.bold())
                }.font(.subheadline)
                Spacer()
                Button {
                  studio.zoom = item.keeper
                } label: {
                  VStack {
                    PhotoView(shot: item.keeper).frame(width: 48, height: 48).clipShape(
                      .rect(cornerRadius: 7))
                    Text("Keeping").font(.caption2)
                  }
                }
              }.padding(9).background(.white, in: .rect(cornerRadius: 14))
            }
          }
        }
        if bytes > 0 && chosen.allSatisfy({ $0.shot.bytes > 0 }) {
          Text(
            "Estimated still files • "
              + ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
          ).font(.caption)
        }
        Button(
          studio.demo ? "Simulate removal · \(chosen.count)" : "Delete \(chosen.count) from Photos…"
        ) { confirm = true }
        .buttonStyle(MainAction(tint: Color(red: 0.62, green: 0.2, blue: 0.13))).disabled(
          chosen.isEmpty)
      }
    }.padding().background(Color.paper)
      .alert(
        studio.demo ? "Simulate removal?" : "Delete \(chosen.count) from Photos?",
        isPresented: $confirm
      ) {
        Button(studio.demo ? "Simulate" : "Delete", role: .destructive) { studio.removeSelected() }
        Button("Cancel", role: .cancel) {}
      } message: {
        Text(
          studio.demo
            ? "Only these sample illustrations will change."
            : "Only confirm personal photos. Selected items will move to Recently Deleted across iCloud devices. Visual matches may differ. Includes \(chosen.filter{$0.shot.live}.count) Live Photos with motion and audio."
        )
      }
      .alert("Create an album with \(keepers.count) keepers?", isPresented: $album) {
        Button("Create") { studio.addAlbum() }
        Button("Cancel", role: .cancel) {}
      }
  }
}

struct FaceFlag: View {
  @Environment(Studio.self) var studio
  let shot: Shot
  let hint: FaceHint?
  let select: () -> Void
  @State private var failed = false
  var body: some View {
    VStack {
      Text(
        shot.isMe
          ? "You · protected"
          : hint == .possible
            ? "Possible match"
            : hint == .check
              ? "Check faces"
              : hint == .unavailable ? "Check manually" : hint == nil ? "Checking…" : "Check photo"
      ).font(.caption)
      Button(shot.isMe ? "Remove tag" : "That’s me") {
        var p = studio.profile
        if shot.isMe { p.confirmed.remove(shot.id) } else { p.confirmed.insert(shot.id) }
        do {
          try studio.updateProfile(p)
          select()
        } catch { failed = true }
      }.font(.caption.bold()).frame(minHeight: 38)
    }.alert("Couldn’t save this tag", isPresented: $failed) { Button("OK") {} }
  }
}
