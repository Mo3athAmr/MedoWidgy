import SwiftUI
import UIKit

/// يصوّر الويدجت بنفس كود الويدجت الحقيقي، عشان الموديل والمستخدم يشوفون نفس النتيجة.
@MainActor
enum PreviewRenderer {
    static func size(_ key: SizeKey) -> CGSize {
        SharedStore.shared.recordedSize(key)
            ?? SizeKey.estimate(key, screenWidth: screenWidth)
    }

    private static var screenWidth: CGFloat {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let bounds = scene?.screen.bounds ?? CGRect(x: 0, y: 0, width: 393, height: 852)
        return min(bounds.width, bounds.height)
    }

    static func image(_ frame: RenderedWidget, key: SizeKey, dark: Bool, scale: CGFloat = 2) -> UIImage? {
        let view = WidgetPreview(frame: frame, key: key, size: size(key))
            .environment(\.colorScheme, dark ? .dark : .light)
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        renderer.isOpaque = false
        return renderer.uiImage
    }

    /// يقيس وين يقع الحبر فعلاً داخل بطاقة النشاط الحي، ويوصف الميلان إذا فيه.
    static func tilt(_ frame: RenderedWidget) -> String? {
        let size = size(.live)
        let content = WidgetContentView(tree: frame.tree, images: frame.images, widgetID: "", key: .live).frame(width: size.width, height: size.height)
        let renderer = ImageRenderer(content: content.environment(\.colorScheme, .dark))
        renderer.scale = 1
        renderer.isOpaque = false
        guard let image = renderer.cgImage else { return nil }
        let w = image.width, h = image.height
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        let drawn = pixels.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return nil }
        let rows = (0..<h).filter { y in (0..<w).contains { pixels[(y * w + $0) * 4 + 3] > 40 } }
        guard let top = rows.first, let last = rows.last else { return "the card is empty" }
        let bottom = h - 1 - last
        if min(top, bottom) < 5 { return "content touches the \(top < bottom ? "top" : "bottom") edge, keep 10 or more points free" }
        guard abs(top - bottom) > 14 else { return nil }
        return "UNBALANCED: \(top) empty points above and \(bottom) below. The content sits too \(top > bottom ? "low" : "high"). Anchor the first row to the top and the last to the bottom with ui.gap() between them, or center everything."
    }

    /// المساحة اللي يحتاجها المحتوى فعلاً. إذا أكبر من المتاح فالنظام بيضغطه أو يقصه.
    static func idealSize(_ frame: RenderedWidget, key: SizeKey) -> CGSize {
        let width = size(key).width
        let content = WidgetContentView(tree: frame.tree, images: frame.images, widgetID: "", key: key, measuring: true)
            .fixedSize(horizontal: false, vertical: true)
        return UIHostingController(rootView: content)
            .sizeThatFits(in: CGSize(width: width, height: 4000))
    }
}

struct WidgetPreview: View {
    let frame: RenderedWidget
    let key: SizeKey
    let size: CGSize
    var editing = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: key.isAccessory ? (key == .circular ? size.height / 2 : 12) : 24,
                                     style: .continuous)
        ZStack {
            if key.isAccessory {
                Color(white: 0.16)
            } else {
                WidgetBackdropView(tree: frame.tree, images: frame.images, editing: editing)
            }
            // على شاشة القفل ما فيه خلفية، فنصغر المحتوى شوي عشان ما يلصق بحافة المعاينة
            WidgetContentView(tree: frame.tree, images: frame.images, widgetID: "", key: key, editing: editing)
                .scaleEffect(key == .rectangular && !editing ? 0.9 : 1)
        }
        .frame(width: size.width, height: size.height)
        .clipShape(shape)
        .environment(\.colorScheme, .dark, when: key.isAccessory)
    }
}

private extension View {
    @ViewBuilder func environment(_ path: WritableKeyPath<EnvironmentValues, ColorScheme>,
                                  _ value: ColorScheme, when active: Bool) -> some View {
        if active { environment(path, value) } else { self }
    }
}
