import SwiftUI
import LocalAuthentication

/// Optional lock: Face ID, Touch ID or the iPhone's passcode before the app shows anything, and a cover over the
/// screen whenever the app leaves the foreground, so the app switcher never shows balances or purchases.
@MainActor
final class AppLock: ObservableObject {
    static let shared = AppLock()
    @Published var locked: Bool
    @Published var covered = false
    private var busy = false
    private var leftAt: Date? = nil
    /// Back within this long (a quick look at a message), and it stays open.
    static let grace: TimeInterval = 30

    private init() {
        locked = Demo.screen == "lock" || (!Demo.active && Store.shared.data.settings.lockApp && AppLock.available)
    }

    /// Whether this iPhone can lock at all: it needs a passcode (Face ID and Touch ID fall back to it).
    static var available: Bool { LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) }

    static var biometry: LABiometryType {
        let c = LAContext()
        _ = c.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        return c.biometryType
    }

    var enabled: Bool { Store.shared.data.settings.lockApp && AppLock.available }

    func phaseChanged(_ p: ScenePhase) {
        guard !Demo.active else { return }
        switch p {
        case .background:
            covered = enabled
            if enabled, leftAt == nil { leftAt = Date() }
        case .inactive:
            if enabled && !busy { covered = true }     // the app switcher takes its picture now
        case .active:
            covered = false
            if enabled, let t = leftAt, Date().timeIntervalSince(t) > AppLock.grace { locked = true }
            leftAt = nil
            if locked { unlock() }
        @unknown default: break
        }
    }

    /// Asks for Face ID / Touch ID, or the passcode.
    func unlock(_ done: ((Bool) -> Void)? = nil) {
        guard !Demo.active else { return }
        guard !busy else { return }
        let ctx = LAContext()
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else {
            // no passcode on this iPhone any more: a lock that can't be opened would shut the person out
            locked = false; done?(false); return
        }
        busy = true
        let reason = Store.shared.t("lockReason")
        ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { ok, _ in
            Task { @MainActor in
                self.busy = false
                if ok { self.locked = false; self.covered = false }
                done?(ok)
            }
        }
    }
}

/// What shows instead of the app while it is locked, or while it is in the app switcher.
struct LockCover: View {
    @EnvironmentObject var store: Store
    @ObservedObject var lock: AppLock
    @Environment(\.palette) private var p

    var body: some View {
        ZStack {
            p.bg.ignoresSafeArea()
            VStack(spacing: 18) {
                Icon3D(name: "lock", size: 84, shadow: true)
                Text(store.t("lockedT")).font(.alx(22, .bold)).foregroundStyle(p.label)
                if lock.locked {
                    Text(store.t("lockedP")).font(.alx(15)).foregroundStyle(p.label2).multilineTextAlignment(.center)
                        .padding(.horizontal, 40)
                    PrimaryButton(title: store.t(AppLock.biometry == .faceID ? "unlockFace" : AppLock.biometry == .touchID ? "unlockTouch" : "unlockCode")) {
                        lock.unlock()
                    }
                    .padding(.horizontal, 40).padding(.top, 6)
                }
            }
        }
        .accessibilityElement(children: .contain)
    }
}
