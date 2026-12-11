package io.github.howardtangovo.device_root_signals

import java.io.ByteArrayInputStream
import java.io.IOException
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class AndroidRootProbeTest {
    private fun check(
        uid: Int = 10_001,
        buildType: String = "user",
        buildTags: String = "release-keys",
        executableSu: Boolean = false,
        writableSystem: Boolean = false,
        files: Map<String, AndroidFile> = emptyMap(),
        mount: () -> Boolean = { false },
    ) = checkAndroid({ uid }, buildType, buildTags, { executableSu }, { writableSystem }, files::get, mount)

    @Test
    fun normalBuildHasNoSignals() {
        assertEquals(AndroidRootReport("complete", emptyList()), check())
    }

    @Test
    fun engineeringBuildAndItsSuAreOnlyObservations() {
        assertEquals(
            AndroidRootReport("complete", listOf(
                "android.engineering_build", "android.test_keys", "android.non_production_su",
            )),
            check(
                buildType = "userdebug", buildTags = "dev-keys, test-keys", executableSu = true,
                files = mapOf("/system/xbin/su" to AndroidFile(0, 0x89e8)), // Regular 4750.
            ),
        )
        assertEquals(listOf("android.test_keys"), check(buildTags = "test-keys").signals)
    }

    @Test
    fun rootCredentialsAndFilesystemChecksAreIndependent() {
        assertEquals(listOf("android.effective_root"), check(uid = 0).signals)
        assertEquals(listOf("android.su_executable"), check(executableSu = true).signals)
        assertEquals(listOf("android.system_writable"), check(writableSystem = true).signals)
        assertEquals(
            listOf("android.non_production_su"),
            check(buildType = "", buildTags = "not-test-keys", executableSu = true).signals,
        )
    }

    @Test
    fun exposesSystemlessMountWithOrdinaryAppPermissions() {
        assertEquals(
            AndroidRootReport("complete", listOf("android.magisk_mount")),
            check(mount = { mountSeen(MAGISK_MOUNT) }),
        )
        assertTrue(mountSeen(MAGISK_MOUNT.replace("/debug_ramdisk", "/sbin")))
        assertTrue(mountSeen(MAGISK_MOUNT.replace("/debug_ramdisk", "/debug_ramdisk/.magisk/worker")))
        assertTrue(mountSeen("43 18 0:15 /subtree /mnt/runtime\\040mount ro - ext4 magisk ro\n"))
    }

    @Test
    fun rootOwnedOwnerExecutableToolWorksWithoutAppExecuteAccess() {
        for (path in listOf(
            "/sbin/magisk", "/debug_ramdisk/magisk", "/data/adb/magisk/magisk",
            "/data/adb/ksud", "/data/adb/apd", "/system/xbin/daemonsu",
        )) {
            assertEquals(
                path, AndroidRootReport("complete", listOf("android.root_tool_executable")),
                check(files = mapOf(path to AndroidFile(0, 0x81c0))), // Regular 0700.
            )
        }
        for (file in listOf(AndroidFile(10_001, 0x81c0), AndroidFile(0, 0x8181), AndroidFile(0, 0xa1ff))) {
            assertEquals(emptyList<String>(), check(files = mapOf("/data/adb/ksud" to file)).signals)
        }
    }

    @Test
    fun privilegedSuRequiresRootRegularSetUidAndOtherExecuteEvenWithoutAppExecuteAccess() {
        assertEquals(
            AndroidRootReport("complete", listOf("android.privileged_su")),
            check(files = mapOf("/system/bin/su" to AndroidFile(0, 0x89ed))), // Regular 4755.
        )
        for (file in listOf(
            AndroidFile(0, 0x81ed), AndroidFile(0, 0x89ec), AndroidFile(10_001, 0x89ed),
            AndroidFile(0, 0xa9ed), AndroidFile(0, 0x49ed),
        )) {
            assertEquals(emptyList<String>(), check(files = mapOf("/system/bin/su" to file)).signals)
        }
    }

    @Test
    fun rejectsMalformedOrNonMatchingMountRecords() {
        for (record in listOf(
            MAGISK_MOUNT.trimEnd(),
            MAGISK_MOUNT.replace("42 18", "junk 18"),
            MAGISK_MOUNT.replace("0:13", "0"),
            MAGISK_MOUNT.replace("/ /debug_ramdisk", "relative /debug_ramdisk"),
            MAGISK_MOUNT.replace("/debug_ramdisk", "relative"),
            MAGISK_MOUNT.replace("/debug_ramdisk", "/mount\\04"),
            MAGISK_MOUNT.replace("shared:5 -", "shared:5"),
            MAGISK_MOUNT.replace("tmpfs magisk", " magisk"),
            MAGISK_MOUNT.replace("tmpfs magisk", "tmpfs tmpfs"),
            MAGISK_MOUNT.replace("tmpfs magisk", "tmpfs magisk-copy"),
            MAGISK_MOUNT.replace("tmpfs magisk", "tmpfs /dev/magisk"),
            MAGISK_MOUNT.replace("rw,size=64k", ""),
            MAGISK_MOUNT.replace("rw,size=64k", "rw,,size=64k"),
            MAGISK_MOUNT.replace("rw,size=64k", "rw,size=64k trailing"),
            MAGISK_MOUNT.replace("rw,nosuid", "rw,\u0000nosuid"),
        )) {
            assertFalse(record, mountSeen(record))
        }
    }

    @Test
    fun acceptsCompleteMountRecordWith8193BodyBytes() {
        val record = mountWithBodyBytes(8193)
        assertEquals(8193, record.toByteArray().size - 1)
        assertTrue(mountSeen(record))
    }

    @Test
    fun acceptsRecordTerminatedAtThe64KiBWindowBoundary() {
        val record = mountWithBodyBytes(64 * 1024 - 1)
        assertEquals(64 * 1024, record.toByteArray().size)
        assertTrue(mountSeen(record))
    }

    @Test
    fun boundsReadsAndOnlyCountsCompleteRecordsInsideThePrefix() {
        val limit = 256 * 1024
        val input = "x".repeat(limit) + "\n" + MAGISK_MOUNT
        val stream = ByteArrayInputStream(input.toByteArray())
        assertFalse(hasMagiskMount(stream))
        assertEquals(input.length - limit, stream.available())

        val record = mountWithBodyBytes(8193)
        val prefix = "\n".repeat(limit - record.length)
        assertTrue(mountSeen(prefix + record))
        assertFalse(mountSeen("\n" + prefix + record))
    }

    @Test
    fun rejectsIncompleteMalformedAndOversizedRecordsAndRecoversAtNewline() {
        val atCap = mountWithBodyBytes(64 * 1024)
        assertTrue(mountSeen(atCap))
        assertFalse(mountSeen(atCap.dropLast(1)))

        val oversized = mountWithBodyBytes(64 * 1024 + 1)
        val malformed = atCap.replace(" - ", " ")
        assertFalse(mountSeen(oversized))
        assertFalse(mountSeen(malformed))
        assertTrue(mountSeen(oversized + malformed + MAGISK_MOUNT))
    }

    @Test
    fun mountIoFailurePreservesFileEvidence() {
        assertEquals(
            AndroidRootReport("probe_failed", listOf("android.root_tool_executable")),
            check(files = mapOf("/data/adb/apd" to AndroidFile(0, 0x81c0))) { throw IOException() },
        )
    }

    @Test
    fun legacyClientReceivesOnlyOriginalSignals() {
        val report = checkAndroid(
            { 10_001 }, "user", "test-keys", { false }, { false },
            fileAt = { error("Legacy requests do not inspect extended path metadata") },
            hasSystemlessMount = { error("Legacy requests do not read mountinfo") },
            includeExtended = false,
        )
        assertEquals(AndroidRootReport("complete", listOf("android.test_keys")), report)
    }

    private fun mountSeen(records: String): Boolean = hasMagiskMount(records.byteInputStream())

    private fun mountWithBodyBytes(size: Int): String {
        val prefix = MAGISK_MOUNT.dropLast(1) + ",opt="
        return prefix + "x".repeat(size - prefix.length) + "\n"
    }

    private companion object {
        const val MAGISK_MOUNT = "42 18 0:13 / /debug_ramdisk rw,nosuid shared:5 - tmpfs magisk rw,size=64k\n"
    }
}
