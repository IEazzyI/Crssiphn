#if PLAY
import SwiftUI
import UIKit

// SDL owns UIApplicationMain. Present the disc UI on the same UIKit loop,
// and retain access to the chosen file until the runtime closes the disc.
@MainActor private enum Gate {
    static var window: UIWindow?
    static var session: DiscSession?
}

@MainActor @_cdecl("CSChooseDisc")
public func chooseDisc(_ metal: UnsafeMutablePointer<Int32>) -> UnsafeMutablePointer<CChar>? {
    precondition(Thread.isMainThread)
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let window: UIWindow
    if let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first {
        window = UIWindow(windowScene: scene)
    } else {
        window = UIWindow(frame: UIScreen.main.bounds)
    }
    let session = DiscSession()
    Gate.session = session
    Gate.window = window
    window.rootViewController = UIHostingController(rootView: Console(session: session))
    window.windowLevel = .normal + 1
    window.makeKeyAndVisible()
    while session.launchURL == nil {
        autoreleasepool {
            _ = RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.1))
        }
    }
    guard let url = session.launchURL else { return nil }
    metal.pointee = session.useMetal ? 1 : 0
    return url.withUnsafeFileSystemRepresentation { path in
        guard let path else { return nil }
        return strdup(path)
    }
}

@MainActor @_cdecl("CSHideGate")
public func hideGate() {
    Gate.window?.isHidden = true
    Gate.window?.rootViewController = nil
    Gate.window = nil
}
#endif
