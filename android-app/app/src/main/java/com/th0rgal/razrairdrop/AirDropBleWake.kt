package com.th0rgal.razrairdrop

import android.Manifest
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothManager
import android.bluetooth.le.AdvertiseCallback
import android.bluetooth.le.AdvertiseData
import android.bluetooth.le.AdvertiseSettings
import android.bluetooth.le.BluetoothLeAdvertiser
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.os.Build
import android.util.Log
import androidx.core.content.ContextCompat
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow

enum class BleWakeStatus {
    IDLE,
    ACTIVE,
    NO_PERMISSION,
    BLUETOOTH_OFF,
    UNSUPPORTED,
    FAILED,
}

/**
 * Broadcasts the standard Apple Continuity AirDrop BLE wake-up advertisement
 * (Apple Company ID 0x004C, Type 0x05, Length 0x12) so nearby iPhones/iPads/Macs
 * wake their AWDL radio and respond to mDNS _airdrop._tcp.local discovery.
 */
object AirDropBleWake {
    private const val TAG = "AirDropBleWake"
    private const val APPLE_COMPANY_ID = 0x004C

    // Standard Apple AirDrop BLE wake packet (type=0x05, len=0x12, version=0x01, zeroed contact hashes)
    private val AIRDROP_WAKE_PAYLOAD = byteArrayOf(
        0x05, 0x12,
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x01,
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x00,
    )

    private val lock = Any()
    private var advertiser: BluetoothLeAdvertiser? = null
    private var activeCallback: AdvertiseCallback? = null
    private var activeLowPower: Boolean? = null
    private var shareActive: Boolean = false
    private var discoverableActive: Boolean = false
    private var btReceiverRegistered: Boolean = false
    private var registeredContext: Context? = null

    private val _statusFlow = MutableStateFlow(BleWakeStatus.IDLE)
    val statusFlow: StateFlow<BleWakeStatus> = _statusFlow

    @Volatile
    var lastErrorCode: Int? = null
        private set

    fun warningMessage(status: BleWakeStatus = _statusFlow.value): String? = when (status) {
        BleWakeStatus.NO_PERMISSION ->
            "Nearby Devices permission required — Apple devices won't wake up"
        BleWakeStatus.BLUETOOTH_OFF ->
            "Bluetooth is off — turn on Bluetooth so Apple devices can detect this phone"
        BleWakeStatus.UNSUPPORTED ->
            "BLE advertising unavailable — sleeping Apple devices may not wake automatically"
        BleWakeStatus.FAILED ->
            "BLE wake advertising failed${lastErrorCode?.let { " (code $it)" } ?: ""} — try toggling Bluetooth"
        BleWakeStatus.IDLE, BleWakeStatus.ACTIVE -> null
    }

