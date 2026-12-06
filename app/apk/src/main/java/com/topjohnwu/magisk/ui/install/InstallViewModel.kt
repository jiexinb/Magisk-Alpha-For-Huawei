package com.topjohnwu.magisk.ui.install

import android.net.Uri
import androidx.lifecycle.viewModelScope
import com.topjohnwu.magisk.arch.BaseViewModel
import com.topjohnwu.magisk.core.AppContext
import com.topjohnwu.magisk.core.BuildConfig.APP_VERSION_CODE
import com.topjohnwu.magisk.core.Const
import com.topjohnwu.magisk.core.Info
import com.topjohnwu.magisk.core.repository.FirmwareCrawler
import com.topjohnwu.magisk.core.repository.NetworkService
import com.topjohnwu.magisk.core.utils.UsbBlockDevice
import com.topjohnwu.magisk.ui.navigation.Route
import com.topjohnwu.superuser.Shell
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import timber.log.Timber
import java.io.File
import java.io.IOException

class InstallViewModel(
    svc: NetworkService,
    crawler: FirmwareCrawler,
) : BaseViewModel() {

    enum class Method { NONE, PATCH, DIRECT, INACTIVE_SLOT }

    data class BootPartition(val label: String, val path: String, val isPatched: Boolean = false)

    data class UiState(
        val method: Method = Method.NONE,
        val notes: String = "",
        val patchUri: Uri? = null,
        val usbDevice: String? = null,
        val showSecondSlotWarning: Boolean = false,
        val showPatchDialog: Boolean = false,
        val candidate: FirmwareCrawler.Candidate? = null,
        val bootPartitions: List<BootPartition> = emptyList(),
        val selectedPartition: BootPartition? = null,
        val showPartitionDialog: Boolean = false,
        val partitionScanDone: Boolean = false,
    )

    val isRooted get() = Info.isRooted
    val isGooglebook get() = Info.isGooglebook
    val skipOptions = Info.isEmulator || (Info.isSAR && !Info.isFDE && Info.ramdisk)
    val noSecondSlot = !isRooted || !Info.isAB || Info.isEmulator

    private val _uiState = MutableStateFlow(UiState())
    val uiState: StateFlow<UiState> = _uiState.asStateFlow()

    private var candidateJob: Job? = null

    init {
        candidateJob = viewModelScope.launch(Dispatchers.IO) {
            val candidate = crawler.crawl()
            _uiState.update { it.copy(candidate = candidate) }
        }
        viewModelScope.launch(Dispatchers.IO) {
            try {
                val noteFile = File(AppContext.cacheDir, "${APP_VERSION_CODE}.md")
                val noteText = when {
                    noteFile.exists() -> noteFile.readText()
                    else -> {
                        val note = svc.fetchUpdate(APP_VERSION_CODE)?.note.orEmpty()
                        if (note.isEmpty()) return@launch
                        noteFile.writeText(note)
                        note
                    }
                }
                _uiState.update { it.copy(notes = noteText) }
            } catch (e: IOException) {
                Timber.e(e)
            }
        }
    }

    fun selectMethod(method: Method) {
        _uiState.update { it.copy(method = method) }
        when (method) {
            Method.PATCH -> {
                val job = candidateJob
                if (job != null && job.isActive) {
                    viewModelScope.launch {
                        job.join()
                        _uiState.update { it.copy(showPatchDialog = true) }
                    }
                } else {
                    _uiState.update { it.copy(showPatchDialog = true) }
                }
            }
            Method.INACTIVE_SLOT -> {
                _uiState.update { it.copy(showSecondSlotWarning = true) }
            }
            Method.DIRECT -> {
                // Show the dialog immediately with a "scanning" state so the tap
                // feels instant; fill the real partition list asynchronously.
                _uiState.update {
                    it.copy(
                        bootPartitions = emptyList(),
                        selectedPartition = null,
                        partitionScanDone = false,
                        showPartitionDialog = true
                    )
                }
                viewModelScope.launch(Dispatchers.IO) {
                    val partitions = detectBootPartitions()
                    // Default to the partition that already holds Magisk; if none is
                    // patched, fall back to the first (highest priority) partition.
                    val default = partitions.firstOrNull { it.isPatched } ?: partitions.firstOrNull()
                    _uiState.update {
                        it.copy(
                            bootPartitions = partitions,
                            selectedPartition = default,
                            partitionScanDone = true
                        )
                    }
                }
            }
            else -> {}
        }
    }

    private fun detectBootPartitions(): List<BootPartition> {
        return try {
            Shell.cmd("find_boot_partitions ${Info.slot}").exec().out
                .mapNotNull { line ->
                    val parts = line.split("|", limit = 3)
                    if (parts.size == 3 && parts[1].isNotBlank()) {
                        BootPartition(parts[0], parts[1], parts[2] == "1")
                    } else null
                }
                .distinctBy { it.path }
        } catch (e: Exception) {
            Timber.e(e)
            emptyList()
        }
    }

    fun selectPartition(partition: BootPartition) {
        _uiState.update {
            it.copy(
                selectedPartition = partition,
                showPartitionDialog = false
            )
        }
        install()
    }

    fun onPartitionDialogDismissed() {
        _uiState.update { it.copy(showPartitionDialog = false) }
    }

    fun onSecondSlotWarningConsumed() {
        _uiState.update { it.copy(showSecondSlotWarning = false) }
    }

    fun onPatchDialogConsumed() {
        _uiState.update { it.copy(showPatchDialog = false) }
    }

    // Also sets the method: it is only kept in memory, and the image may be picked after the
    // process was recreated, e.g. if it was killed while the file picker was open
    fun onPatchSelected(uri: Uri, usbDeviceName: String? = null) {
        if (usbDeviceName != null) {
            viewModelScope.launch {
                if (UsbBlockDevice.requestPermission(AppContext, usbDeviceName)) {
                    _uiState.update {
                        it.copy(method = Method.PATCH, patchUri = uri, usbDevice = usbDeviceName)
                    }
                    install()
                }
            }
        } else {
            _uiState.update { it.copy(method = Method.PATCH, patchUri = uri, usbDevice = null) }
            install()
        }
    }

    fun install() {
        when (_uiState.value.method) {
            Method.PATCH -> navigateTo(Route.Flash(
                action = Const.Value.PATCH_FILE,
                additionalData = _uiState.value.patchUri!!.toString(),
                usbDevice = _uiState.value.usbDevice
            ))
            Method.DIRECT -> navigateTo(Route.Flash(
                action = Const.Value.FLASH_MAGISK,
                additionalData = _uiState.value.selectedPartition?.path
            ))
            Method.INACTIVE_SLOT -> navigateTo(Route.Flash(
                action = Const.Value.FLASH_INACTIVE_SLOT
            ))
            else -> error("Unknown method")
        }
    }
}
