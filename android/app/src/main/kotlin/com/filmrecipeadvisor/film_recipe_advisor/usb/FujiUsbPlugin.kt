package com.filmrecipeadvisor.film_recipe_advisor.usb

import android.app.Activity
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.hardware.usb.UsbConstants
import android.hardware.usb.UsbDevice
import android.hardware.usb.UsbDeviceConnection
import android.hardware.usb.UsbEndpoint
import android.hardware.usb.UsbInterface
import android.hardware.usb.UsbManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.util.concurrent.Executors

/**
 * 富士相机 USB Host 通道（Android 侧）。
 *
 * 设计原则 —— 只做「USB 字节搬运」，**不含任何 PTP 协议逻辑**：
 * PTP 容器封包/解包、会话、寄存器表全部在 Dart 侧（lib/core/ptp/），
 * 这样 Android 与 iOS 共用同一份协议实现，平台层尽量薄。
 *
 * ⚠️ 这里是踩过坑之后重写的版本，针对已知失败模式做了防护：
 *  1. **`claimInterface` 的返回值必须检查**。它是 boolean，失败时不会抛异常。
 *     旧实现丢弃返回值并照报成功，导致后续每次 bulkTransfer 都返回 -1(EIO)
 *     却定位不到原因。这里失败会重试并按错误上报。
 *  2. **重新打开时强制刷新 UsbDevice**。不能复用 close 之前的缓存对象 ——
 *     Android 的 UsbDevice 在设备重新枚举后会失效，用它 openDevice 得到的是坏连接。
 *  3. **close → reopen 之间加延时**。内核释放接口有延迟，立即重开会 claim 失败。
 *  4. **bulkTransfer 出错时清除端点 halt**。USB 端点一旦 stall，后续传输会持续 EIO，
 *     必须发 CLEAR_FEATURE(ENDPOINT_HALT) 才能恢复。
 *  5. 所有 USB I/O 在单线程 executor 上串行执行，绝不占用主线程（bulkTransfer 会阻塞）。
 */
