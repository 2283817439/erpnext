package com.panhub.pda

import android.Manifest
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothGatt
import android.bluetooth.BluetoothGattCallback
import android.bluetooth.BluetoothGattCharacteristic
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.UUID
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/**
 * 磐枢 PDA 主 Activity + 蓝牙标签打印原生通道。
 *
 * MethodChannel `com.panhub.pda/bluetooth`：
 * - bondedDevices -> [{name, address}]
 * - sendRaw {address, mode: "spp"|"ble", bytes: Uint8List}
 *   SPP 走 RFCOMM 串口 UUID；BLE 走 GATT 第一个可写特征分片写入。
 *
 * TODO(真机未验): SPP/BLE 出纸、MTU 分片、机型兼容均未在真机验证。
 * flutter create 补全后须把本文件放回同路径（见 pda/README.md），
 * 且 android/app/build.gradle 的 namespace/applicationId 用 com.panhub.pda。
 */
class MainActivity : FlutterActivity() {

    companion object {
        private const val CHANNEL = "com.panhub.pda/bluetooth"
        private val SPP_UUID: UUID =
            UUID.fromString("00001101-0000-1000-8000-00805F9B34FB")
    }

    private val mainHandler = Handler(Looper.getMainLooper())

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "bondedDevices" -> runAsync(result) { bondedDevices() }
                    "sendRaw" -> {
                        val address = call.argument<String>("address") ?: ""
                        val mode = call.argument<String>("mode") ?: "spp"
                        val bytes = call.argument<ByteArray>("bytes")
                            ?: ByteArray(0)
                        runAsync(result) {
                            sendRaw(address, mode, bytes)
                            null
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /** 蓝牙 IO 放后台线程，结果回主线程给 Dart。 */
    private fun runAsync(
        result: MethodChannel.Result,
        block: () -> Any?,
    ) {
        Thread {
            try {
                val value = block()
                mainHandler.post { result.success(value) }
            } catch (e: Exception) {
                mainHandler.post {
                    result.error("bluetooth_error", e.message, null)
                }
            }
        }.start()
    }

    private fun adapter(): BluetoothAdapter {
        val manager = getSystemService(BluetoothManager::class.java)
        val adapter = manager?.adapter
            ?: throw IllegalStateException("本机无蓝牙适配器")
        if (!adapter.isEnabled) {
            throw IllegalStateException("蓝牙未开启，请先在系统设置打开蓝牙")
        }
        ensureConnectPermission()
        return adapter
    }

    /** Android 12+ BLUETOOTH_CONNECT 是运行时权限。 */
    private fun ensureConnectPermission() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return
        val granted = ContextCompat.checkSelfPermission(
            this, Manifest.permission.BLUETOOTH_CONNECT,
        ) == PackageManager.PERMISSION_GRANTED
        if (!granted) {
            ActivityCompat.requestPermissions(
                this,
                arrayOf(Manifest.permission.BLUETOOTH_CONNECT),
                1001,
            )
            throw IllegalStateException("已请求蓝牙连接权限，请授权后重试")
        }
    }

    private fun bondedDevices(): List<Map<String, String>> {
        return adapter().bondedDevices.map { device ->
            mapOf(
                "name" to (device.name ?: ""),
                "address" to device.address,
            )
        }
    }

    private fun sendRaw(address: String, mode: String, bytes: ByteArray) {
        if (address.isBlank()) throw IllegalArgumentException("打印机地址为空")
        if (bytes.isEmpty()) throw IllegalArgumentException("打印字节为空")
        val device = adapter().getRemoteDevice(address)
        when (mode) {
            "spp" -> sendSpp(device, bytes)
            "ble" -> sendBle(device, bytes)
            else -> throw IllegalArgumentException("未知蓝牙模式: $mode")
        }
    }

    private fun sendSpp(device: BluetoothDevice, bytes: ByteArray) {
        adapter().cancelDiscovery()
        val socket = device.createRfcommSocketToServiceRecord(SPP_UUID)
        try {
            socket.connect()
            socket.outputStream.use { out ->
                var offset = 0
                while (offset < bytes.size) {
                    val len = minOf(1024, bytes.size - offset)
                    out.write(bytes, offset, len)
                    offset += len
                }
                out.flush()
            }
        } finally {
            try {
                socket.close()
            } catch (_: Exception) {
                // 关闭失败不掩盖发送结果。
            }
        }
    }

    private fun sendBle(device: BluetoothDevice, bytes: ByteArray) {
        val done = CountDownLatch(1)
        var failure: String? = null
        var gattRef: BluetoothGatt? = null

        val callback = object : BluetoothGattCallback() {
            private var characteristic: BluetoothGattCharacteristic? = null
            private var chunkSize = 20 // MTU 协商前的安全分片
            private var offset = 0

            override fun onConnectionStateChange(
                gatt: BluetoothGatt,
                status: Int,
                newState: Int,
            ) {
                if (newState == BluetoothProfile.STATE_CONNECTED) {
                    // 先协商大 MTU，失败回调里也会继续写（20 字节分片）。
                    if (!gatt.requestMtu(247)) gatt.discoverServices()
                } else if (newState == BluetoothProfile.STATE_DISCONNECTED) {
                    if (offset < bytes.size) failure = "BLE 连接断开"
                    done.countDown()
                }
            }

            override fun onMtuChanged(
                gatt: BluetoothGatt,
                mtu: Int,
                status: Int,
            ) {
                if (status == BluetoothGatt.GATT_SUCCESS) {
                    chunkSize = maxOf(20, mtu - 3)
                }
                gatt.discoverServices()
            }

            override fun onServicesDiscovered(
                gatt: BluetoothGatt,
                status: Int,
            ) {
                characteristic = gatt.services
                    .flatMap { it.characteristics }
                    .firstOrNull { ch ->
                        ch.properties and (
                            BluetoothGattCharacteristic.PROPERTY_WRITE or
                                BluetoothGattCharacteristic.PROPERTY_WRITE_NO_RESPONSE
                            ) != 0
                    }
                if (characteristic == null) {
                    failure = "BLE 设备无可写特征（不是标签机或需指定服务 UUID）"
                    done.countDown()
                    return
                }
                writeNext(gatt)
            }

            override fun onCharacteristicWrite(
                gatt: BluetoothGatt,
                ch: BluetoothGattCharacteristic,
                status: Int,
            ) {
                if (status != BluetoothGatt.GATT_SUCCESS) {
                    failure = "BLE 写入失败 status=$status"
                    done.countDown()
                    return
                }
                writeNext(gatt)
            }

            private fun writeNext(gatt: BluetoothGatt) {
                val ch = characteristic ?: return
                if (offset >= bytes.size) {
                    done.countDown()
                    return
                }
                val len = minOf(chunkSize, bytes.size - offset)
                val chunk = bytes.copyOfRange(offset, offset + len)
                offset += len
                val writeType =
                    if (ch.properties and
                        BluetoothGattCharacteristic.PROPERTY_WRITE_NO_RESPONSE != 0
                    ) {
                        BluetoothGattCharacteristic.WRITE_TYPE_NO_RESPONSE
                    } else {
                        BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT
                    }
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    val rc = gatt.writeCharacteristic(ch, chunk, writeType)
                    if (rc != BluetoothGatt.GATT_SUCCESS) {
                        failure = "BLE 写入被拒绝 rc=$rc"
                        done.countDown()
                        return
                    }
                } else {
                    @Suppress("DEPRECATION")
                    ch.value = chunk
                    ch.writeType = writeType
                    @Suppress("DEPRECATION")
                    if (!gatt.writeCharacteristic(ch)) {
                        failure = "BLE 写入被拒绝"
                        done.countDown()
                        return
                    }
                }
                // WRITE_NO_RESPONSE 无回调，靠延时节流后继续下一片；
                // TODO(真机核): 节流间隔按标签机实测调整。
                if (writeType ==
                    BluetoothGattCharacteristic.WRITE_TYPE_NO_RESPONSE
                ) {
                    mainHandler.postDelayed({ writeNext(gatt) }, 20)
                }
            }
        }

        gattRef = device.connectGatt(this, false, callback)
        try {
            if (!done.await(30, TimeUnit.SECONDS)) {
                throw IllegalStateException("BLE 打印超时（30s）")
            }
            failure?.let { throw IllegalStateException(it) }
        } finally {
            gattRef?.disconnect()
            gattRef?.close()
        }
    }
}
