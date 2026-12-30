//
//  ProGlassTheme.swift
//  PlayCover
//

import AppKit
import SwiftUI

// MARK: - Tokens
enum ProTheme {
    static let accent = Color(red: 0.22, green: 0.47, blue: 0.97)
    /// Horizontal margin shared by page headers and scrolling content.
    static let margin: CGFloat = 20
    static let controlHeight: CGFloat = 30
}

extension EnvironmentValues {
    /// Room the page title leaves for the window buttons while the sidebar is hidden.
    @Entry var proHeaderInset: CGFloat = 0
}

// MARK: - Canvas
/// Opaque, softly coloured backdrop that gives the glass surfaces something to refract.
struct ProGlassCanvas<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(backdrop.ignoresSafeArea().allowsHitTesting(false))
            .tint(ProTheme.accent)
    }

    private var backdrop: some View {
        let isDark = colorScheme == .dark
        return ZStack {
            isDark ? Color(red: 0.07, green: 0.08, blue: 0.12) : Color(red: 0.93, green: 0.95, blue: 0.98)
            glow(Color(red: 0.24, green: 0.52, blue: 1.0), opacity: isDark ? 0.34 : 0.30, at: .topLeading)
            glow(Color(red: 0.56, green: 0.42, blue: 0.98), opacity: isDark ? 0.22 : 0.18, at: .bottomLeading)
            glow(Color(red: 0.30, green: 0.74, blue: 0.92), opacity: isDark ? 0.16 : 0.18, at: .bottomTrailing)
        }
    }

    private func glow(_ color: Color, opacity: Double, at center: UnitPoint) -> some View {
        RadialGradient(colors: [color.opacity(opacity), color.opacity(0)], center: center, startRadius: 0, endRadius: 620)
    }
}

// MARK: - Surfaces
/// Light translucent card. Uses no material, so long grids stay cheap to scroll.
struct ProGlassCardModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    var cornerRadius: CGFloat = 14
    var padding: CGFloat = 14
    var interactive: Bool = false
    @State private var isHovered = false

    func body(content: Content) -> some View {
        let isDark = colorScheme == .dark
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .padding(padding)
            .background(shape.fill(Color.white.opacity(isDark ? (isHovered ? 0.11 : 0.06) : (isHovered ? 0.82 : 0.56))))
            .overlay(
                // A gradient stroke is rasterised on the CPU for every card that scrolls in
                shape.strokeBorder(Color.white.opacity(isDark ? 0.13 : 0.85), lineWidth: 1)
            )
            .contentShape(shape)
            .animation(.easeOut(duration: 0.12), value: isHovered)
            .onHover { if interactive { isHovered = $0 } }
    }
}

/// Real frosted material for surfaces floating above other content: dialogs, toasts and the palette.
struct ProGlassPanelModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    var cornerRadius: CGFloat = 18
    var padding: CGFloat = 16

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .padding(padding)
            .background(shape.fill(.regularMaterial))
            .overlay(shape.strokeBorder(Color.white.opacity(colorScheme == .dark ? 0.16 : 0.7), lineWidth: 1))
            .shadow(color: .black.opacity(colorScheme == .dark ? 0.45 : 0.18), radius: 22, y: 10)
    }
}

/// Recessed fill shared by text fields, menus and segmented controls.
private struct ProGlassFieldModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    var isFocused = false

    func body(content: Content) -> some View {
        let isDark = colorScheme == .dark
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        content
            .frame(height: ProTheme.controlHeight)
            .background(shape.fill(Color.white.opacity(isDark ? 0.08 : 0.62)))
            .overlay(shape.strokeBorder(
                isFocused ? ProTheme.accent.opacity(0.7) : (isDark ? Color.white.opacity(0.12) : Color.black.opacity(0.08)),
                lineWidth: isFocused ? 1.5 : 1
            ))
    }
}

extension View {
    func proGlassCard(cornerRadius: CGFloat = 14, padding: CGFloat = 14, interactive: Bool = false) -> some View {
        modifier(ProGlassCardModifier(cornerRadius: cornerRadius, padding: padding, interactive: interactive))
    }

