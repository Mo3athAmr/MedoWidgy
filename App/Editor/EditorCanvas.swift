import SwiftUI

/// الويدجت نفسه ومعه طبقة التحكم: الحدود، خطوط المحاذاة، صندوق التحديد، والسحب.
struct EditorCanvas: View {
    @Bindable var model: EditorModel
    let full: Bool
    let room: CGSize

    private var zoom: CGFloat {
        let size = model.bounds
        let fit = min(room.width / size.width, room.height / size.height)
        return min(max(fit, 0.3), model.size.isAccessory ? 3 : 1.9)
    }

    var body: some View {
        let size = model.bounds
        ZStack {
            if let frame = model.current {
                WidgetPreview(frame: frame, key: model.size, size: size, editing: true)
                    .overlayPreferenceValue(ElementFrames.self) { anchors in
                        GeometryReader { proxy in
                            EditorOverlay(model: model, rects: anchors.mapValues { proxy[$0] }, full: full, zoom: zoom)
                        }
                    }
            } else if let problem = model.problem {
                Text(problem).font(.footnote).foregroundStyle(.secondary).padding()
            } else {
                ProgressView()
            }
        }
        .frame(width: size.width, height: size.height)
        .scaleEffect(zoom)
        .frame(width: size.width * zoom, height: size.height * zoom)
        // إحداثيات اللمس من اليسار دائماً. الويدجت نفسه يرجع لاتجاهه من الداخل
        .environment(\.layoutDirection, .leftToRight)
        .sensoryFeedback(.alignment, trigger: model.snaps)
    }
}

private struct EditorOverlay: View {
    @Bindable var model: EditorModel
    let rects: [String: CGRect]
    let full: Bool
    let zoom: CGFloat
    @State private var mode: Mode = .idle
    @State private var pinching = false

    private enum Mode { case idle, moving, sizing, ignored }
    private var line: CGFloat { 1 / zoom }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear.contentShape(.rect)
            if model.selection != nil { safeArea }
            ForEach(model.guides, id: \.self) { guide in guideLine(guide) }
            if let rect = model.selection.flatMap({ rects[$0] }) { selectionBox(rect) }
        }
        .frame(width: model.bounds.width, height: model.bounds.height, alignment: .topLeading)
        .gesture(drag)
        .simultaneousGesture(pinch)
        .simultaneousGesture(SpatialTapGesture().onEnded { tap in
            model.selection = model.pick(tap.location, full: full)
        })
        .onChange(of: rects, initial: true) { _, new in model.rects = new }
        .accessibilityLabel(L("مساحة التعديل"))
    }

    private var safeArea: some View {
        let warn = model.isPastMargin
        return RoundedRectangle(cornerRadius: model.size.isAccessory ? 8 : 14, style: .continuous)
            .strokeBorder(warn ? Color.orange : Color.accentColor.opacity(0.45), style: StrokeStyle(lineWidth: line, dash: [4 * line, 4 * line]))
            .frame(width: model.bounds.width - model.margin * 2, height: model.bounds.height - model.margin * 2)
            .offset(x: model.margin, y: model.margin)
            .allowsHitTesting(false)
    }

    private func guideLine(_ guide: EditGuide) -> some View {
        Path { path in
            if guide.vertical {
                path.move(to: CGPoint(x: guide.position, y: guide.from))
                path.addLine(to: CGPoint(x: guide.position, y: guide.to))
            } else {
                path.move(to: CGPoint(x: guide.from, y: guide.position))
                path.addLine(to: CGPoint(x: guide.to, y: guide.position))
            }
        }
        .stroke(Color.pink, lineWidth: 1.2 * line)
        .allowsHitTesting(false)
    }

    private func selectionBox(_ rect: CGRect) -> some View {
        let box = rect.insetBy(dx: -3 * line, dy: -3 * line)
        let dot = 14 * line
        return ZStack(alignment: .topLeading) {
            Rectangle().strokeBorder(Color.accentColor, lineWidth: 1.5 * line)
                .background(Color.white.opacity(0.001))
                .frame(width: max(box.width, 1), height: max(box.height, 1))
                .offset(x: box.minX, y: box.minY)
            ForEach(0..<4, id: \.self) { corner in
                Circle().fill(Color.white)
                    .overlay { Circle().strokeBorder(Color.accentColor, lineWidth: 2 * line) }
                    .frame(width: dot, height: dot)
                    .offset(x: (corner % 2 == 0 ? box.minX : box.maxX) - dot / 2, y: (corner < 2 ? box.minY : box.maxY) - dot / 2)
            }
        }
        .allowsHitTesting(false)
    }

    private func isCorner(_ point: CGPoint) -> Bool {
        guard let rect = model.selectedRect else { return false }
        let reach = 20 * line
        for x in [rect.minX, rect.maxX] {
            for y in [rect.minY, rect.maxY] where hypot(point.x - x, point.y - y) < reach { return true }
        }
        return false
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 3)
            .onChanged { value in
                if pinching { return }
                if mode == .idle { begin(value.startLocation) }
                switch mode {
                case .moving: model.move(value.translation)
                case .sizing:
                    guard let center = start else { return }
                    let from = hypot(value.startLocation.x - center.x, value.startLocation.y - center.y)
                    let to = hypot(value.location.x - center.x, value.location.y - center.y)
                    if from > 1 { model.resize(to / from) }
                default: break
                }
            }
            .onEnded { _ in
                if mode == .moving || mode == .sizing { model.endGesture() }
                mode = .idle
                start = nil
            }
    }

    @State private var start: CGPoint?

    private func begin(_ point: CGPoint) {
        if isCorner(point) {
            mode = .sizing
        } else {
            let inside = model.selectedRect?.insetBy(dx: -10, dy: -10).contains(point) ?? false
            if !inside { model.selection = model.pick(point, full: full) }
            mode = model.selection == nil ? .ignored : .moving
        }
        guard mode != .ignored else { return }
        model.beginMove()
        if let rect = model.selectedRect { start = CGPoint(x: rect.midX, y: rect.midY) }
    }

    private var pinch: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                guard model.selection != nil else { return }
                if !pinching {
                    if mode == .moving || mode == .sizing { model.endGesture() }
                    mode = .ignored
                    pinching = true
                    model.beginMove()
                }
                model.resize(value.magnification)
            }
            .onEnded { _ in
                if pinching { model.endGesture() }
                pinching = false
                mode = .idle
            }
    }
}
