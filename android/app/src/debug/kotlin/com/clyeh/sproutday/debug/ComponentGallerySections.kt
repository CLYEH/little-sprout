package com.clyeh.sproutday.debug

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.clyeh.sproutday.R
import com.clyeh.sproutday.designsystem.SproutAvatar
import com.clyeh.sproutday.designsystem.SproutCard
import com.clyeh.sproutday.designsystem.SproutPrimaryButton
import com.clyeh.sproutday.designsystem.SproutSecondaryButton
import com.clyeh.sproutday.designsystem.SproutSpacing
import com.clyeh.sproutday.designsystem.SproutTextButton
import com.clyeh.sproutday.designsystem.SproutTextField
import com.clyeh.sproutday.designsystem.SproutTextStyles
import com.clyeh.sproutday.designsystem.SproutTheme

@Composable
internal fun Heading(text: String) {
    Text(text, style = SproutTextStyles.pageTitle, modifier = Modifier.semantics { heading() })
}

@Composable
internal fun Section(
    title: String,
    content: @Composable ColumnScope.() -> Unit,
) {
    Column(verticalArrangement = Arrangement.spacedBy(SproutSpacing.sm)) {
        Text(title, style = SproutTextStyles.strong, modifier = Modifier.semantics { heading() })
        content()
    }
}

@Composable
internal fun Swatches() {
    val c = SproutTheme.colors
    val swatches =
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
        )
    Section("色票") {
        FlowRow(
            horizontalArrangement = Arrangement.spacedBy(SproutSpacing.lg),
            verticalArrangement = Arrangement.spacedBy(SproutSpacing.sm),
        ) {
            swatches.forEach { (name, color) -> Swatch(name, color) }
        }
    }
}

@Composable
private fun Swatch(
    name: String,
    color: Color,
) {
    val shape = RoundedCornerShape(8.dp)
    Row(
        horizontalArrangement = Arrangement.spacedBy(SproutSpacing.xs),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(Modifier.size(28.dp).background(color, shape).border(1.dp, SproutTheme.colors.controlOutline, shape))
        Text(name, style = SproutTextStyles.meta)
    }
}

@Composable
internal fun TypeSamples() {
    Section("字級") {
        Text("頁標題 22 · 家庭動態", style = SproutTextStyles.pageTitle)
        Text("大數值 26 · 92.5 公分", style = SproutTextStyles.display)
        Text("粗體 17 · 小禾的反應", style = SproutTextStyles.strong)
        Text("動作 17 · 加入照片", style = SproutTextStyles.action)
        Text("正文 17 · 公園的一片葉子，也能開心好久。", style = SproutTextStyles.body)
        Text("次要 13 · 今天 15:42・小禾", style = SproutTextStyles.meta, color = SproutTheme.colors.muted)
    }
}

@Composable
internal fun Buttons() {
    Section("按鈕") {
        SproutPrimaryButton("加入照片", {}, Modifier.fillMaxWidth())
        SproutPrimaryButton("加入照片", {}, Modifier.fillMaxWidth(), icon = R.drawable.ic_lucide_image_plus)
        SproutSecondaryButton("複製邀請碼", {}, Modifier.fillMaxWidth())
        FlowRow(horizontalArrangement = Arrangement.spacedBy(SproutSpacing.sm)) {
            SproutTextButton("查看", {})
            SproutTextButton("寫日記", {}, icon = R.drawable.ic_lucide_pencil)
        }
    }
}

@Composable
internal fun Fields() {
    var email by rememberSaveable { mutableStateOf("") }
    var name by rememberSaveable { mutableStateOf("小禾") }
    Section("文字輸入框") {
        SproutTextField(
            value = email,
            onValueChange = { email = it },
            label = "電子郵件",
            placeholder = "name@example.com",
            hint = "我們會寄送驗證碼到這個信箱。",
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Email),
        )
        SproutTextField(value = name, onValueChange = { name = it }, label = "寶貝的名字")
    }
}

@Composable
internal fun Cards() {
    Section("卡片") {
        SproutCard {
            Row(
                modifier = Modifier.padding(SproutSpacing.lg),
                horizontalArrangement = Arrangement.spacedBy(SproutSpacing.md),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                SproutAvatar(painterResource(R.drawable.preview_avatar), contentDescription = null)
                Column {
                    Text("媽媽", style = SproutTextStyles.strong)
                    Text("今天 15:42・小禾", style = SproutTextStyles.meta, color = SproutTheme.colors.muted)
                }
            }
            Text(
                "公園的一片葉子，\n也能開心好久。",
                style = SproutTextStyles.body,
                modifier = Modifier.padding(horizontal = SproutSpacing.lg).padding(bottom = SproutSpacing.lg),
            )
        }
    }
}

@Composable
internal fun Avatars() {
    Section("圓形頭像 28／32／44／48／84") {
        FlowRow(horizontalArrangement = Arrangement.spacedBy(SproutSpacing.lg)) {
            AvatarSizes.forEach { size ->
                SproutAvatar(
                    painterResource(R.drawable.preview_avatar),
                    contentDescription = "頭像 $size",
                    size = size.dp,
                )
            }
        }
    }
}

private val AvatarSizes = listOf(28, 32, 44, 48, 84)
