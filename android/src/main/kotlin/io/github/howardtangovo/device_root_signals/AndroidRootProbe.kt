package io.github.howardtangovo.device_root_signals

import android.os.Build
import android.system.ErrnoException
import android.system.Os
import android.system.OsConstants
import android.system.OsConstants.EACCES
import android.system.OsConstants.ENOENT
import android.system.OsConstants.ENOTDIR
import android.system.OsConstants.EPERM
import android.system.OsConstants.EROFS
import java.io.FileInputStream
import java.io.IOException
import java.io.InputStream

internal data class AndroidRootReport(val status: String, val signals: List<String>)

private val suPaths = listOf("/system/bin/su", "/system/xbin/su", "/sbin/su")
private val rootToolPaths = listOf(
    "/sbin/magisk", "/debug_ramdisk/magisk", "/data/adb/magisk/magisk",
    "/data/adb/ksud", "/data/adb/apd", "/system/xbin/daemonsu",
)

internal data class AndroidFile(val uid: Int, val mode: Int) {
    // Linux st_mode bits also let host fixtures use the same checks as the device.
    fun isRootExecutable(executeBits: Int): Boolean =
        uid == 0 && mode and 0xf000 == 0x8000 && mode and executeBits == executeBits
}

private const val OWNER_EXECUTE = 0x40
private const val SET_UID_AND_OTHER_EXECUTE = 0x801

internal fun checkAndroid(
    effectiveUid: () -> Int = Os::geteuid,
    buildType: String = Build.TYPE.orEmpty(),
    buildTags: String = Build.TAGS.orEmpty(),
    hasExecutableSu: () -> Boolean = ::hasExecutableSu,
    canWriteSystem: () -> Boolean = { Os.access("/system", OsConstants.W_OK) },
    fileAt: (String) -> AndroidFile? = { path ->
        Os.stat(path).let { AndroidFile(it.st_uid, it.st_mode) }
    },
    hasSystemlessMount: () -> Boolean = ::readMagiskMount,
    includeExtended: Boolean = true,
): AndroidRootReport {
    val signals = mutableListOf<String>()
    var probeFailed = false

    fun probe(check: () -> Boolean): Boolean = try {
        check()
    } catch (_: ErrnoException) {
        probeFailed = true
        false
    } catch (_: IOException) {
        probeFailed = true
        false
    }

    if (probe { effectiveUid() == 0 }) signals += "android.effective_root"
    if (buildType == "eng" || buildType == "userdebug") signals += "android.engineering_build"
    if (buildTags.split(',').any { it.trim() == "test-keys" }) signals += "android.test_keys"
    if (probe(hasExecutableSu)) {
        // Development builds can ship su as part of the standard image.
        signals += if (buildType == "user") "android.su_executable" else "android.non_production_su"
    }
    if (probe { checkAccess(canWriteSystem) }) signals += "android.system_writable"
    if (includeExtended) {
        if (probe { checkAccess(hasSystemlessMount) }) signals += "android.magisk_mount"
        if (rootToolPaths.any { path ->
            probe { checkAccess { fileAt(path)?.isRootExecutable(OWNER_EXECUTE) == true } }
        }) signals += "android.root_tool_executable"
        if (suPaths.any { path ->
            probe { checkAccess { fileAt(path)?.isRootExecutable(SET_UID_AND_OTHER_EXECUTE) == true } }
        }) signals += "android.privileged_su"
    }
    return AndroidRootReport(if (probeFailed) "probe_failed" else "complete", signals)
}

private fun readMagiskMount(): Boolean {
    val descriptor = Os.open("/proc/self/mountinfo", OsConstants.O_RDONLY or OsConstants.O_CLOEXEC, 0)
    try {
        // FileInputStream does not own a descriptor passed to its constructor on Android.
        return FileInputStream(descriptor).use(::hasMagiskMount)
    } finally {
        Os.close(descriptor)
    }
}

private const val MOUNT_PREFIX_BYTES = 256 * 1024
private const val MOUNT_RECORD_BYTES = 64 * 1024

internal fun hasMagiskMount(input: InputStream): Boolean {
    // Ignore a capped or unterminated record, but continue past long records within the prefix.
    val chunk = ByteArray(8192)
    val record = ByteArray(MOUNT_RECORD_BYTES)
    var remaining = MOUNT_PREFIX_BYTES
    var length = 0
    while (remaining > 0) {
        val count = input.read(chunk, 0, minOf(remaining, chunk.size))
        if (count <= 0) return false
        remaining -= count
        for (index in 0 until count) {
            val byte = chunk[index]
            if (byte == '\n'.code.toByte()) {
                if (length <= record.size && isMagiskMountRecord(record, length)) return true
                length = 0
            } else if (length <= record.size) {
                if (length < record.size) record[length] = byte
                length++
            }
        }
    }
    return false
}

private val deviceNumber = Regex("[0-9]+:[0-9]+")
private val optionalField = Regex("[a-z][a-z0-9_]*(?::[^ ]+)?")
private val mountPathEscape = Regex("""\\(?:040|011|012|134)""")

private fun isMagiskMountRecord(record: ByteArray, length: Int): Boolean {
    if ((0 until length).any { record[it].toInt() in 0..31 }) return false
    val fields = String(record, 0, length, Charsets.ISO_8859_1).split(' ')
    val separator = fields.size - 4
    return separator >= 6 && fields[separator] == "-" &&
        fields[separator + 1].isNotEmpty() && fields[separator + 1] != "-" &&
        fields[separator + 2] == "magisk" &&
        validMountId(fields[0]) && validMountId(fields[1]) &&
        deviceNumber.matches(fields[2]) && validMountPath(fields[3]) && validMountPath(fields[4]) &&
        validMountOptions(fields[5]) && validMountOptions(fields.last()) &&
        (6 until separator).all { optionalField.matches(fields[it]) }
}

private fun validMountPath(field: String): Boolean =
    field.startsWith('/') && ('\\' !in field || '\\' !in mountPathEscape.replace(field, ""))

private fun validMountId(field: String): Boolean =
    field.all { it in '0'..'9' } && field.toIntOrNull()?.let { it > 0 } == true

private fun validMountOptions(field: String): Boolean {
    val options = field.split(',')
    return (options.first() == "ro" || options.first() == "rw") && options.none { it.isEmpty() }
}

private fun hasExecutableSu(): Boolean {
    var failure: ErrnoException? = null
    for (path in suPaths) {
        try {
            val target = Os.stat(path)
            if (target.st_uid == 0 && OsConstants.S_ISREG(target.st_mode) &&
                Os.access(path, OsConstants.X_OK)
            ) return true
        } catch (error: ErrnoException) {
            if (!isUnavailable(error)) failure = error
        }
    }
    failure?.let { throw it }
    return false
}

private inline fun checkAccess(check: () -> Boolean): Boolean = try {
    check()
} catch (error: ErrnoException) {
    if (!isUnavailable(error)) throw error
    false
}

private fun isUnavailable(error: ErrnoException): Boolean =
    when (error.errno) {
        ENOENT, ENOTDIR, EACCES, EPERM, EROFS -> true
        else -> false
    }
