//
//  ProFloatingToolbar.swift
//  PlayTools
//

import Foundation
import UIKit

final class ProFloatingToolbar: NSObject {
    static let shared = ProFloatingToolbar()

    private var containerView: UIVisualEffectView?
    private var panelStack: UIStackView?
    private var toggleButton: UIButton?
    private var pinButton: UIButton?
    private var scrollButton: UIButton?
    private var macroButton: UIButton?

    private var topConstraint: NSLayoutConstraint?
    private var trailingConstraint: NSLayoutConstraint?

    private var isExpanded = false
    private var isEnabled = true
    private var isPinned = false
    private var isTouchScroll = false
    private var isMacrosOn = true
    private var yOffset: CGFloat = 140

    func initialize(enabled: Bool, initialTouchScroll: Bool = false, initialMacros: Bool = true) {
        self.isEnabled = enabled
        self.isTouchScroll = initialTouchScroll
        self.isMacrosOn = initialMacros
        guard enabled else { return }

        let nc = NotificationCenter.default
        nc.addObserver(forName: UIWindow.didBecomeKeyNotification, object: nil, queue: .main) { [weak self] _ in
            self?.attachIfNeeded()
        }
        nc.addObserver(forName: NSNotification.Name("NSWindowDidEndLiveResizeNotification"), object: nil, queue: .main) { [weak self] _ in
            self?.clampVerticalPosition()
        }
        nc.addObserver(forName: UIDevice.orientationDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                self?.attachIfNeeded()
                self?.clampVerticalPosition()
            }
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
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

    func syncStates(pinned: Bool? = nil, touchScroll: Bool? = nil, macros: Bool? = nil) {
        if let pinned { isPinned = pinned }
        if let touchScroll { isTouchScroll = touchScroll }
        if let macros { isMacrosOn = macros }
        updateButtonHighlights()
    }

    private func attachIfNeeded() {
        guard isEnabled, let window = PlayScreen.shared.keyWindow else { return }
        if let existing = containerView, existing.superview === window {
            window.bringSubviewToFront(existing)
            clampVerticalPosition()
            return
        }

        containerView?.removeFromSuperview()

        let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterialDark))
        blur.translatesAutoresizingMaskIntoConstraints = false
        blur.layer.cornerRadius = 18
        blur.clipsToBounds = true
        blur.layer.borderWidth = 1.0
        blur.layer.borderColor = UIColor.white.withAlphaComponent(0.30).cgColor
        blur.alpha = 0.68

        let rootStack = UIStackView()
        rootStack.axis = .vertical
        rootStack.alignment = .center
        rootStack.spacing = 6
        rootStack.translatesAutoresizingMaskIntoConstraints = false

