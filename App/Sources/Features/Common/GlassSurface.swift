import SwiftUI

/// Only for controls that float above the content layer.
private struct GlassSurface<S: InsettableShape>: ViewModifier {
    var shape: S
    var interactive: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            if reduceTransparency {
                content
                    .background(Color(uiColor: .systemBackground), in: shape)
                    .overlay {
                        shape.strokeBorder(.primary.opacity(0.22), lineWidth: 0.5)
                            .allowsHitTesting(false)
                    }
            } else {
                content.glassEffect(.regular.interactive(interactive), in: shape)
            }
        } else {
            content
                .background {
                    if reduceTransparency {
                        shape.fill(Color(uiColor: .systemBackground))
                    } else {
                        shape.fill(.regularMaterial)
                    }
                }
                .overlay {
                    shape.strokeBorder(.primary.opacity(reduceTransparency ? 0.22 : 0.1), lineWidth: 0.5)
                        .allowsHitTesting(false)
                }
                .shadow(color: .black.opacity(0.14), radius: 8, y: 3)
        }
    }
}

struct FloatingControlGroup<Content: View>: View {
    var spacing: CGFloat = 8
    @ViewBuilder var content: () -> Content

    var body: some View {
        if #available(iOS 26, *) {
            GlassEffectContainer(spacing: spacing, content: content)
        } else {
            content()
        }
    }
}

private struct FloatingButtonModifier: ViewModifier {
    var prominent: Bool

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            if prominent {
                content.buttonStyle(.glassProminent)
            } else {
                content.buttonStyle(.glass)
            }
        } else if prominent {
            content.buttonStyle(.borderedProminent)
        } else {
            content.buttonStyle(MaterialButtonStyle())
        }
    }
}

private struct MaterialButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Capsule())
            .glassSurface(in: Capsule())
            .overlay {
                Capsule().fill(.primary.opacity(configuration.isPressed ? 0.12 : 0))
                    .allowsHitTesting(false)
            }
    }
}

extension View {
    func glassSurface<S: InsettableShape>(in shape: S, interactive: Bool = false) -> some View {
        modifier(GlassSurface(shape: shape, interactive: interactive))
    }

    func floatingButtonStyle(prominent: Bool = false) -> some View {
        modifier(FloatingButtonModifier(prominent: prominent))
    }

    @ViewBuilder
    func floatingScrollEdge(_ edges: Edge.Set) -> some View {
        if #available(iOS 26, *) {
            self.scrollEdgeEffectStyle(.soft, for: edges)
        } else {
            self
        }
    }

    @ViewBuilder
    func rootTabScrollEdge() -> some View {
        if #available(iOS 26, *) {
            self
                .scrollEdgeEffectStyle(.soft, for: .top)
                .scrollEdgeEffectHidden(true, for: .bottom)
        } else {
            self
        }
    }
}
