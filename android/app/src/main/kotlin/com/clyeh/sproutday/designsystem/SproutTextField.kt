package com.clyeh.sproutday.designsystem

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.unit.dp

/**
 * 單行文字輸入框（`cmp/Text Field`）：常駐標籤＋外框欄位＋可選提示。標籤與提示放在 decorationBox 裡，
 * TalkBack 把它們和欄位當同一個節點朗讀，點標籤也會聚焦欄位。聚焦時外框加粗成 2dp 玫瑰色（稿面 OTP Cell 聚焦態的做法）。
 */
@Composable
@Suppress("LongParameterList") // Compose 元件的慣例參數表；除 value／onValueChange／label 外都有預設值
fun SproutTextField(
    value: String,
    onValueChange: (String) -> Unit,
    label: String,
    modifier: Modifier = Modifier,
    placeholder: String? = null,
    hint: String? = null,
    keyboardOptions: KeyboardOptions = KeyboardOptions.Default,
) {
    val colors = SproutTheme.colors
    val interaction = remember { MutableInteractionSource() }
    val focused by interaction.collectIsFocusedAsState()
    val shape = RoundedCornerShape(SproutRadius.control)
    BasicTextField(
        value = value,
        onValueChange = onValueChange,
        modifier = modifier.fillMaxWidth(),
        textStyle = SproutTextStyles.body.copy(color = colors.ink),
        cursorBrush = SolidColor(colors.primaryInk),
        keyboardOptions = keyboardOptions,
        singleLine = true,
        interactionSource = interaction,
        decorationBox = { innerTextField ->
            Column(verticalArrangement = Arrangement.spacedBy(SproutSpacing.sm)) {
                Text(label, style = SproutTextStyles.action, color = colors.ink)
                Box(
                    modifier =
                        Modifier
                            .fillMaxWidth()
                            .heightIn(min = FieldMinHeight)
                            .background(colors.surface, shape)
                            .border(
                                width = if (focused) 2.dp else 1.dp,
                                color = if (focused) colors.primaryInk else colors.controlOutline,
                                shape = shape,
                            ).padding(horizontal = SproutSpacing.xl, vertical = SproutSpacing.lg),
                    contentAlignment = Alignment.CenterStart,
                ) {
                    if (value.isEmpty() && placeholder != null) {
                        Text(placeholder, style = SproutTextStyles.body, color = colors.muted)
                    }
                    innerTextField()
                }
                if (hint != null) Text(hint, style = SproutTextStyles.meta, color = colors.muted)
            }
        },
    )
}

private val FieldMinHeight = 52.dp