        let handle = makeIconButton(symbol: "chevron.left", action: #selector(handleToggleTap))
        self.toggleButton = handle
        rootStack.addArrangedSubview(handle)

        let actionsStack = UIStackView()
        actionsStack.axis = .vertical
        actionsStack.alignment = .center
        actionsStack.spacing = 6
        actionsStack.isHidden = true

        let pinBtn = makeIconButton(symbol: "pin.fill", action: #selector(tapPin))
        let aspectBtn = makeIconButton(symbol: "aspectratio", action: #selector(tapAspect))
        let rotateBtn = makeIconButton(symbol: "rotate.right", action: #selector(tapRotate))
        let scrollBtn = makeIconButton(symbol: "computermouse.fill", action: #selector(tapScrollMode))
        let folderBtn = makeIconButton(symbol: "folder.fill", action: #selector(tapSandbox))
        let macroBtn = makeIconButton(symbol: "bolt.circle.fill", action: #selector(tapMacros))

        self.pinButton = pinBtn
        self.scrollButton = scrollBtn
        self.macroButton = macroBtn

        for btn in [pinBtn, aspectBtn, rotateBtn, scrollBtn, folderBtn, macroBtn] {
            actionsStack.addArrangedSubview(btn)
        }
        self.panelStack = actionsStack
        rootStack.addArrangedSubview(actionsStack)

        blur.contentView.addSubview(rootStack)
        NSLayoutConstraint.activate([
            rootStack.topAnchor.constraint(equalTo: blur.contentView.topAnchor, constant: 6),
            rootStack.bottomAnchor.constraint(equalTo: blur.contentView.bottomAnchor, constant: -6),
            rootStack.leadingAnchor.constraint(equalTo: blur.contentView.leadingAnchor, constant: 5),
            rootStack.trailingAnchor.constraint(equalTo: blur.contentView.trailingAnchor, constant: -5)
        ])

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handleDrag(_:)))
        pan.cancelsTouchesInView = true
        blur.addGestureRecognizer(pan)

        window.addSubview(blur)
        // Pin magnetically to the trailing (right) edge so landscape rotation / resize NEVER strands it mid-screen!
        let topC = blur.topAnchor.constraint(equalTo: window.topAnchor, constant: yOffset)
        let trailingC = blur.trailingAnchor.constraint(equalTo: window.trailingAnchor, constant: -8)
        NSLayoutConstraint.activate([topC, trailingC])

        self.topConstraint = topC
        self.trailingConstraint = trailingC
        self.containerView = blur
        self.isExpanded = false
        updateButtonHighlights()
        clampVerticalPosition()
    }

    private func makeIconButton(symbol: String, action: Selector) -> UIButton {
        let btn = UIButton(type: .system)
        let cfg = UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
        btn.setImage(UIImage(systemName: symbol, withConfiguration: cfg), for: .normal)
        btn.tintColor = .white
        btn.backgroundColor = UIColor.white.withAlphaComponent(0.14)
        btn.layer.cornerRadius = 11
        btn.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            btn.widthAnchor.constraint(equalToConstant: 30),
            btn.heightAnchor.constraint(equalToConstant: 30)
        ])
        btn.addTarget(self, action: action, for: .touchUpInside)
        return btn
    }

    private func updateButtonHighlights() {
        pinButton?.backgroundColor = isPinned
            ? UIColor.systemBlue.withAlphaComponent(0.75)
            : UIColor.white.withAlphaComponent(0.14)
        scrollButton?.backgroundColor = isTouchScroll
            ? UIColor.systemGreen.withAlphaComponent(0.72)
            : UIColor.white.withAlphaComponent(0.14)
        macroButton?.backgroundColor = isMacrosOn
            ? UIColor.systemPurple.withAlphaComponent(0.72)
            : UIColor.white.withAlphaComponent(0.14)
    }

    private func clampVerticalPosition() {
        guard let window = PlayScreen.shared.keyWindow, let topC = topConstraint, let view = containerView else { return }
        let toolbarHeight: CGFloat = isExpanded ? 258 : 42
        let maxTop = max(48, window.bounds.height - toolbarHeight - 24)
        let clamped = max(48, min(maxTop, yOffset))
        if abs(yOffset - clamped) > 0.5 || abs(topC.constant - clamped) > 0.5 {
            yOffset = clamped
            topC.constant = clamped
        }
        if window.subviews.last !== view {
            window.bringSubviewToFront(view)
        }
    }

    @objc private func handleToggleTap() {
        isExpanded.toggle()
        let cfg = UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
        toggleButton?.setImage(UIImage(systemName: isExpanded ? "chevron.right" : "chevron.left", withConfiguration: cfg), for: .normal)
        UIView.animate(withDuration: 0.22, delay: 0, usingSpringWithDamping: 0.84, initialSpringVelocity: 0.4) {
            self.panelStack?.isHidden = !self.isExpanded
            self.containerView?.alpha = self.isExpanded ? 0.96 : 0.65
            self.clampVerticalPosition()
            self.containerView?.superview?.layoutIfNeeded()
        }
    }

    @objc private func handleDrag(_ gesture: UIPanGestureRecognizer) {
        guard let window = PlayScreen.shared.keyWindow else { return }
        let delta = gesture.translation(in: window)
        gesture.setTranslation(.zero, in: window)
        yOffset += delta.y
        clampVerticalPosition()
    }

    @objc private func tapPin() {
        ProWindowAndHotkey.shared.toggleAlwaysOnTop()
    }

    @objc private func tapAspect() {
        ProWindowAndHotkey.shared.cycleWindowAspectPreset()
    }

    @objc private func tapRotate() {
        RotateViewController.orientationTraverser = (RotateViewController.orientationTraverser + 1) % RotateViewController.orientationList.count
        let cmd = UIKeyCommand(
            title: "Rotate",
            image: nil,
            action: #selector(UIApplication.rotateView(_:)),
            input: "",
            modifierFlags: [],
            propertyList: ["rotationIndex": RotateViewController.orientationTraverser]
        )
        UIApplication.shared.sendAction(#selector(UIApplication.rotateView(_:)), to: UIApplication.shared, from: cmd, for: nil)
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
