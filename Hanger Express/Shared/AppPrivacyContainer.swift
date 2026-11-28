import SwiftUI
import UIKit

private nonisolated struct AppPrivacySceneKey: EnvironmentKey {
    static let defaultValue: AppPrivacySceneController? = nil
}
extension EnvironmentValues {
    var appPrivacyScene: AppPrivacySceneController? {
        get { self[AppPrivacySceneKey.self] }
        set { self[AppPrivacySceneKey.self] = newValue }
    }
}

/// Retains the underlying hierarchy and tasks. A separate scene window also
/// covers sheets, browser checkout, mail composers and alerts above the root view.
struct AppPrivacyContainer<Content: View>: View {
    @State private var controller: AppPrivacySceneController
    private let content: Content

    init(settings: AppPrivacySettings, @ViewBuilder content: () -> Content) {
        _controller = State(initialValue: AppPrivacySceneController(settings: settings))
        self.content = content()
    }

    var body: some View {
        content
            .opacity(controller.isCovered ? 0 : 1)
            .allowsHitTesting(!controller.isCovered)
            .accessibilityHidden(controller.isCovered)
            .animation(nil, value: controller.isCovered)
            .environment(\.appPrivacyScene, controller)
            .background(PrivacySceneBridge(controller: controller).frame(width: 0, height: 0))
            .onChange(of: controller.settings.revision) { _, _ in controller.settingsChanged() }
            .onChange(of: controller.settings.unlockShip) { _, _ in controller.presentationChanged?() }
            .onChange(of: controller.settings.unlockColor) { _, _ in controller.presentationChanged?() }
    }
}

private struct AppPrivacyCover: View {
    let controller: AppPrivacySceneController

    var body: some View {
        VStack(spacing: 22) {
            Image(systemName: "lock.shield.fill").font(.system(size: 52)).foregroundStyle(.cyan)
            Text("Hangar Express").font(.title.bold())
            if controller.isActive && controller.settings.isEnabled {
                Text("App Locked").font(.headline).accessibilityIdentifier("privacy.locked")
                if let message = controller.errorMessage { Text(message).font(.footnote).multilineTextAlignment(.center) }
                if controller.isAuthenticating { ProgressView("Verifying…").tint(.white) }
                if controller.hasAttemptedUnlock && !controller.isAuthenticating {
                    Button("Try Again") { controller.unlock() }
                        .buttonStyle(.borderedProminent)
                        .disabled(!controller.protectedDataAvailable)
                        .accessibilityIdentifier("privacy.unlock")
                }
            }
        }
        .padding(32).frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(.white).background(Color.black).ignoresSafeArea()
        .preferredColorScheme(.dark)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("privacy.cover")
    }
}

private struct PrivacySceneBridge: UIViewRepresentable {
    let controller: AppPrivacySceneController

    func makeCoordinator() -> Coordinator { Coordinator(controller: controller) }
    func makeUIView(context: Context) -> WindowProbe {
        let view = WindowProbe()
        view.windowChanged = { [weak coordinator = context.coordinator] window in
            if let window { coordinator?.attach(to: window) } else { coordinator?.detach() }
        }
        return view
    }
    func updateUIView(_ uiView: WindowProbe, context: Context) {
        if let window = uiView.window { context.coordinator.attach(to: window) }
    }
    static func dismantleUIView(_ uiView: WindowProbe, coordinator: Coordinator) {
        uiView.windowChanged = nil
        coordinator.detach()
    }

    final class WindowProbe: UIView {
        var windowChanged: ((UIWindow?) -> Void)?
        override func didMoveToWindow() { super.didMoveToWindow(); windowChanged?(window) }
    }

    @MainActor final class Coordinator: NSObject {
        private let controller: AppPrivacySceneController
        private weak var baseWindow: UIWindow?
        private weak var scene: UIWindowScene?
        private var cover: UIWindow?
        private var host: UIHostingController<AnyView>?
        private var originalAccessibilityHidden = false
        private var originalInteraction = true
        private var animator: UIViewPropertyAnimator?
        private var transitionView: ShipUnlockTransitionView?
        private var transitionID: UUID?
        private var handledUnlockID: UUID?
        private let preloader = UnlockTransitionPreloader()

