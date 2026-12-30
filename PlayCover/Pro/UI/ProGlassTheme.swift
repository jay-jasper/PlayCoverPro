//
//  ProGlassTheme.swift
//  PlayCover
//

import AppKit
import SwiftUI

// MARK: - Ambient Luminous Glassmorphism Canvas
struct ProGlassCanvas<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                ZStack {
                    (colorScheme == .dark
                        ? Color(red: 0.06, green: 0.07, blue: 0.12)
                        : Color(red: 0.93, green: 0.95, blue: 0.99))

                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [
                                    Color(red: 0.22, green: 0.56, blue: 0.98).opacity(colorScheme == .dark ? 0.34 : 0.22),
                                    Color.clear
                                ],
                                center: .center,
                                startRadius: 10,
                                endRadius: 340
                            )
                        )
                        .frame(width: 620, height: 620)
                        .offset(x: -240, y: -210)
                        .blur(radius: 40)

                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [
                                    Color(red: 0.55, green: 0.32, blue: 0.96).opacity(colorScheme == .dark ? 0.30 : 0.18),
                                    Color.clear
                                ],
                                center: .center,
                                startRadius: 10,
                                endRadius: 320
                            )
                        )
                        .frame(width: 580, height: 580)
                        .offset(x: 260, y: -140)
                        .blur(radius: 48)

                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [
                                    Color(red: 0.12, green: 0.78, blue: 0.72).opacity(colorScheme == .dark ? 0.24 : 0.16),
                                    Color.clear
                                ],
                                center: .center,
                                startRadius: 10,
                                endRadius: 300
                            )
                        )
                        .frame(width: 520, height: 520)
                        .offset(x: 120, y: 240)
                        .blur(radius: 52)
                }
                .clipped()
                .ignoresSafeArea()
                .allowsHitTesting(false)
            )
    }
}

// MARK: - Frosted Glass Card Modifier
struct ProGlassCardModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    var cornerRadius: CGFloat = 16
    var padding: CGFloat = 14
    var interactive: Bool = false
    @State private var isHovered = false

    func body(content: Content) -> some View {
        let rimTop = colorScheme == .dark ? Color.white.opacity(isHovered ? 0.42 : 0.26) : Color.white.opacity(0.85)
        let rimBottom = colorScheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.06)
        let tintOverlay = colorScheme == .dark
            ? Color.white.opacity(isHovered ? 0.07 : 0.03)
            : Color.white.opacity(isHovered ? 0.50 : 0.34)

        content
            .padding(padding)
            .background(
                ZStack {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(.ultraThinMaterial)
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(tintOverlay)
                }
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [rimTop, Color.white.opacity(0.10), rimBottom],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: isHovered ? 1.25 : 1.0
                    )
            )
            .shadow(
                color: Color.black.opacity(colorScheme == .dark ? (isHovered ? 0.36 : 0.24) : (isHovered ? 0.12 : 0.07)),
                radius: isHovered ? 18 : 12,
                x: 0,
                y: isHovered ? 8 : 5
            )
            .scaleEffect(interactive && isHovered ? 1.012 : 1.0)
            .animation(.spring(response: 0.26, dampingFraction: 0.82), value: isHovered)
            .onHover { hovering in
                if interactive {
                    isHovered = hovering
                }
            }
    }
}

extension View {
    func proGlassCard(cornerRadius: CGFloat = 16, padding: CGFloat = 14, interactive: Bool = false) -> some View {
        modifier(ProGlassCardModifier(cornerRadius: cornerRadius, padding: padding, interactive: interactive))
    }
}

