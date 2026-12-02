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
        override func didMoveToWindow() { super.didMoveToWindow(); shown = nil; tries = 0; settle(); styleAdd() }
        func apply(_ compact: Bool) { want = compact; tries = 0; settle(); styleAdd() }

        /// The + in the middle: Setpoint's green Add button (a green circle, white +) instead of a plain tab icon. The
        /// bar puts its own icon back whenever it redraws, so the green one is laid on top of it, inside the bar: it
        /// moves and shrinks with the bar when it collapses, and taps go through to the tab underneath. Checked again on
        /// every update, in case the bar made a new icon.
        private var addTries = 0
        private func styleAdd() {
            let retry = { [weak self] in
                guard let self, self.addTries < 20 else { return }
                self.addTries += 1
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in self?.styleAdd() }
            }
            guard let bar = tabBar() else { retry(); return }
            func icons(_ v: UIView) -> [UIImageView] {
                var out: [UIImageView] = []
                if let iv = v as? UIImageView, iv.tag != Self.addTag, String(describing: iv.image).contains("plus.circle.fill") { out.append(iv) }
                for c in v.subviews { out += icons(c) }
                return out
            }
            let found = icons(bar)
            if found.isEmpty { retry(); return } // the bar hasn't drawn its icons yet (at launch)
            addTries = 0
            for icon in found where !icon.subviews.contains(where: { $0.tag == Self.addTag }) {
                let green = UIImageView(image: Self.addImage)
                green.tag = Self.addTag
                green.contentMode = .scaleAspectFit
                green.isUserInteractionEnabled = false
                green.frame = icon.bounds
                green.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                icon.addSubview(green)
            }
        }
        private static let addTag = 7_701
        private static let addImage: UIImage? = UIImage(systemName: "plus.circle.fill", withConfiguration:
            UIImage.SymbolConfiguration(paletteColors: [.white, UIColor(Brand.green)]))?
            .withRenderingMode(.alwaysOriginal)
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
