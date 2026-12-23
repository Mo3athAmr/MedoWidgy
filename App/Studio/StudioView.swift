import SwiftUI

struct Brief: Codable, Equatable {
    struct Question: Codable, Equatable { var q: String; var options: [String] }
    var title: String
    var prompt: String
    var questions: [Question]?
    var note: String?
}

@Observable @MainActor
final class StudioModel {
    var idea = ""
    var sizes: Set<SizeKey> = Set(SizeKey.standard)
    var brief: Brief?
    var answers: [String: String] = [:]
    private(set) var isRunning = false
    private(set) var error: String?
    private var task: Task<Void, Never>?

    func improve() {
        task?.cancel()
        isRunning = true
        error = nil
        var request = L("الفكرة: \(idea)\nالمقاسات المطلوبة: \(SizeKey.allCases.filter(sizes.contains).map(\.rawValue).joined(separator: ", "))")
        if let brief, !answers.isEmpty {
            request += L("\n\nالبرومبت الحالي (المستخدم ممكن عدّله بيده، حافظ على تعديلاته):\n\(brief.prompt)\n\nإجابات الأسئلة:\n")
            request += answers.map { "- \($0.key): \($0.value)" }.joined(separator: "\n")
        }
        let client = AppSettings.shared.client
        task = Task {
            defer { isRunning = false }
            do {
                let reply = try await client.complete(system: Prompts.improverWithPreferences,
                                                      messages: [.user([["type": "text", "text": .string(request)]])],
                                                      tools: []) { _ in }
                let text = LLMMessage(role: "assistant", content: reply.blocks).text
                guard !Task.isCancelled else { return }
                if let a = text.firstIndex(of: "{"), let b = text.lastIndex(of: "}"), a < b,
                   let parsed = try? JSONDecoder().decode(Brief.self, from: Data(text[a...b].utf8)) {
                    brief = parsed
                } else {
                    brief = Brief(title: L("برومبت محسّن"), prompt: text)
                }
                answers = [:]
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
        }
    }

    func reset() {
        task?.cancel()
        idea = ""
        brief = nil
        answers = [:]
        error = nil
    }
}

struct StudioView: View {
    @State private var model = StudioModel()
    @State private var settings = AppSettings.shared
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text(L("اكتب الفكرة بكلمتين، وأحولها لطلب مفصل يفهمه وكيل التصميم."))
                        .foregroundStyle(.secondary)

                    TextField(L("مثال: ويدجت مباريات ريال مدريد يتحدث كل ساعة"), text: $model.idea, axis: .vertical)
                        .lineLimit(3...8).focused($focused)
                        .padding(16)
                        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 24))

                    VStack(alignment: .leading, spacing: 10) {
                        Text(L("المقاسات")).font(.subheadline.weight(.semibold))
                        Flow(spacing: 8) {
                            ForEach(SizeKey.allCases) { key in
                                Chip(title: key.title, selected: model.sizes.contains(key)) {
                                    if model.sizes.contains(key), model.sizes.count > 1 { model.sizes.remove(key) } else { model.sizes.insert(key) }
                                }
                            }
                        }
                    }

                    Button {
                        focused = false
                        model.brief = nil
                        model.answers = [:]
                        model.improve()
                    } label: {
                        HStack {
                            if model.isRunning { ProgressView() } else { Image(systemName: "wand.and.sparkles") }
                            Text(model.isRunning ? L("يحلل الفكرة") : L("حسّن الطلب"))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent).controlSize(.large)
                    .disabled(model.isRunning || !settings.isReady || model.idea.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    if !settings.isReady {
                        Button(L("اربط حسابك أو مفتاحك من الإعدادات")) { Router.shared.tab = .settings }.font(.footnote)
                    }
                    if let error = model.error { Text(error).font(.footnote).foregroundStyle(.red) }
                    if model.brief != nil { result }
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .background { Backdrop() }
            .navigationTitle(L("المحسّن"))
            .toolbar {
                if model.brief != nil || !model.idea.isEmpty { Button(L("ابدأ من جديد"), systemImage: "arrow.counterclockwise") { model.reset() } }
            }
        }
    }

    @ViewBuilder private var result: some View {
        let brief = model.brief ?? Brief(title: "", prompt: "")
        VStack(alignment: .leading, spacing: 16) {
            Text(brief.title).font(.title3.bold())
            TextField(L("البرومبت"), text: Binding(get: { model.brief?.prompt ?? "" }, set: { model.brief?.prompt = $0 }), axis: .vertical)
                .lineSpacing(4)
            if let note = brief.note, !note.isEmpty {
                Label(note, systemImage: "info.circle").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: .rect(cornerRadius: 26))

        if let questions = brief.questions, !questions.isEmpty {
            VStack(alignment: .leading, spacing: 16) {
                ForEach(questions, id: \.q) { question in
                    VStack(alignment: .leading, spacing: 9) {
                        Text(question.q).font(.subheadline.weight(.semibold))
                        Flow(spacing: 8) {
                            ForEach(question.options, id: \.self) { option in
                                Chip(title: option, selected: model.answers[question.q] == option) {
                                    model.answers[question.q] = model.answers[question.q] == option ? nil : option
                                }
                            }
                        }
                    }
                }
                if !model.answers.isEmpty {
                    Button(L("حدّث البرومبت بإجاباتي")) { model.improve() }.buttonStyle(.glass).disabled(model.isRunning)
                }
            }
        }

        HStack(spacing: 10) {
            Button {
                ChatStore.shared.newConversation()
                Router.shared.tab = .chat
                ChatStore.shared.send(brief.prompt)
            } label: { Label(L("أرسله للوكيل"), systemImage: "arrow.up").frame(maxWidth: .infinity) }
                .buttonStyle(.glassProminent)
                .disabled(model.isRunning || ChatStore.shared.runningID != nil)
            Button(L("نسخ"), systemImage: "doc.on.doc") { UIPasteboard.general.string = brief.prompt }
                .labelStyle(.iconOnly).buttonStyle(.glass)
        }
        .controlSize(.large)
    }
}

struct Chip: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).font(.subheadline.weight(selected ? .semibold : .regular))
                .padding(.horizontal, 14).padding(.vertical, 9).contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(selected ? .regular.tint(.accentColor.opacity(0.35)).interactive() : .regular.interactive(), in: .capsule)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// صف يلتف لسطر جديد.
struct Flow: Layout {
    var spacing: CGFloat = 8

    private func rows(_ width: CGFloat, _ subviews: Subviews) -> (frames: [CGRect], size: CGSize) {
        var frames: [CGRect] = []
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if x > 0, x + size.width > width { x = 0; y += line + spacing; line = 0 }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + spacing
            line = max(line, size.height)
            widest = max(widest, x - spacing)
        }
        return (frames, CGSize(width: widest, height: y + line))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        rows(proposal.width ?? 320, subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, frame) in zip(subviews, rows(bounds.width, subviews).frames) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                       proposal: ProposedViewSize(frame.size))
        }
    }
}
