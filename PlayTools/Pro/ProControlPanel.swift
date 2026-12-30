//
//  ProControlPanel.swift
//  PlayTools
//

import UIKit

/// Glass panel over the game with every in-game function: window, input and tools.
/// Opened from the menu bar (⌘⇧M) or the edge handle; closed by ✕, Esc or a click outside.
final class ProControlPanel: NSObject {
    static let shared = ProControlPanel()

    private var overlay: UIView?
    private var tiles: [Tile: ProPanelTile] = [:]
    private var isTouchScroll = false
    private var isMacrosOn = true

    var isVisible: Bool { overlay?.window != nil }

    private enum Tile: CaseIterable {
        case pin, rotate, hideWindow, pointer
        case touchScroll, macros, keymap, nextKeymap
        case folder, handle

        var title: String {
            switch self {
            case .pin: return "窗口置顶"
            case .rotate: return "旋转画面"
            case .hideWindow: return "隐藏窗口"
            case .pointer: return "隐藏指针"
            case .touchScroll: return "触控滚轮"
            case .macros: return "快捷键宏"
            case .keymap: return "编辑键位"
            case .nextKeymap: return "切换键位"
            case .folder: return "沙盒目录"
            case .handle: return "贴边按钮"
            }
        }

        var symbol: String {
            switch self {
            case .pin: return "pin.fill"
            case .rotate: return "rotate.right"
            case .hideWindow: return "eye.slash"
            case .pointer: return "cursorarrow"
            case .touchScroll: return "computermouse.fill"
            case .macros: return "bolt.fill"
            case .keymap: return "keyboard"
            case .nextKeymap: return "arrow.left.arrow.right"
            case .folder: return "folder.fill"
            case .handle: return "sidebar.right"
            }
        }

        /// Toggles keep the panel open and show their state; the others act on the game and close it.
        var isToggle: Bool {
            switch self {
            case .pin, .touchScroll, .macros, .handle: return true
            default: return false
            }
        }
    }

    func toggle() {
        if isVisible { close() } else { open() }
    }

    func syncStates(touchScroll: Bool? = nil, macros: Bool? = nil) {
        if let touchScroll { isTouchScroll = touchScroll }
        if let macros { isMacrosOn = macros }
        refresh()
    }

    func refresh() {
        tiles[.pin]?.isOn = AKInterface.shared?.isWindowFloating ?? false
        tiles[.touchScroll]?.isOn = isTouchScroll
        tiles[.macros]?.isOn = isMacrosOn
        tiles[.handle]?.isOn = ProFloatingToolbar.shared.isShown
    }

    func open() {
        guard !isVisible, let window = PlayScreen.shared.keyWindow else { return }
        // A locked cursor could not reach the panel
        if mode.cursorHidden() { _ = ModeAutomaton.onOption() }

        let overlay = UIView(frame: window.bounds)
        overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        // Next to the card, not around it: touches on the card's gaps would bubble up and close the panel
        let backdrop = UIControl(frame: overlay.bounds)
        backdrop.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        backdrop.backgroundColor = UIColor.black.withAlphaComponent(0.28)
        backdrop.addTarget(self, action: #selector(close), for: .touchUpInside)

        let card = makeCard()
        overlay.addSubview(backdrop)
        overlay.addSubview(card)
        window.addSubview(overlay)
        let width = card.widthAnchor.constraint(equalToConstant: 420)
        width.priority = .defaultHigh
        // The safe area keeps the card clear of the title bar in small windows
        let area = overlay.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            card.centerXAnchor.constraint(equalTo: area.centerXAnchor),
            card.centerYAnchor.constraint(equalTo: area.centerYAnchor),
            width,
            card.widthAnchor.constraint(lessThanOrEqualTo: area.widthAnchor, constant: -24),
            card.heightAnchor.constraint(lessThanOrEqualTo: area.heightAnchor, constant: -16)
        ])
        self.overlay = overlay
        refresh()