    fun hasPermission(context: Context): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            return ContextCompat.checkSelfPermission(
                context,
                Manifest.permission.BLUETOOTH_ADVERTISE,
            ) == PackageManager.PERMISSION_GRANTED
        }
        return true
    }

    private fun ensureBtReceiverLocked(appContext: Context) {
        if (btReceiverRegistered) return
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                if (intent.action != BluetoothAdapter.ACTION_STATE_CHANGED) return
                val state = intent.getIntExtra(BluetoothAdapter.EXTRA_STATE, BluetoothAdapter.ERROR)
                synchronized(lock) {
                    when (state) {
                        BluetoothAdapter.STATE_OFF,
                        BluetoothAdapter.STATE_TURNING_OFF -> {
                            advertiser = null
                            activeCallback = null
                            activeLowPower = null
                            _statusFlow.value = if (shareActive || discoverableActive) {
                                BleWakeStatus.BLUETOOTH_OFF
                            } else {
                                BleWakeStatus.IDLE
                            }
                        }
                        BluetoothAdapter.STATE_ON -> {
                            if (shareActive || discoverableActive) {
                                Log.i(TAG, "Bluetooth turned back on; restarting Apple BLE wake")
                                syncLocked(registeredContext ?: context.applicationContext)
                            }
                        }
                    }
                }
            }
        }
        runCatching {
            ContextCompat.registerReceiver(
                appContext,
                receiver,
                IntentFilter(BluetoothAdapter.ACTION_STATE_CHANGED),
                ContextCompat.RECEIVER_EXPORTED,
            )
            btReceiverRegistered = true
            registeredContext = appContext
        }.onFailure { e ->
            Log.w(TAG, "Failed to register Bluetooth state receiver", e)
        }
    }

    fun setShareActive(context: Context, active: Boolean): Boolean = synchronized(lock) {
        shareActive = active
        syncLocked(context.applicationContext)
    }

    fun setDiscoverableActive(context: Context, active: Boolean): Boolean = synchronized(lock) {
        discoverableActive = active
        syncLocked(context.applicationContext)
    }

    internal fun startInternal(context: Context, lowPower: Boolean = false): Boolean = synchronized(lock) {
        startLocked(context.applicationContext, lowPower)
    }

    internal fun stopInternal() = synchronized(lock) {
        stopLocked()
    }

    fun start(context: Context, lowPower: Boolean = false): Boolean = synchronized(lock) {
        startLocked(context.applicationContext, lowPower)
    }

    fun stop() = synchronized(lock) {
        shareActive = false
        discoverableActive = false
        stopLocked()
    }

    private fun syncLocked(appContext: Context): Boolean {
        ensureBtReceiverLocked(appContext)
        return when {
            shareActive -> {
                if (!hasPermission(appContext)) {
                    Log.w(TAG, "BLUETOOTH_ADVERTISE not granted; skipping AirDropWakeService")
                    _statusFlow.value = BleWakeStatus.NO_PERMISSION
                    AirDropWakeService.sync(appContext, active = false, lowPower = false)
                    false
                } else {
                    AirDropWakeService.sync(appContext, active = true, lowPower = false)
                    startLocked(appContext, lowPower = false)
                }
            }
            discoverableActive -> {
                if (!hasPermission(appContext)) {
                    Log.w(TAG, "BLUETOOTH_ADVERTISE not granted; skipping AirDropWakeService")
                    _statusFlow.value = BleWakeStatus.NO_PERMISSION
                    AirDropWakeService.sync(appContext, active = false, lowPower = false)
                    false
                } else {
                    // Use low-latency / high-power advertising while discoverable too (auto-off is 10 min)
                    // and start immediately so a deferred/blocked background FGS cannot silently drop wake.
                    AirDropWakeService.sync(appContext, active = true, lowPower = false)
                    startLocked(appContext, lowPower = false)
                }
            }
            else -> {
                AirDropWakeService.sync(appContext, active = false, lowPower = false)
                stopLocked()
                false
            }
        }
    }

    private fun startLocked(appContext: Context, lowPower: Boolean): Boolean {
        ensureBtReceiverLocked(appContext)
        if (!hasPermission(appContext)) {
            Log.w(TAG, "BLUETOOTH_ADVERTISE not granted; skipping Apple BLE wake")
            stopLocked()
            _statusFlow.value = BleWakeStatus.NO_PERMISSION
            return false
        }

        val btManager = appContext.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
        val adapter = btManager?.adapter
        if (adapter == null || !adapter.isEnabled) {
            Log.w(TAG, "Bluetooth adapter disabled; skipping Apple BLE wake")
            advertiser = null
            activeCallback = null
            activeLowPower = null
            _statusFlow.value = BleWakeStatus.BLUETOOTH_OFF
            return false
        }

        if (activeCallback != null && activeLowPower == lowPower) {
            return true
        }
        if (activeCallback != null) {
            stopLocked()
        }

        val adv = adapter.bluetoothLeAdvertiser ?: run {
            Log.w(TAG, "BLE advertising unsupported on this adapter")
            _statusFlow.value = BleWakeStatus.UNSUPPORTED
            return false
        }

        // Always use low-latency + high TX power for reliable Apple Continuity wake-up.
        val advertiseMode = if (lowPower) {
            AdvertiseSettings.ADVERTISE_MODE_BALANCED
        } else {
            AdvertiseSettings.ADVERTISE_MODE_LOW_LATENCY
        }
        val txPowerLevel = if (lowPower) {
            AdvertiseSettings.ADVERTISE_TX_POWER_MEDIUM
        } else {
            AdvertiseSettings.ADVERTISE_TX_POWER_HIGH
        }

        val settings = AdvertiseSettings.Builder()
            .setAdvertiseMode(advertiseMode)
            .setTxPowerLevel(txPowerLevel)
            .setConnectable(false)
            .setTimeout(0)
            .build()

        val data = AdvertiseData.Builder()
            .setIncludeDeviceName(false)
            .setIncludeTxPowerLevel(false)
            .addManufacturerData(APPLE_COMPANY_ID, AIRDROP_WAKE_PAYLOAD)
            .build()

        val modeLabel = if (lowPower) "balanced/medium" else "low-latency/high"
        val cb = object : AdvertiseCallback() {
            override fun onStartSuccess(settingsInEffect: AdvertiseSettings?) {
                Log.i(TAG, "Apple AirDrop BLE wake advertising started ($modeLabel)")
                lastErrorCode = null
                _statusFlow.value = BleWakeStatus.ACTIVE
            }

            override fun onStartFailure(errorCode: Int) {
                Log.w(TAG, "Apple AirDrop BLE wake advertising failed ($modeLabel): code=$errorCode")
                synchronized(lock) {
                    if (activeCallback === this) {
                        advertiser = null
                        activeCallback = null
                        activeLowPower = null
                    }
                    lastErrorCode = errorCode
                    _statusFlow.value = BleWakeStatus.FAILED
                }
            }
        }

        return runCatching {
            @Suppress("MissingPermission")
            adv.startAdvertising(settings, data, cb)
            advertiser = adv
            activeCallback = cb
            activeLowPower = lowPower
            lastErrorCode = null
            _statusFlow.value = BleWakeStatus.ACTIVE
            true
        }.getOrElse { e ->
            Log.w(TAG, "Failed to start BLE wake advertising ($modeLabel)", e)
            _statusFlow.value = BleWakeStatus.FAILED
            false
        }
    }

    private fun stopLocked() {
        val adv = advertiser
        val cb = activeCallback
        advertiser = null
        activeCallback = null
        activeLowPower = null
        if (adv != null && cb != null) {
            runCatching {
                @Suppress("MissingPermission")
                adv.stopAdvertising(cb)
                Log.i(TAG, "Apple AirDrop BLE wake advertising stopped")
            }
        }
        if (!shareActive && !discoverableActive) {
            _statusFlow.value = BleWakeStatus.IDLE
        }
    }
}
