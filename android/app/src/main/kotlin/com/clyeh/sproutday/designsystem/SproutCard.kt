package com.clyeh.sproutday.designsystem

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Surface
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier

/** 卡片殼（`cmp/Card Post`／`cmp/Card Album` 的共同外框）：卡面底、圓角 16、無陰影、裁切內容；內距由內容決定（照片要貼齊）。 */
@Composable
fun SproutCard(
    modifier: Modifier = Modifier,
    content: @Composable ColumnScope.() -> Unit,
) {
    Surface(
        modifier = modifier.fillMaxWidth(),
        shape = RoundedCornerShape(SproutRadius.card),
        color = SproutTheme.colors.surface,
        contentColor = SproutTheme.colors.ink,
    ) {
        Column(content = content)
    }
}