class FujiUsbPlugin(
    private val activity: Activity,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL = "app.filmrecipe/fuji_usb"

        /** 富士（Fujifilm）USB 厂商 ID。 */
        const val FUJI_VENDOR_ID = 0x04CB

        private const val TAG = "FujiUsb"
        private const val PERM_ACTION = "com.filmrecipeadvisor.film_recipe_advisor.USB_PERMISSION"

        /** PTP 接口特征：Still Image class / subclass / protocol。 */
        private const val PTP_CLASS = 6
        private const val PTP_SUBCLASS = 1
        private const val PTP_PROTOCOL = 1

        /** claim 失败时的重试节奏（毫秒）。 */
        private val CLAIM_RETRY_DELAYS_MS = longArrayOf(0, 150, 300, 600)

        /** close 之后等待内核释放接口的时间。 */
        private const val REOPEN_SETTLE_MS = 250L

        /** USB 标准请求 CLEAR_FEATURE。⚠️ 值为 0x01 —— 0x02 是 bmRequestType 的接收方位，
         *  曾把两者搞混，导致「清端点 stall」实际发出的是无效请求、等于没清。 */
        private const val REQ_CLEAR_FEATURE = 0x01

        /** bmRequestType：主机→设备 / 标准请求 / 接收方=端点。 */
        private const val REQ_TYPE_ENDPOINT = 0x02

        /** CLEAR_FEATURE 的 wValue：ENDPOINT_HALT。 */
        private const val FEATURE_ENDPOINT_HALT = 0x00

        /** bulk IN 失败后的重试节奏。端点 stall 必须清掉才能恢复。 */
        private val IN_RETRY_DELAYS_MS = longArrayOf(0, 100, 250)

        /**
         * ⚠️ **单次 bulk 传输的硬上限：16384 字节。**
         *
         * 这是 Linux `usbfs` 的 `MAX_USBFS_BUFFER_SIZE`。超过它的请求会被内核直接
         * 以 `-EINVAL` 拒绝 —— 表现为 `bulkTransfer` **立即**返回 -1（耗时 0ms），
         * 而不是等到超时；且清端点 halt 也无效，因为端点根本没 stall。
         *
         * 踩坑记录：Dart 侧最初照抄 FilmKit（WebUSB）用 64KB 读缓冲，
         * 在 Android 上 100% 失败。WebUSB 能接受大缓冲，usbfs 不行 —— 这是纯平台差异。
         */
        private const val MAX_BULK_BYTES = 16384
    }

    private val channel = MethodChannel(messenger, CHANNEL)
    private val usbIo = Executors.newSingleThreadExecutor { r -> Thread(r, "fuji-usb-io") }
    private val main = Handler(Looper.getMainLooper())

    private var connection: UsbDeviceConnection? = null
    private var iface: UsbInterface? = null
    private var epOut: UsbEndpoint? = null
    private var epIn: UsbEndpoint? = null
    @Volatile private var deviceKey: Int = -1

    private var permReceiver: BroadcastReceiver? = null
    private var pendingPermResult: MethodChannel.Result? = null

    fun attach() {
        channel.setMethodCallHandler(this)
    }

    fun detach() {
        channel.setMethodCallHandler(null)
        releaseConnection(settle = false)
        unregisterPermReceiver()
        usbIo.shutdown()
    }

    private fun manager(): UsbManager =
        activity.getSystemService(Context.USB_SERVICE) as UsbManager

    // ── 方法分发 ────────────────────────────────────────────────────────────

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "listDevices" -> listDevices(result)
            "requestPermission" -> requestPermission(call, result)
            "open" -> runAsync(result) { open(call.intArg("deviceId", -1)) }
            "bulkTransferOut" -> runAsync(result) { bulkOut(call) }
            "bulkTransferIn" -> runAsync(result) { bulkIn(call) }
            "close" -> runAsync(result) { releaseConnection(settle = false); null }
            "isCameraStillAttached" -> isCameraStillAttached(result)
            else -> result.notImplemented()
        }
    }

    /** 所有会阻塞的 USB 操作都在 io 线程执行，完成后回主线程 reply。 */
    private fun runAsync(result: MethodChannel.Result, block: () -> Any?) {
        usbIo.execute {
            try {
                val value = block()
                main.post { result.success(value) }
            } catch (t: Throwable) {
                Log.e(TAG, "call failed", t)
                main.post { result.error(errorCode(t), t.message, null) }
            }
        }
    }

    private fun errorCode(t: Throwable): String = when (t) {
        is UsbClaimException -> "CLAIM_FAILED"
        is UsbPermissionException -> "NO_PERMISSION"
        is UsbDetachedException -> "DEVICE_DETACHED"
        is UsbTimeoutException -> "TRANSFER_TIMEOUT"
        is UsbTransferException -> "TRANSFER_FAILED"
        is UsbNotOpenException -> "NOT_OPEN"
        is IOException -> "IO_ERROR"
        else -> "UNKNOWN"
    }

    // ── 枚举 ────────────────────────────────────────────────────────────────

    private fun listDevices(result: MethodChannel.Result) {
        try {
            val out = ArrayList<Map<String, Any?>>()
            for (d in manager().deviceList.values) {
                if (d.vendorId != FUJI_VENDOR_ID) continue
                out.add(
                    mapOf(
                        "deviceId" to d.deviceId,
                        "vendorId" to d.vendorId,
                        "productId" to d.productId,
                        "productName" to (runCatching { d.productName }.getOrNull() ?: ""),
                        "manufacturerName" to (runCatching { d.manufacturerName }.getOrNull() ?: ""),
                        "hasPermission" to manager().hasPermission(d),
                        "interfaceCount" to d.interfaceCount,
                    )
                )
            }
            result.success(out)
        } catch (t: Throwable) {
            result.error("LIST_FAILED", t.message, null)
        }
    }

    private fun isCameraStillAttached(result: MethodChannel.Result) {
        try {
            val stillThere = manager().deviceList.values.any { it.deviceId == deviceKey && it.vendorId == FUJI_VENDOR_ID }
            result.success(stillThere)
        } catch (t: Throwable) {
            result.error("LIST_FAILED", t.message, null)
        }
    }

    // ── 权限 ────────────────────────────────────────────────────────────────

    private fun requestPermission(call: MethodCall, result: MethodChannel.Result) {
        val deviceId = call.intArg("deviceId", -1)
        val device = findDevice(deviceId)
        if (device == null) {
            result.error("DEVICE_NOT_FOUND", "deviceId=$deviceId", null)
            return
        }
        if (manager().hasPermission(device)) {
            result.success(true)
            return
        }

        pendingPermResult = result
        registerPermReceiver()

        val intent = Intent(PERM_ACTION).setPackage(activity.packageName)
        var flags = PendingIntent.FLAG_UPDATE_CURRENT
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            flags = flags or PendingIntent.FLAG_MUTABLE
        }
        val pi = PendingIntent.getBroadcast(activity, 0, intent, flags)
        manager().requestPermission(device, pi)

        // 用户不回应时兜底，避免 Flutter 侧永久 await
        main.postDelayed({
            val r = pendingPermResult
            if (r != null) {
                pendingPermResult = null
                r.success(false)
            }
        }, 20_000L)
    }

    private fun registerPermReceiver() {
        if (permReceiver != null) return
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                if (intent.action != PERM_ACTION) return
                val granted = intent.getBooleanExtra(UsbManager.EXTRA_PERMISSION_GRANTED, false)
                val r = pendingPermResult
                pendingPermResult = null
                r?.success(granted)
            }
        }
        permReceiver = receiver
        val filter = IntentFilter(PERM_ACTION)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            activity.registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            @Suppress("UnspecifiedRegisterReceiverFlag")
            activity.registerReceiver(receiver, filter)
        }
    }

    private fun unregisterPermReceiver() {
        permReceiver?.let { runCatching { activity.unregisterReceiver(it) } }
        permReceiver = null
    }

    // ── 打开 / 关闭 ─────────────────────────────────────────────────────────

    /**
     * 打开设备并 claim PTP 接口。
     *
     * **关键**：每次都从 UsbManager 重新取 UsbDevice，不使用缓存 —— 重新枚举后旧对象会失效。
     */
    private fun open(deviceId: Int): Map<String, Any?> {
        releaseConnection(settle = true)

        val device = findDevice(deviceId) ?: throw IOException("device not found: $deviceId")
        if (!manager().hasPermission(device)) {
            throw UsbPermissionException("no USB permission for deviceId=$deviceId")
        }

        val conn = manager().openDevice(device) ?: throw IOException("openDevice returned null")
        var chosenIface: UsbInterface? = null
        var out: UsbEndpoint? = null
        var input: UsbEndpoint? = null

        for (i in 0 until device.interfaceCount) {
            val itf = device.getInterface(i)
            var eo: UsbEndpoint? = null
            var ei: UsbEndpoint? = null
            for (j in 0 until itf.endpointCount) {
                val ep = itf.getEndpoint(j)
                if (ep.type != UsbConstants.USB_ENDPOINT_XFER_BULK) continue
                if (ep.direction == UsbConstants.USB_DIR_OUT) eo = ep else ei = ep
            }
            if (eo == null || ei == null) continue
            chosenIface = itf; out = eo; input = ei
            if (itf.interfaceClass == PTP_CLASS &&
                itf.interfaceSubclass == PTP_SUBCLASS &&
                itf.interfaceProtocol == PTP_PROTOCOL
            ) break
        }

        if (chosenIface == null || out == null || input == null) {
            runCatching { conn.close() }
            throw IOException("no bulk in/out endpoint pair (interfaces=${device.interfaceCount})")
        }

        // ★ 核心修复：claim 的返回值必须检查。失败时重试，仍失败则明确报错，
        //   绝不带着未 claim 的连接继续（那会让后续 bulkTransfer 全部返回 -1）。
        var claimed = false
        var lastAttempt = 0
        for ((attempt, delay) in CLAIM_RETRY_DELAYS_MS.withIndex()) {
            if (delay > 0) Thread.sleep(delay)
            claimed = conn.claimInterface(chosenIface, true)
            lastAttempt = attempt + 1
            if (claimed) break
            Log.w(TAG, "claimInterface failed, attempt=${attempt + 1}")
        }
        if (!claimed) {
            runCatching { conn.close() }
            throw UsbClaimException(
                "claimInterface failed after $lastAttempt attempts " +
                    "(iface class=${chosenIface.interfaceClass} sub=${chosenIface.interfaceSubclass}). " +
                    "接口可能仍被内核或其它 App 占用。"
            )
        }

        connection = conn
        iface = chosenIface
        epOut = out
        epIn = input
        deviceKey = deviceId

        // 刚 claim 到手时端点可能残留上一次会话的 stall（读到一半被中断会留下 EPIPE，
        // 之后每次读都立即返回 -1）。主动清一次，保证从干净状态开始。
        clearHalt(conn, out)
        clearHalt(conn, input)

        Log.i(
            TAG,
            "open OK: product=${device.productName} ifaces=${device.interfaceCount} " +
                "picked=cls${chosenIface.interfaceClass}/${chosenIface.interfaceSubclass}/${chosenIface.interfaceProtocol} " +
                "epOut=#${out.endpointNumber}/addr0x${Integer.toHexString(out.address)} maxPkt=${out.maxPacketSize} " +
                "epIn=#${input.endpointNumber}/addr0x${Integer.toHexString(input.address)} maxPkt=${input.maxPacketSize}"
        )

        return mapOf(
            "epOut" to out.endpointNumber,
            "epIn" to input.endpointNumber,
            "epOutAddress" to out.address,
            "epInAddress" to input.address,
            "epOutMaxPacket" to out.maxPacketSize,
            "epInMaxPacket" to input.maxPacketSize,
            "productName" to (runCatching { device.productName }.getOrNull() ?: ""),
            "vendorId" to device.vendorId,
            "productId" to device.productId,
        )
    }

    private fun releaseConnection(settle: Boolean) {
        val conn = connection
        val itf = iface
        connection = null
        iface = null
        epOut = null
        epIn = null
        deviceKey = -1
        if (conn != null) {
            itf?.let { runCatching { conn.releaseInterface(it) } }
            runCatching { conn.close() }
        }
        // 内核释放接口需要时间；立即重开会 claim 失败（旧实现踩过）。
        if (settle) Thread.sleep(REOPEN_SETTLE_MS)
    }

    // ── bulk 传输 ───────────────────────────────────────────────────────────

    private fun bulkOut(call: MethodCall): Map<String, Any?> {
        requireAttached()
        val conn = connection ?: throw UsbNotOpenException("device not open")
        val ep = epOut ?: throw UsbNotOpenException("no OUT endpoint")
        val data = call.argument<ByteArray>("data") ?: throw IOException("missing data")
        val timeout = call.intArg("timeoutMs", 5000)
        if (data.isEmpty()) throw IOException("empty data")

        // 超过 usbfs 上限会被内核直接拒绝，因此在原生侧就分块，调用方无需关心。
        var offset = 0
        var guard = 0
        while (offset < data.size) {
            if (++guard > 4096) throw IOException("bulkOut 分块次数异常")
            val end = minOf(offset + MAX_BULK_BYTES, data.size)
            val chunkLen = end - offset
            val chunk = if (chunkLen == data.size) data else data.copyOfRange(offset, end)

            val startedAt = System.currentTimeMillis()
            val written = conn.bulkTransfer(ep, chunk, chunkLen, timeout)
            if (written <= 0) {
                requireAttached()
                if (System.currentTimeMillis() - startedAt >= timeout / 2) {
                    throw UsbTimeoutException("相机写入超时，请重新连接后检查原始备份")
                }
                Log.w(TAG, "bulkOut 失败 ($written) @offset=$offset len=$chunkLen，清 halt 后重试")
                clearHalt(conn, ep)
                val retry = conn.bulkTransfer(ep, chunk, chunkLen, timeout)
                if (retry <= 0) {
                    requireAttached()
                    throw UsbTransferException(
                        "bulkTransferOut failed: $written (retry $retry, offset=$offset, len=$chunkLen)"
                    )
                }
                Log.i(TAG, "bulkOut 重试成功 @offset=$offset -> $retry")
                offset += retry
                continue
            }
            offset += written
        }

        Log.i(TAG, "bulkOut ok: ep=#${ep.endpointNumber}/addr0x${Integer.toHexString(ep.address)} " +
            "len=${data.size} -> $offset")
        return mapOf("written" to offset)
    }

    /**
     * bulk IN 读取。
     *
     * ⚠️ 端点一旦 stall，`bulkTransfer` 会**立即**返回 -1（而不是等到超时）——
     * 这与「相机没响应导致的超时」在返回值上无法区分，但**耗时**可以区分：
     * 立即失败 = stall/错误，等到 timeout = 相机没回应。
     * 因此这里在重试前会清 halt，并把每次尝试的耗时与结果都记进日志。
     */
    private fun bulkIn(call: MethodCall): Map<String, Any?> {
        requireAttached()
        val conn = connection ?: throw UsbNotOpenException("device not open")
        val ep = epIn ?: throw UsbNotOpenException("no IN endpoint")
        val timeout = call.intArg("timeoutMs", 5000)

        // 超出 usbfs 上限会被内核以 -EINVAL 直接拒绝（立即 -1），必须夹紧。
        val requested = call.intArg("maxLen", 4096)
        val maxLen = minOf(requested, MAX_BULK_BYTES)
        if (requested > maxLen) {
            Log.w(TAG, "bulkIn 请求 $requested 字节超出 usbfs 上限，已夹到 $maxLen（调用方应分块续读）")
        }

        val buf = ByteArray(maxLen)
        var last = -1

        for ((attempt, delay) in IN_RETRY_DELAYS_MS.withIndex()) {
            if (delay > 0) Thread.sleep(delay)
            if (attempt > 0) clearHalt(conn, ep) // 第二次起先清 stall 再试

            val startedAt = System.currentTimeMillis()
            val read = conn.bulkTransfer(ep, buf, maxLen, timeout)
            val elapsed = System.currentTimeMillis() - startedAt

            if (read >= 0) {
                if (attempt > 0) {
                    Log.i(TAG, "bulkIn 第 ${attempt + 1} 次尝试成功（清 halt 后）")
                }
                Log.i(TAG, "bulkIn ok: ep=#${ep.endpointNumber}/addr0x${Integer.toHexString(ep.address)} " +
                    "-> $read 字节")
                return mapOf("data" to buf.copyOf(read))
            }

            last = read
            requireAttached()
            // 超时后会话是否仍对齐已不确定，交由上层停止并重连；不再重复等待三轮。
            if (elapsed >= timeout / 2) {
                throw UsbTimeoutException("相机读取超时（${elapsed}ms），请重新连接后检查备份")
            }
            Log.w(TAG, "bulkIn 第 ${attempt + 1}/${IN_RETRY_DELAYS_MS.size} 次失败：$last " +
                "(${elapsed}ms, maxLen=$maxLen timeout=${timeout}ms) " +
                if (elapsed < timeout / 2) "← 立即失败，疑似端点 stall/错误" else "← 接近超时，疑似相机未响应")
        }

        throw UsbTransferException(
            "bulkTransferIn failed: $last (${IN_RETRY_DELAYS_MS.size} 次尝试, maxLen=$maxLen, timeout=${timeout}ms)"
        )
    }

    /** 发送 CLEAR_FEATURE(ENDPOINT_HALT)，解除端点 stall。 */
    private fun clearHalt(conn: UsbDeviceConnection, ep: UsbEndpoint) {
        val rc = runCatching {
            conn.controlTransfer(
                REQ_TYPE_ENDPOINT,
                REQ_CLEAR_FEATURE,
                FEATURE_ENDPOINT_HALT,
                ep.address,
                null,
                0,
                1000
            )
        }.getOrDefault(-999)
        Log.i(TAG, "clearHalt addr0x${Integer.toHexString(ep.address)} -> $rc")
    }

    // ── 工具 ────────────────────────────────────────────────────────────────

    private fun findDevice(deviceId: Int): UsbDevice? =
        manager().deviceList.values.firstOrNull { it.deviceId == deviceId }

    private fun requireAttached() {
        if (deviceKey < 0 || findDevice(deviceKey) == null) {
            throw UsbDetachedException("相机 USB 连接已断开")
        }
    }

    private fun MethodCall.intArg(name: String, fallback: Int): Int =
        argument<Int>(name) ?: fallback
}

class UsbClaimException(message: String) : IOException(message)
class UsbPermissionException(message: String) : IOException(message)
class UsbTransferException(message: String) : IOException(message)
class UsbNotOpenException(message: String) : IOException(message)
class UsbDetachedException(message: String) : IOException(message)
class UsbTimeoutException(message: String) : IOException(message)
