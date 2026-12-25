package com.netscope.app

import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.net.LinkProperties
import android.net.NetworkCapabilities
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.net.Inet4Address

class MainActivity : FlutterActivity() {
    private val channelName = "netscope/network"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "netscope/lantern")
            .setMethodCallHandler { call, result ->
                try {
                    val intent = Intent(this, LanternService::class.java)
                    when (call.method) {
                        "start" -> {
                            if (Build.VERSION.SDK_INT >= 26) startForegroundService(intent) else startService(intent)
                            result.success(null)
                        }
                        "stop" -> {
                            stopService(intent)
                            result.success(null)
                        }
                        "status" -> result.success(
                            mapOf(
                                "available" to LanternService.binary(this).exists(),
                                "running" to LanternService.running(),
                                "log" to LanternService.log()
                            )
                        )
                        else -> result.notImplemented()
                    }
                } catch (t: Throwable) {
                    result.error("lantern", t.message, null)
                }
            }
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
        channel.setMethodCallHandler { call, result ->
            if (call.method == "getNetworkInfo") {
                try {
                    result.success(readNetworkInfo())
                } catch (t: Throwable) {
                    result.error("native", t.message, null)
                }
            } else {
                result.notImplemented()
            }
        }
    }

    private fun readNetworkInfo(): Map<String, Any?> {
        val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        if (Build.VERSION.SDK_INT < 23) {
            // activeNetwork needs API 23; older devices only get a basic answer.
            @Suppress("DEPRECATION")
            val up = cm.activeNetworkInfo?.isConnected == true
            return mapOf(
                "connected" to up,
                "validated" to up,
                "transport" to if (up) "شبکه" else "بدون اتصال",
                "dnsServers" to emptyList<String>(),
                "ipv6" to emptyList<String>()
            )
        }
        val active = cm.activeNetwork
        if (active == null) {
            return mapOf(
                "connected" to false,
                "validated" to false,
                "transport" to "بدون اتصال",
                "dnsServers" to emptyList<String>(),
                "ipv6" to emptyList<String>()
            )
        }

        val caps = cm.getNetworkCapabilities(active)
        val lp = cm.getLinkProperties(active)
        val connected = caps != null && caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
        val validated = Build.VERSION.SDK_INT < 23 || (caps?.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED) == true)

        val transport = when {
            caps?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true -> "Wi‑Fi"
            caps?.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) == true -> "دیتای همراه"
            caps?.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) == true -> "Ethernet"
            Build.VERSION.SDK_INT >= 23 && caps?.hasTransport(NetworkCapabilities.TRANSPORT_VPN) == true -> "VPN"
            else -> "شبکه دیگر"
        }

        val dns = lp?.dnsServers?.map { it.hostAddress ?: "" }?.filter { it.isNotBlank() } ?: emptyList()
        val ipv6 = lp?.linkAddresses?.mapNotNull { it.address.hostAddress }
            ?.filter { it.contains(":") } ?: emptyList()
        val ipv4 = lp?.linkAddresses?.map { it.address }
            ?.firstOrNull { it is Inet4Address }
            ?.hostAddress

        return mapOf(
            "connected" to connected,
            "validated" to validated,
            "transport" to transport,
            "dnsServers" to dns,
            "ipv4" to ipv4,
            "ipv6" to ipv6,
            "vpn" to (caps?.hasTransport(NetworkCapabilities.TRANSPORT_VPN) == true),
            "captivePortal" to (Build.VERSION.SDK_INT >= 23 &&
                caps?.hasCapability(NetworkCapabilities.NET_CAPABILITY_CAPTIVE_PORTAL) == true),
            "metered" to cm.isActiveNetworkMetered,
            "gateway" to lp?.routes?.firstOrNull { it.isDefaultRoute && it.gateway is Inet4Address }
                ?.gateway?.hostAddress?.takeIf { it != "0.0.0.0" },
            "privateDns" to if (Build.VERSION.SDK_INT >= 28 && lp?.isPrivateDnsActive == true) {
                lp.privateDnsServerName ?: "خودکار"
            } else null,
            "mtu" to if (Build.VERSION.SDK_INT >= 29) lp?.mtu?.takeIf { it > 0 } else null,
            "signalDbm" to if (Build.VERSION.SDK_INT >= 29) {
                caps?.signalStrength?.takeIf { it != NetworkCapabilities.SIGNAL_STRENGTH_UNSPECIFIED }
            } else null
        )
    }
}
