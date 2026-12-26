import SwiftUI

/// Палитра акцентных цветов в стиле Apple CarPlay
enum CarPlayAccent: String, CaseIterable, Identifiable {
    case blue = "blue"
    case orange = "orange"
    case green = "green"
    case purple = "purple"
    case red = "red"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .blue: return "Синий"
        case .orange: return "Оранжевый"
        case .green: return "Изумрудный"
        case .purple: return "Фиолетовый"
        case .red: return "Красный"
        }
    }

    var color: Color {
        switch self {
        case .blue: return Color(red: 0.0, green: 0.48, blue: 1.0)
        case .orange: return Color(red: 1.0, green: 0.34, blue: 0.08)
        case .green: return Color(red: 0.18, green: 0.78, blue: 0.45)
        case .purple: return Color(red: 0.56, green: 0.36, blue: 0.98)
        case .red: return Color(red: 0.96, green: 0.25, blue: 0.36)
        }
    }
}

/// Дизайн-система VAZ DRIVE v6 (Pure Liquid Glass Dock).
struct FlatCardStyle: ViewModifier {
    var cornerRadius: CGFloat = 20
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let fill = scheme == .dark ? Color(red: 0.094, green: 0.094, blue: 0.106).opacity(0.7) : Color.white.opacity(0.75)
        let stroke = scheme == .dark ? Color.white.opacity(0.11) : Color.black.opacity(0.07)
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(fill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(stroke, lineWidth: 1)
            )
    }
}

struct LiquidGlassDockSurface: ViewModifier {
    var cornerRadius: CGFloat = 28
    var accent: Color = Color(red: 0.0, green: 0.48, blue: 1.0)
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .glassEffect(
                    .regular.interactive(),
                    in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                )
        } else {
            content
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .stroke(Color.white.opacity(scheme == .dark ? 0.16 : 0.75), lineWidth: 1)
                )
                .shadow(color: Color.black.opacity(scheme == .dark ? 0.35 : 0.10), radius: 14, x: 0, y: 6)
        }
    }
}

struct LiquidGlassActiveTabCapsule: ViewModifier {
    var isActive: Bool
    var namespace: Namespace.ID
    var accent: Color = Color(red: 0.0, green: 0.48, blue: 1.0)
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .background {
                    if isActive {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(.clear)
                            .glassEffect(
                                .regular.interactive(),
                                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                            )
                            .glassEffectID("activeDockCapsule", in: namespace)
                    }
                }
        } else {
            content
                .background {
                    if isActive {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(accent.opacity(scheme == .dark ? 0.90 : 0.95))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(Color.white.opacity(0.65), lineWidth: 1.5)
                            )
                            .shadow(color: accent.opacity(0.42), radius: 8, y: 2)
                            .matchedGeometryEffect(id: "activeDockCapsule", in: namespace)
                    }
                }
        }
    }
}

extension View {
    func flatCard(cornerRadius: CGFloat = 20) -> some View {
        modifier(FlatCardStyle(cornerRadius: cornerRadius))
    }

    func liquidGlassDock(cornerRadius: CGFloat = 28, accent: Color = Color(red: 0.0, green: 0.48, blue: 1.0)) -> some View {
        modifier(LiquidGlassDockSurface(cornerRadius: cornerRadius, accent: accent))
    }

    func liquidGlassActiveTab(isActive: Bool, in namespace: Namespace.ID, accent: Color = Color(red: 0.0, green: 0.48, blue: 1.0)) -> some View {
        modifier(LiquidGlassActiveTabCapsule(isActive: isActive, namespace: namespace, accent: accent))
    }
}
