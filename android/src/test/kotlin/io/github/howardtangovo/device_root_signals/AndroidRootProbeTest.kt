package io.github.howardtangovo.device_root_signals

import org.junit.Assert.assertEquals
import org.junit.Test

class AndroidRootProbeTest {
    @Test
    fun normalBuildHasNoSignals() {
        assertEquals(
            AndroidRootReport("complete", emptyList()),
            checkAndroid({ 10_001 }, "user", "release-keys", { false }, { false }),
        )
    }

    @Test
    fun engineeringBuildAndItsSuAreOnlyObservations() {
        assertEquals(
            AndroidRootReport("complete", listOf(
                "android.engineering_build", "android.test_keys", "android.non_production_su",
            )),
            checkAndroid({ 10_001 }, "userdebug", "dev-keys, test-keys", { true }, { false }),
        )
    }

    @Test
    fun rootCredentialsAndFilesystemChecksAreIndependent() {
        val none: () -> Boolean = { false }
        val present: () -> Boolean = { true }
        val appUid = { 10_001 }
        val rootUid = { 0 }
        assertEquals(
            listOf("android.effective_root"),
            checkAndroid(rootUid, "user", "release-keys", none, none).signals,
        )
        assertEquals(
            listOf("android.su_executable"),
            checkAndroid(appUid, "user", "release-keys", present, none).signals,
        )
        assertEquals(
            listOf("android.system_writable"),
            checkAndroid(appUid, "user", "release-keys", none, present).signals,
        )
    }

    @Test
    fun unrecognizedBuildTypeDoesNotPromoteSu() {
        assertEquals(
            listOf("android.non_production_su"),
            checkAndroid({ 10_001 }, "", "not-test-keys", { true }, { false }).signals,
        )
    }
}
