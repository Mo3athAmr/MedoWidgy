import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static let widgetPackage = UTType(exportedAs: "app.widgety.package", conformingTo: .json)
}

/// ويدجت وصلك من شخص ثاني: تشوفه وتعرف وين يتصل قبل ما تضيفه.
struct ImportSheet: View {
    let package: WidgetPackage
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let def = package.widget
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    if !def.summary.isEmpty { Text(def.summary).foregroundStyle(.secondary).multilineTextAlignment(.center) }
                    ForEach(def.sizes) { key in
                        DefinitionTile(definition: def, key: key, width: 338, sample: true)
                            .shadow(color: .black.opacity(0.14), radius: 14, y: 6)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Label(def.openHosts.isEmpty ? L("ما يتصل بالإنترنت") : L("يجيب بياناته من هذي المواقع فقط:"), systemImage: "network").font(.subheadline.weight(.semibold))
                        ForEach(def.openHosts, id: \.self) { Text($0).font(.footnote.monospaced()).foregroundStyle(.secondary) }
                        if let device = def.device, def.isPrivate {
                            Divider().padding(.vertical, 4)
                            Text(L("يقرأ من جوالك:")).font(.subheadline.weight(.semibold))
                            DeviceRows(sources: device)
                        }
                        if let services = def.services, !services.isEmpty {
                            Divider().padding(.vertical, 4)
                            Text(L("يقرأ من تطبيقاتك المربوطة:")).font(.subheadline.weight(.semibold))
                            ServiceRows(slugs: services)
                            Text(L("يقرأ فقط وما يعدل شي، وما يقدر يرسل بياناتك لأي موقع ثاني.")).font(.footnote).foregroundStyle(.secondary)
                        }
                        if !def.secrets.isEmpty { Text(L("يحتاج مفتاح خدمة منك بعد الإضافة. مفاتيح المرسل ما تنرسل مع الملف.")).font(.footnote).foregroundStyle(.secondary) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .glassEffect(.regular, in: .rect(cornerRadius: 24))
                }
                .padding(16)
            }
            .background { Backdrop() }
            .safeAreaInset(edge: .bottom) {
                Button {
                    SharedStore.shared.publish(def)
                    ChatStore.shared.widgetsChanged()
                    Router.shared.showTemplates = false
                    Router.shared.openWidget = def.id
                    Router.shared.tab = .library
                    dismiss()
                } label: { Label(L("أضفه لويدجتاتي"), systemImage: "plus").frame(maxWidth: .infinity) }
                    .buttonStyle(.glassProminent).controlSize(.large)
                    .padding(.horizontal, 16).padding(.bottom, 8)
            }
            .navigationTitle(def.name).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L("إغلاق"), systemImage: "xmark") { dismiss() } } }
        }
        .appLanguage()
    }
}
