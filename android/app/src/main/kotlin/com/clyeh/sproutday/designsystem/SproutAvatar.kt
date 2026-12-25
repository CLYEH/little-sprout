package com.clyeh.sproutday.designsystem

import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.painter.Painter
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

/**
 * 圓形頭像（`cmp/Avatar / *`）。稿面尺寸 28／32／44／48／84。本身不可點；要當按鈕時由呼叫端包一層 ≥48dp 的可點容器。
 * [contentDescription] 在旁邊已有姓名文字時傳 null（避免 TalkBack 念兩次）。
 */
@Composable
fun SproutAvatar(
    painter: Painter,
    contentDescription: String?,
    modifier: Modifier = Modifier,
    size: Dp = 44.dp,
) {
    Image(
        painter = painter,
        contentDescription = contentDescription,
        contentScale = ContentScale.Crop,
        modifier = modifier.size(size).clip(CircleShape),
    )
}