        init(controller: AppPrivacySceneController) { self.controller = controller }

        func attach(to window: UIWindow) {
            guard let nextScene = window.windowScene else { return }
            guard baseWindow !== window || scene !== nextScene else { return }
            detach()
            baseWindow = window; scene = nextScene
            originalAccessibilityHidden = window.accessibilityElementsHidden
            originalInteraction = window.isUserInteractionEnabled
            let center = NotificationCenter.default
            center.addObserver(self, selector: #selector(inactive(_:)), name: UIScene.willDeactivateNotification, object: nextScene)
            center.addObserver(self, selector: #selector(active(_:)), name: UIScene.didActivateNotification, object: nextScene)
            center.addObserver(self, selector: #selector(background(_:)), name: UIScene.didEnterBackgroundNotification, object: nextScene)
            center.addObserver(self, selector: #selector(disconnected(_:)), name: UIScene.didDisconnectNotification, object: nextScene)
            center.addObserver(self, selector: #selector(dataUnavailable(_:)), name: UIApplication.protectedDataWillBecomeUnavailableNotification, object: nil)
            center.addObserver(self, selector: #selector(dataAvailable(_:)), name: UIApplication.protectedDataDidBecomeAvailableNotification, object: nil)
            controller.presentationChanged = { [weak self] in self?.updateCover() }
            controller.setProtectedDataAvailable(UIApplication.shared.isProtectedDataAvailable)
            switch nextScene.activationState {
            case .foregroundActive: controller.setPhase(.active)
            case .foregroundInactive: controller.setPhase(.inactive)
            default: controller.setPhase(.background)
            }
            updateCover()
        }

        @objc private func inactive(_ notification: Notification) { controller.setPhase(.inactive) }
        @objc private func active(_ notification: Notification) { controller.setPhase(.active) }
        @objc private func background(_ notification: Notification) { controller.setPhase(.background) }
        @objc private func disconnected(_ notification: Notification) { detach() }
        @objc private func dataUnavailable(_ notification: Notification) { controller.setProtectedDataAvailable(false) }
        @objc private func dataAvailable(_ notification: Notification) { controller.setProtectedDataAvailable(true) }

        private func updateCover() {
            guard let scene, let baseWindow else { return }
            if controller.isCovered {
                // Make the window opaque before cancelling a partially revealed
                // frame, including when backgrounding during the flight.
                cover?.backgroundColor = .black
                cancelTransition()
                UIView.performWithoutAnimation {
                    if cover == nil {
                        let window = UIWindow(windowScene: scene)
                        window.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.alert.rawValue + 1)
                        window.backgroundColor = .black
                        let host = UIHostingController(rootView: AnyView(EmptyView()))
                        host.view.accessibilityViewIsModal = true
                        window.rootViewController = host
                        self.host = host; cover = window
                    }
                    host?.view.isHidden = false
                    host?.rootView = AnyView(AppPrivacyCover(controller: controller).environment(\.locale, controller.settings.locale))
                    baseWindow.accessibilityElementsHidden = true
                    baseWindow.isUserInteractionEnabled = false
                    cover?.isHidden = false
                    if controller.isActive && controller.isLocked { cover?.makeKeyAndVisible() }
                }
                prepareTransitionIfNeeded()
            } else if let transitionID {
                // Keep the authenticated screen noninteractive until the visual
                // reveal ends. Ordinary observation updates must not restart it.
                if transitionID != controller.unlockTransitionID {
                    cancelTransition(); revealContent()
                }
                return
            } else if let id = controller.unlockTransitionID, id != handledUnlockID, cover?.isHidden == false {
                beginTransition(id)
            } else {
                revealContent()
            }
        }

        private func beginTransition(_ id: UUID) {
            guard let cover else { revealContent(); return }
            handledUnlockID = id; transitionID = id
            let reduceMotion = UIAccessibility.isReduceMotionEnabled
            let transition = preloader.take(in: cover, ship: controller.settings.unlockShip, reduceMotion: reduceMotion,
                                            color: controller.settings.unlockColor)
            transition.isUserInteractionEnabled = true
            transition.isAccessibilityElement = true
            transition.accessibilityElementsHidden = false
            transition.accessibilityIdentifier = "privacy.unlockTransition"
            transition.accessibilityValue = controller.settings.unlockShip.title
            transition.isHidden = false
            cover.bringSubviewToFront(transition)
            transitionView = transition
            cover.backgroundColor = .clear
            host?.view.isHidden = true
            #if HANGAR_BENCHMARKS
            if BenchmarkDashboardView.requestedSize != nil,
               ProcessInfo.processInfo.environment["HANGAR_PRIVACY_UI_FIXTURE"] == "1",
               let raw = ProcessInfo.processInfo.environment["HANGAR_PRIVACY_TRANSITION_FRAME"],
               let progress = Double(raw), progress.isFinite, (0...1).contains(progress) {
                // A still frame for screenshot QA. Tap it to finish; never ships.
                transition.reveal(reduceMotion: reduceMotion, progress: CGFloat(progress))
                transition.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(finishPreview)))
                transition.accessibilityTraits = .button
                return
            }
            #endif
            // Ease into and out of flight with zero endpoint velocity, avoiding
            // the abrupt launch of the previous fast-start curve.
            let timing = UICubicTimingParameters(controlPoint1: CGPoint(x: 0.32, y: 0),
                                                controlPoint2: CGPoint(x: 0.68, y: 1))
            let duration = ShipUnlockTransitionView.duration / controller.settings.effectiveUnlockAnimationSpeed
            let animator = UIViewPropertyAnimator(duration: reduceMotion ? 0.16 : duration,
                                                  timingParameters: timing)
            animator.addAnimations {
                transition.reveal(reduceMotion: reduceMotion)
            }
            self.animator = animator
            animator.addCompletion { [weak self] position in
                guard let self, position == .end, self.transitionID == id,
                      self.controller.unlockTransitionID == id, !self.controller.isCovered else { return }
                self.cancelTransition()
                self.revealContent()
            }
            animator.startAnimation()
        }

        private func prepareTransitionIfNeeded() {
            let awaitsReveal = controller.isLocked ||
                (controller.unlockTransitionID != nil && controller.unlockTransitionID != handledUnlockID)
            guard let cover, controller.settings.isEnabled, awaitsReveal,
                  controller.phase != .background, controller.protectedDataAvailable else {
                preloader.discard()
                return
            }
            _ = preloader.prepare(in: cover, ship: controller.settings.unlockShip,
                                  reduceMotion: UIAccessibility.isReduceMotionEnabled, color: controller.settings.unlockColor)
        }

        #if HANGAR_BENCHMARKS
        @objc private func finishPreview() {
            guard transitionID == controller.unlockTransitionID, !controller.isCovered else { return }
            cancelTransition(); revealContent()
        }
        #endif

        private func cancelTransition() {
            if animator?.state == .active { animator?.stopAnimation(true) }
            animator = nil
            transitionView?.removeFromSuperview(); transitionView = nil; transitionID = nil
        }

        private func revealContent() {
            guard let baseWindow else { return }
            preloader.discard()
            UIView.performWithoutAnimation {
                let wasKey = cover?.isKeyWindow == true
                cover?.isHidden = true
                baseWindow.accessibilityElementsHidden = originalAccessibilityHidden
                baseWindow.isUserInteractionEnabled = originalInteraction
                if wasKey && !baseWindow.isHidden { baseWindow.makeKey() }
            }
            if let id = controller.unlockTransitionID {
                controller.completeUnlockTransition(id)
            }
        }

        func detach() {
            NotificationCenter.default.removeObserver(self)
            cancelTransition()
            preloader.discard()
            controller.detach()
            let wasKey = cover?.isKeyWindow == true
            cover?.isHidden = true
            if let baseWindow {
                baseWindow.accessibilityElementsHidden = originalAccessibilityHidden
                baseWindow.isUserInteractionEnabled = originalInteraction
                if wasKey && scene?.activationState == .foregroundActive && !baseWindow.isHidden { baseWindow.makeKey() }
            }
            cover?.rootViewController = nil
            cover = nil; host = nil; scene = nil; baseWindow = nil
            handledUnlockID = nil
        }
    }
}
