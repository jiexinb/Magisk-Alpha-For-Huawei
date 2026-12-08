package com.topjohnwu.magisk.core.repository

import com.topjohnwu.magisk.core.BuildConfig
import com.topjohnwu.magisk.core.Config
import com.topjohnwu.magisk.core.Config.Value.BETA_CHANNEL
import com.topjohnwu.magisk.core.Config.Value.CUSTOM_CHANNEL
import com.topjohnwu.magisk.core.Config.Value.DEBUG_CHANNEL
import com.topjohnwu.magisk.core.Config.Value.DEFAULT_CHANNEL
import com.topjohnwu.magisk.core.Config.Value.STABLE_CHANNEL
import com.topjohnwu.magisk.core.Const
import com.topjohnwu.magisk.core.Info
import com.topjohnwu.magisk.core.data.GithubApiServices
import com.topjohnwu.magisk.core.data.RawUrl
import com.topjohnwu.magisk.core.ktx.dateFormat
import com.topjohnwu.magisk.core.model.GooglebookRecoveryJson
import com.topjohnwu.magisk.core.model.Release
import com.topjohnwu.magisk.core.model.ReleaseAssets
import com.topjohnwu.magisk.core.model.UpdateInfo
import retrofit2.HttpException
import timber.log.Timber
import java.io.IOException

class NetworkService(
    private val raw: RawUrl,
    private val api: GithubApiServices,
) {
    suspend fun fetchUpdate() = safe {
        var info = when (Config.updateChannel) {
            DEFAULT_CHANNEL -> if (BuildConfig.DEBUG) fetchDebugUpdate() else fetchStableUpdate()
            STABLE_CHANNEL -> fetchStableUpdate()
            BETA_CHANNEL -> fetchBetaUpdate()
            DEBUG_CHANNEL -> fetchDebugUpdate()
            CUSTOM_CHANNEL -> fetchCustomUpdate(Config.customChannelUrl)
            else -> throw IllegalArgumentException()
        }
        // Stay on the release channel: do not silently jump to beta just because
        // the locally installed build reports a higher version code than stable.
        info
    }

    suspend fun fetchUpdate(version: Int) = safe {
        findRelease { it.versionCode == version }.asInfo()
    }

    suspend fun fetchGooglebookRecovery() = safe {
        raw.fetchGooglebookRecoveryJson(Const.Url.GOOGLEBOOK_RECOVERY_URL)
    }

    suspend fun fetchPixelFactoryImages() = safe {
        raw.fetchPixelFactoryImages(Const.Url.PIXEL_FACTORY_IMAGES_URL)
    }

    // Keep going through all release pages until we find a match
    private suspend inline fun findRelease(predicate: (Release) -> Boolean): Release? {
        var page = 1
        while (true) {
            val response = api.fetchReleases(page = page)
            val releases = response.body() ?: throw HttpException(response)
            // Remove all non Magisk releases
            releases.removeAll { it.tag[0] != 'v' && !it.tag.startsWith("canary") }
            // Make sure it's sorted correctly
            releases.sortByDescending { it.createdTime }
            releases.find(predicate)?.let { return it }
            if (response.headers()["link"]?.contains("rel=\"next\"", ignoreCase = true) == true) {
                page += 1
            } else {
                return null
            }
        }
    }

    private fun Release?.asInfo(
        selector: (ReleaseAssets) -> Boolean = { pickApkAsset(it) }): UpdateInfo {
        return if (this == null) UpdateInfo()
        else if (tag[0] == 'v') asPublicInfo(selector)
        else asCanaryInfo(selector)
    }

    // Alpha Huawei builds publish per-ABI APKs (-arm64 / -arm32) to keep each
    // download small. Pick the asset matching this device's primary ABI; fall
    // back to a universal (unsuffixed) APK or any non-debug APK for compatibility.
    private fun pickApkAsset(asset: ReleaseAssets): Boolean {
        val name = asset.name
        if (!name.endsWith(".apk") || name.contains("debug")) return false
        val is64 = Const.CPU_ABI == "arm64-v8a"
        val arm64Asset = name.contains("arm64", ignoreCase = true)
        val arm32Asset = name.contains("arm32", ignoreCase = true) ||
            name.contains("armeabi", ignoreCase = true)
        return when {
            is64 && arm64Asset -> true
            !is64 && arm32Asset -> true
            // Universal APK (no ABI suffix) is acceptable for any device
            !arm64Asset && !arm32Asset -> true
            else -> false
        }
    }

    // Resolve the best APK asset: exact ABI match first, then universal APK,
    // then any non-debug APK. Never crash if no asset matches.
    private fun Release.bestApkAsset(selector: (ReleaseAssets) -> Boolean): ReleaseAssets? =
        assets.find(selector)
            ?: assets.firstOrNull { it.name.endsWith(".apk") && !it.name.contains("debug") }

    private fun Release.asPublicInfo(selector: (ReleaseAssets) -> Boolean): UpdateInfo {
        val version = tag.drop(1)
        val date = dateFormat.format(createdTime)
        return UpdateInfo(
            version = version,
            versionCode = versionCode,
            link = bestApkAsset(selector)?.url.orEmpty(),
            note = "## $date $name\n\n$body"
        )
    }

    private fun Release.asCanaryInfo(selector: (ReleaseAssets) -> Boolean): UpdateInfo {
        return UpdateInfo(
            version = name.substring(8, 16),
            versionCode = versionCode,
            link = bestApkAsset(selector)?.url.orEmpty(),
            note = "## $name\n\n$body"
        )
    }

    // Version number: debug == beta >= stable

    // Find the latest non-prerelease
    private suspend fun fetchStableUpdate() = api.fetchLatestRelease().asInfo()

    // Find the latest release, regardless whether it's prerelease
    private suspend fun fetchBetaUpdate() = findRelease { true }.asInfo()

    private suspend fun fetchDebugUpdate() =
        findRelease { true }.asInfo { it.name == "app-debug.apk" }

    private suspend fun fetchCustomUpdate(url: String): UpdateInfo {
        val info = raw.fetchUpdateJson(url).magisk
        return info.let { it.copy(note = raw.fetchString(it.note)) }
    }

    private inline fun <T> safe(factory: () -> T): T? {
        return try {
            if (Info.isConnected.value == true)
                factory()
            else
                null
        } catch (e: Exception) {
            Timber.e(e)
            null
        }
    }

    private inline fun <T> wrap(factory: () -> T): T {
        return try {
            factory()
        } catch (e: HttpException) {
            throw IOException(e)
        }
    }

    // Fetch files
    suspend fun fetchFile(url: String) = wrap { raw.fetchFile(url) }
    suspend fun fetchString(url: String) = wrap { raw.fetchString(url) }
    suspend fun fetchModuleJson(url: String) = wrap { raw.fetchModuleJson(url) }
}
