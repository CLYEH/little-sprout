import CoreGraphics

/// `JoinCodeView`（06／06b／06c）依 `FamilyStore.requestJoinState` 決定顯示哪一態——過期
/// （`LS011`）與次數用盡（`LS012`）各自有專屬文案與預寫訊息（票文 Scope 第 1 點「過期與次數
/// 用盡兩種文案分開」），其餘錯誤（碼不存在、已是成員、已有待審申請…）落回一般錯誤列，不需要
/// 專屬版面。抽成獨立、可測試的純值型別，理由同 `InvitePhase`（見該檔文件註解）。
enum JoinCodeFormPhase: Equatable {
    case idle
    case submitting
    /// 邀請碼已過期（06b）。
    case expired
    /// 邀請碼使用次數已用完（06c）。
    case exhausted
    /// 其餘錯誤（碼不存在、已是成員、已有待審申請、網路失敗…）——沿用一般 `errorRow` 顯示
    /// `error.userFacingMessage`，不需要專屬版面。
    case genericError(AppError)

    init(requestJoinState: FamilyOperationState) {
        if requestJoinState.isSubmitting {
            self = .submitting
            return
        }
        guard case .failure(let error) = requestJoinState else {
            self = .idle
            return
        }
        switch Self.code(of: error) {
        case LSErrorCode.inviteCodeExpired.rawValue:
            self = .expired
        case LSErrorCode.inviteCodeExhausted.rawValue:
            self = .exhausted
        default:
            self = .genericError(error)
        }
    }

    /// 六格邊框與判決句是否該切成「錯誤態」——過期／用盡／其他錯誤皆是，送出中／閒置不是。
    var isError: Bool {
        switch self {
        case .idle, .submitting: false
        case .expired, .exhausted, .genericError: true
        }
    }

    private static func code(of error: AppError) -> String? {
        switch error {
        case .validationRetryable(_, let code), .retryableSystem(_, let code),
             .rejected(_, let code), .server(_, let code):
            return code
        case .network, .appleSignInFailed:
            return nil
        }
    }
}

// MARK: - 文案

extension JoinCodeFormPhase {
    /// 過期／用完：這支碼打不通了，要換新的，不必留著鍵盤遮住原因。
    var needsNewCode: Bool { self == .expired || self == .exhausted }

    var headline: String {
        switch self {
        case .expired: "這組邀請碼已經過期了。"
        case .exhausted: "這組邀請碼的次數用完了。"
        case .genericError(let error): error.userFacingMessage
        case .idle, .submitting: ""
        }
    }

    var policyNote: String {
        switch self {
        case .expired: "邀請碼從產生那天算 7 天。"
        case .exhausted: "一組邀請碼最多 5 位家人可以用，避免被轉傳出去。"
        case .idle, .submitting, .genericError: ""
        }
    }

    var prewrittenMessage: String {
        switch self {
        case .expired: "我的邀請碼過期了，可以再產生一組新的給我嗎？"
        case .exhausted: "邀請碼的名額用完了，可以再產生一組新的給我嗎？"
        case .idle, .submitting, .genericError: ""
        }
    }

    var prewrittenNote: String {
        "按下後會開啟訊息，內容先幫你寫好：「\(prewrittenMessage)」"
    }
}

/// 邀請碼頁量到的高度，決定鍵盤開著時露出整段還是只露輸入框。
struct JoinCodeLayoutMetrics: Equatable {
    var visibleHeight: CGFloat = 0
    var sectionHeight: CGFloat = 0
    var fieldHeight: CGFloat = 0
    var inputHeight: CGFloat = 0

    var fitsSection: Bool { sectionHeight <= visibleHeight }
}
