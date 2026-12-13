import UIKit
import WebKit
import LocalAuthentication
import SafariServices
import UserNotifications
import EventKit
import Capacitor

// MARK: - Brand Configuration (Injected at build time per brand & role)

struct ClinicIOSBrandConfig {
    static let appTitle = "__APP_TITLE__"
    static let subtitle = "__APP_SUBTITLE__"
    static let homeURL = "__HOME_URL__"
    static let bookingURL = "__BOOKING_URL__"
    static let recordsURL = "__RECORDS_URL__"
    static let servicesURL = "__SERVICES_URL__"
    static let phoneURL = "__PHONE_URL__"
    static let brandHex = "__BRAND_HEX__"
    static let accentHex = "__ACCENT_HEX__"
    static let isStaff = __IS_STAFF__
}

// MARK: - Color Helper

private extension UIColor {
    convenience init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r = CGFloat((int >> 16) & 0xFF) / 255.0
        let g = CGFloat((int >> 8) & 0xFF) / 255.0
        let b = CGFloat(int & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b, alpha: 1.0)
    }
}

// MARK: - iOS 26 Liquid Glass Material Helper (Safe fallback for iOS 17/18)

private func makeLiquidGlassEffect(fallback: UIBlurEffect.Style = .systemUltraThinMaterial) -> UIVisualEffect {
    if #available(iOS 26.0, *),
       let glassType = NSClassFromString("UIGlassEffect") as? NSObject.Type {
        let instance = glassType.init()
        if let effect = instance as? UIVisualEffect {
            if effect.responds(to: Selector(("setInteractive:"))) {
                effect.setValue(true, forKey: "interactive")
            }
            return effect
        }
    }
    return UIBlurEffect(style: fallback)
}

// MARK: - Native Haptics Engine

final class ClinicHaptics {
    static func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .light) {
        let gen = UIImpactFeedbackGenerator(style: style)
        gen.prepare()
        gen.impactOccurred()
    }

    static func selection() {
        let gen = UISelectionFeedbackGenerator()
        gen.prepare()
        gen.selectionChanged()
    }

    static func notify(_ type: UINotificationFeedbackGenerator.FeedbackType) {
        let gen = UINotificationFeedbackGenerator()
        gen.prepare()
        gen.notificationOccurred(type)
    }
}

// MARK: - Native iOS 26 Experience Manager

final class ClinicNativeExperience: NSObject, WKScriptMessageHandler, UIScrollViewDelegate {
    static let shared = ClinicNativeExperience()

    private weak var window: UIWindow?
    private weak var bridgeVC: CAPBridgeViewController?
    private weak var webView: WKWebView?

    private var glassDock: UIVisualEffectView?
    private var backButton: UIButton?
    private var lockButton: UIButton?
    private var refreshControl: UIRefreshControl?

    private var lockOverlay: UIView?
    private var isAuthenticating = false
    private var isUnlocked = false
    private var backgroundTimestamp: Date?
    private let graceInterval: TimeInterval = 30.0
    private var pendingShortcutType: String?
    private var lastScrollOffsetY: CGFloat = 0
    private var isDockHidden = false
    private var attached = false

    private let biometricEnabledKey = "clinic_biometric_lock_enabled_v1"