    func proGlassPanel(cornerRadius: CGFloat = 18, padding: CGFloat = 16) -> some View {
        modifier(ProGlassPanelModifier(cornerRadius: cornerRadius, padding: padding))
    }

    func proGlassField(isFocused: Bool = false) -> some View {
        modifier(ProGlassFieldModifier(isFocused: isFocused))
    }
}

// MARK: - Page scaffold
/// Title row, optional filter row, then the content with all remaining height.
struct ProPage<Actions: View, Filters: View, Content: View>: View {
    @Environment(\.proHeaderInset) private var headerInset
    let title: String
    let subtitle: String
    @ViewBuilder let actions: Actions
    @ViewBuilder let filters: Filters
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 20, weight: .bold)).lineLimit(1)
                    Text(subtitle).font(.caption).foregroundColor(.secondary).lineLimit(1)
                }
                .padding(.leading, headerInset)
                Spacer(minLength: 12)
                actions
            }
            .frame(height: 38)
            .padding(.horizontal, ProTheme.margin)

            HStack(spacing: 8) { filters }
                .padding(.horizontal, ProTheme.margin)

            content.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.top, 12)
    }
}

/// Scrolling page content aligned with the page header.
struct ProPageScroll<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, ProTheme.margin)
                .padding(.top, 2)
                .padding(.bottom, 20)
        }
    }
}

struct ProEmptyState<Actions: View>: View {
    let icon: String
    let title: String
    let message: String
    @ViewBuilder let actions: Actions

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 34, weight: .light))
                .foregroundColor(.secondary)
                .padding(.bottom, 4)
            Text(title).font(.headline)
            Text(message)
                .font(.callout)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
            HStack(spacing: 8) { actions }.padding(.top, 6)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// One-line notice shown above page content.
struct ProNotice<Actions: View>: View {
    let icon: String
    let text: String
    var color: Color = ProTheme.accent
    @ViewBuilder let actions: Actions

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon).foregroundColor(color)
            Text(text).font(.caption).lineLimit(2)
            Spacer(minLength: 8)
            actions
        }
        .proGlassCard(cornerRadius: 10, padding: 8)
        .padding(.horizontal, ProTheme.margin)
    }
}

// MARK: - Controls
struct ProSearchField<Accessory: View>: View {
    let placeholder: String
    @Binding var text: String
    var icon = "magnifyingglass"
    var onSubmit: () -> Void = {}
    var onClear: () -> Void = {}
    @ViewBuilder let accessory: Accessory
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: icon).font(.system(size: 12)).foregroundColor(.secondary)
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .focused($isFocused)
                .onSubmit(onSubmit)
            if !text.isEmpty {
                Button {
                    text = ""
                    onClear()
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清除")
            }
            accessory
        }
        .padding(.leading, 9)
        .padding(.trailing, 4)
        .proGlassField(isFocused: isFocused)
    }
}

extension ProSearchField where Accessory == EmptyView {
    init(placeholder: String, text: Binding<String>) {
        self.init(placeholder: placeholder, text: text) { EmptyView() }
    }
}

struct ProSegment<Value: Hashable> {
    let value: Value
    let title: String
    var icon: String?
}

struct ProSegmentedControl<Value: Hashable>: View {
    @Environment(\.colorScheme) private var colorScheme
    @Binding var selection: Value
    let segments: [ProSegment<Value>]

