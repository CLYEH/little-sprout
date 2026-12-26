package com.clyeh.sproutday

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/**
 * 單元測試執行時不得連網（LS-690）：Robolectric 沒設離線時會在測試中途自己連 Maven 抓系統 jar，連線一失敗就紅成
 * 「測試失敗」（12-25 的 CI 紅過兩次）。有快取的機器上少了這個設定不會紅，所以直接驗 app/build.gradle.kts 的接線。
 */
class RobolectricOfflineTest {
    @Test
    fun robolectricReadsItsSdkJarFromTheBuildDirectory() {
        assertEquals("true", System.getProperty("robolectric.offline"))
        val jars = File(checkNotNull(System.getProperty("robolectric.dependency.dir"))).list().orEmpty()
        assertTrue("Gradle 要先把系統 jar 放進來：${jars.toList()}", jars.any { it.startsWith("android-all-instrumented-") })
    }
}