// MARK: - Glass Gradient Primary Button
struct ProGlassPrimaryButtonStyle: ButtonStyle {
    var compact: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(compact ? .caption.weight(.semibold) : .subheadline.weight(.semibold))
            .foregroundColor(.white)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, compact ? 13 : 18)
            .frame(height: compact ? 30 : 36)
            .background(
                ZStack {
                    Capsule(style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color(red: 0.16, green: 0.56, blue: 0.99),
                                    Color(red: 0.44, green: 0.36, blue: 0.98)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    Capsule(style: .continuous)
                        .strokeBorder(Color.white.opacity(0.35), lineWidth: 0.8)
                }
            )
            .shadow(color: Color(red: 0.24, green: 0.48, blue: 0.98).opacity(0.38), radius: 8, x: 0, y: 4)
            .scaleEffect(configuration.isPressed ? 0.96 : 1.0)
            .opacity(configuration.isPressed ? 0.88 : 1.0)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

// MARK: - Glass Secondary Frosted Button
struct ProGlassSecondaryButtonStyle: ButtonStyle {
    @Environment(\.colorScheme) private var colorScheme
    var compact: Bool = false
    var destructive: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(compact ? .caption.weight(.medium) : .subheadline.weight(.medium))
            .foregroundColor(destructive ? .red : .primary)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, compact ? 11 : 15)
            .frame(height: compact ? 30 : 36)
            .background(
                Capsule(style: .continuous)
                    .fill(.thinMaterial)
                    .overlay(
                        Capsule(style: .continuous)
                            .fill(destructive ? Color.red.opacity(0.10) : Color.white.opacity(colorScheme == .dark ? 0.06 : 0.35))
                    )
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(
                        destructive ? Color.red.opacity(0.35) : Color.white.opacity(colorScheme == .dark ? 0.22 : 0.65),
                        lineWidth: 0.9
                    )
            )
            .scaleEffect(configuration.isPressed ? 0.96 : 1.0)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

// MARK: - Glass Tag Pill
struct ProGlassPill: View {
    let text: String
    var color: Color = .accentColor
    var icon: String? = nil

    var body: some View {
        HStack(spacing: 4) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .semibold))
            }
            Text(text)
                .font(.caption2.weight(.semibold))
                .lineLimit(1)
        }
        .fixedSize(horizontal: true, vertical: false)
        .foregroundColor(color)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(
            Capsule(style: .continuous)
                .fill(color.opacity(0.15))
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(color.opacity(0.32), lineWidth: 0.7)
                )
        )
    }
}

// MARK: - Luminous Glass Progress Bar
struct ProGlassProgressBar: View {
    let progress: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(Color.primary.opacity(0.08))
                Capsule(style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0.14, green: 0.76, blue: 0.96),
                                Color(red: 0.36, green: 0.44, blue: 0.98),
                                Color(red: 0.64, green: 0.34, blue: 0.98)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: max(6, geo.size.width * CGFloat(min(1, max(0, progress)))))
                    .shadow(color: Color(red: 0.25, green: 0.58, blue: 0.98).opacity(0.45), radius: 5, x: 0, y: 0)
            }
        }
        .frame(height: 8)
    }
}

// MARK: - Glass Section Header
struct ProGlassHeader: View {
    let icon: String
    let title: String
    let subtitle: String
    var gradient: [Color] = [
        Color(red: 0.18, green: 0.58, blue: 0.99),
        Color(red: 0.52, green: 0.34, blue: 0.98)
    ]

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(LinearGradient(colors: gradient, startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 40, height: 40)
                    .shadow(color: gradient[0].opacity(0.35), radius: 8, x: 0, y: 4)
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(.white)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.title3.weight(.bold))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                Text(subtitle)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .layoutPriority(1)
        }
    }
}

// MARK: - Cached Local App Icon Loader (avoids repeated synchronous NSWorkspace disk lookups)
final class ProIconCache {
    static let shared = ProIconCache()
    private let cache = NSCache<NSString, NSImage>()

    private init() {
        cache.countLimit = 128
    }

    func icon(forPath path: String) -> NSImage {
        let key = path as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }
        let img = NSWorkspace.shared.icon(forFile: path)
        cache.setObject(img, forKey: key)
        return img
    }
}
