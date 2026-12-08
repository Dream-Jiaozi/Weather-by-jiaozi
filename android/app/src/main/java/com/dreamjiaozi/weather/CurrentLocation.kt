package com.dreamjiaozi.weather

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationManager
import android.os.SystemClock
import androidx.core.content.ContextCompat
import androidx.core.location.LocationManagerCompat
import androidx.core.os.CancellationSignal
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withTimeoutOrNull
import kotlin.coroutines.resume
import kotlin.math.round

internal const val locationPermission = Manifest.permission.ACCESS_COARSE_LOCATION
internal fun hasCoarseLocation(context: Context) =
    ContextCompat.checkSelfPermission(context, locationPermission) == PackageManager.PERMISSION_GRANTED

@SuppressLint("MissingPermission")
internal suspend fun currentCity(context: Context): City? {
    if (!hasCoarseLocation(context)) return null
    val manager = context.getSystemService(LocationManager::class.java) ?: return null
    val providers = manager.getProviders(true).filter {
        it == LocationManager.NETWORK_PROVIDER || it == "fused" || it == LocationManager.PASSIVE_PROVIDER
    }
    fun fresh(location: Location): Boolean {
        val age = SystemClock.elapsedRealtimeNanos() - location.elapsedRealtimeNanos
        return age in 0L..180_000_000_000L && location.latitude in -90.0..90.0 && location.longitude in -180.0..180.0
    }
    val point = providers.mapNotNull { runCatching { manager.getLastKnownLocation(it) }.getOrNull() }
        .filter(::fresh).maxByOrNull { it.elapsedRealtimeNanos } ?: run {
        val source = providers.firstOrNull { it == LocationManager.NETWORK_PROVIDER || it == "fused" } ?: return null
        withTimeoutOrNull(12_000) {
            suspendCancellableCoroutine<Location?> { cont ->
                val cancel = CancellationSignal()
                cont.invokeOnCancellation { cancel.cancel() }
                try {
                    LocationManagerCompat.getCurrentLocation(manager, source, cancel, ContextCompat.getMainExecutor(context)) {
                        if (cont.isActive) cont.resume(it)
                    }
                } catch (_: SecurityException) {
                    if (cont.isActive) cont.resume(null)
                } catch (_: IllegalArgumentException) {
                    if (cont.isActive) cont.resume(null)
                }
            }
        }
    } ?: return null
    if (!fresh(point)) return null
    val lat = round(point.latitude * 100) / 100
    val lon = round(point.longitude * 100) / 100
    fun distance(city: City): Float = FloatArray(1).also {
        Location.distanceBetween(lat, lon, city.lat, city.lon, it)
    }[0]
    val nearby = WeatherApi.cities.minByOrNull(::distance)?.takeIf { distance(it) < 18000f }
    return City(nearby?.name ?: "本地天气", nearby?.region.orEmpty(), lat, lon)
}
