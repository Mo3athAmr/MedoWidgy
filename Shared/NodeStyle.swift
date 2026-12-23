import SwiftUI

struct NodeContext {
    var images: ImageMap = [:]
    var widgetID = ""
    /// false وقت المعاينة والتصوير، true داخل الويدجت الحقيقي
    var interactive = false
    /// شاشة التعديل: كل عنصر يبلّغ عن مكانه
    var editing = false
    /// الأزرار تمر على التطبيق عشان يحدّث النشاط الحي
    var live = false
}

extension EnvironmentValues {
    @Entry var nodeContext = NodeContext()
}

enum NodeStyle {
    static let colorNames = ["primary", "secondary", "tertiary", "accent", "white", "black", "clear", "red",
                             "orange", "yellow", "green", "mint", "teal", "cyan", "blue", "indigo", "purple",
                             "pink", "brown", "gray"]

    static func color(_ value: JSONValue?, _ scheme: ColorScheme) -> Color? {
        guard let value else { return nil }
        if let o = value.objectValue {
            guard o["light"] != nil || o["dark"] != nil else { return nil }
            let first = scheme == .dark ? o["dark"] : o["light"]
            return color(first ?? o["light"] ?? o["dark"], scheme)
        }
        guard let text = value.stringValue else { return nil }
        let parts = text.split(separator: "/", maxSplits: 1).map(String.init)
        guard let name = parts.first, let base = named(name) ?? hex(name) else { return nil }
        if parts.count == 2, let alpha = Double(parts[1]) { return base.opacity(min(max(alpha, 0), 1)) }
        return base
    }

    private static func named(_ name: String) -> Color? {
        switch name.lowercased() {
        case "primary": return .primary
        case "secondary": return .secondary
        case "tertiary": return Color.primary.opacity(0.35)
        case "accent": return .accentColor
        case "white": return .white
        case "black": return .black
        case "clear", "transparent": return .clear
        case "red": return .red
        case "orange": return .orange
        case "yellow": return .yellow
        case "green": return .green
        case "mint": return .mint
        case "teal": return .teal
        case "cyan": return .cyan
        case "blue": return .blue
        case "indigo": return .indigo
        case "purple": return .purple
        case "pink": return .pink
        case "brown": return .brown
        case "gray", "grey": return .gray
        default: return nil
        }
    }

    private static func hex(_ text: String) -> Color? {
        guard text.hasPrefix("#") else { return nil }
        var h = String(text.dropFirst())
        if h.count == 3 { h = h.map { "\($0)\($0)" }.joined() }
        guard h.count == 6 || h.count == 8, let v = UInt64(h, radix: 16) else { return nil }
        let rgba = h.count == 6 ? (v << 8) | 0xFF : v
        func channel(_ shift: UInt64) -> Double { Double((rgba >> shift) & 0xFF) / 255 }
        return Color(.sRGB, red: channel(24), green: channel(16), blue: channel(8), opacity: channel(0))
    }

    static func point(_ value: JSONValue?, _ fallback: UnitPoint) -> UnitPoint {
        if let a = value?.arrayValue, a.count == 2, let x = a[0].doubleValue, let y = a[1].doubleValue {
            return UnitPoint(x: x, y: y)
        }
        switch value?.stringValue {
        case "top": return .top
        case "bottom": return .bottom
        case "leading": return .leading
        case "trailing": return .trailing
        case "center": return .center
        case "topLeading": return .topLeading
        case "topTrailing": return .topTrailing
        case "bottomLeading": return .bottomLeading
        case "bottomTrailing": return .bottomTrailing
        default: return fallback
        }
    }

