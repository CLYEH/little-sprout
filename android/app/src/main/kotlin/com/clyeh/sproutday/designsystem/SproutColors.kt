package com.clyeh.sproutday.designsystem

import androidx.compose.runtime.Immutable
import androidx.compose.ui.graphics.Color

/**
 * 柔粉視覺的語意色票（LS-679）。名稱與淺色值照
 * `docs/design-proposals/soft-social-20261009/skill/references/visual-system.md`「語意色彩」表；
 * [onPrimary] 是該表 `primary-ink` 用在主鈕底上的角色，獨立成欄是因為深色模式下兩者不同值。
 *
 * **深色值不是核准稿**：提案沒有深色稿。除 [growth]／[milestone]／[weight] 外沿用 iOS 同一批 token（LS-507）的推導值；
 * 那三個成長輔助色 iOS 沒有定義，是本票推導的。
 */
@Immutable
data class SproutColors(
    val primary: Color,
    val onPrimary: Color,
    val primaryInk: Color,
    val selected: Color,
    val canvas: Color,
    val surface: Color,
    val ink: Color,
    val muted: Color,
    val growth: Color,
    val milestone: Color,
    val weight: Color,
    val separator: Color,
    val controlOutline: Color,
)

val LightSproutColors =
    SproutColors(
        primary = Color(0xFFF3C8D4),
        onPrimary = Color(0xFF8E2447),
        primaryInk = Color(0xFF8E2447),
        selected = Color(0xFFF6DDE2),
        canvas = Color(0xFFFAF3F5),
        surface = Color(0xFFFFFFFF),
        ink = Color(0xFF362B2F),
        muted = Color(0xFF715C65),
        growth = Color(0xFFE6F0E9),
        milestone = Color(0xFFF8DECC),
        weight = Color(0xFFFFF1C2),
        separator = Color(0xFFE7D7DE),
        controlOutline = Color(0xFF8A6470),
    )

val DarkSproutColors =
    SproutColors(
        primary = Color(0xFFF3C8D4),
        onPrimary = Color(0xFF8E2447),
        primaryInk = Color(0xFFF3C8D4),
        selected = Color(0xFF3D2A32),
        canvas = Color(0xFF191215),
        surface = Color(0xFF261D21),
        ink = Color(0xFFF7ECEF),
        muted = Color(0xFFCDB8C0),
        growth = Color(0xFF24322A),
        milestone = Color(0xFF3D2C21),
        weight = Color(0xFF39321F),
        separator = Color(0xFF43343A),
        controlOutline = Color(0xFF9B7580),
    )