        overlay.alpha = 0
        card.transform = CGAffineTransform(scaleX: 0.96, y: 0.96)
        UIView.animate(withDuration: 0.18, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
            overlay.alpha = 1
            card.transform = .identity
        }
    }

    @objc func close() {
        guard let overlay else { return }
        self.overlay = nil
        tiles.removeAll()
        overlay.isUserInteractionEnabled = false
        UIView.animate(withDuration: 0.14, animations: { overlay.alpha = 0 }, completion: { _ in
            // Removed entirely, so the blur costs nothing while playing
            overlay.removeFromSuperview()
        })
    }

    // MARK: - Layout
    private func makeCard() -> UIView {
        let card = UIVisualEffectView(effect: UIBlurEffect(style: .systemThinMaterialDark))
        card.overrideUserInterfaceStyle = .dark
        card.translatesAutoresizingMaskIntoConstraints = false
        card.layer.cornerRadius = 22
        card.layer.cornerCurve = .continuous
        card.layer.borderWidth = 1
        card.layer.borderColor = UIColor.white.withAlphaComponent(0.18).cgColor
        card.clipsToBounds = true

        let ratios = UIStackView(arrangedSubviews: ProWindowAndHotkey.shared.presetTitles.enumerated().map { index, title in
            let button = ProPanelButton(title: title)
            button.tag = index
            button.addTarget(self, action: #selector(selectRatio(_:)), for: .touchUpInside)
            return button
        })
        ratios.distribution = .fillEqually
        ratios.spacing = 8

        let stack = UIStackView(arrangedSubviews: [
            makeHeader(),
            makeCaption("窗口"), makeRow([.pin, .rotate, .hideWindow, .pointer]), ratios,
            makeCaption("操控"), makeRow([.touchScroll, .macros, .keymap, .nextKeymap]),
            makeCaption("工具"), makeRow([.folder, .handle])
        ])
        stack.axis = .vertical
        stack.spacing = 8
        stack.setCustomSpacing(12, after: stack.arrangedSubviews[0])
        stack.translatesAutoresizingMaskIntoConstraints = false

        // Scrolls only when the game window is too small for the whole panel
        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.alwaysBounceVertical = false
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.addSubview(stack)
        card.contentView.addSubview(scroll)
        let fitted = scroll.heightAnchor.constraint(equalTo: stack.heightAnchor, constant: 34)
        fitted.priority = .defaultHigh
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: card.contentView.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: card.contentView.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: card.contentView.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: card.contentView.trailingAnchor),
            fitted,
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 16),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -18),
            stack.leadingAnchor.constraint(equalTo: scroll.frameLayoutGuide.leadingAnchor, constant: 18),
            stack.trailingAnchor.constraint(equalTo: scroll.frameLayoutGuide.trailingAnchor, constant: -18)
        ])
        return card
    }

    private func makeHeader() -> UIView {
        let title = UILabel()
        title.text = "控制面板"
        title.font = .systemFont(ofSize: 18, weight: .bold)
        title.textColor = .white
        let hint = UILabel()
        hint.text = "⌘⇧M 打开 · Esc 关闭"
        hint.font = .systemFont(ofSize: 11)
        hint.textColor = UIColor.white.withAlphaComponent(0.6)
        let titles = UIStackView(arrangedSubviews: [title, hint])
        titles.axis = .vertical
        titles.spacing = 1

        let closeButton = ProPanelButton(symbol: "xmark")
        closeButton.accessibilityLabel = "关闭"
        closeButton.addTarget(self, action: #selector(close), for: .touchUpInside)
        closeButton.widthAnchor.constraint(equalToConstant: 32).isActive = true

        let header = UIStackView(arrangedSubviews: [titles, UIView(), closeButton])
        header.alignment = .center
        return header
    }

    private func makeCaption(_ text: String) -> UIView {
        let label = UILabel()
        label.text = text
        label.font = .systemFont(ofSize: 11, weight: .semibold)
        label.textColor = UIColor.white.withAlphaComponent(0.55)
        return label
    }

    private func makeRow(_ items: [Tile]) -> UIView {
        var views: [UIView] = items.map { item in
            let tile = ProPanelTile(title: item.title, symbol: item.symbol)
            tile.tag = Tile.allCases.firstIndex(of: item) ?? 0
            tile.addTarget(self, action: #selector(selectTile(_:)), for: .touchUpInside)
            tiles[item] = tile
            return tile
        }
        // Keeps the columns of a short row aligned with the rows above
        while views.count < 4 { views.append(UIView()) }
        let row = UIStackView(arrangedSubviews: views)
        row.distribution = .fillEqually
        row.spacing = 8
        return row
    }

    // MARK: - Actions
    @objc private func selectRatio(_ sender: UIControl) {
        close()
        ProWindowAndHotkey.shared.applyPreset(at: sender.tag)
    }

    @objc private func selectTile(_ sender: UIControl) {
        let item = Tile.allCases[sender.tag]
        if !item.isToggle { close() }
        switch item {
        case .pin: ProWindowAndHotkey.shared.toggleAlwaysOnTop()
        case .rotate: rotate()
        case .hideWindow: AKInterface.shared?.hideMainWindow()
        case .pointer: AKInterface.shared?.hideCursorMove()
        case .touchScroll: ProInputEnhancer.shared.toggleTouchScrollMode()
        case .macros: ProMacroEngine.shared.toggleEnabled()
        case .keymap: ModeAutomaton.onCmdK()
        case .nextKeymap: UIApplication.shared.nextKeymap(self)
        case .folder: ProWindowAndHotkey.shared.openSandboxDocumentsInFinder()
        case .handle: ProFloatingToolbar.shared.toggleVisibility()
        }
        refresh()
    }

    private func rotate() {
        let next = (RotateViewController.orientationTraverser + 1) % RotateViewController.orientationList.count
        UIApplication.shared.rotateView(UIKeyCommand(
            title: "", image: nil, action: #selector(UIApplication.rotateView(_:)),
            input: "", modifierFlags: [], propertyList: ["rotationIndex": next]
        ))
    }
}

// MARK: - Controls
/// Button that reacts to being pressed, with a flat translucent fill.
class ProPanelButton: UIControl {
    fileprivate var restingFill: UIColor { UIColor.white.withAlphaComponent(0.10) }

    init(title: String? = nil, symbol: String? = nil) {
        super.init(frame: .zero)
        layer.cornerRadius = 10
        layer.cornerCurve = .continuous
        backgroundColor = restingFill
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = title

        let content: UIView
        if let symbol {
            let config = UIImage.SymbolConfiguration(pointSize: 12, weight: .bold)
            let icon = UIImageView(image: UIImage(systemName: symbol, withConfiguration: config))
            icon.tintColor = .white
            icon.contentMode = .center
            content = icon
        } else {
            let label = UILabel()
            label.text = title
            label.font = .systemFont(ofSize: 12, weight: .medium)
            label.textColor = .white
            label.textAlignment = .center
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.8
            content = label
        }
        content.isUserInteractionEnabled = false
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 32),
            content.centerYAnchor.constraint(equalTo: centerYAnchor),
            content.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            content.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isHighlighted: Bool {
        didSet { backgroundColor = isHighlighted ? UIColor.white.withAlphaComponent(0.26) : restingFill }
    }
}

final class ProPanelTile: UIControl {
    private let icon = UIImageView()

    var isOn = false {
        didSet { updateFill() }
    }

    init(title: String, symbol: String) {
        super.init(frame: .zero)
        layer.cornerRadius = 14
        layer.cornerCurve = .continuous
        isAccessibilityElement = true
        accessibilityLabel = title

        icon.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold))
        icon.tintColor = .white
        icon.contentMode = .center
        let label = UILabel()
        label.text = title
        label.font = .systemFont(ofSize: 11, weight: .medium)
        label.textColor = .white
        label.textAlignment = .center

        let stack = UIStackView(arrangedSubviews: [icon, label])
        stack.axis = .vertical
        stack.spacing = 5
        stack.isUserInteractionEnabled = false
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 62),
            icon.heightAnchor.constraint(equalToConstant: 22),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4)
        ])
        updateFill()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isHighlighted: Bool {
        didSet { updateFill() }
    }

    private func updateFill() {
        accessibilityTraits = isOn ? [.button, .selected] : .button
        if isOn {
            backgroundColor = UIColor.systemBlue.withAlphaComponent(isHighlighted ? 1 : 0.85)
        } else {
            backgroundColor = UIColor.white.withAlphaComponent(isHighlighted ? 0.26 : 0.10)
        }
    }
}
