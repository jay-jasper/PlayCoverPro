//
//  ProFloatingToolbar.swift
//  PlayTools
//

import Foundation
import UIKit

final class ProFloatingToolbar: NSObject {
    static let shared = ProFloatingToolbar()

    private var containerView: UIView?
    private var panelStack: UIStackView?
    private var toggleButton: UIButton?
    private var isExpanded = false
    private var isEnabled = true
    private var yRatio: CGFloat = 0.42

    func initialize(enabled: Bool) {
        self.isEnabled = enabled
        guard enabled else { return }

        NotificationCenter.default.addObserver(
            forName: UIWindow.didBecomeKeyNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.attachIfNeeded()
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            self?.attachIfNeeded()
        }
    }

    func toggleVisibility() {
        isEnabled.toggle()
        if isEnabled {
            attachIfNeeded()
            containerView?.isHidden = false
            Toast.showHint(title: "贴边悬浮工具栏: 显示")
        } else {
            containerView?.isHidden = true
            Toast.showHint(title: "贴边悬浮工具栏: 隐藏")
        }
    }

    private func attachIfNeeded() {
        guard isEnabled, let window = PlayScreen.shared.keyWindow else { return }
        if let existing = containerView, existing.superview === window {
            window.bringSubviewToFront(existing)
            layoutContainer(in: window, animated: false)
            return
        }

        containerView?.removeFromSuperview()

        let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterial))
        blur.layer.cornerRadius = 16
        blur.clipsToBounds = true
        blur.layer.borderWidth = 1.0
        blur.layer.borderColor = UIColor.white.withAlphaComponent(0.32).cgColor
        blur.backgroundColor = UIColor.black.withAlphaComponent(0.22)

        let stack = UIStackView()
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false

        let handle = makeIconButton(symbol: "chevron.left", tint: .white, action: #selector(handleToggleTap))
        self.toggleButton = handle
        stack.addArrangedSubview(handle)

        let actionItems: [(String, Selector)] = [
            ("pin.fill", #selector(tapPin)),
            ("aspectratio", #selector(tapAspect)),
            ("computermouse.fill", #selector(tapScrollMode)),
            ("folder.fill", #selector(tapSandbox)),
            ("bolt.circle.fill", #selector(tapMacros))
        ]

        let actionsStack = UIStackView()
        actionsStack.axis = .vertical
        actionsStack.alignment = .center
        actionsStack.spacing = 6
        actionsStack.isHidden = true

        for (symbol, sel) in actionItems {
            actionsStack.addArrangedSubview(makeIconButton(symbol: symbol, tint: .white, action: sel))
        }
        self.panelStack = actionsStack
        stack.addArrangedSubview(actionsStack)

        blur.contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: blur.contentView.topAnchor, constant: 6),
            stack.bottomAnchor.constraint(equalTo: blur.contentView.bottomAnchor, constant: -6),
            stack.leadingAnchor.constraint(equalTo: blur.contentView.leadingAnchor, constant: 5),
            stack.trailingAnchor.constraint(equalTo: blur.contentView.trailingAnchor, constant: -5)
        ])

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handleDrag(_:)))
        blur.addGestureRecognizer(pan)

        window.addSubview(blur)
        self.containerView = blur
        self.isExpanded = false
        layoutContainer(in: window, animated: false)
    }

    private func makeIconButton(symbol: String, tint: UIColor, action: Selector) -> UIButton {
        let btn = UIButton(type: .system)
        let cfg = UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
        btn.setImage(UIImage(systemName: symbol, withConfiguration: cfg), for: .normal)
        btn.tintColor = tint
        btn.backgroundColor = UIColor.white.withAlphaComponent(0.14)
        btn.layer.cornerRadius = 11
        btn.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            btn.widthAnchor.constraint(equalToConstant: 28),
            btn.heightAnchor.constraint(equalToConstant: 28)
        ])
        btn.addTarget(self, action: action, for: .touchUpInside)
        return btn
    }

    private func layoutContainer(in window: UIWindow, animated: Bool) {
        guard let view = containerView else { return }
        let width: CGFloat = 38
        let height: CGFloat = isExpanded ? 214 : 40
        let x = max(8, window.bounds.width - width - 6)
        let y = max(44, min(window.bounds.height - height - 20, window.bounds.height * yRatio))
        let target = CGRect(x: x, y: y, width: width, height: height)

        if animated {
            UIView.animate(withDuration: 0.22, delay: 0, usingSpringWithDamping: 0.82, initialSpringVelocity: 0.5) {
                view.frame = target
                view.alpha = self.isExpanded ? 0.96 : 0.62
            }
        } else {
            view.frame = target
            view.alpha = isExpanded ? 0.96 : 0.62
        }
    }

    @objc private func handleToggleTap() {
        isExpanded.toggle()
        panelStack?.isHidden = !isExpanded
        let cfg = UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
        toggleButton?.setImage(UIImage(systemName: isExpanded ? "chevron.right" : "chevron.left", withConfiguration: cfg), for: .normal)
        if let window = PlayScreen.shared.keyWindow {
            layoutContainer(in: window, animated: true)
        }
    }

    @objc private func handleDrag(_ gesture: UIPanGestureRecognizer) {
        guard let window = PlayScreen.shared.keyWindow, let view = containerView else { return }
        let translation = gesture.translation(in: window)
        gesture.setTranslation(.zero, in: window)
        let newY = max(44, min(window.bounds.height - view.frame.height - 20, view.frame.origin.y + translation.y))
        view.frame.origin.y = newY
        if window.bounds.height > 0 {
            yRatio = newY / window.bounds.height
        }
    }

    @objc private func tapPin() {
        ProWindowAndHotkey.shared.toggleAlwaysOnTop()
    }

    @objc private func tapAspect() {
        ProWindowAndHotkey.shared.cycleWindowAspectPreset()
    }

    @objc private func tapScrollMode() {
        ProInputEnhancer.shared.toggleTouchScrollMode()
    }

    @objc private func tapSandbox() {
        ProWindowAndHotkey.shared.openSandboxDocumentsInFinder()
    }

    @objc private func tapMacros() {
        ProMacroEngine.shared.toggleEnabled()
    }
}
