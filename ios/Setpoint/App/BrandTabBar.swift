import SwiftUI
import UIKit

// Setpoint's own tab bar: a Liquid Glass capsule floating at the bottom like the system's, with the big green + in the
// middle as part of the bar itself. The bar, its highlight and the + are one SwiftUI view, drawn together in the same
// frame, so nothing can lag behind, flicker or jump. (The system's bar recoloured anything inside its glass, and a
// button laid beside it had to chase it frame by frame: it was always a frame behind.) The tabs' screens stay in
// SwiftUI's own TabView with the system's bar hidden (`TabPage`), so they live and present sheets and menus as before.

/// The tab bar's state, shared by every screen: compact while you scroll down a page, full again when you scroll up,
/// reach the top or switch tabs.
@MainActor @Observable
final class TabBarState {
    static let shared = TabBarState()
    var compact = UserDefaults.standard.string(forKey: "bar") == "compact" // build-server screenshots
    /// The screen's own bottom inset (the home indicator), measured by the bar.
    var safeBottom: CGFloat = 34
    /// When scrolling last changed the bar's size: one clock for every page, so a page that isn't on screen (the
    /// Diary's other days) can't change it straight back.
    @ObservationIgnored var lastScrollChange = Date.distantPast
    /// Scrolling changes the size; a tab switch (your tap) sets it full.
    func set(_ v: Bool, byScroll: Bool) {
        guard compact != v else { return }
        compact = v
        if byScroll { lastScrollChange = Date() }
    }

    /// The glass, full and compact (compact is 82 % of full, with the names stepping aside).
    static let fullHeight: CGFloat = 62, compactHeight: CGFloat = 51, compactScale: CGFloat = 0.82
    /// From the screen's sides, as the system's bar sits.
    static let side: CGFloat = 21
    /// From the bottom of the screen: the system's bar sits 21 pt up on phones with a home indicator.
    static func gap(_ safeBottom: CGFloat) -> CGFloat { safeBottom > 0 ? 21 : 10 }
    /// What pages keep clear above the screen's own inset, always the full bar's room: the pages never move as the
    /// bar changes size.
    static func reserve(_ safeBottom: CGFloat) -> CGFloat { max(0, gap(safeBottom) + fullHeight - safeBottom) }
}

// MARK: - The bar

/// Places the bar at the bottom of the screen, over the tabs (not over sheets, which cover it as they covered the
/// system's). Out of the way while the keyboard is up.
struct TabBarHost: View {
    let tab: AppTab
    let badge: Bool
    let select: (AppTab) -> Void
    @State private var state = TabBarState.shared
    @State private var keyboard = false

    var body: some View {
        GeometryReader { g in
            let safe = g.safeAreaInsets.bottom
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                BrandTabBar(tab: tab, badge: badge, width: max(0, g.size.width - TabBarState.side * 2), select: select)
                    .padding(.bottom, TabBarState.gap(safe))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .ignoresSafeArea(.container, edges: .bottom)
            .onChange(of: safe, initial: true) { if state.safeBottom != safe { state.safeBottom = safe } }
        }
        .ignoresSafeArea(.keyboard)
        .opacity(keyboard ? 0 : 1)
        .allowsHitTesting(!keyboard)
        .animation(.easeOut(duration: 0.2), value: keyboard)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in keyboard = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in keyboard = false }
    }
}

/// The glass capsule with Diary, Progress, the green +, Foods and You. Press anywhere on it and the highlight comes to
/// your finger as a lens; slide along and it follows, and letting go opens the tab under your finger (like the
/// system's bar). Switching tabs, the highlight springs across and stretches a little as it lands.
struct BrandTabBar: View {
    let tab: AppTab
    let badge: Bool
    /// The full bar's width (the screen less its sides).
    let width: CGFloat
    let select: (AppTab) -> Void
    @State private var state = TabBarState.shared
    @State private var finger: CGFloat?        // where your finger is along the bar while you press or slide on it
    @State private var onPlus = false          // the press started on the + (the button takes it)
    @State private var landed = 0              // goes up as the highlight lands on a new tab: it stretches a little
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var direction

