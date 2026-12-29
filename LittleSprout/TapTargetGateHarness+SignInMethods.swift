#if DEBUG
import SwiftUI

/// LS-729：登入方式的兩個 host。深色由 `-LSSignInMethodsDark 1` 開啟。
extension TapTargetGateHarness {
    @MainActor
    static var signInMethodsHost: some View { signInMethods(.previewLinked) }

    @MainActor
    static var signInMethodsHiddenEmailHost: some View { signInMethods(.previewHiddenEmail) }

    @MainActor
    private static func signInMethods(_ methods: SignInMethods) -> some View {
        NavigationStack {
            SignInMethodsView(model: SignInMethodsModel(service: PreviewSignInMethodsService(methods: methods)))
        }
        .preferredColorScheme(UserDefaults.standard.bool(forKey: "LSSignInMethodsDark") ? .dark : .light)
    }
}
#endif
