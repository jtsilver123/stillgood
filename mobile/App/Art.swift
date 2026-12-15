import Photos
import SwiftUI

extension Color {
  static let pine = Color(red: 0.055, green: 0.26, blue: 0.202)
  static let paper = Color(red: 0.974, green: 0.97, blue: 0.947)
  static let mist = Color(red: 0.9, green: 0.938, blue: 0.89)
  static let ember = Color(red: 0.84, green: 0.32, blue: 0.14)
}
extension View {
  func titleStyle(_ size: CGFloat = 33) -> some View {
    font(.system(size: size, weight: .semibold, design: .serif)).foregroundStyle(Color.pine)
  }
  func panel() -> some View {
    padding(16).background(.white, in: RoundedRectangle(cornerRadius: 20))
  }
}
struct MainAction: ButtonStyle {
  @Environment(\.isEnabled) var enabled
  var tint: Color = .pine
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.font(.headline).frame(maxWidth: .infinity, minHeight: 52).background(
      tint, in: RoundedRectangle(cornerRadius: 16)
    ).foregroundStyle(.white).opacity(enabled ? configuration.isPressed ? 0.7 : 1 : 0.38)
  }
}
struct Landscape: View {
  let key: Int
  var body: some View {
    Canvas { ctx, size in
      let w = size.width
      let h = size.height
      let index = key / 10
      let variant = key % 10
      let shift = CGFloat(index % 5) * 0.09 + CGFloat(variant) * 0.055
      let top = [
        Color.orange, Color(red: 0.2, green: 0.56, blue: 0.62),
        Color(red: 0.64, green: 0.53, blue: 0.68), Color(red: 0.87, green: 0.4, blue: 0.22),
      ][index % 4]
      let sky = Gradient(colors: [top, Color(red: 1, green: 0.88, blue: 0.66)])
      ctx.fill(
        Path(CGRect(origin: .zero, size: size)),
        with: .linearGradient(sky, startPoint: .zero, endPoint: CGPoint(x: 0, y: h * 0.8)))
      let sun = min(w, h) * 0.34
      ctx.fill(
        Path(
          ellipseIn: CGRect(x: w * (0.74 - shift) - sun / 2, y: h * 0.15, width: sun, height: sun)),
        with: .color(Color(red: 1, green: 0.94, blue: 0.72)))
      for layer in 0..<4 {
        var p = Path()
        p.move(to: CGPoint(x: 0, y: h))
        for j in 0...90 {
          let x = CGFloat(j) / 90
          let a = (x + shift) * 7 + CGFloat(layer * 3 + index)
          let z =
            0.48 + CGFloat(layer) * 0.123 + sin(a) * 0.104 + sin(a * 2.35) * 0.038 + sin(a * 7.6)
            * 0.009
          p.addLine(to: CGPoint(x: x * w, y: h * z))
        }
        p.addLine(to: CGPoint(x: w, y: h))
        p.closeSubpath()
        ctx.fill(
          p,
          with: .color(
            [
              Color.pine.opacity(0.28), Color(red: 0.21, green: 0.49, blue: 0.45),
              Color(red: 0.08, green: 0.34, blue: 0.31), Color.pine,
            ][layer]))
      }
    }
  }
}
struct PhotoView: View {
  @Environment(Studio.self) var studio
  let shot: Shot
  var large = false
  var fit = false
  var loaded: ((Bool) -> Void)? = nil
  var faceCheck: ((FaceHint) -> Void)? = nil
  @State private var image: UIImage?
  @State private var failed = false
  var body: some View {
    ZStack {
      Color.pine.opacity(0.1)
      if let n = shot.demo {
        Landscape(key: n).onAppear { loaded?(true) }
      } else if let image {
        Image(uiImage: image).resizable().aspectRatio(contentMode: fit ? .fit : .fill)
      } else if failed {
        Label("Unavailable", systemImage: "icloud.slash").font(.caption)
      } else {
        ProgressView()
      }
    }.clipped().task(id: shot.id) {
      guard shot.demo == nil, let asset = studio.assets[shot.id] else { return }
      failed = false
      image = nil
      let edge = large ? 1800 : 420
      let result = await Task.detached(priority: large ? .userInitiated : .utility) {
        Library.image(asset, edge: edge)
      }.value
      guard !Task.isCancelled else { return }
      image = result
      failed = result == nil
      if let faceCheck, let result, !studio.profile.references.isEmpty {
        let refs = studio.profile.references
        let hint = await Task.detached { FaceTools.hint(result, references: refs) }.value
        guard !Task.isCancelled else { return }
        faceCheck(hint)
      }
      loaded?(result != nil)
    }
  }
}
struct ZoomView<Actions: View>: View {
  let shot: Shot
  @ViewBuilder let actions: () -> Actions
  @Environment(\.dismiss) var dismiss
  @State var scale: CGFloat = 1
  @State var shift: CGSize = .zero
  var body: some View {
    ZStack(alignment: .topTrailing) {
      Color.black.ignoresSafeArea()
      PhotoView(shot: shot, large: true, fit: true).id(shot.id).scaleEffect(scale).offset(shift)
        .clipped()
        .gesture(
          MagnifyGesture().onChanged { scale = min(5, max(1, $0.magnification)) }.onEnded { _ in
            if scale == 1 { shift = .zero }
          }
        )
        .simultaneousGesture(DragGesture().onChanged { if scale > 1 { shift = $0.translation } })
        .onTapGesture(count: 2) {
          shift = .zero
          scale = scale > 1 ? 1 : 2
        }
      Button("Done") { dismiss() }.buttonStyle(.borderedProminent).padding()
    }
    .onChange(of: shot.id) {
      scale = 1
      shift = .zero
    }
    .safeAreaInset(edge: .bottom, spacing: 0) {
      actions().padding(.horizontal).padding(.vertical, 8).frame(maxWidth: .infinity)
        .background(Color.paper)
    }
  }
}
