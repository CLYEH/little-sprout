@testable import LittleSprout
import SwiftUI
import XCTest

/// LS-507：色彩 token 快照——淺／深各一組色值逐一斷言。淺色值取自柔粉提案
/// （`docs/design-proposals/soft-social-20261009/skill/references/visual-system.md`），深色值是依該規範推導的；
/// 改任何一個 Color Set 都要同時改這張表（也就是改色一定是刻意的）。
@MainActor
final class DesignTokenSnapshotTests: XCTestCase {
    private struct Token {
        let name: String
        let color: Color
        let light: UInt32
        let dark: UInt32
    }

    private static let snapshot: [Token] = [
        Token(name: "bg", color: .lsBackground, light: 0xFAF3F5, dark: 0x191215),
        Token(name: "bg-lit", color: .lsBackgroundLit, light: 0xFAF3F5, dark: 0x191215),
        Token(name: "surface", color: .lsSurface, light: 0xFFFFFF, dark: 0x261D21),
        Token(name: "surface-2", color: .lsSurface2, light: 0xF6DDE2, dark: 0x3D2A32),
        Token(name: "accent-soft", color: .lsAccentSoft, light: 0xF6DDE2, dark: 0x3D2A32),
        Token(name: "accent", color: .lsAccent, light: 0x8E2447, dark: 0xF3C8D4),
        Token(name: "accent-on-paper", color: .lsAccentOnPaper, light: 0x8E2447, dark: 0xF3C8D4),
        Token(name: "primary-fill", color: .lsPrimaryFill, light: 0xF3C8D4, dark: 0xF3C8D4),
        Token(name: "on-primary", color: .lsOnPrimary, light: 0x8E2447, dark: 0x8E2447),
        Token(name: "on-accent", color: .lsOnAccent, light: 0xFFFFFF, dark: 0x191215),
        Token(name: "on-photo", color: .lsOnPhoto, light: 0xFFFFFF, dark: 0xFFFFFF),
        Token(name: "text-primary", color: .lsTextPrimary, light: 0x362B2F, dark: 0xF7ECEF),
        Token(name: "text-secondary", color: .lsTextSecondary, light: 0x715C65, dark: 0xCDB8C0),
        Token(name: "border", color: .lsBorder, light: 0xE7D7DE, dark: 0x43343A),
        Token(name: "control-line", color: .lsControlLine, light: 0x8A6470, dark: 0x9B7580),
        Token(name: "print-paper", color: .lsPrintPaper, light: 0xFFFFFF, dark: 0x261D21),
        Token(name: "print-ink", color: .lsPrintInk, light: 0x362B2F, dark: 0xF7ECEF),
        Token(name: "print-ink-secondary", color: .lsPrintInkSecondary, light: 0x715C65, dark: 0xCDB8C0),
        Token(name: "paper-edge", color: .lsPaperEdge, light: 0xE7D7DE, dark: 0x43343A),
        Token(name: "paper-rule", color: .lsPaperRule, light: 0xE7D7DE, dark: 0x43343A)
    ]

    func test_colorTokens_light() {
        assertSnapshot(.light, expected: \.light)
    }

    func test_colorTokens_dark() {
        assertSnapshot(.dark, expected: \.dark)
    }

    private func assertSnapshot(_ scheme: ColorScheme, expected: KeyPath<Token, UInt32>) {
        var environment = EnvironmentValues()
        environment.colorScheme = scheme
        for token in Self.snapshot {
            let resolved = token.color.resolve(in: environment)
            let actual = [resolved.red, resolved.green, resolved.blue]
                .reduce(UInt32(0)) { $0 << 8 | UInt32(($1 * 255).rounded()) }
            XCTAssertEqual(
                actual, token[keyPath: expected],
                String(format: "%@（\(scheme)）應為 #%06X，實際 #%06X", token.name, token[keyPath: expected], actual)
            )
            XCTAssertEqual(resolved.opacity, 1, accuracy: 0.001, "\(token.name)（\(scheme)）應為不透明色")
        }
    }
}
