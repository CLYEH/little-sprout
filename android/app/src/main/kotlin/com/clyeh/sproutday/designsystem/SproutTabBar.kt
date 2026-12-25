package com.clyeh.sproutday.designsystem

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp

/**
 * 底部導覽（`cmp/Tab Bar`）：圖示＋常駐文字，選取項用顏色＋字重＋底線三重標示（不只靠色相）。
 * 不用 M3 `NavigationBar`：它的膠囊指示器與固定高度和稿面不同、大字型下會裁字。系統導覽列的 inset 由本元件自己墊。
 */
@Composable
fun SproutTabBar(
    selected: SproutTab,
    onSelect: (SproutTab) -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = SproutTheme.colors
    Column(modifier = modifier.fillMaxWidth().background(colors.surface)) {
        HorizontalDivider(thickness = 1.dp, color = colors.separator)
        Row(
            modifier =
                Modifier
                    .fillMaxWidth()
                    .windowInsetsPadding(WindowInsets.navigationBars)
                    .padding(horizontal = SproutSpacing.lg, vertical = SproutSpacing.sm)
                    .selectableGroup(),
            horizontalArrangement = Arrangement.SpaceBetween,
        ) {
            SproutTab.entries.forEach { tab ->
                TabItem(tab, tab == selected, Modifier.weight(1f)) { onSelect(tab) }
            }
        }
    }
}

@Composable
private fun TabItem(
    tab: SproutTab,
    isSelected: Boolean,
    modifier: Modifier,
    onClick: () -> Unit,
) {
    val colors = SproutTheme.colors
    val tint = if (isSelected) colors.primaryInk else colors.muted
    Column(
        modifier =
            modifier
                .heightIn(min = TabMinHeight)
                .selectable(selected = isSelected, role = Role.Tab, onClick = onClick),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(3.dp, Alignment.CenterVertically),
    ) {
        Icon(
            painterResource(tab.icon),
            contentDescription = null,
            tint = tint,
            modifier = Modifier.size(if (isSelected) 26.dp else 24.dp),
        )
        Text(
            tab.label,
            style = if (isSelected) SproutTextStyles.strong else SproutTextStyles.body,
            color = tint,
            textAlign = TextAlign.Center,
        )
        Box(
            Modifier
                .width(28.dp)
                .height(3.dp)
                .background(if (isSelected) colors.primaryInk else Color.Transparent, RoundedCornerShape(1.5.dp)),
        )
    }
}

private val TabMinHeight = 68.dp
