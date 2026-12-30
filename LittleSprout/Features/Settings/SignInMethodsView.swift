import AuthenticationServices
import SwiftUI

/// LS-729：登入方式——把 Apple／Google 綁到目前帳號、解除，或替隱藏 Email 的帳號加上 Email。
struct SignInMethodsView: View {
    let model: SignInMethodsModel

    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @Environment(\.authorizationController) private var authorizationController
    @State private var unlinkTarget: LinkableProvider?
    @State private var isAddingEmail = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.block) {
                header
                content
            }
            .padding(.horizontal, AppSpacing.screenPad)
            .padding(.top, AppSpacing.item)
            .padding(.bottom, AppSpacing.block)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .appBackground()
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load() }
        .onChange(of: model.outcome) { _, outcome in
            guard case .linked(let provider) = outcome else { return }
            AccessibilityNotification.Announcement("已綁定 \(provider.displayName)").post()
        }
        .sheet(item: conflict) { SignInMethodConflictSheet(provider: $0) }
        .sheet(item: $unlinkTarget) { provider in
            DeleteConfirmationSheet(
                headTitle: "解除 \(provider.displayName) 綁定？",
                bodyText: model.methods.map { SignInMethodsCopy.unlinkBody($0, provider: provider) } ?? "",
                confirmLabel: "解除綁定",
                confirmIcon: "minus.circle",
                keepLabel: "保留",
                confirmAction: { try await model.unlink(provider) },
                errorCopy: { SignInMethodsCopy.unlinkError($0, canAddEmail: model.methods?.usableEmail == nil) }
            )
        }
        .fullScreenCover(isPresented: $isAddingEmail) {
            AddEmailFlow(service: model.service) {
                isAddingEmail = false
                Task { await model.load() }
            }
        }
        .alert("沒有綁定成功", isPresented: isShowingFailure, presenting: failure) { _ in
            Button("好", role: .cancel) {}
        } message: { error in
            Text(error.userFacingMessage)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: AppSpacing.label) {
            Text("登入方式")
                .appFont(.display, weight: .bold)
                .foregroundStyle(Color.lsTextPrimary)
                .accessibilityAddTraits(.isHeader)
            Text("綁定後，用哪一種登入都會進到同一個帳號。")
                .appFont(.body)
                .foregroundStyle(Color.lsTextSecondary)
        }
    }

    @ViewBuilder
    private var content: some View {
        if let methods = model.methods {
            SettingsCard {
                ForEach(LinkableProvider.allCases) { provider in
                    providerRow(provider, methods: methods)
                    SettingsRowDivider()
                }
                emailRow(methods)
            }
            if let footer = SignInMethodsCopy.footer(methods) {
                Text(footer)
                    .appFont(.body)
                    .foregroundStyle(Color.lsTextSecondary)
            }
        } else if model.loadError == nil {
            ProgressView().frame(maxWidth: .infinity)
        }
        if let error = model.loadError {
            errorRow(error)
        }
    }

    // MARK: - 列

    private func providerRow(_ provider: LinkableProvider, methods: SignInMethods) -> some View {
        let name = provider.displayName
        let identity = methods.identity(for: provider)
        return SignInMethodRow(
            name: name,
            okLabel: identity == nil ? nil : "已綁定",
            detail: identity.map(detail) ?? "還沒綁定",
            action: identity == nil
                ? .init(title: "綁定", accessibilityLabel: "綁定 \(name)") { link(provider) }
                : methods.canUnlink
                ? .init(title: "解除", accessibilityLabel: "解除 \(name) 綁定") { unlinkTarget = provider }
                : nil,
            isBusy: model.inFlight == provider,
            isDisabled: model.inFlight != nil
        ) {
            switch provider {
            case .apple:
                Image(systemName: "apple.logo").appIconFrame(.medium).foregroundStyle(Color.lsTextPrimary)
            case .google:
                Image("GoogleG").resizable().scaledToFit().appIconFrame(.medium)
            }
        }
    }

    private func detail(_ identity: SignInIdentity) -> String? {
        guard let email = identity.email else { return nil }
        return SignInMethods.isAppleRelay(email) ? "註冊時隱藏了 Email" : email
    }

    private func emailRow(_ methods: SignInMethods) -> some View {
        SignInMethodRow(
            name: "Email 驗證碼",
            okLabel: methods.usableEmail == nil ? nil : "可以使用",
            detail: methods.usableEmail ?? "還沒有可以收信的 Email",
            action: methods.usableEmail == nil
                ? .init(title: "加上", accessibilityLabel: "加上 Email") { isAddingEmail = true }
                : nil,
            isBusy: false,
            isDisabled: model.inFlight != nil
        ) {
            Image(systemName: "envelope").appIconFrame(.medium).foregroundStyle(Color.lsTextSecondary)
        }
    }

    private func errorRow(_ error: AppError) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.label) {
            Text(error.userFacingMessage)
                .appFont(.note)
                .foregroundStyle(Color.lsDanger)
            Button {
                Task { await model.load() }
            } label: {
                Text("重試")
                    .appFont(.body, weight: .semibold)
                    .frame(minHeight: 48)
                    .contentShape(Rectangle())
            }
            .foregroundStyle(Color.lsAccent)
        }
    }

    // MARK: - 結果

    private var conflict: Binding<LinkableProvider?> {
        Binding {
            guard case .usedByAnotherAccount(let provider) = model.outcome else { return nil }
            return provider
        } set: { if $0 == nil { model.outcome = nil } }
    }

    private var failure: AppError? {
        guard case .failed(let error) = model.outcome else { return nil }
        return error
    }

    private var isShowingFailure: Binding<Bool> {
        Binding { failure != nil } set: { if !$0 { model.outcome = nil } }
    }

    // MARK: - 綁定

    private func link(_ provider: LinkableProvider) {
        Task {
            switch provider {
            case .apple:
                await model.link(.apple, isCancellation: { $0 is CancellationError }, using: { service in
                    let (idToken, nonce) = try await requestAppleToken()
                    try await service.linkApple(idToken: idToken, nonce: nonce)
                })
            case .google:
                await model.link(.google, isCancellation: WelcomeView.isUserCanceledGoogleSignIn, using: { service in
                    try await service.linkGoogle { url in
                        try await webAuthenticationSession.authenticate(using: url, callbackURLScheme: "sproutday")
                    }
                })
            }
        }
    }

    private func requestAppleToken() async throws -> (idToken: String, nonce: String) {
        let nonce = AppleSignInNonce.randomNonce()
        let request = ASAuthorizationAppleIDProvider().createRequest()
        request.requestedScopes = [.email]
        request.nonce = AppleSignInNonce.sha256(nonce)
        let result: ASAuthorizationResult
        do {
            result = try await authorizationController.performRequest(request)
        } catch {
            // `.canceled` → nil：使用者自己關掉，不顯示訊息。
            throw AppError.fromAppleSignIn(error) ?? CancellationError()
        }
        guard case .appleID(let credential) = result,
              let token = credential.identityToken.flatMap({ String(data: $0, encoding: .utf8) })
        else { throw AppError.server(message: "無法取得 Apple 登入憑證", code: nil) }
        return (token, nonce)
    }
}

