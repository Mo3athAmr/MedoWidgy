import SwiftUI

/// التعديل بيدك. بسيط: مكان وحجم. كامل: ألوان وخطوط ونصوص وطبقات.
struct EditorView: View {
    @State private var model: EditorModel
    private let save: (WidgetEdits?) -> Void
    @AppStorage("editor.full") private var full = false
    @State private var panel = Panel.layers
    @State private var dark = false
    @State private var confirmClose = false
    @State private var showReset = false
    @Environment(\.dismiss) private var dismiss

    enum Panel: String, CaseIterable, Identifiable {
        case layers = "الطبقات", colors = "الألوان", font = "الخط"
        var id: String { rawValue }
    }

    init(_ def: WidgetDefinition, sample: Bool = false, optionValues: [String: JSONValue]? = nil, size: SizeKey? = nil, save: @escaping (WidgetEdits?) -> Void) {
        _model = State(initialValue: EditorModel(def, sample: sample, optionValues: optionValues, size: size))
        self.save = save
    }

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                VStack(spacing: 0) {
                    sizePicker
                    GeometryReader { area in
                        EditorCanvas(model: model, full: full, room: CGSize(width: area.size.width - 28, height: area.size.height - 20))
                            .environment(\.colorScheme, dark ? .dark : .light)
                            .shadow(color: .black.opacity(0.16), radius: 14, y: 6)
                            .frame(width: area.size.width, height: area.size.height)
                            .background { Color.clear.contentShape(.rect).onTapGesture { model.selection = nil } }
                    }
                    controls
                        .frame(height: panelHeight(geo.size.height))
                }
            }
            .background { Backdrop() }
            .navigationTitle(model.definition.name).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("إغلاق"), systemImage: "xmark") { if model.hasChanges { confirmClose = true } else { dismiss() } }
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button(L("تراجع"), systemImage: "arrow.uturn.backward") { model.undo() }.disabled(!model.canUndo)
                    Button(L("إعادة"), systemImage: "arrow.uturn.forward") { model.redo() }.disabled(!model.canRedo)
                    Button(L("حفظ"), systemImage: "checkmark") { save(model.edits.cleaned); dismiss() }.disabled(!model.hasChanges)
                }
            }
            .confirmationDialog(L("عندك تعديلات ما انحفظت"), isPresented: $confirmClose, titleVisibility: .visible) {
                Button(L("احفظ")) { save(model.edits.cleaned); dismiss() }
                Button(L("تجاهل التعديلات"), role: .destructive) { dismiss() }
            }
            .confirmationDialog(L("ترجع لأي شي؟"), isPresented: $showReset, titleVisibility: .visible) {
                if let id = model.selection { Button(L("هذا العنصر فقط")) { model.resetElement(id) } }
                Button(L("أماكن وأشكال هذا المقاس")) { model.resetSize() }
                Button(L("كل التعديلات بكل المقاسات"), role: .destructive) { model.resetAll() }
            }
        }
        .appLanguage()
        .interactiveDismissDisabled()
        .task {
            await model.load()
            #if DEBUG
            if let id = UserDefaults.standard.string(forKey: "demoSelect") { model.selection = id }
            #endif
        }
    }

    private func panelHeight(_ height: CGFloat) -> CGFloat { full ? min(max(height * 0.42, 260), 360) : 212 }

    private var sizePicker: some View {
        HStack(spacing: 10) {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(model.definition.sizes) { key in
                        Chip(title: key.title, selected: model.size == key) { model.size = key }
                    }
                }
                .padding(4)
            }
            .scrollIndicators(.hidden)
            Button(dark ? L("معاينة نهارية") : L("معاينة ليلية"), systemImage: dark ? "sun.max" : "moon") { dark.toggle() }
                .labelStyle(.iconOnly).buttonStyle(.glass).buttonBorderShape(.circle)
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
    }

    // MARK: لوحة التحكم

    private var controls: some View {
        VStack(spacing: 10) {
            HStack {
                Picker(L("نوع التعديل"), selection: $full) {
                    Text(L("بسيط")).tag(false)
                    Text(L("كامل")).tag(true)
                }
                .pickerStyle(.segmented)
                Button(L("إرجاع"), systemImage: "arrow.counterclockwise") { showReset = true }
                    .labelStyle(.iconOnly).buttonStyle(.glass).buttonBorderShape(.circle)
                    .disabled(model.edits.isEmpty)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let id = model.selection, let item = model.info(id) {
                        element(item)
                    } else if full {
                        widget
                    } else {
                        Label(L("اضغط أي عنصر، واسحبه بإصبعك. كبّره من الزاوية أو بإصبعين."), systemImage: "hand.draw")
                            .font(.subheadline).foregroundStyle(.secondary).padding(.top, 8)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 16)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .padding(.horizontal, 16).padding(.top, 14)
        .background {
            UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28).fill(.regularMaterial).ignoresSafeArea(edges: .bottom)
        }
    }

    @ViewBuilder private func element(_ item: ElementInfo) -> some View {
        let now = model.edits[model.size, item.id]
        HStack(spacing: 8) {
            Image(systemName: item.symbol).foregroundStyle(.tint)
            Text(item.title).font(.subheadline.weight(.semibold)).lineLimit(1)
            Spacer()
            if model.isPastMargin { Label(L("قريب من الحافة"), systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange) }
            Button(L("إلغاء التحديد"), systemImage: "xmark.circle.fill") { model.selection = nil }.labelStyle(.iconOnly).foregroundStyle(.secondary)
        }
        HStack(spacing: 14) {
            arrows
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    Button { model.center(vertical: false) } label: { Image(systemName: "align.horizontal.center").frame(maxWidth: .infinity) }.accessibilityLabel(L("وسّطه بالعرض"))
                    Button { model.center(vertical: true) } label: { Image(systemName: "align.vertical.center").frame(maxWidth: .infinity) }.accessibilityLabel(L("وسّطه بالطول"))
                }
                .buttonStyle(.bordered)
                HStack(spacing: 8) {
                    Image(systemName: "textformat.size.smaller").foregroundStyle(.secondary)
                    Slider(value: Binding(get: { now.scale ?? 1 }, set: { model.setScale($0) }), in: 0.35...3)
                        .accessibilityLabel(L("الحجم"))
                    Text("\(Int(((now.scale ?? 1) * 100).rounded()))%").font(.caption).monospacedDigit().frame(width: 42)
                }
            }
        }
        if full { details(item, now) }
    }

    private var arrows: some View {
        Grid(horizontalSpacing: 2, verticalSpacing: 2) {
            GridRow { Color.clear.frame(width: 30, height: 26); arrow("chevron.up", L("فوق"), 0, -1); Color.clear.frame(width: 30, height: 26) }
            GridRow { arrow("chevron.left", L("يسار"), -1, 0); Color.clear.frame(width: 30, height: 26); arrow("chevron.right", L("يمين"), 1, 0) }
            GridRow { Color.clear.frame(width: 30, height: 26); arrow("chevron.down", L("تحت"), 0, 1); Color.clear.frame(width: 30, height: 26) }
        }
        // الأسهم على الشاشة نفسها: اليسار يسار
        .environment(\.layoutDirection, .leftToRight)
    }

    private func arrow(_ icon: String, _ label: String, _ dx: Double, _ dy: Double) -> some View {
        Button { model.nudge(dx, dy) } label: {
            Image(systemName: icon).font(.footnote.weight(.bold)).frame(width: 30, height: 26).background(.quaternary, in: .rect(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(label)
    }

    @ViewBuilder private func details(_ item: ElementInfo, _ now: ElementEdit) -> some View {
        Divider()
        if let literal = item.editableText {
            LabeledContent(L("النص")) {
                TextField(literal, text: Binding(get: { now.text?.to ?? literal }, set: { new in
                    model.edit(item.id, "text") { $0.text = new == literal ? nil : TextSwap(from: literal, to: new) }
                }))
                .multilineTextAlignment(.trailing)
            }
        } else if item.isText {
            Text(L("هذا النص يجي من البيانات، فتغيّر مكانه وشكله فقط.")).font(.caption).foregroundStyle(.secondary)
        }
        if item.color != nil {
            ColorPicker(L("اللون"), selection: color(now.color ?? item.color ?? "#000000") { hex in
                model.edit(item.id, "color") { $0.color = hex }
            }, supportsOpacity: false)
        }
        LabeledContent(L("الشفافية")) {
            Slider(value: Binding(get: { now.opacity ?? 1 }, set: { value in
                model.edit(item.id, "opacity") { $0.opacity = value > 0.98 ? nil : (value * 100).rounded() / 100 }
            }), in: 0.1...1)
            .frame(maxWidth: 210)
        }
        HStack(spacing: 10) {
            Button { model.edit(item.id, "z") { $0.z = ($0.z ?? 0) + 1 } } label: { Label(L("للأمام"), systemImage: "square.2.layers.3d.top.filled").frame(maxWidth: .infinity) }
            Button { model.edit(item.id, "z") { $0.z = ($0.z ?? 0) - 1 } } label: { Label(L("للخلف"), systemImage: "square.2.layers.3d.bottom.filled").frame(maxWidth: .infinity) }
            Button {
                model.edit(item.id, "hide") { $0.hidden = true }
                model.selection = nil
            } label: { Label(L("إخفاء"), systemImage: "eye.slash").frame(maxWidth: .infinity) }
        }
        .font(.footnote).buttonStyle(.bordered)
        if item.isText {
            Text(L("خط هذا النص")).font(.subheadline.weight(.semibold))
            FontPicker(selected: now.font, original: L("مثل الويدجت")) { id in model.edit(item.id, "font") { $0.font = id } }
        }
    }

    // MARK: الويدجت كامل

    @ViewBuilder private var widget: some View {
        Picker(L("القسم"), selection: $panel) { ForEach(Panel.allCases) { Text(L(raw: $0.rawValue)).tag($0) } }.pickerStyle(.segmented)
        switch panel {
        case .layers: layers
        case .colors: colors
        case .font: FontPicker(selected: model.edits.font) { model.setFont($0) }
        }
    }

    private var layers: some View {
        VStack(spacing: 0) {
            ForEach(model.elements) { item in
                let hidden = model.edits[model.size, item.id].hidden == true
                HStack(spacing: 10) {
                    Button { model.selection = item.id } label: {
                        HStack(spacing: 10) {
                            Image(systemName: item.symbol).frame(width: 22).foregroundStyle(item.isGroup ? .secondary : Color.accentColor)
                            Text(item.title).lineLimit(1).foregroundStyle(hidden ? .secondary : .primary)
                            Spacer(minLength: 0)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .disabled(hidden)
                    Button(hidden ? L("أظهره") : L("أخفه"), systemImage: hidden ? "eye.slash" : "eye") {
                        model.edit(item.id, "hide") { $0.hidden = hidden ? nil : true }
                    }
                    .labelStyle(.iconOnly).buttonStyle(.borderless).foregroundStyle(.secondary)
                }
                .font(.subheadline)
                .padding(.leading, CGFloat(min(item.depth, 5)) * 14)
                .padding(.vertical, 9)
                Divider()
            }
        }
    }

    private var colors: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Button(L("أهدأ")) { model.tone(.calmer) }.frame(maxWidth: .infinity)
                Button(L("أغمق")) { model.tone(.deeper) }.frame(maxWidth: .infinity)
                Button(L("أفتح")) { model.tone(.lighter) }.frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered).font(.subheadline)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 62), spacing: 10)], spacing: 14) {
                ForEach(model.palette, id: \.original) { item in
                    VStack(spacing: 4) {
                        ColorPicker(item.original, selection: color(item.now) { model.setColor(item.original, $0) }, supportsOpacity: false)
                            .labelsHidden()
                        if item.now != item.original {
                            Button(L("إرجاع")) { model.setColor(item.original, nil) }.font(.caption2)
                        }
                    }
                }
            }
            Text(L("كل لون يتغير في كل مكان استخدمه التصميم، وبكل المقاسات.")).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func color(_ text: String, _ set: @escaping (String) -> Void) -> Binding<Color> {
        Binding(get: {
            let fallback: Color = text == TreeColors.ground ? (dark ? Color(white: 0.11) : .white) : .primary
            return NodeStyle.color(.string(TreeColors.base(text).name), dark ? .dark : .light) ?? fallback
        }, set: { new in
            set(new.hexText(dark ? .dark : .light))
        })
    }
}

extension Color {
    /// ‎#RRGGBB بعد حساب الوضع الليلي أو النهاري.
    func hexText(_ style: UIUserInterfaceStyle) -> String {
        let fixed = UIColor(self).resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        fixed.getRed(&r, green: &g, blue: &b, alpha: &a)
        func byte(_ v: CGFloat) -> Double { Double(min(max(v, 0), 1) * 255) }
        return ClubKits.hex(SIMD3<Double>(byte(r), byte(g), byte(b)))
    }
}

/// ما نفتح شاشة التعديل كنافذة سحب، لأن السحب للأسفل يتعارض مع تحريك العناصر.
struct EditorTarget: Identifiable {
    var definition: WidgetDefinition
    var size: SizeKey?
    var id: String { definition.id }
}