    var body: some View {
        HStack(spacing: 2) {
            ForEach(segments, id: \.value) { segment in
                let isSelected = segment.value == selection
                Button { selection = segment.value } label: {
                    Group {
                        if let icon = segment.icon {
                            Image(systemName: icon)
                        } else {
                            Text(segment.title)
                        }
                    }
                    .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                    .foregroundColor(isSelected ? .primary : .secondary)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 10)
                    .frame(height: ProTheme.controlHeight - 6)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(isSelected ? Color.white.opacity(colorScheme == .dark ? 0.18 : 1) : .clear)
                            .shadow(color: .black.opacity(isSelected ? 0.10 : 0), radius: 2, y: 1)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(segment.title)
                .accessibilityLabel(segment.title)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(.horizontal, 3)
        .proGlassField()
    }
}

/// Menu that narrows a list; `nil` means no filter.
struct ProFilterMenu: View {
    let allTitle: String
    let options: [String]
    @Binding var selection: String?

    var body: some View {
        Menu {
            Picker(allTitle, selection: $selection) {
                Text(allTitle).tag(String?.none)
                ForEach(options, id: \.self) { Text($0).tag(String?.some($0)) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            Text(selection ?? allTitle)
        }
        .menuStyle(.borderlessButton)
        .tint(selection == nil ? .primary : ProTheme.accent)
        .fixedSize()
        .padding(.horizontal, 9)
        .proGlassField()
    }
}

/// Overflow menu drawn like the other secondary buttons.
struct ProMoreMenu<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        Menu { content } label: { Image(systemName: "ellipsis") }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .tint(.primary)
            .fixedSize()
            .padding(.horizontal, 8)
            .proGlassField()
            .help("更多操作")
            .accessibilityLabel("更多操作")
    }
}

struct ProIconButton: View {
    let icon: String
    let title: String
    var destructive = false
    let action: () -> Void

    var body: some View {
        Button(action: action) { Image(systemName: icon).frame(width: 12) }
            .buttonStyle(ProGlassSecondaryButtonStyle(compact: true, destructive: destructive))
            .help(title)
            .accessibilityLabel(title)
    }
}

struct ProGlassPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    var compact: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        configuration.label
            .font(.system(size: compact ? 12 : 13, weight: .semibold))
            .foregroundColor(.white)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, compact ? 12 : 16)
            .frame(height: compact ? ProTheme.controlHeight : 34)
            .background(shape.fill(ProTheme.accent))
            .overlay(shape.strokeBorder(
                LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom),
                lineWidth: 1
            ))
            .contentShape(shape)
            .opacity(isEnabled ? (configuration.isPressed ? 0.75 : 1) : 0.4)
    }
}

struct ProGlassSecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var colorScheme
    var compact: Bool = false
    var destructive: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        let isDark = colorScheme == .dark
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        configuration.label
            .font(.system(size: compact ? 12 : 13, weight: .medium))
            .foregroundColor(destructive ? .red : .primary)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, compact ? 10 : 14)
            .frame(height: compact ? ProTheme.controlHeight : 34)
            .background(shape.fill(Color.white.opacity(isDark ? 0.09 : 0.72)))
            .overlay(shape.strokeBorder(isDark ? Color.white.opacity(0.12) : Color.black.opacity(0.08), lineWidth: 1))
            .contentShape(shape)
            .opacity(isEnabled ? (configuration.isPressed ? 0.65 : 1) : 0.4)
    }
}

struct ProGlassPill: View {
    let text: String
    var color: Color = ProTheme.accent
    var icon: String?

    var body: some View {
        HStack(spacing: 3) {
            if let icon { Image(systemName: icon).font(.system(size: 9, weight: .semibold)) }
            Text(text).font(.caption2.weight(.medium)).lineLimit(1)
        }
        .fixedSize(horizontal: true, vertical: false)
        .foregroundColor(color)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(color.opacity(0.13)))
    }
}

struct ProGlassProgressBar: View {
    let progress: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.10))
                Capsule()
                    .fill(ProTheme.accent)
                    .frame(width: max(5, geo.size.width * CGFloat(min(1, max(0, progress)))))
            }
        }
        .frame(height: 5)
    }
}

/// Header for sheets and settings panes. Main pages use `ProPage`.
struct ProGlassHeader: View {
    let icon: String
    let title: String
    let subtitle: String
    var gradient: [Color] = [ProTheme.accent, ProTheme.accent]

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(.white)
                .frame(width: 34, height: 34)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(LinearGradient(colors: gradient, startPoint: .topLeading, endPoint: .bottomTrailing))
                )
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.title3.weight(.bold))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                Text(subtitle)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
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
        // The modification date changes when a bundle is replaced, so upgrades show the new icon
        let modified = (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
        let key = "\(path)|\(modified?.timeIntervalSince1970 ?? 0)" as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }
        let img = NSWorkspace.shared.icon(forFile: path)
        cache.setObject(img, forKey: key)
        return img
    }
}