/// 一種登入方式：圖示、名稱、狀態與至多一顆動作鈕。AX 字級時按鈕移到文字下方、撐滿整列。
private struct SignInMethodRow<Icon: View>: View {
    struct Action {
        let title: String
        let accessibilityLabel: String
        let perform: () -> Void
    }

    let name: String
    let okLabel: String?
    let detail: String?
    let action: Action?
    let isBusy: Bool
    let isDisabled: Bool
    @ViewBuilder let icon: Icon

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let isStacked = dynamicTypeSize.isAccessibilitySize
        let layout = isStacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: AppSpacing.group))
            : AnyLayout(HStackLayout(spacing: AppSpacing.group))
        layout {
            HStack(alignment: isStacked ? .top : .center, spacing: AppSpacing.group) {
                icon.accessibilityHidden(true)
                texts
            }
            .accessibilityElement(children: .combine)
            if let action {
                button(action, isStacked: isStacked)
            }
        }
        .padding(.horizontal, AppSpacing.insetCard)
        .padding(.vertical, AppSpacing.item)
    }

    private var texts: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name)
                .appFont(.body, weight: .semibold)
                .foregroundStyle(Color.lsTextPrimary)
            if let okLabel {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark").appIconFrame(.small).accessibilityHidden(true)
                    Text(okLabel).appFont(.body, weight: .semibold)
                }
                .foregroundStyle(Color.lsSuccess)
            }
            if let detail {
                Text(detail)
                    .appFont(.body)
                    .foregroundStyle(Color.lsTextSecondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func button(_ action: Action, isStacked: Bool) -> some View {
        Button(action: action.perform) {
            // 處理中保留原字占位，按鈕寬度不跳動。
            Text(action.title)
                .appFont(.body, weight: .semibold)
                .foregroundStyle(Color.lsTextPrimary)
                .opacity(isBusy ? 0 : 1)
                .overlay { if isBusy { ProgressView() } }
                .padding(.horizontal, AppSpacing.item)
                .frame(maxWidth: isStacked ? .infinity : nil, minHeight: 48)
                .background(Color.lsSurface2, in: RoundedRectangle(cornerRadius: AppSpacing.radiusMedium))
        }
        .disabled(isDisabled)
        .accessibilityLabel(isBusy ? "\(action.accessibilityLabel)，處理中" : action.accessibilityLabel)
    }
}

/// 要綁的 Apple／Google 已經是另一個帳號的登入方式：不綁、不合併，說明怎麼辦。
private struct SignInMethodConflictSheet: View {
    let provider: LinkableProvider

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let name = provider.displayName
        VStack(spacing: 0) {
            Capsule()
                .fill(Color.lsBorder)
                .frame(width: 36, height: 5)
                .padding(.top, AppSpacing.block)
                .padding(.bottom, AppSpacing.tight)
                .accessibilityHidden(true)
            ScrollView {
                VStack(alignment: .leading, spacing: AppSpacing.item) {
                    Text("這個 \(name) 帳號已經用在另一個 Sprout Day 帳號")
                        .appFont(.lead, weight: .bold)
                        .foregroundStyle(Color.lsTextPrimary)
                        .accessibilityAddTraits(.isHeader)
                    Text("一種登入方式只能屬於一個帳號，所以這次沒有綁定，兩個帳號的內容都沒有變。")
                        .appFont(.body)
                        .foregroundStyle(Color.lsTextPrimary)
                    Text("如果那個帳號你不要了：先登出，改用 \(name) 登入，在設定裡刪除那個帳號，再回來綁定。")
                        .appFont(.body)
                        .foregroundStyle(Color.lsTextSecondary)
                }
                .padding(.horizontal, AppSpacing.screenPad)
                .padding(.vertical, AppSpacing.item)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .clipped()
            PrimaryButton(title: "知道了") { dismiss() }
                .padding(.horizontal, AppSpacing.screenPad)
                .padding(.top, AppSpacing.group)
                .padding(.bottom, AppSpacing.block)
        }
        .background(Color.lsSurface)
        .presentationDetents(dynamicTypeSize.isAccessibilitySize ? [.large] : [.medium, .large])
        .presentationDragIndicator(.hidden)
        .presentationContentInteraction(.scrolls)
    }
}

/// 加上 Email：沿用登入的「輸入信箱 → 輸入驗證碼」兩頁。
private struct AddEmailFlow: View {
    let service: any SignInMethodsService
    let onAdded: () -> Void

    @State private var sentTo: [String] = []

    var body: some View {
        let flow = EmailCodeFlow.addEmail(service)
        NavigationStack(path: $sentTo) {
            EmailSignInView(flow: flow) { sentTo.append($0) }
                .navigationDestination(for: String.self) { email in
                    OTPVerificationView(email: email, flow: flow, onVerified: onAdded)
                }
        }
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        SignInMethodsView(model: SignInMethodsModel(service: PreviewSignInMethodsService(methods: .previewLinked)))
    }
}
#endif
