import SwiftUI
import UIKit

/// The tab bar's state, shared by every screen: compact while you scroll down a page, full again when you scroll up
/// or reach the top.
@MainActor @Observable
final class TabBarState {
    static let shared = TabBarState()
    var compact = UserDefaults.standard.string(forKey: "bar") == "compact" // build-server screenshots
}

/// Watches the bar's size on its own, so a scroll that shrinks the bar redraws only this, not the whole app: redrawing
/// RootView re-sent the tab bar all its items, which could put the names back halfway through shrinking.
struct TabBarShrinkerHost: View {
    @State private var state = TabBarState.shared
    var body: some View { TabBarShrinker(compact: state.compact) }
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
        /// Only when the size really changes: every other redraw used to set the + following at full speed for a moment.
        func apply(_ compact: Bool) {
            guard compact != want || shown == nil else { return }
            want = compact; tries = 0; settle(); followAdd(fast: true)
        }

        /// The + in the middle: Setpoint's big green Add button, a green circle with a white + nearly as tall as the bar,
        /// with no name under it. The glass redraws everything inside it in one colour (white or black), so the button
        /// sits on the bar just outside the glass, over the middle tab, and follows it every frame: it moves and shrinks
        /// with the bar when it collapses, and taps go through to the tab underneath. It's placed by the glass itself
        /// (the middle of five equal tabs), never by the system's own + icon: while a tab switch slides the glass
        /// highlight along, the system hides that icon for a moment, and the button used to vanish with it (the small
        /// plain + showed through for a few frames).
        private let green = AddButton()
        private var link: CADisplayLink?
        private weak var bar: UITabBar?
        private weak var addItem: UITabBarItem?
        private var fastUntil = Date.distantPast
        private var fast = false
        /// UI tests, read from the + tab's value: frames the system hid its own + icon (what used to take the button
        /// away), and frames the button was missing while the bar was on screen
        private var iconHidden = 0, missing = 0, covered = 0
        private weak var sysIcon: UIImageView?
        private var seen = false
        /// Full speed while the bar moves or changes size (so it keeps up with the animation), then a calm 30 a second.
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
            guard let bar else { green.isHidden = true; seen = false; return }
            // the middle tab has no name (the button says it); VoiceOver still calls it Add
            if addItem == nil || bar.items?.contains(where: { $0 === addItem }) != true {
                addItem = bar.items?.first { String(describing: $0.image).contains("plus.circle.fill") }
            }
            if let item = addItem {
                if item.title != nil { item.title = nil }
                if item.accessibilityLabel == nil { item.accessibilityLabel = String(localized: "Add") }
            }
            // drawn above everything in the bar whatever order its views are in: the system sometimes puts its own views back on
            // top as a frame is drawn (after a tab switch or the bar growing back), and the button was hidden for that frame
            if green.layer.zPosition < 1000 { green.layer.zPosition = 1000 }
            if Self.uiTest, green.superview === bar, bar.subviews.last !== green, green.layer.zPosition < 1000 { covered += 1 }
            if green.superview !== bar { bar.addSubview(green) } else if bar.subviews.last !== green { bar.bringSubviewToFront(green) }
            // where the glass is drawn right now (mid-animation too), in the bar's coordinates
            let to = bar.layer.presentation() ?? bar.layer
            func rect(_ l: CALayer) -> CGRect { let p = l.presentation() ?? l; return to.convert(p.convert(p.bounds, to: nil), from: nil) }
            let glass = rect(Self.platter(bar).layer)
            guard glass.width > 0, glass.height > 0 else { return }
            let side = max(glass.height - 10, 24) // a 5 pt edge of glass all round, full or compact
            let r = CGRect(x: glass.midX - side / 2, y: glass.midY - side / 2, width: side, height: side)
            if green.frame != r {
                green.frame = r
                if !fast { followAdd(fast: true) } // the bar is moving: keep up with it frame by frame
            }
            if Self.uiTest, let item = addItem {
                if sysIcon?.window == nil { sysIcon = Self.plusIcon(in: bar, not: green) }
                if let i = sysIcon, i.isHidden || i.alpha < 0.01 { iconHidden += 1 }
                if seen && (green.isHidden || green.alpha < 0.01) { missing += 1 }
                let v = "\(iconHidden) \(missing) \(covered)"
                if item.accessibilityValue != v { item.accessibilityValue = v }
            }
            if green.isHidden { green.isHidden = false }
            seen = true
        }
        private static let uiTest = ProcessInfo.processInfo.arguments.contains("-uitest")
        private static func plusIcon(in v: UIView, not green: UIView) -> UIImageView? {
            if v === green { return nil }
            if let iv = v as? UIImageView, String(describing: iv.image).contains("plus.circle.fill") { return iv }
            for c in v.subviews { if let f = plusIcon(in: c, not: green) { return f } }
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
        /// The green circle and its white + (like every green button in the app), drawn by hand so the glass can't recolour them.
        final class AddButton: UIView {
            private let plus = UIImageView(image: UIImage(systemName: "plus", withConfiguration:
                UIImage.SymbolConfiguration(weight: .bold))?.withRenderingMode(.alwaysTemplate))
            override init(frame: CGRect) {
                super.init(frame: frame)
                backgroundColor = UIColor(Brand.green)
                isUserInteractionEnabled = false
                isAccessibilityElement = false
                plus.tintColor = UIColor(Brand.onGreen)
                plus.contentMode = .scaleAspectFit
                addSubview(plus)
                layer.borderWidth = 0.5
                layer.borderColor = UIColor.white.withAlphaComponent(0.22).cgColor // the bright rim glass buttons have
                layer.shadowColor = UIColor.black.cgColor
                layer.shadowOpacity = 0.22
                layer.shadowRadius = 6
                layer.shadowOffset = CGSize(width: 0, height: 2)
            }
            required init?(coder: NSCoder) { fatalError() }
            override func layoutSubviews() {
                super.layoutSubviews()
                layer.cornerRadius = bounds.height / 2
                layer.shadowPath = UIBezierPath(ovalIn: bounds).cgPath
                let p = bounds.height * 0.42
                plus.frame = CGRect(x: (bounds.width - p) / 2, y: (bounds.height - p) / 2, width: p, height: p)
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
}

/// Only your own scrolling changes the bar: a page moving by itself (the tab bar coming back after a screen without it,
/// the page growing or shrinking) could set it shrinking and growing over and over.
private struct ShrinksTabBar: ViewModifier {
    /// A box, not a value: the scroll handler below is made once, and a plain value would stay what it was then.
    @MainActor private final class Scrolling { var on = false }
    @State private var scrolling = Scrolling()
    func body(content: Content) -> some View {
        content
        .onScrollPhaseChange { _, phase in scrolling.on = phase != .idle }
        .onScrollGeometryChange(for: CGFloat.self) { g in g.contentOffset.y + g.contentInsets.top } action: { old, new in
            let bar = TabBarState.shared
            if UserDefaults.standard.string(forKey: "bar") == "compact" { return } // build-server screenshot holds it compact
            if new < 24 { if bar.compact { bar.compact = false } ; return }  // at the top: always full
            guard scrolling.on else { return }
            let d = new - old
            if d > 6, !bar.compact { bar.compact = true }
            else if d < -6, bar.compact { bar.compact = false }
        }
    }
}

