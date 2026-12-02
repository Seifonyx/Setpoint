import SwiftUI
import UIKit

/// The tab bar's state, shared by every screen: compact while you scroll down a page, full again when you scroll up
/// or reach the top.
@MainActor @Observable
final class TabBarState {
    static let shared = TabBarState()
    var compact = UserDefaults.standard.string(forKey: "bar") == "compact" // build-server screenshots
}

/// Shrinks the system's own Liquid Glass tab bar in place while you scroll (like Instagram): the same bar, glass and
/// touch feel, just smaller and with the names stepping aside; full size again when you scroll up or reach the top.
/// It finds the tab bar the system draws and scales its glass platter, anchored to the bottom, so pages keep their usual spacing.
struct TabBarShrinker: UIViewRepresentable {
    let compact: Bool
    func makeUIView(context: Context) -> Probe { Probe() }
    func updateUIView(_ v: Probe, context: Context) { v.apply(compact) }

    final class Probe: UIView {
        private var want = false        // what the bar should be
        private var shown: Bool?        // what it is now
        private var tries = 0
        override func didMoveToWindow() {
            super.didMoveToWindow(); shown = nil; tries = 0; settle()
            if window != nil { followAdd(fast: true) } else { link?.invalidate(); link = nil; green.removeFromSuperview() }
        }
        func apply(_ compact: Bool) { want = compact; tries = 0; settle(); followAdd(fast: true) }

