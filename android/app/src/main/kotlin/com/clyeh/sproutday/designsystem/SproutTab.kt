package com.clyeh.sproutday.designsystem

import androidx.annotation.DrawableRes
import com.clyeh.sproutday.R

/** 提案的四個分頁。 */
enum class SproutTab(
    val label: String,
    @param:DrawableRes val icon: Int,
) {
    Feed("動態", R.drawable.ic_lucide_house),
    Albums("相簿", R.drawable.ic_lucide_images),
    Child("寶貝", R.drawable.ic_lucide_baby),
    Family("家庭", R.drawable.ic_lucide_users),
}
