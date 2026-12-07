package com.topjohnwu.magisk.core.model

import android.os.Parcelable
import com.squareup.moshi.FromJson
import com.squareup.moshi.Json
import com.squareup.moshi.JsonClass
import com.squareup.moshi.JsonQualifier
import com.squareup.moshi.ToJson
import kotlinx.parcelize.Parcelize
import java.time.Instant

@JsonClass(generateAdapter = true)
class UpdateJson(
    val magisk: UpdateInfo = UpdateInfo(),
)

@Parcelize
@JsonClass(generateAdapter = true)
data class UpdateInfo(
    val version: String = "",
    val versionCode: Int = -1,
    val link: String = "",
    val note: String = ""
) : Parcelable

@JsonClass(generateAdapter = true)
data class ModuleJson(
    val version: String,
    val versionCode: Int,
    val zipUrl: String,
    val changelog: String,
)

@JsonClass(generateAdapter = true)
data class ReleaseAssets(
    val name: String,
    @param:Json(name = "browser_download_url") val url: String,
)

class DateTimeAdapter {
    @ToJson
    fun toJson(date: Instant): String {
        return date.toString()
    }

    @FromJson
    fun fromJson(date: String): Instant {
        return Instant.parse(date)
    }
}

@JsonClass(generateAdapter = true)
data class Release(
    @param:Json(name = "tag_name") val tag: String,
    val name: String,
    val prerelease: Boolean,
    val assets: List<ReleaseAssets>,
    val body: String,
    @param:Json(name = "created_at") val createdTime: Instant,
) {
    val versionCode: Int get() {
        // Alpha Huawei builds use a commit-hash tag that mirrors the APK versionName,
        // e.g. v0972f67d-alpha-hw. This is NOT a semantic version: parsing "0972" as a
        // number would wrongly yield 972000 and trigger a false "update available"
        // prompt. Map such tags to the build's fixed versionCode, which must stay in
        // sync with config.prop / gradle.properties (magisk.versionCode).
        if (HASH_TAG.matches(tag)) return HUAWEI_VERSION_CODE
        return if (tag[0] == 'v') {
            val numeric = tag.drop(1).takeWhile { it.isDigit() || it == '.' }
            val ver = numeric.trimEnd('.')
            val normalized = if (ver.count { it == '.' } == 0) "$ver.0" else ver
            runCatching { (normalized.toFloat() * 1000).toInt() }.getOrDefault(0)
        } else {
            tag.drop(7).toIntOrNull() ?: 0
        }
    }

    companion object {
        // Keep in sync with config.prop `versionCode` and gradle.properties `magisk.versionCode`.
        const val HUAWEI_VERSION_CODE = 31100
        // v<commit-hash>-alpha-hw (e.g. v0972f67d-alpha-hw); also matches -alpha-huawei.
        private val HASH_TAG = Regex("^v[0-9a-f]{6,}-alpha-hw.*$")
    }
}