    private struct Item { let tab: AppTab; let title: LocalizedStringKey; let icon: String }
    private static let items: [Item] = [
        Item(tab: .diary, title: "Diary", icon: "book.pages"),
        Item(tab: .progress, title: "Progress", icon: "chart.bar"),
        Item(tab: .add, title: "Add", icon: "plus"),
        Item(tab: .foods, title: "Foods", icon: "fork.knife.circle"),
        Item(tab: .you, title: "You", icon: "person.crop.circle"),
    ]
    /// Left to right on screen (Arabic reads the bar right to left, so it's laid out the other way round). The bar's
    /// own sums are all left to right.
    private var order: [Item] { direction == .rightToLeft ? Self.items.reversed() : Self.items }

    private var compact: Bool { state.compact }
    private var height: CGFloat { compact ? TabBarState.compactHeight : TabBarState.fullHeight }
    private var barWidth: CGFloat { compact ? width * TabBarState.compactScale : width }
    private let inset: CGFloat = 4
    private var slot: CGFloat { max(1, (barWidth - inset * 2) / CGFloat(order.count)) }
    private func center(_ i: Int) -> CGFloat { inset + slot * (CGFloat(i) + 0.5) }
    private func index(at x: CGFloat) -> Int { min(order.count - 1, max(0, Int((x - inset) / slot))) }
    private var selectedIndex: Int { order.firstIndex { $0.tab == tab } ?? 0 }

