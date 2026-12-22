import SwiftUI

/// Дизайн-система VAZ DRIVE v6 (Pure Liquid Glass Dock):
/// - Все карточки, кнопки и плитки — чистый плоский стиль Apple с тонкими границами.
/// - Нижний док (`LiquidGlassDock`) — настоящий прозрачный Liquid Glass на iOS 26+
///   без непрозрачных подложек, чтобы сквозь стекло работало оптическое преломление.
struct FlatCardStyle: ViewModifier {
    var cornerRadius: CGFloat = 20
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let fill = scheme == .dark ? Color(red: 0.11, green: 0.12, blue: 0.15) : Color.white
        let stroke = scheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.07)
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
    var cornerRadius: CGFloat = 30
    var accent: Color = Color(red: 0.0, green: 0.48, blue: 1.0)

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .glassEffect(
                    .regular.interactive(),
                    in: Capsule()
                )
        } else {
            content
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(
                    Capsule()
                        .stroke(Color.primary.opacity(0.10), lineWidth: 0.8)
                )
                .shadow(color: Color.black.opacity(0.10), radius: 14, x: 0, y: 6)
        }
    }
}

struct LiquidGlassActiveTabCapsule: ViewModifier {
    @Namespace private var fallbackNamespace
    var isActive: Bool
    var namespace: Namespace.ID
    var accent: Color = Color(red: 0.0, green: 0.48, blue: 1.0)
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .background {
                    if isActive {
                        Capsule()
                            .fill(.clear)
                            .glassEffect(
                                .regular.interactive(),
                                in: Capsule()
                            )
                            .glassEffectID("activeDockCapsule", in: namespace)
                    }
                }
        } else {
            content
                .background {
                    if isActive {
                        Capsule()
                            .fill(scheme == .dark ? Color.white.opacity(0.16) : Color.white.opacity(0.80))
                            .overlay(
                                Capsule()
                                    .stroke(Color.white.opacity(scheme == .dark ? 0.24 : 0.95), lineWidth: 1)
                            )
                            .shadow(color: accent.opacity(0.18), radius: 8, y: 2)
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

    func liquidGlassDock(cornerRadius: CGFloat = 30, accent: Color = Color(red: 0.0, green: 0.48, blue: 1.0)) -> some View {
        modifier(LiquidGlassDockSurface(cornerRadius: cornerRadius, accent: accent))
    }

    func liquidGlassActiveTab(isActive: Bool, in namespace: Namespace.ID, accent: Color = Color(red: 0.0, green: 0.48, blue: 1.0)) -> some View {
        modifier(LiquidGlassActiveTabCapsule(isActive: isActive, namespace: namespace, accent: accent))
    }
}