        /// The + in the middle: Setpoint's green Add button (a green circle, white +) instead of a plain tab icon. The
        /// glass redraws everything inside it in one colour (white or black), so the green button sits on the bar just
        /// outside the glass, over the tab's own icon, and follows that icon every frame: it moves and shrinks with the
        /// bar when it collapses, and taps go through to the tab underneath.
        private let green: UIImageView = {
            let v = UIImageView(image: UIImage(systemName: "plus.circle.fill", withConfiguration:
                UIImage.SymbolConfiguration(paletteColors: [.white, UIColor(Brand.green)]))?.withRenderingMode(.alwaysOriginal))
            v.contentMode = .scaleAspectFit
            v.isUserInteractionEnabled = false
            v.isAccessibilityElement = false
            return v
        }()
        private var link: CADisplayLink?
        private weak var bar: UITabBar?
        private weak var addIcon: UIImageView?
        private var fastUntil = Date.distantPast
        private var fast = false
        private var looks = 0
        /// Full speed for a moment after the bar changes size (so it keeps up with the animation), then a calm 30 a second.
        private func followAdd(fast: Bool) {
            if fast { fastUntil = Date().addingTimeInterval(1.2) }
            self.fast = fast
            if link == nil {
                let l = CADisplayLink(target: Weak(self), selector: #selector(Weak.tick(_:)))
                l.add(to: .main, forMode: .common)
                link = l
            }
            link?.preferredFrameRateRange = fast ? .default : CAFrameRateRange(minimum: 20, maximum: 30, preferred: 30)
        }
        fileprivate func tick() {
            if fast, Date() > fastUntil { followAdd(fast: false) }
            if bar?.window == nil { bar = tabBar() }
            guard let bar else { green.isHidden = true; return }
            if addIcon?.window == nil || addIcon?.isDescendant(of: bar) != true {
                looks += 1
                green.isHidden = true
                guard looks % 10 == 1 else { return }   // the bar hasn't drawn its icons yet: look again shortly
                addIcon = Self.addIcon(in: bar, not: green)
                guard addIcon != nil else { return }
            }
            guard let icon = addIcon else { return }
            if green.superview !== bar { bar.addSubview(green) } else if bar.subviews.last !== green { bar.bringSubviewToFront(green) }
            // where the icon is drawn right now (mid-animation too), in the bar's coordinates
            let from = icon.layer.presentation() ?? icon.layer, to = bar.layer.presentation() ?? bar.layer
            let r = to.convert(from.convert(from.bounds, to: nil), from: nil).insetBy(dx: -0.5, dy: -0.5)
            if green.frame != r { green.frame = r }
            let hide = icon.isHidden || icon.alpha < 0.01
            if green.isHidden != hide { green.isHidden = hide }
        }
        private static func addIcon(in v: UIView, not green: UIView) -> UIImageView? {
            if v === green { return nil }
            if let iv = v as? UIImageView, String(describing: iv.image).contains("plus.circle.fill") { return iv }
            for c in v.subviews { if let f = addIcon(in: c, not: green) { return f } }
            return nil
        }
        /// The display link holds its target strongly; this keeps the probe free to go.
        @MainActor private final class Weak: NSObject {
            weak var probe: Probe?
            init(_ p: Probe) { probe = p }
            @objc func tick(_ link: CADisplayLink) {
                guard let probe else { link.invalidate(); return }
                probe.tick()
            }
        }
        /// Bring the bar to the wanted size; if the system hasn't made the bar yet (at launch), try again shortly.
        private func settle() {
            guard want != shown else { return }
            guard let bar = tabBar().map(Self.platter) else {
                if tries < 20 { tries += 1; DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in self?.settle() } }
                return
            }
            let compact = want
            shown = compact
            let scale: CGFloat = compact ? 0.82 : 1
            let drop = bar.bounds.height * (1 - scale) / 2   // keep its bottom edge where it was
            let t = compact ? CGAffineTransform(translationX: 0, y: drop).scaledBy(x: scale, y: scale) : .identity
            let items = tabBar()?.items ?? []
            let change = {
                bar.transform = t
                self.titles(items, hidden: compact)
                Self.fade(in: bar, hidden: compact)
                bar.setNeedsLayout(); bar.layoutIfNeeded() // the icons slide to the middle of their (now icon-only) tabs
            }
            if UIAccessibility.isReduceMotionEnabled || window == nil { change(); return }
            UIView.animate(withDuration: 0.42, delay: 0, usingSpringWithDamping: 0.82, initialSpringVelocity: 0, options: [.allowUserInteraction, .beginFromCurrentState], animations: change)
        }
        /// While compact the tabs have no titles, so the system lays them out icon-only, each icon in the middle of
        /// its tab (moving the icons ourselves doesn't stick: the bar puts them back). VoiceOver keeps the names.
        private var saved: [String?] = []
        private func titles(_ items: [UITabBarItem], hidden: Bool) {
            if hidden {
                if saved.isEmpty || saved.count != items.count { saved = items.map(\.title) }
                for (item, title) in zip(items, saved) { item.accessibilityLabel = title; item.title = nil }
            } else if !saved.isEmpty {
                for (item, title) in zip(items, saved) { item.title = title; item.accessibilityLabel = nil }
                saved = []
            }
        }
        /// The names fade as they go (and stay invisible if the system redraws one while the bar is compact).
        private static func fade(in bar: UIView, hidden: Bool) {
            func labels(_ v: UIView) -> [UILabel] { (v as? UILabel).map { [$0] } ?? v.subviews.flatMap(labels) }
            for label in labels(bar) { label.alpha = hidden ? 0 : 1 }
        }
        /// On iOS 26 the glass and the tabs live in the bar's "platter" view (360×62 inside the 402×83 bar):
        /// scale that, so glass and icons shrink together.
        private static func platter(_ bar: UITabBar) -> UIView {
            bar.subviews.first { String(describing: type(of: $0)).contains("Platter") } ?? bar
        }
        private func tabBar() -> UITabBar? {
            func find(_ vc: UIViewController?) -> UITabBarController? {
                guard let vc else { return nil }
                if let t = vc as? UITabBarController { return t }
                for c in vc.children { if let t = find(c) { return t } }
                return nil
            }
            if let bar = find(window?.rootViewController)?.tabBar { return bar }
            // otherwise look through the window's views for the bar the system drew
            func scan(_ v: UIView) -> UITabBar? {
                if let b = v as? UITabBar { return b }
                for c in v.subviews { if let b = scan(c) { return b } }
                return nil
            }
            return window.flatMap(scan)
        }
    }
}

extension View {
    /// On a tab's main scrolling page: scrolling down makes the tab bar compact, scrolling up or reaching the top
    /// makes it full again.
    func shrinksTabBar() -> some View { modifier(ShrinksTabBar()) }
    /// On a screen with its own bottom bar: no tab bar while it's on show (the system hides it).
    func hidesTabBar() -> some View { modifier(HidesTabBar()) }
}

private struct ShrinksTabBar: ViewModifier {
    func body(content: Content) -> some View {
        content.onScrollGeometryChange(for: CGFloat.self) { g in g.contentOffset.y + g.contentInsets.top } action: { old, new in
            let bar = TabBarState.shared
            if UserDefaults.standard.string(forKey: "bar") == "compact" { return } // build-server screenshot holds it compact
            if new < 24 { if bar.compact { bar.compact = false } ; return }  // at the top: always full
            let d = new - old
            if d > 6, !bar.compact { bar.compact = true }
            else if d < -6, bar.compact { bar.compact = false }
        }
    }
}

private struct HidesTabBar: ViewModifier {
    func body(content: Content) -> some View { content.toolbar(.hidden, for: .tabBar) }
}
