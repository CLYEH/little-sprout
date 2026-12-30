import Foundation
@testable import LittleSprout
import XCTest

/// LS-712：卡片上「誰分享的」——作者 id 從各表的欄位帶到卡片內容，再對到家庭成員。
@MainActor
final class FeedAuthorTests: XCTestCase {
    private let family = Family(id: UUID(), name: "林家", createdBy: UUID(), createdAt: Date(), requireApproval: true)

    func test_assemble_carriesAuthorOfDiaryAlbumAndPhoto() async throws {
        let (diaryID, albumID, mediaID) = (UUID(), UUID(), UUID())
        let (mom, dad, grandma) = (UUID(), UUID(), UUID())
        let stub = StubTimelineAPIClient()
        stub.setFetchDiariesHandler { _ in
            [DiaryRow(id: diaryID, body: "x", entryDate: Date(), createdAt: Date(), authorId: mom)]
        }
        stub.setFetchAlbumsHandler { _ in
            [AlbumRow(id: albumID, title: "y", coverMediaId: nil, createdBy: dad)]
        }
        stub.setFetchMediaHandler { _ in
            [MediaRow(
                id: mediaID, storagePath: "f/a.jpg", type: .photo, width: 4, height: 3, thumbPath: nil,
                thumbWidth: nil, thumbHeight: nil, durationSeconds: nil, uploadedBy: grandma
            )]
        }

        let entries = try await TimelineContentAssembler.assemble(
            pointers: [
                pointer(kind: .diary, refId: diaryID), pointer(kind: .album, refId: albumID),
                pointer(kind: .media, refId: mediaID)
            ],
            apiClient: stub
        )

        XCTAssertEqual(entries.map(\.authorID), [mom, dad, grandma])
    }

    func test_feedAuthor_findsMember() {
        let store = FamilyStore.preview(withFamily: family)
        let grandma = FamilyMember(userID: UUID(), role: .member, displayName: "阿嬤", avatarURL: nil)
        store.seedMembersForPreview([grandma])
        XCTAssertEqual(store.feedAuthor(id: grandma.userID).name, "阿嬤")
    }

    /// 帳號刪除後作者欄位是 NULL；查不到人時不猜名字。
    func test_feedAuthor_unknownFallsBackToFamily() {
        let store = FamilyStore.preview(withFamily: family)
        XCTAssertEqual(store.feedAuthor(id: nil).name, "家人")
        XCTAssertEqual(store.feedAuthor(id: UUID()).name, "家人")
    }
}

/// 作者列第二行「今天・小禾・2 歲 3 個月」。
final class FeedCardMetaTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Taipei")!
        return calendar
    }

    private func date(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }

    /// 斷言可讀的字，不管看不見的防斷行字元。
    private func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{00A0}", with: " ").replacingOccurrences(of: "\u{2060}", with: "")
    }

    func test_dayText_todayYesterdayAndOlder() {
        let now = date("2026-10-06T04:00:00Z")
        func day(_ iso: String) -> String { plain(FeedCardMeta.dayText(date(iso), now: now, calendar: calendar)) }
        XCTAssertEqual(day("2026-10-05T16:30:00Z"), "今天", "台北時間 10/6 凌晨也是今天")
        XCTAssertEqual(day("2026-10-05T15:30:00Z"), "昨天")
        XCTAssertEqual(day("2026-09-08T04:00:00Z"), "9 月 8 日")
        XCTAssertEqual(day("2025-12-31T04:00:00Z"), "2025 年 12 月 31 日", "不是今年才帶年份")
    }

    /// 裝置用民國曆時，年份仍是西元。
    func test_dayText_ignoresDeviceCalendarYear() {
        var roc = Calendar(identifier: .republicOfChina)
        roc.timeZone = TimeZone(identifier: "Asia/Taipei")!
        let text = FeedCardMeta.dayText(date("2025-12-31T04:00:00Z"), now: date("2026-10-06T04:00:00Z"), calendar: roc)
        XCTAssertEqual(plain(text), "2025 年 12 月 31 日")
    }

    func test_text_joinsDateNoteAndChildren() {
        let now = date("2026-10-06T04:00:00Z")
        let children = [("小禾", "2024-07-01"), ("小安", "2026-02-01")].map { name, born in
            Child(
                id: UUID(), name: name, birthday: BirthdayFormat.date(fromWireString: born)!, avatarURL: nil,
                deletedAt: nil, createdAt: now
            )
        }
        func text(_ children: [Child], note: String? = nil) -> String {
            plain(FeedCardMeta.text(
                date: now, children: children, ageAsOf: now, ageTimeZone: calendar.timeZone, note: note, now: now,
                calendar: calendar
            ))
        }
        XCTAssertEqual(text([]), "今天")
        XCTAssertEqual(text([], note: "新增相簿"), "今天・新增相簿")
        XCTAssertEqual(text(children), "今天・小禾・2 歲 3 個月、小安・8 個月大")
        let raw = FeedCardMeta.text(date: now, children: children, ageAsOf: now, now: now, calendar: calendar)
        XCTAssertTrue(raw.contains("小\u{2060}禾"), "名字中間不能斷行")
    }
}
