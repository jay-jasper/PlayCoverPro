//
//  ProFloatingToolbar.swift
//  PlayTools
//

import UIKit

/// Small handle on the right edge of the game that opens the control panel. Drag it up or down to move it.
final class ProFloatingToolbar: NSObject {
    static let shared = ProFloatingToolbar()

    private let size: CGFloat = 34
    private var handle: UIButton?
    private var topConstraint: NSLayoutConstraint?
    private var isEnabled = false
    private var isObserving = false
    private var yOffset: CGFloat = 140

    var isShown: Bool { isEnabled }

    func initialize(enabled: Bool) {
        isEnabled = enabled
        guard enabled else { return }
        startObserving()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            self?.attachIfNeeded()
        }
    }

    func toggleVisibility() {
        isEnabled.toggle()
        if isEnabled {
            startObserving()
            attachIfNeeded()
        } else {
            handle?.removeFromSuperview()
            handle = nil
        }
        Toast.showHint(title: isEnabled ? "贴边按钮: 显示" : "贴边按钮: 隐藏")
    }

    private func startObserving() {
        guard !isObserving else { return }
        isObserving = true
        let center = NotificationCenter.default
        center.addObserver(forName: UIWindow.didBecomeKeyNotification, object: nil, queue: .main) { [weak self] _ in
            self?.attachIfNeeded()
        }
        center.addObserver(forName: NSNotification.Name("NSWindowDidEndLiveResizeNotification"),
                           object: nil, queue: .main) { [weak self] _ in
            self?.clampVerticalPosition()
        }
        center.addObserver(forName: UIDevice.orientationDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { self?.attachIfNeeded() }
        }
    }

    private func attachIfNeeded() {
        guard isEnabled, let window = PlayScreen.shared.keyWindow else { return }
        if let handle, handle.superview === window {
            // Never above an open panel
            if !ProControlPanel.shared.isVisible { window.bringSubviewToFront(handle) }
            clampVerticalPosition()
            return
        }
        handle?.removeFromSuperview()

        // A plain fill: a live blur here would be recomposited with every frame the game draws
        let button = UIButton(type: .custom)
        let config = UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
        button.setImage(UIImage(systemName: "slider.horizontal.3", withConfiguration: config), for: .normal)
        button.tintColor = .white
        button.backgroundColor = UIColor(white: 0.12, alpha: 0.55)
        button.layer.cornerRadius = 11
        button.layer.cornerCurve = .continuous
        button.layer.borderWidth = 1
        button.layer.borderColor = UIColor.white.withAlphaComponent(0.25).cgColor
        button.accessibilityLabel = "打开控制面板"
        button.addTarget(self, action: #selector(openPanel), for: .touchUpInside)
        button.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(handleDrag(_:))))
        button.translatesAutoresizingMaskIntoConstraints = false
        window.addSubview(button)

        let top = button.topAnchor.constraint(equalTo: window.topAnchor, constant: yOffset)
        NSLayoutConstraint.activate([
            top,
            // Pinned to the edge, so rotating or resizing cannot strand it in the middle
            button.trailingAnchor.constraint(equalTo: window.trailingAnchor, constant: -8),
            button.widthAnchor.constraint(equalToConstant: size),
            button.heightAnchor.constraint(equalToConstant: size)
        ])
        topConstraint = top
        handle = button
        clampVerticalPosition()
    }

    private func clampVerticalPosition() {
        guard let window = handle?.superview else { return }
        yOffset = max(48, min(max(48, window.bounds.height - size - 24), yOffset))
        if topConstraint?.constant != yOffset { topConstraint?.constant = yOffset }
    }

    @objc private func openPanel() {
        ProControlPanel.shared.open()
    }

    @objc private func handleDrag(_ gesture: UIPanGestureRecognizer) {
        guard let window = handle?.superview else { return }
        yOffset += gesture.translation(in: window).y
        gesture.setTranslation(.zero, in: window)
        clampVerticalPosition()
    }
}
