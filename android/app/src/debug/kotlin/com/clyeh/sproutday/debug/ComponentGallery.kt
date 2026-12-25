package com.clyeh.sproutday.debug

import androidx.activity.compose.BackHandler
import androidx.activity.compose.LocalActivity
import androidx.compose.foundation.background
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.core.view.WindowCompat
import com.clyeh.sproutday.designsystem.SproutSpacing
import com.clyeh.sproutday.designsystem.SproutTab
import com.clyeh.sproutday.designsystem.SproutTabBar
import com.clyeh.sproutday.designsystem.SproutTextButton
import com.clyeh.sproutday.designsystem.SproutTheme

/** 元件預覽頁（LS-679，只在 debug build）：列出設計系統全部元件，淺／深可切換，供對稿。文案取自提案稿。 */
@Composable
fun ComponentGallery(onClose: () -> Unit) {
    val systemDark = isSystemInDarkTheme()
    var dark by rememberSaveable { mutableStateOf(systemDark) }
    BackHandler(onBack = onClose)
    StatusBarAppearance(dark)
    SproutTheme(darkTheme = dark) {
        var tab by rememberSaveable { mutableStateOf(SproutTab.Feed) }
        Column(
            Modifier
                .fillMaxSize()
                .background(SproutTheme.colors.canvas)
                .windowInsetsPadding(
                    WindowInsets.safeDrawing.only(WindowInsetsSides.Top + WindowInsetsSides.Horizontal),
                ).imePadding(),
        ) {
            Column(
                modifier =
                    Modifier
                        .weight(1f)
                        .verticalScroll(rememberScrollState())
                        .padding(SproutSpacing.xl),
                verticalArrangement = Arrangement.spacedBy(SproutSpacing.lg),
            ) {
                FlowRow(horizontalArrangement = Arrangement.spacedBy(SproutSpacing.sm)) {
                    SproutTextButton("返回", onClose)
                    SproutTextButton(if (dark) "切換淺色" else "切換深色", { dark = !dark })
                }
                Heading("元件預覽（${if (dark) "深色" else "淺色"}）")
                Swatches()
                TypeSamples()
                Buttons()
                Fields()
                Cards()
                Avatars()
                Section("Tab Bar（見畫面底部）") {}
            }
            SproutTabBar(selected = tab, onSelect = { tab = it })
        }
    }
}

/** edge-to-edge 下狀態列圖示的深淺要跟著預覽的模式走；離開預覽時還原。 */
@Composable
private fun StatusBarAppearance(dark: Boolean) {
    val window = LocalActivity.current?.window ?: return
    DisposableEffect(window, dark) {
        val controller = WindowCompat.getInsetsController(window, window.decorView)
        val before = controller.isAppearanceLightStatusBars
        controller.isAppearanceLightStatusBars = !dark
        onDispose { controller.isAppearanceLightStatusBars = before }
    }
}
