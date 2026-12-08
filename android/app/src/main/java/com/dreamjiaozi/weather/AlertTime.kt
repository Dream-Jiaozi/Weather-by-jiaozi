package com.dreamjiaozi.weather

import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale

private val chinaAlertTime = DateTimeFormatter.ofPattern("M月d日 HH:mm", Locale.SIMPLIFIED_CHINESE)
    .withZone(ZoneId.of("Asia/Shanghai"))
private val twelveHourClock = Regex(
    """(?i)(?<![\d:])(?:(上午|下午|凌晨|中午|晚上|早上)\s*)?(0?[1-9]|1[0-2])[:：]([0-5]\d)(?:\s*(上午|下午|凌晨|中午|晚上|早上|a\.?m\.?|p\.?m\.?))?(?!\d)"""
)
private val clockZone = Regex("""(?i)(\d{1,2}[:：]\d{2})\s*CST\b""")

internal fun alertDetail(summary: String, endEpoch: Long, source: String): String {
    val normalized = twelveHourClock.replace(summary.trim()) { match ->
        val (prefix, hour, minute, suffix) = match.destructured
        val marker = (prefix.ifBlank { suffix }).lowercase(Locale.ROOT).replace(".", "")
        if (marker.isEmpty()) match.value else {
            val afternoon = marker in setOf("下午", "晚上", "中午", "pm")
            val hour24 = hour.toInt() % 12 + if (afternoon) 12 else 0
            String.format(Locale.ROOT, "%02d:%s", hour24, minute)
        }
    }.let { clockZone.replace(it, "$1") }
    val expiration = if (normalized.isEmpty() && endEpoch > 0) {
        runCatching { "有效至 " + chinaAlertTime.format(Instant.ofEpochSecond(endEpoch)) }.getOrDefault("")
    } else ""
    val credit = source.trim().takeIf { it.isNotEmpty() && !normalized.contains(it) }
        ?.let { "来源：$it" }.orEmpty()
    return listOf(normalized, expiration, credit).filter(String::isNotBlank).joinToString("\n")
}
