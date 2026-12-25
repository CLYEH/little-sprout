package com.clyeh.sproutday.designsystem

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Shapes
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.intl.LocaleList
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.sp

/**
 * 字級（提案：頁標題 22、大數值 26、正文與動作 17、次要資訊 13）。不打包字型：稿面的 Noto Sans TC 由系統 CJK 字型提供，
 * `zh-TW` localeList 讓系統挑繁中字形。行高用 em——Android 14 起 sp 是非線性縮放，sp 行高在大字型下會和字級脫節。
 */
object SproutTextStyles {
    val pageTitle = style(22.sp, FontWeight.Bold)
    val display = style(26.sp, FontWeight.Bold)
    val body = style(17.sp, FontWeight.Normal)
    val action = style(17.sp, FontWeight.SemiBold)
    val strong = style(17.sp, FontWeight.Bold)
    val meta = style(13.sp, FontWeight.Normal)

    private fun style(
        size: TextUnit,
        weight: FontWeight,
    ) = TextStyle(fontSize = size, fontWeight = weight, lineHeight = 1.4.em, localeList = LocaleList("zh-TW"))
}

object SproutSpacing {
    val xs = 4.dp
    val sm = 8.dp
    val md = 10.dp
    val lg = 12.dp
    val xl = 16.dp
    val xxl = 24.dp
}

/** 圓角：卡片 16、按鈕與輸入框 12。 */
object SproutRadius {
    val control = 12.dp
    val card = 16.dp
}

private val LocalSproutColors = staticCompositionLocalOf { LightSproutColors }

object SproutTheme {
    val colors: SproutColors
        @Composable get() = LocalSproutColors.current
}

/** app 的 theme：提供 [SproutColors]，並把它對映進 M3 `colorScheme`／`typography`／`shapes`，讓原生 M3 元件同色系。 */
@Composable
fun SproutTheme(
    darkTheme: Boolean = isSystemInDarkTheme(),
    content: @Composable () -> Unit,
) {
    val colors = if (darkTheme) DarkSproutColors else LightSproutColors
    CompositionLocalProvider(LocalSproutColors provides colors) {
        MaterialTheme(
            colorScheme = colors.toColorScheme(darkTheme),
            typography =
                Typography(
                    headlineSmall = SproutTextStyles.display,
                    titleLarge = SproutTextStyles.pageTitle,
                    titleMedium = SproutTextStyles.strong,
                    bodyLarge = SproutTextStyles.body,
                    labelLarge = SproutTextStyles.action,
                    bodySmall = SproutTextStyles.meta,
                ),
            shapes =
                Shapes(
                    medium = RoundedCornerShape(SproutRadius.control),
                    large = RoundedCornerShape(SproutRadius.card),
                ),
        ) {
            CompositionLocalProvider(LocalContentColor provides colors.ink, content = content)
        }
    }
}

private fun SproutColors.toColorScheme(darkTheme: Boolean) =
    (if (darkTheme) darkColorScheme() else lightColorScheme()).copy(
        primary = primaryInk,
        onPrimary = surface,
        primaryContainer = primary,
        onPrimaryContainer = onPrimary,
        secondaryContainer = selected,
        onSecondaryContainer = primaryInk,
        background = canvas,
        onBackground = ink,
        surface = surface,
        onSurface = ink,
        surfaceVariant = surface,
        onSurfaceVariant = muted,
        surfaceContainerLowest = surface,
        surfaceContainerLow = surface,
        surfaceContainer = surface,
        surfaceContainerHigh = surface,
        surfaceContainerHighest = surface,
        outline = controlOutline,
        outlineVariant = separator,
    )