    /// لون أو تدرج: {gradient:"linear"|"radial", colors:[…], stops:[…], from, to}
    static func fill(_ value: JSONValue?, _ scheme: ColorScheme) -> AnyShapeStyle? {
        guard let value else { return nil }
        guard let raw = value["colors"]?.arrayValue else { return color(value, scheme).map { AnyShapeStyle($0) } }
        let colors = raw.compactMap { color($0, scheme) }
        guard colors.count > 1 else { return colors.first.map { AnyShapeStyle($0) } }
        let gradient: Gradient
        if let stops = value["stops"]?.arrayValue?.compactMap(\.doubleValue), stops.count == colors.count {
            gradient = Gradient(stops: zip(colors, stops).map { Gradient.Stop(color: $0, location: $1) })
        } else {
            gradient = Gradient(colors: colors)
        }
        if value["gradient"]?.stringValue == "radial" {
            return AnyShapeStyle(RadialGradient(gradient: gradient, center: point(value["from"], .center),
                                                startRadius: 0, endRadius: value["radius"]?.doubleValue ?? 220))
        }
        return AnyShapeStyle(LinearGradient(gradient: gradient, startPoint: point(value["from"], .top),
                                            endPoint: point(value["to"], .bottom)))
    }

    /// خط باسمه (font) أو خط النظام مع عرضه (fontWidth).
    static func font(_ node: JSONValue, _ base: JSONValue) -> Font {
        let size = node["size"]?.doubleValue ?? base["size"]?.doubleValue ?? 15
        if let name = (node["font"] ?? base["font"])?.stringValue {
            if name.hasPrefix(FontCatalog.prefix) {
                if let font = FontCatalog.font(name, size: size, weight: (node["weight"] ?? base["weight"])?.stringValue) { return font }
            } else if UIFont(name: name, size: 12) != nil {
                return .custom(name, fixedSize: size)
            }
        }
        let system = Font.system(size: size, weight: weight(node["weight"] ?? base["weight"]), design: design(node["design"] ?? base["design"]))
        switch (node["fontWidth"] ?? base["fontWidth"])?.stringValue {
        case "compressed": return system.width(.compressed)
        case "condensed": return system.width(.condensed)
        case "expanded": return system.width(.expanded)
        default: return system
        }
    }

    static func alignment(_ value: JSONValue?, _ fallback: Alignment = .center) -> Alignment {
        switch value?.stringValue {
        case "top": return .top
        case "bottom": return .bottom
        case "leading": return .leading
        case "trailing": return .trailing
        case "center": return .center
        case "topLeading": return .topLeading
        case "topTrailing": return .topTrailing
        case "bottomLeading": return .bottomLeading
        case "bottomTrailing": return .bottomTrailing
        default: return fallback
        }
    }

    static func horizontal(_ value: JSONValue?) -> HorizontalAlignment {
        switch value?.stringValue {
        case "center": return .center
        case "trailing": return .trailing
        default: return .leading
        }
    }

    static func vertical(_ value: JSONValue?) -> VerticalAlignment {
        switch value?.stringValue {
        case "top": return .top
        case "bottom": return .bottom
        case "firstTextBaseline", "baseline": return .firstTextBaseline
        case "lastTextBaseline": return .lastTextBaseline
        default: return .center
        }
    }

    static func weight(_ value: JSONValue?) -> Font.Weight {
        switch value?.stringValue {
        case "ultraLight": return .ultraLight
        case "thin": return .thin
        case "light": return .light
        case "medium": return .medium
        case "semibold": return .semibold
        case "bold": return .bold
        case "heavy": return .heavy
        case "black": return .black
        default: return .regular
        }
    }

    static func design(_ value: JSONValue?) -> Font.Design {
        switch value?.stringValue {
        case "rounded": return .rounded
        case "serif": return .serif
        case "monospaced", "mono": return .monospaced
        default: return .default
        }
    }

    /// رقم واحد، أو {top,bottom,leading,trailing,h,v}
    static func insets(_ value: JSONValue?, _ fallback: Double = 0) -> EdgeInsets {
        guard let value else {
            return EdgeInsets(top: fallback, leading: fallback, bottom: fallback, trailing: fallback)
        }
        if let n = value.doubleValue { return EdgeInsets(top: n, leading: n, bottom: n, trailing: n) }
        let h = value["h"]?.doubleValue ?? 0, v = value["v"]?.doubleValue ?? 0
        return EdgeInsets(top: value["top"]?.doubleValue ?? v, leading: value["leading"]?.doubleValue ?? h,
                          bottom: value["bottom"]?.doubleValue ?? v, trailing: value["trailing"]?.doubleValue ?? h)
    }
}