    var isBiometricLockEnabled: Bool {
        get {
            if UserDefaults.standard.object(forKey: biometricEnabledKey) == nil {
                return true // Enabled by default for both Patients & Staff
            }
            return UserDefaults.standard.bool(forKey: biometricEnabledKey)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: biometricEnabledKey)
            updateLockButtonAppearance()
        }
    }

    // MARK: - Lifecycle Attachment

    func attach(to bridgeVC: CAPBridgeViewController) {
        self.bridgeVC = bridgeVC
        DispatchQueue.main.async { [weak self] in
            self?.tryAttachToBridge(retries: 20)
        }
    }

    func attach(to window: UIWindow?) {
        guard let window = window else { return }
        self.window = window

        DispatchQueue.main.async { [weak self] in
            self?.tryAttachToBridge(retries: 20)
        }
    }

    private func activeKeyWindow() -> UIWindow? {
        if let w = self.window { return w }
        if let w = self.bridgeVC?.view.window { return w }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.flatMap { $0.windows }.first(where: { $0.isKeyWindow }) ?? scenes.flatMap { $0.windows }.first
    }

    private func findCAPBridge(in vc: UIViewController?) -> CAPBridgeViewController? {
        if let cap = vc as? CAPBridgeViewController { return cap }
        for child in vc?.children ?? [] {
            if let found = findCAPBridge(in: child) { return found }
        }
        return nil
    }

    private func tryAttachToBridge(retries: Int) {
        guard !attached else { return }
        let candidate = self.bridgeVC ?? findCAPBridge(in: activeKeyWindow()?.rootViewController)
        guard let root = candidate,
              let wv = root.webView else {
            if retries > 0 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                    self?.tryAttachToBridge(retries: retries - 1)
                }
            }
            return
        }
        if self.window == nil { self.window = activeKeyWindow() }

        attached = true
        self.bridgeVC = root
        self.webView = wv

        configureWebView(wv)
        installLiquidGlassDock(in: root.view)
        observeSystemEvents()

        if isBiometricLockEnabled && !isUnlocked {
            showPrivacyLock(promptBiometrics: true)
        }

        if let pending = pendingShortcutType {
            pendingShortcutType = nil
            handleShortcut(type: pending)
        }
    }

    // MARK: - WebView Native Enhancements

    private func configureWebView(_ wv: WKWebView) {
        let brandColor = UIColor(hex: ClinicIOSBrandConfig.brandHex)

        // Native 120Hz iOS swipe back/forward navigation
        wv.allowsBackForwardNavigationGestures = true
        wv.scrollView.decelerationRate = .normal
        wv.scrollView.delegate = self
        wv.backgroundColor = brandColor
        wv.scrollView.backgroundColor = brandColor

        // Native Pull-to-Refresh
        let rc = UIRefreshControl()
        rc.tintColor = UIColor(hex: ClinicIOSBrandConfig.accentHex)
        rc.addTarget(self, action: #selector(handlePullToRefresh(_:)), for: .valueChanged)
        wv.scrollView.refreshControl = rc
        self.refreshControl = rc

        // Register JS <-> Native iOS Bridge
        let contentController = wv.configuration.userContentController
        contentController.removeScriptMessageHandler(forName: "ClinicNativeIOS")
        contentController.add(self, name: "ClinicNativeIOS")

        let bridgeJS = """
        (function() {
          if (window.ClinicNativeIOS) return;
          function post(action, payload) {
            try {
              window.webkit.messageHandlers.ClinicNativeIOS.postMessage({ action: action, payload: payload || {} });
            } catch (e) {}
          }
          window.ClinicNativeIOS = {
            platform: 'ios',
            liquidGlass: true,
            haptic: function(style) { post('haptic', { style: style || 'light' }); },
            share: function(opts) { post('share', opts || {}); },
            openExternal: function(url) { post('openExternal', { url: url }); },
            scheduleReminder: function(opts) { post('scheduleReminder', opts || {}); },
            addToCalendar: function(opts) { post('addToCalendar', opts || {}); },
            toggleBiometric: function() { post('toggleBiometric', {}); },
            lockNow: function() { post('lockNow', {}); }
          };
          // Subtle native haptic feedback on primary buttons & tabs
          document.addEventListener('click', function(ev) {
            var el = ev.target && ev.target.closest ? ev.target.closest('button, a[role="tab"], .btn, [data-haptic]') : null;
            if (!el) return;
            var style = el.getAttribute('data-haptic') || 'light';
            post('haptic', { style: style });
          }, { passive: true });
        })();
        """
        let script = WKUserScript(source: bridgeJS, injectionTime: .atDocumentStart, forMainFrameOnly: false)
        contentController.addUserScript(script)
    }

    @objc private func handlePullToRefresh(_ sender: UIRefreshControl) {
        ClinicHaptics.impact(.medium)
        webView?.reload()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
            sender.endRefreshing()
        }
    }

    // MARK: - Floating iOS 26 Liquid Glass Capsule

    private func installLiquidGlassDock(in parentView: UIView) {
        glassDock?.removeFromSuperview()

        let effect = makeLiquidGlassEffect(fallback: .systemUltraThinMaterial)
        let dock = UIVisualEffectView(effect: effect)
        dock.translatesAutoresizingMaskIntoConstraints = false
        dock.layer.cornerRadius = 23
        dock.layer.cornerCurve = .continuous
        dock.clipsToBounds = true
        dock.semanticContentAttribute = .forceRightToLeft

        // Specular glass edge highlight for depth & contrast
        dock.layer.borderWidth = 0.75
        dock.layer.borderColor = UIColor.white.withAlphaComponent(0.28).cgColor

        if UIAccessibility.isReduceTransparencyEnabled {
            dock.backgroundColor = UIColor(hex: ClinicIOSBrandConfig.brandHex).withAlphaComponent(0.94)
        }

        let stack = UIStackView()
        stack.axis = .horizontal
        stack.alignment = .center
        stack.distribution = .equalSpacing
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.semanticContentAttribute = .forceRightToLeft

        let btnBack = makeGlassIconButton(symbol: "chevron.forward", label: "بازگشت", action: #selector(didTapBack))
        let btnHome = makeGlassIconButton(symbol: "house.fill", label: "صفحه اصلی", action: #selector(didTapHome))
        let btnLock = makeGlassIconButton(symbol: "faceid", label: "قفل Face ID", action: #selector(didTapLock))
        let btnShare = makeGlassIconButton(symbol: "square.and.arrow.up", label: "اشتراک‌گذاری", action: #selector(didTapShare))

        // Long press on Face ID button toggles biometric lock ON/OFF
        let longPress = UILongPressGestureRecognizer(target: self, action: #selector(didLongPressLock(_:)))
        longPress.minimumPressDuration = 0.55
        btnLock.addGestureRecognizer(longPress)

        self.backButton = btnBack
        self.lockButton = btnLock
        updateLockButtonAppearance()

        [btnBack, btnHome, btnLock, btnShare].forEach { stack.addArrangedSubview($0) }
        dock.contentView.addSubview(stack)

        // Wrap in shadow container so outer shadow isn't clipped
        parentView.addSubview(dock)
        NSLayoutConstraint.activate([
            dock.centerXAnchor.constraint(equalTo: parentView.centerXAnchor),
            dock.bottomAnchor.constraint(equalTo: parentView.safeAreaLayoutGuide.bottomAnchor, constant: -10),
            dock.heightAnchor.constraint(equalToConstant: 46),

            stack.leadingAnchor.constraint(equalTo: dock.contentView.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: dock.contentView.trailingAnchor, constant: -12),
            stack.topAnchor.constraint(equalTo: dock.contentView.topAnchor),
            stack.bottomAnchor.constraint(equalTo: dock.contentView.bottomAnchor)
        ])

        self.glassDock = dock
    }

    private func makeGlassIconButton(symbol: String, label: String, action: Selector) -> UIButton {
        let btn = UIButton(type: .system)
        let cfg = UIImage.SymbolConfiguration(pointSize: 16, weight: .semibold)
        btn.setImage(UIImage(systemName: symbol, withConfiguration: cfg), for: .normal)
        btn.tintColor = UIColor.label
        btn.accessibilityLabel = label
        btn.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            btn.widthAnchor.constraint(equalToConstant: 40),
            btn.heightAnchor.constraint(equalToConstant: 38)
        ])
        btn.addTarget(self, action: action, for: .touchUpInside)
        return btn
    }

    private func updateLockButtonAppearance() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self, let btn = self.lockButton else { return }
            let enabled = self.isBiometricLockEnabled
            let cfg = UIImage.SymbolConfiguration(pointSize: 16, weight: .semibold)
            let name = enabled ? "faceid" : "lock.open"
            btn.setImage(UIImage(systemName: name, withConfiguration: cfg), for: .normal)
            btn.tintColor = enabled ? UIColor(hex: ClinicIOSBrandConfig.accentHex) : UIColor.secondaryLabel
        }
    }

    private func setDockHidden(_ hidden: Bool) {
        guard isDockHidden != hidden, let dock = glassDock else { return }
        isDockHidden = hidden
        UIView.animate(
            withDuration: 0.34,
            delay: 0,
            usingSpringWithDamping: 0.82,
            initialSpringVelocity: 0.4,
            options: [.allowUserInteraction, .beginFromCurrentState]
        ) {
            dock.alpha = hidden ? 0.0 : 1.0
            dock.transform = hidden ? CGAffineTransform(translationX: 0, y: 28).scaledBy(x: 0.92, y: 0.92) : .identity
        }
    }

    // MARK: - Dock Actions

    @objc private func didTapBack() {
        guard let wv = webView else { return }
        if wv.canGoBack {
            ClinicHaptics.impact(.light)
            wv.goBack()
        } else {
            ClinicHaptics.notify(.warning)
        }
    }

    @objc private func didTapHome() {
        ClinicHaptics.selection()
        loadURLString(ClinicIOSBrandConfig.homeURL)
    }

    @objc private func didTapLock() {
        ClinicHaptics.impact(.medium)
        if isBiometricLockEnabled {
            isUnlocked = false
            showPrivacyLock(promptBiometrics: true)
        } else {
            isBiometricLockEnabled = true
            showToast("قفل Face ID فعال شد")
        }
    }

    @objc private func didLongPressLock(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began else { return }
        ClinicHaptics.notify(.success)
        isBiometricLockEnabled.toggle()
        showToast(isBiometricLockEnabled ? "قفل Face ID فعال شد" : "قفل Face ID غیرفعال شد")
    }

    @objc private func didTapShare() {
        ClinicHaptics.impact(.light)
        let currentURL = webView?.url?.absoluteString ?? ClinicIOSBrandConfig.homeURL
        presentShareSheet(title: ClinicIOSBrandConfig.appTitle, text: ClinicIOSBrandConfig.subtitle, urlString: currentURL)
    }

    // MARK: - Scroll & Keyboard Awareness

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        let y = scrollView.contentOffset.y
        let delta = y - lastScrollOffsetY
        if y <= 12 {
            setDockHidden(false)
        } else if delta > 14 {
            setDockHidden(true)
        } else if delta < -14 {
            setDockHidden(false)
        }
        lastScrollOffsetY = y
        backButton?.alpha = (webView?.canGoBack ?? false) ? 1.0 : 0.35
    }

    private func observeSystemEvents() {
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(keyboardWillShow), name: UIResponder.keyboardWillShowNotification, object: nil)
        nc.addObserver(self, selector: #selector(keyboardWillHide), name: UIResponder.keyboardWillHideNotification, object: nil)
        nc.addObserver(self, selector: #selector(accessibilityChanged), name: UIAccessibility.reduceTransparencyStatusDidChangeNotification, object: nil)
    }

    @objc private func keyboardWillShow() { setDockHidden(true) }
    @objc private func keyboardWillHide() { setDockHidden(false) }
    @objc private func accessibilityChanged() {
        if let parent = bridgeVC?.view {
            installLiquidGlassDock(in: parent)
        }
    }

    // MARK: - Native Face ID / Touch ID Privacy Shield

    func appWillResignActive() {
        guard isBiometricLockEnabled else { return }
        backgroundTimestamp = Date()
        showPrivacyLock(promptBiometrics: false)
    }

    func appDidBecomeActive() {
        guard isBiometricLockEnabled else {
            removePrivacyLock(animated: true)
            return
        }
        if let ts = backgroundTimestamp, Date().timeIntervalSince(ts) < graceInterval, isUnlocked {
            // Grace period for SMS OTP switching: remove shield without re-prompting
            backgroundTimestamp = nil
            removePrivacyLock(animated: true)
            return
        }
        if lockOverlay != nil {
            authenticateWithBiometrics()
        }
    }

    private func showPrivacyLock(promptBiometrics: Bool) {
        guard let window = activeKeyWindow() else { return }
        if lockOverlay != nil {
            if promptBiometrics { authenticateWithBiometrics() }
            return
        }

        let overlay = UIView(frame: window.bounds)
        overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        overlay.backgroundColor = UIColor(hex: ClinicIOSBrandConfig.brandHex).withAlphaComponent(0.35)

        let blur = UIVisualEffectView(effect: makeLiquidGlassEffect(fallback: .systemUltraThinMaterialDark))
        blur.frame = overlay.bounds
        blur.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        overlay.addSubview(blur)

        let card = UIVisualEffectView(effect: makeLiquidGlassEffect(fallback: .systemThinMaterialDark))
        card.translatesAutoresizingMaskIntoConstraints = false
        card.layer.cornerRadius = 30
        card.layer.cornerCurve = .continuous
        card.clipsToBounds = true
        card.layer.borderWidth = 0.8
        card.layer.borderColor = UIColor.white.withAlphaComponent(0.25).cgColor

        let stack = UIStackView()
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false

        let iconCfg = UIImage.SymbolConfiguration(pointSize: 44, weight: .light)
        let iconView = UIImageView(image: UIImage(systemName: "faceid", withConfiguration: iconCfg))
        iconView.tintColor = UIColor(hex: ClinicIOSBrandConfig.accentHex)

        let titleLbl = UILabel()
        titleLbl.text = ClinicIOSBrandConfig.appTitle
        titleLbl.font = .systemFont(ofSize: 20, weight: .bold)
        titleLbl.textColor = .white
        titleLbl.textAlignment = .center

        let subLbl = UILabel()
        subLbl.text = "برای حفظ محرمانگی اطلاعات پزشکی، با Face ID وارد شوید"
        subLbl.font = .systemFont(ofSize: 13.5, weight: .regular)
        subLbl.textColor = UIColor.white.withAlphaComponent(0.82)
        subLbl.textAlignment = .center
        subLbl.numberOfLines = 0

        let unlockBtn = UIButton(type: .system)
        unlockBtn.setTitle("  بازگشایی با Face ID  ", for: .normal)
        unlockBtn.titleLabel?.font = .systemFont(ofSize: 15.5, weight: .semibold)
        unlockBtn.setTitleColor(.white, for: .normal)
        unlockBtn.backgroundColor = UIColor(hex: ClinicIOSBrandConfig.brandHex)
        unlockBtn.layer.cornerRadius = 18
        unlockBtn.layer.cornerCurve = .continuous
        unlockBtn.contentEdgeInsets = UIEdgeInsets(top: 13, left: 24, bottom: 13, right: 24)
        unlockBtn.addTarget(self, action: #selector(didTapUnlockButton), for: .touchUpInside)

        [iconView, titleLbl, subLbl, unlockBtn].forEach { stack.addArrangedSubview($0) }
        card.contentView.addSubview(stack)
        overlay.addSubview(card)

        NSLayoutConstraint.activate([
            card.centerXAnchor.constraint(equalTo: overlay.centerXAnchor),
            card.centerYAnchor.constraint(equalTo: overlay.centerYAnchor),
            card.widthAnchor.constraint(lessThanOrEqualToConstant: 320),
            card.leadingAnchor.constraint(greaterThanOrEqualTo: overlay.leadingAnchor, constant: 28),
            card.trailingAnchor.constraint(lessThanOrEqualTo: overlay.trailingAnchor, constant: -28),

            stack.topAnchor.constraint(equalTo: card.contentView.topAnchor, constant: 28),
            stack.bottomAnchor.constraint(equalTo: card.contentView.bottomAnchor, constant: -26),
            stack.leadingAnchor.constraint(equalTo: card.contentView.leadingAnchor, constant: 22),
            stack.trailingAnchor.constraint(equalTo: card.contentView.trailingAnchor, constant: -22)
        ])

        window.addSubview(overlay)
        self.lockOverlay = overlay

        if promptBiometrics {
            authenticateWithBiometrics()
        }
    }

    @objc private func didTapUnlockButton() {
        ClinicHaptics.impact(.light)
        authenticateWithBiometrics()
    }

    private func authenticateWithBiometrics() {
        guard !isAuthenticating else { return }
        isAuthenticating = true

        let ctx = LAContext()
        ctx.localizedFallbackTitle = "رمز گوشی"
        let reason = "احراز هویت برای ورود امن به \(ClinicIOSBrandConfig.appTitle)"

        var error: NSError?
        if ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) {
            ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { [weak self] success, _ in
                DispatchQueue.main.async {
                    self?.isAuthenticating = false
                    if success {
                        ClinicHaptics.notify(.success)
                        self?.isUnlocked = true
                        self?.backgroundTimestamp = nil
                        self?.removePrivacyLock(animated: true)
                    } else {
                        ClinicHaptics.notify(.error)
                    }
                }
            }
        } else {
            // Device has no passcode/biometrics enrolled — never lock user out
            DispatchQueue.main.async { [weak self] in
                self?.isAuthenticating = false
                self?.isUnlocked = true
                self?.removePrivacyLock(animated: true)
            }
        }
    }

    private func removePrivacyLock(animated: Bool) {
        guard let overlay = lockOverlay else { return }
        self.lockOverlay = nil
        if animated {
            UIView.animate(withDuration: 0.28, animations: {
                overlay.alpha = 0
            }) { _ in
                overlay.removeFromSuperview()
            }
        } else {
            overlay.removeFromSuperview()
        }
    }

    // MARK: - Home Screen Quick Actions

    func handleShortcut(type: String) {
        if !attached {
            pendingShortcutType = type
            return
        }
        ClinicHaptics.impact(.medium)
        switch type {
        case "clinic.booking":
            loadURLString(ClinicIOSBrandConfig.bookingURL)
        case "clinic.records":
            loadURLString(ClinicIOSBrandConfig.recordsURL)
        case "clinic.services":
            loadURLString(ClinicIOSBrandConfig.servicesURL)
        case "clinic.call":
            if let url = URL(string: ClinicIOSBrandConfig.phoneURL) {
                UIApplication.shared.open(url)
            }
        default:
            loadURLString(ClinicIOSBrandConfig.homeURL)
        }
    }

    private func loadURLString(_ urlString: String) {
        guard let url = URL(string: urlString) else { return }
        webView?.load(URLRequest(url: url))
    }

    // MARK: - JS Bridge Handler

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let dict = message.body as? [String: Any],
              let action = dict["action"] as? String else { return }
        let payload = dict["payload"] as? [String: Any] ?? [:]

        switch action {
        case "haptic":
            let style = payload["style"] as? String ?? "light"
            switch style {
            case "medium": ClinicHaptics.impact(.medium)
            case "heavy": ClinicHaptics.impact(.heavy)
            case "selection": ClinicHaptics.selection()
            case "success": ClinicHaptics.notify(.success)
            case "warning": ClinicHaptics.notify(.warning)
            case "error": ClinicHaptics.notify(.error)
            default: ClinicHaptics.impact(.light)
            }

        case "share":
            let title = payload["title"] as? String ?? ClinicIOSBrandConfig.appTitle
            let text = payload["text"] as? String ?? ""
            let url = payload["url"] as? String ?? (webView?.url?.absoluteString ?? ClinicIOSBrandConfig.homeURL)
            presentShareSheet(title: title, text: text, urlString: url)

        case "openExternal":
            if let urlStr = payload["url"] as? String, let url = URL(string: urlStr) {
                if url.scheme == "http" || url.scheme == "https" {
                    let safari = SFSafariViewController(url: url)
                    safari.preferredControlTintColor = UIColor(hex: ClinicIOSBrandConfig.brandHex)
                    bridgeVC?.present(safari, animated: true)
                } else {
                    UIApplication.shared.open(url)
                }
            }

        case "scheduleReminder":
            scheduleLocalReminder(payload: payload)

        case "addToCalendar":
            addEventToAppleCalendar(payload: payload)

        case "toggleBiometric":
            isBiometricLockEnabled.toggle()
            showToast(isBiometricLockEnabled ? "قفل Face ID فعال شد" : "قفل Face ID غیرفعال شد")

        case "lockNow":
            isUnlocked = false
            showPrivacyLock(promptBiometrics: true)

        default:
            break
        }
    }

    // MARK: - Share Sheet, Local Reminder & Apple Calendar

    private func presentShareSheet(title: String, text: String, urlString: String) {
        var items: [Any] = []
        if !text.isEmpty { items.append("\(title)\n\(text)") } else { items.append(title) }
        if let url = URL(string: urlString) { items.append(url) }
        let vc = UIActivityViewController(activityItems: items, applicationActivities: nil)
        vc.popoverPresentationController?.sourceView = glassDock ?? bridgeVC?.view
        bridgeVC?.present(vc, animated: true)
    }

    private func scheduleLocalReminder(payload: [String: Any]) {
        let id = payload["id"] as? String ?? UUID().uuidString
        let title = payload["title"] as? String ?? ClinicIOSBrandConfig.appTitle
        let body = payload["body"] as? String ?? "یادآوری نوبت مطب شما"
        let tsMs = payload["timestampMs"] as? Double ?? (Date().timeIntervalSince1970 * 1000 + 3600_000)
        let fireDate = Date(timeIntervalSince1970: tsMs / 1000.0)
        let interval = max(5, fireDate.timeIntervalSinceNow)

        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound, .badge]) { [weak self] granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
            let req = UNNotificationRequest(identifier: "clinic.reminder.\(id)", content: content, trigger: trigger)
            center.add(req) { err in
                if err == nil {
                    DispatchQueue.main.async {
                        ClinicHaptics.notify(.success)
                        self?.showToast("یادآور نوبت روی گوشی ثبت شد")
                    }
                }
            }
        }
    }

    private func addEventToAppleCalendar(payload: [String: Any]) {
        let store = EKEventStore()
        let title = payload["title"] as? String ?? "نوبت \(ClinicIOSBrandConfig.appTitle)"
        let notes = payload["notes"] as? String ?? ""
        let location = payload["location"] as? String ?? ""
        let startMs = payload["startMs"] as? Double ?? (Date().timeIntervalSince1970 * 1000 + 86400_000)
        let endMs = payload["endMs"] as? Double ?? (startMs + 3600_000)

        let saveBlock: (Bool) -> Void = { [weak self] granted in
            guard granted else { return }
            let event = EKEvent(eventStore: store)
            event.title = title
            event.notes = notes
            event.location = location
            event.startDate = Date(timeIntervalSince1970: startMs / 1000.0)
            event.endDate = Date(timeIntervalSince1970: endMs / 1000.0)
            event.calendar = store.defaultCalendarForNewEvents
            event.addAlarm(EKAlarm(relativeOffset: -7200)) // 2 hours before
            do {
                try store.save(event, span: .thisEvent)
                DispatchQueue.main.async {
                    ClinicHaptics.notify(.success)
                    self?.showToast("نوبت به تقویم آیفون اضافه شد")
                }
            } catch {
                DispatchQueue.main.async {
                    ClinicHaptics.notify(.error)
                }
            }
        }

        if #available(iOS 17.0, *) {
            store.requestWriteOnlyAccessToEvents { granted, _ in saveBlock(granted) }
        } else {
            store.requestAccess(to: .event) { granted, _ in saveBlock(granted) }
        }
    }

    // MARK: - Subtle Liquid Glass Toast

    private func showToast(_ text: String) {
        guard let parent = bridgeVC?.view else { return }
        let toast = UIVisualEffectView(effect: makeLiquidGlassEffect(fallback: .systemThinMaterialDark))
        toast.translatesAutoresizingMaskIntoConstraints = false
        toast.layer.cornerRadius = 18
        toast.layer.cornerCurve = .continuous
        toast.clipsToBounds = true
        toast.alpha = 0

        let lbl = UILabel()
        lbl.text = text
        lbl.font = .systemFont(ofSize: 13.5, weight: .semibold)
        lbl.textColor = .label
        lbl.textAlignment = .center
        lbl.translatesAutoresizingMaskIntoConstraints = false

        toast.contentView.addSubview(lbl)
        parent.addSubview(toast)

        NSLayoutConstraint.activate([
            toast.centerXAnchor.constraint(equalTo: parent.centerXAnchor),
            toast.topAnchor.constraint(equalTo: parent.safeAreaLayoutGuide.topAnchor, constant: 14),
            lbl.topAnchor.constraint(equalTo: toast.contentView.topAnchor, constant: 10),
            lbl.bottomAnchor.constraint(equalTo: toast.contentView.bottomAnchor, constant: -10),
            lbl.leadingAnchor.constraint(equalTo: toast.contentView.leadingAnchor, constant: 18),
            lbl.trailingAnchor.constraint(equalTo: toast.contentView.trailingAnchor, constant: -18)
        ])

        UIView.animate(withDuration: 0.25) { toast.alpha = 1 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
            UIView.animate(withDuration: 0.25, animations: { toast.alpha = 0 }) { _ in
                toast.removeFromSuperview()
            }
        }
    }
}