    var body: some View {
        let pressing = finger != nil && !onPlus
        // the highlight sits on the open tab, or under your finger while you press (kept inside the glass)
        let x = pressing ? min(max(finger ?? 0, center(0)), center(order.count - 1)) : center(selectedIndex)
        let pillW = slot + (compact ? 0 : 4), pillH = height - inset * 2
        ZStack(alignment: .topLeading) {
            Capsule().fill(.clear)
                .glassEffect(.regular, in: Capsule())
                .frame(width: barWidth, height: height)
            highlight(pressing: pressing)
                .frame(width: pillW, height: pillH)
                .keyframeAnimator(initialValue: CGFloat(1), trigger: landed) { content, stretch in
                    let s = reduceMotion ? 1 : stretch
                    return content.scaleEffect(x: s, y: 1 - (s - 1) * 0.5)
                } keyframes: { _ in
                    KeyframeTrack {
                        SpringKeyframe(1.13, duration: 0.14, spring: .snappy)
                        SpringKeyframe(1, duration: 0.4, spring: .bouncy)
                    }
                }
                .scaleEffect(pressing ? 1.12 : 1)
                .offset(x: x - pillW / 2, y: inset)
                .animation(pressing ? .interactiveSpring(response: 0.26, dampingFraction: 0.78) : .spring(response: 0.4, dampingFraction: 0.72), value: x)
                .animation(.spring(response: 0.3, dampingFraction: 0.7), value: pressing)
            HStack(spacing: 0) {
                ForEach(order, id: \.tab) { item in
                    Group {
                        if item.tab == .add { plus } else { label(item) }
                    }
                    .frame(width: slot, height: height)
                }
            }
            .padding(.horizontal, inset)
        }
        .frame(width: barWidth, height: height, alignment: .topLeading)
        .contentShape(Capsule())
        .simultaneousGesture(press)
        .environment(\.layoutDirection, .leftToRight) // the sums above are left to right; each tab's own content isn't
        .frame(width: width, height: TabBarState.fullHeight, alignment: .bottom)
        .animation(reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.82), value: compact)
        .onChange(of: tab) { landed += 1 }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tab-bar")
    }

    /// The open tab's soft pill; while you press, a brighter lens that lifts off the glass.
    @ViewBuilder private func highlight(pressing: Bool) -> some View {
        let dark = scheme == .dark
        Capsule()
            .fill(pressing ? Color.white.opacity(dark ? 0.16 : 0.62) : Brand.ink.opacity(dark ? 0.13 : 0.075))
            .overlay(Capsule().strokeBorder(Color.white.opacity(pressing ? (dark ? 0.28 : 0.85) : 0), lineWidth: 0.6))
            .shadow(color: .black.opacity(pressing ? (dark ? 0.35 : 0.12) : 0), radius: 10, y: 3)
    }

    private func label(_ item: Item) -> some View {
        let on = item.tab == tab
        return VStack(spacing: 1) {
            Image(systemName: on ? item.icon + ".fill" : item.icon)
                .environment(\.symbolVariants, .none)
                .font(.system(size: compact ? 19 : 20, weight: .medium))
                .contentTransition(.symbolEffect(.replace))
                .frame(height: 25)
                .overlay(alignment: .topTrailing) {
                    if item.tab == .you && badge {
                        Circle().fill(Brand.danger).frame(width: 9, height: 9)
                            .overlay(Circle().strokeBorder(Brand.card, lineWidth: 1.5))
                            .offset(x: 5, y: -1)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
            if !compact {
                Text(item.title)
                    .font(Brand.fixed(10, .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .transition(.opacity.combined(with: .scale(scale: 0.8, anchor: .top)))
            }
        }
        .foregroundStyle(on ? Brand.ink : Brand.ink2)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.layoutDirection, direction)
        .contentShape(Rectangle())
        // VoiceOver and the UI tests see each tab as a button; a real touch goes through the bar's press below
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(item.title))
        .accessibilityValue(item.tab == .you && badge ? Text("Your weekly check-in is ready") : Text(verbatim: ""))
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("tab-\(item.tab.rawValue)")
        .accessibilityAction { select(item.tab) }
        .accessibilityShowsLargeContentViewer { Label(item.title, systemImage: item.icon) }
    }

    /// Setpoint's big green Add button: a green circle with a white +, nearly as tall as the bar, with a soft light
    /// across its top and a fine bright rim like the glass buttons have.
    private var plus: some View {
        let side = height - 10
        return Button { select(.add) } label: {
            ZStack {
                Circle().fill(Brand.green)
                Circle().fill(LinearGradient(colors: [.white.opacity(0.17), .white.opacity(0)], startPoint: .top, endPoint: .center))
                Image(systemName: "plus")
                    .font(.system(size: side * 0.42, weight: .bold))
                    .foregroundStyle(Brand.onGreen)
            }
            .frame(width: side, height: side)
            .overlay(Circle().strokeBorder(Color.white.opacity(0.24), lineWidth: 0.6))
            .shadow(color: .black.opacity(scheme == .dark ? 0.4 : 0.2), radius: 6, y: 2)
            .contentShape(Circle())
        }
        .buttonStyle(PlusPress())
        .accessibilityLabel(Text("Add"))
        .accessibilityIdentifier("tab-add")
    }

    /// One press for the whole bar: the lens follows your finger, and letting go opens the tab under it.
    private var press: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { v in
                if finger == nil { onPlus = order[index(at: v.startLocation.x)].tab == .add }
                if !onPlus { finger = v.location.x } else if finger == nil { finger = v.location.x }
            }
            .onEnded { v in
                defer { finger = nil; onPlus = false }
                guard !onPlus else { return }
                select(tab(at: v.location.x))
            }
    }

    /// The tab you let go on, like Apple's bar: the one nearest your finger, even when it has drifted above or below
    /// the bar. Letting go on the + after sliding opens the tab beside it on your side (the + opens only on a tap).
    private func tab(at x: CGFloat) -> AppTab {
        let i = index(at: x)
        guard order[i].tab == .add else { return order[i].tab }
        return x < center(i) ? order[i - 1].tab : order[i + 1].tab
    }
}

