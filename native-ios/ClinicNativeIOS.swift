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

private func makeLiquidGlassEffect(fallback: UIBlurEffect.Style = .systemChromeMaterial, interactive: Bool = false) -> UIVisualEffect {
    if #available(iOS 26.0, *),
       let glassType = NSClassFromString("UIGlassEffect") as? NSObject.Type {
        let instance = glassType.init()
        if let effect = instance as? UIVisualEffect {
            if interactive && effect.responds(to: Selector(("setInteractive:"))) {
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

// MARK: - Tab Model

private struct NativeTabItem: Equatable {
    let index: Int
    let label: String
    let badge: String
    let active: Bool
}

// MARK: - Native iOS 26 Experience Manager

final class ClinicNativeExperience: NSObject, WKScriptMessageHandler, UNUserNotificationCenterDelegate {
    static let shared = ClinicNativeExperience()

    private weak var window: UIWindow?
    private weak var bridgeVC: CAPBridgeViewController?
    private weak var webView: WKWebView?

    // Real iOS 26 Liquid Glass Tab Bar (replaces HTML bottom bar — ZERO overlap!)
    private var tabBarShadow: UIView?
    private var tabBarGlass: UIVisualEffectView?
    private var tabStack: UIStackView?
    private var activePill: UIView?
    private var tabButtons: [UIControl] = []
    private var currentTabs: [NativeTabItem] = []
    private var isKeyboardVisible = false
    private var isOverlayOpen = false
    private let notifRequestedKey = "clinic_notif_requested_v1"
    private let widgetSnapshotKey = "clinic_widget_snapshot_v1"

    private var refreshControl: UIRefreshControl?
    private var lockOverlay: UIView?
    private var isAuthenticating = false
    private var isUnlocked = false
    private var backgroundTimestamp: Date?
    private let graceInterval: TimeInterval = 30.0
    private var pendingShortcutType: String?
    private var attached = false

    private let biometricEnabledKey = "clinic_biometric_lock_enabled_v1"

    var isBiometricLockEnabled: Bool {
        get {
            if UserDefaults.standard.object(forKey: biometricEnabledKey) == nil {
                return true
            }
            return UserDefaults.standard.bool(forKey: biometricEnabledKey)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: biometricEnabledKey)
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

        UNUserNotificationCenter.current().delegate = self
        configureWebView(wv, rootView: root.view)
        observeSystemEvents()
        requestNotificationPermissionIfNeeded()

        if isBiometricLockEnabled && !isUnlocked {
            showPrivacyLock(promptBiometrics: true)
        }

        if let pending = pendingShortcutType {
            pendingShortcutType = nil
            handleShortcut(type: pending)
        }
    }

    // MARK: - Edge-to-Edge WebView & Native Liquid Glass Tab Sync

    private func configureWebView(_ wv: WKWebView, rootView: UIView) {
        let lightSurface = UIColor(hex: ClinicIOSBrandConfig.brandHex == "#1E4D3F" ? "#FAF6F2" : "#F7F9F7")

        // Lock initial interface style to .light so status bar clock/battery are always dark & readable on light clinic UI
        bridgeVC?.overrideUserInterfaceStyle = .light
        activeKeyWindow()?.overrideUserInterfaceStyle = .light

        // True edge-to-edge (ZERO green top/bottom bars!)
        rootView.backgroundColor = lightSurface
        wv.isOpaque = false
        wv.backgroundColor = lightSurface
        wv.scrollView.backgroundColor = lightSurface
        wv.scrollView.contentInsetAdjustmentBehavior = .never

        // Native 120Hz iOS swipe back/forward navigation
        wv.allowsBackForwardNavigationGestures = true
        wv.scrollView.decelerationRate = .normal

        // Native Pull-to-Refresh
        let rc = UIRefreshControl()
        rc.tintColor = UIColor(hex: ClinicIOSBrandConfig.brandHex)
        rc.addTarget(self, action: #selector(handlePullToRefresh(_:)), for: .valueChanged)
        wv.scrollView.refreshControl = rc
        self.refreshControl = rc

        // Register JS <-> Native iOS Bridge
        let contentController = wv.configuration.userContentController
        contentController.removeScriptMessageHandler(forName: "ClinicNativeIOS")
        contentController.add(self, name: "ClinicNativeIOS")

        let bridgeJS = """
        (function() {
          if (window.__clinicNativeIOSBooted) return;
          window.__clinicNativeIOSBooted = true;

          function post(action, payload) {
            try {
              window.webkit.messageHandlers.ClinicNativeIOS.postMessage({ action: action, payload: payload || {} });
            } catch (e) {}
          }

          window.ClinicNativeIOS = {
            platform: 'ios',
            version: '1.0.19',
            liquidGlass: true,
            haptic: function(style) { post('haptic', { style: style || 'light' }); },
            share: function(opts) { post('share', opts || {}); },
            openExternal: function(url) { post('openExternal', { url: url }); },
            requestNotifications: function() { post('requestNotifications', {}); },
            notify: function(opts) { post('notify', opts || {}); },
            setBadge: function(count) { post('setBadge', { count: Number(count) || 0 }); },
            saveWidgetSnapshot: function(data) { post('saveWidgetSnapshot', data || {}); },
            scheduleReminder: function(opts) { post('scheduleReminder', opts || {}); },
            addToCalendar: function(opts) { post('addToCalendar', opts || {}); },
            toggleBiometric: function() { post('toggleBiometric', {}); },
            lockNow: function() { post('lockNow', {}); }
          };

          // Sync page background color to native WebView so safe areas & status bar NEVER clash
          var lastBg = '';
          function syncPageSurface() {
            try {
              var bg = getComputedStyle(document.body).backgroundColor;
              if (!bg || bg === 'rgba(0, 0, 0, 0)' || bg === 'transparent') {
                bg = getComputedStyle(document.documentElement).backgroundColor;
              }
              if (bg && bg !== lastBg && bg !== 'rgba(0, 0, 0, 0)') {
                lastBg = bg;
                post('syncSurface', { bg: bg });
              }
            } catch (e) {}
          }

          // Auto-discover the page's fixed bottom tab bar and mirror it in real iOS 26 Liquid Glass
          var activeNavEl = null;
          var activeNavItems = [];
          var lastTabSignature = '';
          var lastOverlayState = false;
          var lastSyncedBadge = -1;

          function hasOpenOverlay() {
            try {
              var els = document.querySelectorAll('.dlg:not([hidden]), .pal:not([hidden]), .msh.on, .sheet.open, .sheet.on, #atMoreSheet.open, #atMoreSheet.on, [role="dialog"]:not([hidden])');
              for (var i = 0; i < els.length; i++) {
                var cs = getComputedStyle(els[i]);
                if (cs.display !== 'none' && cs.visibility !== 'hidden' && parseFloat(cs.opacity || '1') > 0.05) {
                  return true;
                }
              }
            } catch (e) {}
            return false;
          }

          function parsePersianDigits(str) {
            if (!str) return 0;
            var norm = String(str).replace(/[۰-۹]/g, function(d) { return String('۰۱۲۳۴۵۶۷۸۹'.indexOf(d)); }).replace(/[^0-9]/g, '');
            return parseInt(norm, 10) || 0;
          }

          function findBottomNav() {
            var vh = window.innerHeight || 800;
            var candidates = document.querySelectorAll('#atMobDock, nav, .bnav, .mseg, .tabbar, [role="tablist"], footer');
            var best = null;
            for (var i = 0; i < candidates.length; i++) {
              var el = candidates[i];
              if (el.hasAttribute('data-no-native-tabbar') && el.id !== 'atMobDock') continue;
              var cs = getComputedStyle(el);
              if (cs.display === 'none') continue;
              if (cs.position !== 'fixed' && cs.position !== 'sticky') continue;
              var rect = el.getBoundingClientRect();
              if (rect.height < 40 || rect.height > 120) continue;
              if (rect.bottom < vh - 40) continue;
              if (rect.width < window.innerWidth * 0.6) continue;
              var items = el.querySelectorAll('button, a');
              var visibleItems = [];
              for (var j = 0; j < items.length; j++) {
                var it = items[j];
                var ics = getComputedStyle(it);
                if (ics.display !== 'none') {
                  visibleItems.push(it);
                }
              }
              if (visibleItems.length >= 3 && visibleItems.length <= 6) {
                best = { el: el, items: visibleItems };
                break;
              }
            }
            return best;
          }

          function extractTabInfo(el, idx) {
            var badge = '';
            var badgeEl = el.querySelector('.badge, .bdg, .cnt, .dot, [data-badge], sup, .num');
            if (badgeEl) {
              var bt = (badgeEl.textContent || '').trim();
              if (bt && bt !== '0' && bt !== '۰') badge = bt;
            }
            var clone = el.cloneNode(true);
            var badges = clone.querySelectorAll('.badge, .bdg, .cnt, .dot, [data-badge], sup, .num, svg');
            for (var k = 0; k < badges.length; k++) badges[k].remove();
            var label = (clone.textContent || '').replace(/\\s+/g, ' ').trim();
            if (!label) label = (el.getAttribute('aria-label') || '').trim();
            var cls = (el.className || '').toString();
            var active = el.getAttribute('aria-current') === 'page'
              || el.getAttribute('aria-selected') === 'true'
              || el.hasAttribute('data-active')
              || /\\b(on|active|cur|selected|is-active)\\b/i.test(cls);
            return { index: idx, label: label, badge: badge, active: !!active };
          }

          // Only hide HTML bottom bar AFTER native Swift confirms the Liquid Glass bar is rendered
          window.__clinicNativeTabBarActive = function(isActive) {
            if (!activeNavEl) return;
            if (isActive) {
              activeNavEl.style.opacity = '0';
              activeNavEl.style.pointerEvents = 'none';
            } else {
              activeNavEl.style.opacity = '';
              activeNavEl.style.pointerEvents = '';
            }
          };

          function syncBottomNav() {
            syncPageSurface();
            var ov = hasOpenOverlay();
            if (ov !== lastOverlayState) {
              lastOverlayState = ov;
              post('setOverlayOpen', { open: ov });
            }
            var found = findBottomNav();
            if (!found) {
              if (lastTabSignature !== 'NONE') {
                lastTabSignature = 'NONE';
                if (activeNavEl) {
                  activeNavEl.style.opacity = '';
                  activeNavEl.style.pointerEvents = '';
                }
                activeNavEl = null;
                activeNavItems = [];
                post('syncTabs', { tabs: [] });
              }
              return;
            }
            activeNavEl = found.el;
            activeNavItems = found.items;

            var tabs = [];
            var totalBadge = 0;
            for (var i = 0; i < activeNavItems.length; i++) {
              var info = extractTabInfo(activeNavItems[i], i);
              tabs.push(info);
              if (info.badge) totalBadge += parsePersianDigits(info.badge);
            }
            if (totalBadge !== lastSyncedBadge) {
              lastSyncedBadge = totalBadge;
              post('setBadge', { count: Math.min(totalBadge, 99) });
            }
            var sig = JSON.stringify(tabs);
            if (sig !== lastTabSignature) {
              lastTabSignature = sig;
              post('syncTabs', { tabs: tabs });
            }
          }

          window.__clinicSelectNativeTab = function(idx) {
            var live = findBottomNav();
            if (live && live.items && live.items.length) {
              activeNavEl = live.el;
              activeNavItems = live.items;
            }
            var target = activeNavItems && activeNavItems[idx];
            if (!target || !target.isConnected) return;
            var prevPE = activeNavEl ? activeNavEl.style.pointerEvents : '';
            if (activeNavEl) activeNavEl.style.pointerEvents = 'auto';
            try {
              var ev = new MouseEvent('click', { bubbles: true, cancelable: true, view: window });
              var notCancelled = target.dispatchEvent(ev);
              if (notCancelled && target.tagName === 'A' && !target.hasAttribute('data-book')) {
                var href = target.getAttribute('href') || '';
                if (href && href !== '#' && href.indexOf('javascript:') !== 0) {
                  window.location.href = target.href;
                }
              }
            } catch (e) {
              try { target.click(); } catch (e2) {}
            } finally {
              if (activeNavEl) activeNavEl.style.pointerEvents = prevPE;
            }
            setTimeout(syncBottomNav, 80);
            setTimeout(syncBottomNav, 250);
          };

          document.addEventListener('click', function(ev) {
            var el = ev.target && ev.target.closest ? ev.target.closest('button, a[role="tab"], .btn, [data-haptic]') : null;
            if (!el) return;
            var style = el.getAttribute('data-haptic') || 'light';
            post('haptic', { style: style });
            setTimeout(syncBottomNav, 90);
          }, { passive: true });

          var timer = null;
          function scheduleSync() {
            if (timer) clearTimeout(timer);
            timer = setTimeout(syncBottomNav, 120);
          }

          function boot() {
            syncBottomNav();
            setTimeout(syncBottomNav, 400);
            setTimeout(syncBottomNav, 1200);
            try {
              if (document.body) {
                var mo = new MutationObserver(scheduleSync);
                mo.observe(document.body, { childList: true, subtree: true, attributes: true, attributeFilter: ['class', 'aria-current', 'aria-selected', 'data-theme'] });
              }
            } catch (e) {}
          }
          if (document.readyState === 'loading') {
            window.addEventListener('DOMContentLoaded', boot);
          } else {
            boot();
          }
          window.addEventListener('load', scheduleSync);
          window.addEventListener('hashchange', scheduleSync);
          window.addEventListener('popstate', scheduleSync);
          window.addEventListener('resize', scheduleSync);
        })();
        """
        let script = WKUserScript(source: bridgeJS, injectionTime: .atDocumentStart, forMainFrameOnly: true)
        contentController.addUserScript(script)
        wv.evaluateJavaScript(bridgeJS, completionHandler: nil)
    }

    @objc private func handlePullToRefresh(_ sender: UIRefreshControl) {
        ClinicHaptics.impact(.medium)
        webView?.reload()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.85) {
            sender.endRefreshing()
        }
    }

    // MARK: - True iOS 26 Floating Liquid Glass Tab Bar (Replaces HTML Bottom Nav)

    private func updateNativeTabBar(with tabs: [NativeTabItem]) {
        guard let parentView = bridgeVC?.view else { return }

        if tabs.isEmpty {
            hideTabBar(animated: true)
            currentTabs = []
            return
        }

        let structureChanged = tabs.count != currentTabs.count
            || zip(tabs, currentTabs).contains { $0.label != $1.label || $0.badge != $1.badge }

        currentTabs = tabs

        if tabBarShadow == nil {
            buildTabBarContainer(in: parentView)
        }

        if structureChanged || tabButtons.count != tabs.count {
            rebuildTabButtons(tabs: tabs)
        } else {
            updateActiveTabVisuals(tabs: tabs, animated: true)
        }

        if !isKeyboardVisible && !isOverlayOpen {
            showTabBar(animated: true)
        } else {
            hideTabBar(animated: false)
        }
        webView?.evaluateJavaScript("window.__clinicNativeTabBarActive && window.__clinicNativeTabBarActive(true);", completionHandler: nil)
    }

    private func buildTabBarContainer(in parentView: UIView) {
        let shadowWrap = UIView()
        shadowWrap.translatesAutoresizingMaskIntoConstraints = false
        shadowWrap.backgroundColor = .clear
        shadowWrap.layer.shadowColor = UIColor.black.cgColor
        shadowWrap.layer.shadowOpacity = 0.14
        shadowWrap.layer.shadowRadius = 20
        shadowWrap.layer.shadowOffset = CGSize(width: 0, height: 8)
        shadowWrap.alpha = 0

        let glass = UIVisualEffectView(effect: makeLiquidGlassEffect(fallback: .systemChromeMaterial, interactive: true))
        glass.isUserInteractionEnabled = true
        glass.contentView.isUserInteractionEnabled = true
        glass.translatesAutoresizingMaskIntoConstraints = false
        glass.layer.cornerRadius = 34
        glass.layer.cornerCurve = .continuous
        glass.clipsToBounds = true
        glass.layer.borderWidth = 0.85
        glass.layer.borderColor = UIColor.white.withAlphaComponent(0.50).cgColor

        if UIAccessibility.isReduceTransparencyEnabled {
            glass.backgroundColor = UIColor.systemBackground.withAlphaComponent(0.96)
        }

        // High-contrast colored active chip inside the Liquid Glass bar
        let pill = UIView()
        pill.backgroundColor = UIColor { trait in
            trait.userInterfaceStyle == .dark
                ? UIColor(hex: "#2E7D5B").withAlphaComponent(0.96)
                : UIColor(hex: ClinicIOSBrandConfig.brandHex).withAlphaComponent(0.96)
        }
        pill.layer.cornerRadius = 29
        pill.layer.cornerCurve = .continuous
        pill.isUserInteractionEnabled = false

        let stack = UIStackView()
        stack.axis = .horizontal
        stack.alignment = .fill
        stack.distribution = .fillEqually
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.semanticContentAttribute = .forceRightToLeft

        glass.contentView.addSubview(pill)
        glass.contentView.addSubview(stack)
        shadowWrap.addSubview(glass)
        parentView.addSubview(shadowWrap)

        NSLayoutConstraint.activate([
            shadowWrap.leadingAnchor.constraint(equalTo: parentView.leadingAnchor, constant: 14),
            shadowWrap.trailingAnchor.constraint(equalTo: parentView.trailingAnchor, constant: -14),
            shadowWrap.bottomAnchor.constraint(equalTo: parentView.safeAreaLayoutGuide.bottomAnchor, constant: -4),
            shadowWrap.heightAnchor.constraint(equalToConstant: 68),

            glass.topAnchor.constraint(equalTo: shadowWrap.topAnchor),
            glass.bottomAnchor.constraint(equalTo: shadowWrap.bottomAnchor),
            glass.leadingAnchor.constraint(equalTo: shadowWrap.leadingAnchor),
            glass.trailingAnchor.constraint(equalTo: shadowWrap.trailingAnchor),

            stack.topAnchor.constraint(equalTo: glass.contentView.topAnchor, constant: 5),
            stack.bottomAnchor.constraint(equalTo: glass.contentView.bottomAnchor, constant: -5),
            stack.leadingAnchor.constraint(equalTo: glass.contentView.leadingAnchor, constant: 6),
            stack.trailingAnchor.constraint(equalTo: glass.contentView.trailingAnchor, constant: -6)
        ])

        self.tabBarShadow = shadowWrap
        self.tabBarGlass = glass
        self.tabStack = stack
        self.activePill = pill
    }

    private func rebuildTabButtons(tabs: [NativeTabItem]) {
        guard let stack = tabStack else { return }
        tabButtons.forEach { $0.removeFromSuperview() }
        tabButtons.removeAll()

        for tab in tabs {
            let btn = makeTabControl(for: tab)
            stack.addArrangedSubview(btn)
            tabButtons.append(btn)
        }

        tabBarShadow?.layoutIfNeeded()
        updateActiveTabVisuals(tabs: tabs, animated: false)
    }

    private func makeTabControl(for tab: NativeTabItem) -> UIControl {
        let control = UIButton(type: .custom)
        control.tag = tab.index
        control.isUserInteractionEnabled = true
        control.translatesAutoresizingMaskIntoConstraints = false
        control.addTarget(self, action: #selector(didTapNativeTab(_:)), for: .touchUpInside)

        let vstack = UIStackView()
        vstack.axis = .vertical
        vstack.alignment = .center
        vstack.distribution = .fill
        vstack.spacing = 3
        vstack.isUserInteractionEnabled = false
        vstack.translatesAutoresizingMaskIntoConstraints = false

        let symbolName = sfSymbol(for: tab.label, active: tab.active)
        let cfg = UIImage.SymbolConfiguration(pointSize: 21, weight: tab.active ? .bold : .semibold)
        let imgView = UIImageView(image: UIImage(systemName: symbolName, withConfiguration: cfg))
        imgView.tag = 101
        imgView.contentMode = .scaleAspectFit
        imgView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            imgView.heightAnchor.constraint(equalToConstant: 25)
        ])

        let lbl = UILabel()
        lbl.tag = 102
        lbl.text = tab.label
        lbl.font = .systemFont(ofSize: tab.active ? 12.0 : 11.5, weight: tab.active ? .bold : .semibold)
        lbl.textAlignment = .center
        lbl.adjustsFontSizeToFitWidth = true
        lbl.minimumScaleFactor = 0.85

        vstack.addArrangedSubview(imgView)
        vstack.addArrangedSubview(lbl)
        control.addSubview(vstack)

        NSLayoutConstraint.activate([
            vstack.centerXAnchor.constraint(equalTo: control.centerXAnchor),
            vstack.centerYAnchor.constraint(equalTo: control.centerYAnchor),
            vstack.leadingAnchor.constraint(greaterThanOrEqualTo: control.leadingAnchor, constant: 2),
            vstack.trailingAnchor.constraint(lessThanOrEqualTo: control.trailingAnchor, constant: -2)
        ])

        if !tab.badge.isEmpty {
            let badgeLbl = UILabel()
            badgeLbl.text = " \(tab.badge) "
            badgeLbl.font = .systemFont(ofSize: 10.0, weight: .bold)
            badgeLbl.textColor = .white
            badgeLbl.backgroundColor = UIColor(hex: "#B83344")
            badgeLbl.layer.cornerRadius = 8.5
            badgeLbl.clipsToBounds = true
            badgeLbl.isUserInteractionEnabled = false
            badgeLbl.translatesAutoresizingMaskIntoConstraints = false
            control.addSubview(badgeLbl)
            NSLayoutConstraint.activate([
                badgeLbl.topAnchor.constraint(equalTo: control.topAnchor, constant: 2),
                badgeLbl.centerXAnchor.constraint(equalTo: control.centerXAnchor, constant: -15),
                badgeLbl.heightAnchor.constraint(equalToConstant: 17)
            ])
        }

        return control
    }

    private func updateActiveTabVisuals(tabs: [NativeTabItem], animated: Bool) {
        let activeColor = UIColor.white
        let inactiveColor = UIColor.label.withAlphaComponent(0.84)

        var activeControl: UIControl?
        for (idx, tab) in tabs.enumerated() {
            guard idx < tabButtons.count else { continue }
            let ctrl = tabButtons[idx]
            let color = tab.active ? activeColor : inactiveColor
            if let img = ctrl.viewWithTag(101) as? UIImageView {
                let sym = sfSymbol(for: tab.label, active: tab.active)
                let cfg = UIImage.SymbolConfiguration(pointSize: 21, weight: tab.active ? .bold : .semibold)
                img.image = UIImage(systemName: sym, withConfiguration: cfg)
                img.tintColor = color
            }
            if let lbl = ctrl.viewWithTag(102) as? UILabel {
                lbl.textColor = color
                lbl.font = .systemFont(ofSize: tab.active ? 12.0 : 11.5, weight: tab.active ? .bold : .semibold)
            }
            if tab.active { activeControl = ctrl }
        }

        guard let pill = activePill, let glass = tabBarGlass else { return }
        if let target = activeControl {
            let frameInGlass = target.convert(target.bounds, to: glass.contentView).insetBy(dx: 1, dy: 0)
            let applyFrame = {
                pill.alpha = 1
                pill.frame = frameInGlass
            }
            if animated && pill.frame.width > 0 {
                UIView.animate(
                    withDuration: 0.34,
                    delay: 0,
                    usingSpringWithDamping: 0.78,
                    initialSpringVelocity: 0.5,
                    options: [.allowUserInteraction, .beginFromCurrentState],
                    animations: applyFrame
                )
            } else {
                applyFrame()
            }
        } else {
            pill.alpha = 0
        }
    }

    private func sfSymbol(for label: String, active: Bool) -> String {
        if label.contains("امروز") { return active ? "sun.max.fill" : "sun.max" }
        if label.contains("خانه") || label.contains("اصلی") { return active ? "house.fill" : "house" }
        if label.contains("تقویم") || label.contains("نوبت") || label.contains("رزرو") { return "calendar" }
        if label.contains("بیمار") || label.contains("مراجع") || label.contains("پرونده") { return active ? "person.2.fill" : "person.2" }
        if label.contains("مالی") || label.contains("حساب") || label.contains("درآمد") || label.contains("صندوق") { return active ? "creditcard.fill" : "creditcard" }
        if label.contains("خدمات") || label.contains("درمان") { return "sparkles" }
        if label.contains("پیام") || label.contains("چت") { return active ? "message.fill" : "message" }
        if label.contains("بیشتر") || label.contains("منو") || label.contains("تنظیمات") { return "ellipsis" }
        return active ? "circle.grid.2x2.fill" : "circle.grid.2x2"
    }

    @objc private func didTapNativeTab(_ sender: UIControl) {
        ClinicHaptics.selection()
        let idx = sender.tag
        // Optimistic spring animation before web DOM confirms
        let updated = currentTabs.map {
            NativeTabItem(index: $0.index, label: $0.label, badge: $0.badge, active: $0.index == idx)
        }
        currentTabs = updated
        updateActiveTabVisuals(tabs: updated, animated: true)
        webView?.evaluateJavaScript("window.__clinicSelectNativeTab && window.__clinicSelectNativeTab(\(idx));", completionHandler: nil)
    }

    private func showTabBar(animated: Bool) {
        guard let bar = tabBarShadow else { return }
        bar.superview?.bringSubviewToFront(bar)
        let show = {
            bar.alpha = 1
            bar.transform = .identity
        }
        if animated {
            UIView.animate(withDuration: 0.28, delay: 0, usingSpringWithDamping: 0.85, initialSpringVelocity: 0.3, options: [.allowUserInteraction], animations: show)
        } else {
            show()
        }
    }

    private func hideTabBar(animated: Bool) {
        guard let bar = tabBarShadow else { return }
        let hide = {
            bar.alpha = 0
            bar.transform = CGAffineTransform(translationX: 0, y: 24)
        }
        if animated {
            UIView.animate(withDuration: 0.22, animations: hide)
        } else {
            hide()
        }
    }

    // MARK: - Dynamic Page Surface Color Sync (Zero Green Strips!)

    private func syncSurfaceColor(cssRGB: String) {
        let numbers = cssRGB
            .components(separatedBy: CharacterSet(charactersIn: "0123456789.").inverted)
            .compactMap { Double($0) }
        guard numbers.count >= 3 else { return }
        let r = CGFloat(numbers[0] / 255.0)
        let g = CGFloat(numbers[1] / 255.0)
        let b = CGFloat(numbers[2] / 255.0)
        let color = UIColor(red: r, green: g, blue: b, alpha: 1.0)
        let luminance = 0.299 * r + 0.587 * g + 0.114 * b
        let interfaceStyle: UIUserInterfaceStyle = luminance >= 0.5 ? .light : .dark
        DispatchQueue.main.async { [weak self] in
            self?.bridgeVC?.overrideUserInterfaceStyle = interfaceStyle
            self?.activeKeyWindow()?.overrideUserInterfaceStyle = interfaceStyle
            self?.bridgeVC?.view.backgroundColor = color
            self?.webView?.backgroundColor = color
            self?.webView?.scrollView.backgroundColor = color
        }
    }

    // MARK: - System Events

    private func observeSystemEvents() {
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(keyboardWillShow), name: UIResponder.keyboardWillShowNotification, object: nil)
        nc.addObserver(self, selector: #selector(keyboardWillHide), name: UIResponder.keyboardWillHideNotification, object: nil)
    }

    @objc private func keyboardWillShow() {
        isKeyboardVisible = true
        hideTabBar(animated: true)
    }

    @objc private func keyboardWillHide() {
        isKeyboardVisible = false
        if !currentTabs.isEmpty && !isOverlayOpen {
            showTabBar(animated: true)
        }
    }

    // MARK: - Native Face ID / Touch ID Privacy Shield (Patients & Staff)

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
        overlay.backgroundColor = UIColor(hex: ClinicIOSBrandConfig.brandHex).withAlphaComponent(0.30)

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
        subLbl.textColor = UIColor.white.withAlphaComponent(0.84)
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
        case "clinic.today": loadURLString(ClinicIOSBrandConfig.homeURL)
        case "clinic.booking": loadURLString(ClinicIOSBrandConfig.bookingURL)
        case "clinic.records": loadURLString(ClinicIOSBrandConfig.recordsURL)
        case "clinic.services": loadURLString(ClinicIOSBrandConfig.servicesURL)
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
        case "syncSurface":
            if let bg = payload["bg"] as? String {
                syncSurfaceColor(cssRGB: bg)
            }

        case "setOverlayOpen":
            let open = (payload["open"] as? NSNumber)?.boolValue ?? false
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.isOverlayOpen = open
                if open {
                    self.hideTabBar(animated: true)
                } else if !self.isKeyboardVisible && !self.currentTabs.isEmpty {
                    self.showTabBar(animated: true)
                }
            }

        case "syncTabs":
            let rawList = payload["tabs"] as? [[String: Any]] ?? []
            let parsed = rawList.compactMap { item -> NativeTabItem? in
                guard let idxNum = item["index"] as? NSNumber else { return nil }
                let idx = idxNum.intValue
                let label = item["label"] as? String ?? ""
                let badge = item["badge"] as? String ?? ""
                let active = (item["active"] as? NSNumber)?.boolValue ?? false
                return NativeTabItem(index: idx, label: label, badge: badge, active: active)
            }
            DispatchQueue.main.async { [weak self] in
                self?.updateNativeTabBar(with: parsed)
            }

        case "requestNotifications":
            requestNotificationAuthorization()

        case "notify":
            postInstantNotification(payload: payload)

        case "setBadge":
            let count = (payload["count"] as? NSNumber)?.intValue ?? 0
            updateAppBadgeCount(count)

        case "saveWidgetSnapshot":
            saveWidgetSnapshot(payload: payload)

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
        vc.popoverPresentationController?.sourceView = tabBarShadow ?? bridgeVC?.view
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
        center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            if let urlStr = payload["url"] as? String {
                content.userInfo = ["url": urlStr]
            }
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
            let req = UNNotificationRequest(identifier: "clinic.reminder.\(id)", content: content, trigger: trigger)
            center.add(req) { err in
                if err == nil {
                    DispatchQueue.main.async { ClinicHaptics.notify(.success) }
                }
            }
        }
    }

    // MARK: - Rich iOS Notifications, Foreground Banners, Badge & Widget Snapshot

    private func requestNotificationPermissionIfNeeded() {
        guard !UserDefaults.standard.bool(forKey: notifRequestedKey) else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            guard let self = self else { return }
            UserDefaults.standard.set(true, forKey: self.notifRequestedKey)
            self.requestNotificationAuthorization()
        }
    }

    func requestNotificationAuthorization() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    private func postInstantNotification(payload: [String: Any]) {
        let id = payload["id"] as? String ?? UUID().uuidString
        let title = payload["title"] as? String ?? ClinicIOSBrandConfig.appTitle
        let subtitle = payload["subtitle"] as? String ?? ""
        let body = payload["body"] as? String ?? "اعلان جدید از مطب"
        let urlStr = payload["url"] as? String ?? ClinicIOSBrandConfig.homeURL
        let badge = (payload["badge"] as? NSNumber)?.intValue

        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound, .badge]) { [weak self] granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            if !subtitle.isEmpty { content.subtitle = subtitle }
            content.body = body
            content.sound = .default
            content.userInfo = ["url": urlStr]
            if let b = badge { content.badge = NSNumber(value: max(0, b)) }
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1.0, repeats: false)
            let req = UNNotificationRequest(identifier: "clinic.alert.\(id)", content: content, trigger: trigger)
            center.add(req) { err in
                if err == nil {
                    DispatchQueue.main.async {
                        ClinicHaptics.notify(.success)
                        if let b = badge { self?.updateAppBadgeCount(b) }
                    }
                }
            }
        }
    }

    func updateAppBadgeCount(_ count: Int) {
        let safeCount = max(0, count)
        if #available(iOS 16.0, *) {
            UNUserNotificationCenter.current().setBadgeCount(safeCount) { _ in }
        } else {
            DispatchQueue.main.async {
                UIApplication.shared.applicationIconBadgeNumber = safeCount
            }
        }
    }

    private func saveWidgetSnapshot(payload: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: payload) else { return }
        UserDefaults.standard.set(data, forKey: widgetSnapshotKey)
        if let suite = UserDefaults(suiteName: "group.ir.drmohsenheidari.clinic") {
            suite.set(data, forKey: widgetSnapshotKey)
        }
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound, .badge])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        if let urlStr = response.notification.request.content.userInfo["url"] as? String {
            DispatchQueue.main.async { [weak self] in
                self?.loadURLString(urlStr)
            }
        }
        completionHandler()
    }

    private func addEventToAppleCalendar(payload: [String: Any]) {
        let store = EKEventStore()
        let title = payload["title"] as? String ?? "نوبت \(ClinicIOSBrandConfig.appTitle)"
        let notes = payload["notes"] as? String ?? ""
        let location = payload["location"] as? String ?? ""
        let startMs = payload["startMs"] as? Double ?? (Date().timeIntervalSince1970 * 1000 + 86400_000)
        let endMs = payload["endMs"] as? Double ?? (startMs + 3600_000)

        let saveBlock: (Bool) -> Void = { granted in
            guard granted else { return }
            let event = EKEvent(eventStore: store)
            event.title = title
            event.notes = notes
            event.location = location
            event.startDate = Date(timeIntervalSince1970: startMs / 1000.0)
            event.endDate = Date(timeIntervalSince1970: endMs / 1000.0)
            event.calendar = store.defaultCalendarForNewEvents
            event.addAlarm(EKAlarm(relativeOffset: -7200))
            do {
                try store.save(event, span: .thisEvent)
                DispatchQueue.main.async { ClinicHaptics.notify(.success) }
            } catch {
                DispatchQueue.main.async { ClinicHaptics.notify(.error) }
            }
        }

        if #available(iOS 17.0, *) {
            store.requestWriteOnlyAccessToEvents { granted, _ in saveBlock(granted) }
        } else {
            store.requestAccess(to: .event) { granted, _ in saveBlock(granted) }
        }
    }
}
