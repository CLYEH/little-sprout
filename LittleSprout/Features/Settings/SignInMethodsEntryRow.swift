import SwiftUI

/// LS-729：設定 › 帳號的「登入方式」列。副標是目前能用的方式，還沒查到（或查不到）時不顯示。
struct SignInMethodsEntryRow: View {
    @Environment(\.signInMethodsService) private var service

    var body: some View {
        if let service {
            Row(service: service)
            SettingsRowDivider()
        }
    }

    private struct Row: View {
        @State private var model: SignInMethodsModel

        init(service: any SignInMethodsService) {
            _model = State(initialValue: SignInMethodsModel(service: service))
        }

        var body: some View {
            NavigationLink {
                SignInMethodsView(model: model)
            } label: {
                SettingsRowView(icon: "key", label: "登入方式", value: value)
            }
            .task { await model.load() }
        }

        private var value: String? {
            guard let names = model.methods?.usableNames, !names.isEmpty else { return nil }
            return names.joined(separator: "、")
        }
    }
}
