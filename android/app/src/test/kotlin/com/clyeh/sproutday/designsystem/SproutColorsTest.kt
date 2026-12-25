package com.clyeh.sproutday.designsystem

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.graphics.toArgb
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** 色值快照＋WCAG 對比（LS-679）。改任何一個色值都要在這裡明示改，不能悄悄漂移。 */
class SproutColorsTest {
    @Test
    fun lightPaletteMatchesSnapshot() {
        assertEquals(
            """
            primary=#F3C8D4
            onPrimary=#8E2447
            primaryInk=#8E2447
            selected=#F6DDE2
            canvas=#FAF3F5
            surface=#FFFFFF
            ink=#362B2F
            muted=#715C65
            growth=#E6F0E9
            milestone=#F8DECC
            weight=#FFF1C2
            separator=#E7D7DE
            controlOutline=#8A6470
            """.trimIndent(),
            snapshot(LightSproutColors),
        )
    }

    @Test
    fun darkPaletteMatchesSnapshot() {
        assertEquals(
            """
            primary=#F3C8D4
            onPrimary=#8E2447
            primaryInk=#F3C8D4
            selected=#3D2A32
            canvas=#191215
            surface=#261D21
            ink=#F7ECEF
            muted=#CDB8C0
            growth=#24322A
            milestone=#3D2C21
            weight=#39321F
            separator=#43343A
            controlOutline=#9B7580
            """.trimIndent(),
            snapshot(DarkSproutColors),
        )
    }

    /** 長輩硬約束：所有「字在底上」的組合 ≥4.5:1。 */
    @Test
    fun textPairsMeetContrast() {
        for ((mode, c) in modes) {
            val tints = mapOf("growth" to c.growth, "milestone" to c.milestone, "weight" to c.weight)
            val pages = mapOf("canvas" to c.canvas, "surface" to c.surface)
            val pairs =
                listOf(Triple("onPrimary/primary", c.onPrimary, c.primary)) +
                    (pages + tints + ("selected" to c.selected)).map { Triple("ink/${it.key}", c.ink, it.value) } +
                    (pages + tints).map { Triple("muted/${it.key}", c.muted, it.value) } +
                    (pages + ("selected" to c.selected)).map {
                        Triple("primaryInk/${it.key}", c.primaryInk, it.value)
                    }
            for ((name, fg, bg) in pairs) assertContrast("$mode $name", fg, bg, MIN_TEXT_CONTRAST)
        }
    }

    /** 控制外框（輸入框、次要按鈕的邊界）≥3:1。[SproutColors.separator] 只是裝飾分隔線，不在此列。 */
    @Test
    fun controlOutlineMeetsNonTextContrast() {
        for ((mode, c) in modes) {
            assertContrast("$mode controlOutline/surface", c.controlOutline, c.surface, MIN_NON_TEXT_CONTRAST)
            assertContrast("$mode controlOutline/canvas", c.controlOutline, c.canvas, MIN_NON_TEXT_CONTRAST)
        }
    }

    private val modes = listOf("淺色" to LightSproutColors, "深色" to DarkSproutColors)

    private fun assertContrast(
        name: String,
        foreground: Color,
        background: Color,
        minimum: Float,
    ) {
        val (high, low) = listOf(foreground.luminance(), background.luminance()).sortedDescending()
        val ratio = (high + LUMINANCE_OFFSET) / (low + LUMINANCE_OFFSET)
        assertTrue("$name 對比 $ratio < $minimum", ratio >= minimum)
    }

    private fun snapshot(c: SproutColors): String =
        listOf(
            "primary" to c.primary,
            "onPrimary" to c.onPrimary,
            "primaryInk" to c.primaryInk,
            "selected" to c.selected,
            "canvas" to c.canvas,
            "surface" to c.surface,
            "ink" to c.ink,
            "muted" to c.muted,
            "growth" to c.growth,
            "milestone" to c.milestone,
            "weight" to c.weight,
            "separator" to c.separator,
            "controlOutline" to c.controlOutline,
        ).joinToString("\n") { (name, color) -> "$name=#%06X".format(color.toArgb() and RGB_MASK) }

    private companion object {
        const val MIN_TEXT_CONTRAST = 4.5f
        const val MIN_NON_TEXT_CONTRAST = 3f
        const val LUMINANCE_OFFSET = 0.05f
        const val RGB_MASK = 0xFFFFFF
    }
}
