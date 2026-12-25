package com.clyeh.sproutday.designsystem

import androidx.annotation.DrawableRes
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

// 高度一律 heightIn(min = …)：字型放大時往上長，不裁字。圖示都是裝飾（旁邊一定有文字標籤），contentDescription = null。

/** 主要按鈕（`cmp/Button Primary`）：柔粉填色、玫瑰字、控制外框。一個區塊只放一顆。 */
@Composable
fun SproutPrimaryButton(
    text: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    @DrawableRes icon: Int? = null,
) {
    val colors = SproutTheme.colors
    Button(
        onClick = onClick,
        modifier = modifier.heightIn(min = PrimaryMinHeight),
        shape = RoundedCornerShape(SproutRadius.control),
        colors = ButtonDefaults.buttonColors(containerColor = colors.primary, contentColor = colors.onPrimary),
        border = BorderStroke(1.dp, colors.controlOutline),
        contentPadding = ButtonPadding,
    ) { ButtonLabel(text, icon, iconSize = 20.dp) }
}

/** 次要按鈕（`cmp/Button Secondary`）：卡面底、玫瑰字、控制外框。 */
@Composable
fun SproutSecondaryButton(
    text: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    @DrawableRes icon: Int? = null,
) {
    val colors = SproutTheme.colors
    Button(
        onClick = onClick,
        modifier = modifier.heightIn(min = SecondaryMinHeight),
        shape = RoundedCornerShape(SproutRadius.control),
        colors = ButtonDefaults.buttonColors(containerColor = colors.surface, contentColor = colors.primaryInk),
        border = BorderStroke(1.dp, colors.controlOutline),
        contentPadding = ButtonPadding,
    ) { ButtonLabel(text, icon, iconSize = 20.dp) }
}

/** 文字按鈕（`cmp/Button Text / *`）：只有玫瑰字（可帶圖示），沒有底色與外框。 */
@Composable
fun SproutTextButton(
    text: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    @DrawableRes icon: Int? = null,
) {
    TextButton(
        onClick = onClick,
        modifier = modifier.heightIn(min = MinTouchTarget).widthIn(min = MinTouchTarget),
        shape = RoundedCornerShape(SproutRadius.control),
        colors = ButtonDefaults.textButtonColors(contentColor = SproutTheme.colors.primaryInk),
        contentPadding = PaddingValues(horizontal = SproutSpacing.sm, vertical = SproutSpacing.sm),
    ) { ButtonLabel(text, icon, iconSize = 22.dp) }
}

@Composable
private fun RowScope.ButtonLabel(
    text: String,
    @DrawableRes icon: Int?,
    iconSize: Dp,
) {
    if (icon != null) {
        Icon(painterResource(icon), contentDescription = null, modifier = Modifier.size(iconSize))
        Spacer(Modifier.width(SproutSpacing.sm))
    }
    Text(text, style = SproutTextStyles.action, textAlign = TextAlign.Center)
}

internal val MinTouchTarget = 48.dp
private val PrimaryMinHeight = 52.dp
private val SecondaryMinHeight = 48.dp
private val ButtonPadding = PaddingValues(horizontal = SproutSpacing.lg, vertical = SproutSpacing.md)
