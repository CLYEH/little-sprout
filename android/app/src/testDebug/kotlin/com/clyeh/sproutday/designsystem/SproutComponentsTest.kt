package com.clyeh.sproutday.designsystem

import android.app.Application
import androidx.compose.material3.LocalMinimumInteractiveComponentSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsNode
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.assertHeightIsAtLeast
import androidx.compose.ui.test.assertIsNotSelected
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.assertWidthIsAtLeast
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.junit4.ComposeTestRule
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import com.clyeh.sproutday.debug.ComponentGallery
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

// 預覽頁可點節點：返回、切換深淺、按鈕 5、輸入框 2、分頁 4
private const val GALLERY_CLICKABLES = 13
private const val MIN_GALLERY_TEXTS = 30

// 標籤一行（17sp×1.4＝23.8）＋間距 8＋欄位 52＝83.8；欄位少了最小高度只剩約 80
private val LabelPlusField = 83.dp

/**
 * 元件的長輩硬約束（LS-679）：點擊區 ≥48dp、字型放大 200% 不裁字。用元件預覽頁當受測畫面（它列出全部元件）。
 *
 * 點擊區一律在 `LocalMinimumInteractiveComponentSize = 0` 下量：M3 預設會自動把小元件墊到 48dp，
 * 開著量就驗不到元件自己有沒有保證高度。
 *
 * 必須 `GraphicsMode.NATIVE`：LEGACY 模式下每個字量成 1px 寬，換行／裁切的斷言會全部失真。
 */
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35], application = Application::class, qualifiers = "w360dp-h800dp")
class SproutComponentsTest {
    @get:Rule
    val composeRule = createComposeRule()

    @Test
    fun everyClickableIsAtLeast48dpWithoutM3Padding() {
        setContent { ComponentGallery(onClose = {}) }
        val nodes = composeRule.onAllNodes(hasClickAction())
        val count = nodes.fetchSemanticsNodes().size
        // 少於此數代表某個元件從預覽頁掉了或不再可點。
        assertEquals(GALLERY_CLICKABLES, count)
        repeat(count) { nodes[it].assertHeightIsAtLeast(48.dp).assertWidthIsAtLeast(48.dp) }
    }

    /** 短到不足 48dp 寬高的內容（單一字、無圖示）也要撐到 48dp。 */
    @Test
    fun shortLabelButtonsStillMeet48dp() {
        setContent {
            SproutTheme {
                SproutTextButton("好", {})
            }
        }
        composeRule.onNodeWithText("好").assertHeightIsAtLeast(48.dp).assertWidthIsAtLeast(48.dp)
    }

    @Test
    fun galleryTextIsNotClippedAtFontScale2InLight() = assertNoClippedTextAtFontScale2(dark = false)

    @Test
    fun galleryTextIsNotClippedAtFontScale2InDark() = assertNoClippedTextAtFontScale2(dark = true)

    @Test
    fun tabBarExposesRoleAndSelectionAndReportsTaps() {
        var selected by mutableStateOf(SproutTab.Feed)
        setContent { SproutTheme { SproutTabBar(selected = selected, onSelect = { selected = it }) } }
        val isTab = SemanticsMatcher.expectValue(SemanticsProperties.Role, Role.Tab)
        composeRule.onNodeWithText("動態").assert(isTab).assertIsSelected()
        composeRule
            .onNodeWithText("相簿")
            .assert(isTab)
            .assertIsNotSelected()
            .performClick()
        composeRule.onNodeWithText("相簿").assertIsSelected()
        composeRule.onNodeWithText("動態").assertIsNotSelected()
        assertEquals(SproutTab.Albums, selected)
    }

    @Test
    fun tabLabelsStayOnOneLineAtFontScale2() {
        setContent {
            AtFontScale2 { SproutTheme { SproutTabBar(selected = SproutTab.Feed, onSelect = {}) } }
        }
        SproutTab.entries.forEach { tab ->
            val layout =
                composeRule.textLayout(
                    composeRule.onNodeWithText(tab.label, useUnmergedTree = true).fetchSemanticsNode(),
                )
            assertEquals("分頁「${tab.label}」換行了", 1, layout.lineCount)
        }
    }

    @Test
    fun textFieldBoxKeepsMinimumHeightAndTakesInput() {
        var value by mutableStateOf("")
        setContent {
            SproutTheme {
                SproutTextField(value = value, onValueChange = { value = it }, label = "電子郵件", placeholder = "例")
            }
        }
        // 標籤與欄位合併成同一個節點，所以門檻是「標籤＋間距＋欄位最小高度」。
        composeRule.onNodeWithText("電子郵件").assertHeightIsAtLeast(LabelPlusField).performTextInput("a@b.c")
        composeRule.runOnIdle { assertEquals("a@b.c", value) }
    }

    private fun assertNoClippedTextAtFontScale2(dark: Boolean) {
        setContent { AtFontScale2 { ComponentGallery(onClose = {}) } }
        if (dark) composeRule.onNodeWithText("切換深色").performClick()
        val texts =
            composeRule
                .onAllNodes(SemanticsMatcher.keyIsDefined(SemanticsActions.GetTextLayoutResult), useUnmergedTree = true)
                .fetchSemanticsNodes()
                .filterNot { SemanticsActions.SetText in it.config }
        assertTrue("預覽頁的文字節點只剩 ${texts.size} 個", texts.size > MIN_GALLERY_TEXTS)
        for (node in texts) {
            val layout = composeRule.textLayout(node)
            val label = layout.layoutInput.text.text
            assertTrue("字型 200% 下「$label」被裁切", !layout.isClipped())
        }
    }

    private fun setContent(content: @Composable () -> Unit) {
        composeRule.setContent {
            CompositionLocalProvider(LocalMinimumInteractiveComponentSize provides 0.dp, content = content)
        }
    }
}

private fun ComposeTestRule.textLayout(node: SemanticsNode): TextLayoutResult {
    val results = mutableListOf<TextLayoutResult>()
    runOnIdle { node.config[SemanticsActions.GetTextLayoutResult].action?.invoke(results) }
    return results.single()
}

@Composable
private fun AtFontScale2(content: @Composable () -> Unit) {
    val density = LocalDensity.current.density
    CompositionLocalProvider(LocalDensity provides Density(density, fontScale = 2f), content = content)
}

/**
 * 不用 `hasVisualOverflow`：`Text` 經語意交出的 layout 其段落寬＝可用寬、`size` 才是實際寬，`didOverflowWidth` 恆為 true。
 * 改看三件事：高度溢出（固定高度把字裁掉）、任一行寬過版面寬、被刪節號截掉。
 */
private fun TextLayoutResult.isClipped(): Boolean =
    didOverflowHeight ||
        (0 until lineCount).any { getLineRight(it) - getLineLeft(it) > size.width + 1 || isLineEllipsized(it) }