/// The + gives a little as you press it, and springs back.
private struct PlusPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .brightness(configuration.isPressed ? -0.05 : 0)
            .animation(.spring(response: 0.28, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

// MARK: - The tabs' screens

/// What a tab's main screen needs around it: the system's own tab bar hidden (Setpoint's is drawn over the tabs), and
/// the full bar's room kept at the bottom whatever the bar's size, so pages never move as it shrinks, and bottom bars and
/// banners on every screen in the tab sit above it.
struct TabPage: ViewModifier {
    let tab: AppTab
    func body(content: Content) -> some View {
        content
            .environment(\.homeTab, tab)
            .background(TabRoom().frame(width: 0, height: 0).accessibilityHidden(true))
            .toolbar(.hidden, for: .tabBar)
    }
}

/// The bar's room, given to the tabs as a whole (the UIKit safe area of the tab controller), so it reaches screens
/// pushed inside a tab too: a SwiftUI inset on the tab only reached its main screen, and Plan my day's Save day and
/// the undo banner on pushed screens sat under the bar.
private struct TabRoom: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Probe { Probe() }
    func updateUIViewController(_ p: Probe, context: Context) { p.apply() }
    final class Probe: UIViewController {
        override func viewIsAppearing(_ animated: Bool) { super.viewIsAppearing(animated); apply() }
        override func viewSafeAreaInsetsDidChange() { super.viewSafeAreaInsetsDidChange(); apply() }
        func apply() {
            guard let tabs = tabBarController, let w = view.window ?? tabs.view.window else { return }
            let room = TabBarState.reserve(w.safeAreaInsets.bottom)
            if tabs.additionalSafeAreaInsets.bottom != room { tabs.additionalSafeAreaInsets.bottom = room }
        }
    }
}

/// Tapping the open tab on its main screen: the page back to its top, as a tap on the status bar does. The biggest
/// scrolling list in the middle of the screen (the Diary's day, not the row of days around it); other tabs' screens are
/// out of the window while they wait.
@MainActor enum TabScroll {
    static func toTop() {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        guard let w = scene?.keyWindow, let root = w.rootViewController, root.presentedViewController == nil else { return }
        let mid = CGPoint(x: w.bounds.midX, y: w.bounds.midY)
        var best: UIScrollView?
        var area: CGFloat = 0
        func walk(_ v: UIView) {
            if v.isHidden || v.alpha < 0.01 { return }
            if let sv = v as? UIScrollView, sv.scrollsToTop {
                let f = sv.convert(sv.bounds, to: w)
                let scrolls = sv.contentSize.height + sv.adjustedContentInset.top + sv.adjustedContentInset.bottom > sv.bounds.height + 1
                if scrolls, f.contains(mid), f.width * f.height > area { best = sv; area = f.width * f.height }
            }
            v.subviews.forEach(walk)
        }
        walk(root.view)
        if let sv = best { sv.setContentOffset(CGPoint(x: sv.contentOffset.x, y: -sv.adjustedContentInset.top), animated: true) }
    }
}

// MARK: - Shrinking while you scroll

extension View {
    /// On a tab's main scrolling page: scrolling down makes the tab bar compact, scrolling up or reaching the top
    /// makes it full again.
    func shrinksTabBar() -> some View { modifier(ShrinksTabBar()) }
}

/// The bar changes size once per scroll, not back and forth: it shrinks after you've scrolled down 40 pt (and are
/// past the first 80 pt of the page) and grows after you've scrolled back up 80 pt, or when you scroll up to the top,
/// never within a second of the last change on any page. Only a scroll that crosses into the top counts as reaching
/// it (a page sitting at its top, like the Diary's other days, says nothing).
private struct ShrinksTabBar: ViewModifier {
    /// A box, not a value: the scroll handler below is made once, and a plain value would stay what it was then.
    @MainActor private final class Last { var down: CGFloat = 0; var up: CGFloat = 0 }
    @State private var last = Last()
    /// A build-server screenshot holds it compact (asked once: this runs on every step of a scroll).
    private static let held = UserDefaults.standard.string(forKey: "bar") == "compact"
    func body(content: Content) -> some View {
        content.onScrollGeometryChange(for: CGFloat.self) { g in g.contentOffset.y + g.contentInsets.top } action: { old, new in
            let bar = TabBarState.shared
            if Self.held { return }
            if new < 24 {
                last.down = 0; last.up = 0
                if old >= 24, bar.compact { bar.set(false, byScroll: true) } // scrolled up to the top: full again
                return
            }
            let d = new - old
            if d > 0 { last.down += d; last.up = 0 } else { last.up -= d; last.down = 0 }
            guard Date().timeIntervalSince(bar.lastScrollChange) > 1 else { return }
            if !bar.compact, last.down > 40, new > 80 { bar.set(true, byScroll: true); last.down = 0 }
            else if bar.compact, last.up > 80 { bar.set(false, byScroll: true); last.up = 0 }
        }
    }
}
