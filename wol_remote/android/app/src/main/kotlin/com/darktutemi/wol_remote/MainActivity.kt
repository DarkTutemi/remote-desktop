package com.darktutemi.wol_remote

import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.BufferedReader
import java.io.File
import java.io.InputStreamReader
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.Socket

class MainActivity : FlutterActivity() {
    private val channelName = "com.darktutemi.wol_remote/wol"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "sendMagicPacket" -> {
                        val host = call.argument<String>("host") ?: ""
                        val port = call.argument<Int>("port") ?: 9
                        val broadcast = call.argument<Boolean>("broadcast") ?: false
                        val packet = call.argument<ByteArray>("packet")

                        if (host.isBlank() || packet == null) {
                            result.error("INVALID_ARGS", "Thiếu host hoặc packet", null)
                            return@setMethodCallHandler
                        }

                        Thread {
                            val mainHandler = Handler(Looper.getMainLooper())
                            try {
                                val address = InetAddress.getByName(host.trim())
                                DatagramSocket().use { socket ->
                                    socket.broadcast = broadcast
                                    val dp = DatagramPacket(packet, packet.size, address, port)
                                    for (i in 0 until 3) {
                                        socket.send(dp)
                                        if (i < 2) Thread.sleep(80)
                                    }
                                }
                                mainHandler.post {
                                    result.success("${address.hostAddress}:$port")
                                }
                            } catch (e: Exception) {
                                mainHandler.post {
                                    result.error(
                                        "SEND_FAILED",
                                        "${e.javaClass.simpleName}: ${e.message ?: "Không rõ lỗi"}",
                                        null
                                    )
                                }
                            }
                        }.start()
                    }

                    "checkHostStatus" -> {
                        val lanIp = call.argument<String>("lanIp") ?: ""
                        val wanHost = call.argument<String>("wanHost") ?: ""
                        val wanStatusPort = call.argument<Int>("wanStatusPort") ?: 0

                        Thread {
                            val mainHandler = Handler(Looper.getMainLooper())
                            val statusMap = HashMap<String, Any>()

                            // 1. Check LAN (TCP port 135 or 445)
                            if (lanIp.isNotBlank()) {
                                val lanPing = probeTcp(lanIp.trim(), 135, 700)
                                    ?: probeTcp(lanIp.trim(), 445, 700)
                                if (lanPing != null) {
                                    statusMap["online"] = true
                                    statusMap["mode"] = "LAN"
                                    statusMap["latencyMs"] = lanPing
                                    mainHandler.post { result.success(statusMap) }
                                    return@Thread
                                }
                            }

                            // 2. Check WAN (if user configured TCP status port e.g. 9998 -> 135)
                            if (wanHost.isNotBlank() && wanStatusPort > 0) {
                                val wanPing = probeTcp(wanHost.trim(), wanStatusPort, 1500)
                                if (wanPing != null) {
                                    statusMap["online"] = true
                                    statusMap["mode"] = "WAN"
                                    statusMap["latencyMs"] = wanPing
                                    mainHandler.post { result.success(statusMap) }
                                    return@Thread
                                }
                            }

                            statusMap["online"] = false
                            statusMap["mode"] = if (wanStatusPort > 0) "ALL" else "LAN_ONLY"
                            statusMap["latencyMs"] = -1
                            mainHandler.post { result.success(statusMap) }
                        }.start()
                    }

                    "loadProfiles" -> {
                        try {
                            val file = File(filesDir, "profiles.json")
                            if (file.exists()) {
                                result.success(file.readText())
                            } else {
                                result.success(null)
                            }
                        } catch (e: Exception) {
                            result.success(null)
                        }
                    }

                    "saveProfiles" -> {
                        val json = call.argument<String>("json") ?: "[]"
                        try {
                            val file = File(filesDir, "profiles.json")
                            file.writeText(json)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("SAVE_FAILED", e.message, null)
                        }
                    }

                    "openRustDesk" -> {
                        val rustdeskId = (call.argument<String>("rustdeskId") ?: "")
                            .replace(" ", "")
                            .trim()
                        try {
                            var launched = false
                            if (rustdeskId.isNotEmpty()) {
                                val deepLink = Intent(
                                    Intent.ACTION_VIEW,
                                    Uri.parse("rustdesk://$rustdeskId")
                                ).apply {
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                }
                                if (deepLink.resolveActivity(packageManager) != null) {
                                    startActivity(deepLink)
                                    launched = true
                                }
                            }
                            if (!launched) {
                                val launchIntent =
                                    packageManager.getLaunchIntentForPackage("com.carriez.flutter_hbb")
                                if (launchIntent != null) {
                                    launchIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                    startActivity(launchIntent)
                                    launched = true
                                }
                            }
                            if (launched) {
                                result.success(true)
                            } else {
                                result.error(
                                    "NOT_INSTALLED",
                                    "Chưa tìm thấy app RustDesk trên điện thoại",
                                    null
                                )
                            }
                        } catch (e: Exception) {
                            result.error("OPEN_FAILED", e.message ?: "Không mở được RustDesk", null)
                        }
                    }

                    "sendPowerCommand" -> {
                        val lanIp = call.argument<String>("lanIp") ?: ""
                        val wanHost = call.argument<String>("wanHost") ?: ""
                        val agentPort = call.argument<Int>("agentPort") ?: 9997
                        val cmd = call.argument<String>("cmd") ?: ""
                        val token = call.argument<String>("token") ?: ""

                        Thread {
                            val mainHandler = Handler(Looper.getMainLooper())
                            val payload = "{\"cmd\":\"$cmd\",\"token\":\"$token\"}\n".toByteArray()
                            var lastErr = "Không kết nối được PC Power Agent (cổng $agentPort)"

                            val targets = mutableListOf<Pair<String, Int>>()
                            if (lanIp.isNotBlank()) targets.add(Pair(lanIp.trim(), 900))
                            if (wanHost.isNotBlank()) targets.add(Pair(wanHost.trim(), 2200))

                            for ((host, timeoutMs) in targets) {
                                try {
                                    Socket().use { socket ->
                                        socket.connect(InetSocketAddress(host, agentPort), timeoutMs)
                                        socket.soTimeout = 2500
                                        socket.getOutputStream().write(payload)
                                        socket.getOutputStream().flush()
                                        val reader = BufferedReader(InputStreamReader(socket.getInputStream()))
                                        val resp = reader.readLine() ?: ""
                                        mainHandler.post {
                                            result.success(mapOf("host" to host, "response" to resp))
                                        }
                                        return@Thread
                                    }
                                } catch (e: Exception) {
                                    lastErr = "${e.javaClass.simpleName}: ${e.message ?: "Timeout"}"
                                }
                            }

                            mainHandler.post {
                                result.error("AGENT_UNREACHABLE", lastErr, null)
                            }
                        }.start()
                    }

                    else -> result.notImplemented()
                }
            }
    }

    private fun probeTcp(host: String, port: Int, timeoutMs: Int): Int? {
        return try {
            val start = System.currentTimeMillis()
            Socket().use { socket ->
                socket.connect(InetSocketAddress(host, port), timeoutMs)
            }
            (System.currentTimeMillis() - start).toInt()
        } catch (_: Exception) {
            null
        }
    }
}
