import SwiftUI
import UIKit

/// A page with a Save button never throws your changes away on a swipe. Nothing changed: swiping it down closes it, as
/// everywhere. Something changed: it stays, and asks whether to save, discard, or keep editing. (Cancel still discards:
/// you said so.) Put it on the sheet's whole NavigationStack, so it asks from a screen pushed inside it too.
struct KeepChanges: ViewModifier {
    let changed: Bool
    let canSave: Bool
    let save: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var asking = false
    private var question: LocalizedStringKey { canSave ? "Save your changes?" : "Discard your changes?" }

    func body(content: Content) -> some View {
        content
            .interactiveDismissDisabled(changed)
            .background { SwipeWatcher { if changed { asking = true } }.accessibilityHidden(true) }
            .alert(question, isPresented: $asking) {
                if canSave {
                    // once the question has gone: saving can close the page, or ask where else to update
                    Button("Save") { Task { try? await Task.sleep(for: .milliseconds(300)); save() } }
                }
                Button("Discard changes", role: .destructive) { dismiss() }
                Button("Keep editing", role: .cancel) {}
            }
    }
}

extension View {
    /// Swiping this page down asks first when something was changed (`changed`) and not saved yet.
    func keepsChanges(_ changed: Bool, canSave: Bool = true, save: @escaping () -> Void = {}) -> some View {
        modifier(KeepChanges(changed: changed, canSave: canSave, save: save))
    }
}

/// Hears about a swipe that tried to close the sheet and wasn't allowed to. SwiftUI can block the swipe but doesn't say
/// it happened; UIKit tells the sheet's delegate, so this listens in front of SwiftUI's own and passes everything on.
private struct SwipeWatcher: UIViewControllerRepresentable {
    let tried: () -> Void
    func makeUIViewController(context: Context) -> Host { Host() }
    func updateUIViewController(_ host: Host, context: Context) { host.listener.tried = tried; host.listen() }

    final class Host: UIViewController {
        let listener = Listener()
        override func loadView() { view = UIView(); view.isUserInteractionEnabled = false; view.backgroundColor = .clear }
        override func viewDidAppear(_ animated: Bool) { super.viewDidAppear(animated); listen() }
        func listen() {
            var top: UIViewController = self
            while let p = top.parent { top = p }
            guard top !== self, top.presentingViewController != nil, let sheet = top.presentationController, sheet.delegate !== listener else { return }
            listener.original = sheet.delegate
            sheet.delegate = listener
            // the sheet only borrows its delegate: kept with the sheet itself, so SwiftUI still hears that it closed
            objc_setAssociatedObject(sheet, &Self.key, listener, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        }
        nonisolated(unsafe) private static var key: UInt8 = 0
    }

    final class Listener: NSObject, UISheetPresentationControllerDelegate {
        nonisolated(unsafe) weak var original: (any NSObjectProtocol)?
        var tried: () -> Void = {}
        func presentationControllerDidAttemptToDismiss(_ sheet: UIPresentationController) { tried() }
        nonisolated override func responds(to s: Selector!) -> Bool { super.responds(to: s) || original?.responds(to: s) == true }
        nonisolated override func forwardingTarget(for s: Selector!) -> Any? { original }
    }
}
