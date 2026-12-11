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

internal data class AndroidRootReport(val status: String, val signals: List<String>)

internal fun checkAndroid(
    effectiveUid: () -> Int = Os::geteuid,
    buildType: String = Build.TYPE.orEmpty(),
    buildTags: String = Build.TAGS.orEmpty(),
    hasExecutableSu: () -> Boolean = ::hasExecutableSu,
    canWriteSystem: () -> Boolean = { Os.access("/system", OsConstants.W_OK) },
): AndroidRootReport {
    val signals = mutableListOf<String>()
    var probeFailed = false

    fun probe(check: () -> Boolean): Boolean = try {
        check()
    } catch (_: ErrnoException) {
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
    return AndroidRootReport(if (probeFailed) "probe_failed" else "complete", signals)
}

private fun hasExecutableSu(): Boolean {
    var failure: ErrnoException? = null
    for (path in listOf("/system/bin/su", "/system/xbin/su", "/sbin/su")) {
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
