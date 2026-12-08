package com.dreamjiaozi.weather

import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp

private const val WEATHER_CN_PORTAL = "https://platform.weathercn.com/"

@Composable
internal fun WelcomeScreen(onContinue: () -> Unit) {
    val colors = MaterialTheme.colorScheme
    val context = LocalContext.current
    var openFailed by remember { mutableStateOf(false) }
    val sky = Brush.verticalGradient(listOf(
        lerp(colors.background, colors.primaryContainer, .55f),
        colors.background,
        lerp(colors.background, colors.primaryContainer, .22f)
    ))
    Box(Modifier.fillMaxSize().background(sky).safeDrawingPadding(),
        contentAlignment = Alignment.TopCenter) {
        Column(
            Modifier.widthIn(max = 560.dp).fillMaxSize().verticalScroll(rememberScrollState())
                .padding(horizontal = 24.dp, vertical = 22.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp)
        ) {
            Image(painterResource(R.drawable.ic_weather), contentDescription = null,
                modifier = Modifier.size(66.dp))
            Column(verticalArrangement = Arrangement.spacedBy(5.dp)) {
                Text("欢迎使用晴屿天气", Modifier.semantics { heading() }, color = colors.onBackground,
                    style = MaterialTheme.typography.headlineMedium, fontWeight = FontWeight.Bold)
                Text("Weather-by-jiaozi · MIT 许可证", color = colors.primary,
                    style = MaterialTheme.typography.titleSmall)
                Text("由 Dream-Jiaozi 开发。MIT 许可证适用于 App 源代码，天气数据须遵守各数据源的使用条款。",
                    color = colors.onBackground, style = MaterialTheme.typography.bodyMedium)
            }
            Card(shape = RoundedCornerShape(24.dp),
                colors = CardDefaults.cardColors(containerColor = colors.surface, contentColor = colors.onSurface)) {
                Column(Modifier.fillMaxWidth().padding(17.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Text("接入华风爱科 API", Modifier.semantics { heading() },
                        style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold)
                    WelcomeStep("1", "打开华风爱科平台，申请试用版 API 并复制你的 API Key。")
                    WelcomeStep("2", "在 App 右上角打开「更多 → 数据源」，选择「华风爱科」。")
                    WelcomeStep("3", "粘贴你的 API Key，再点击保存。")
                    Text(WEATHER_CN_PORTAL, color = colors.primary,
                        style = MaterialTheme.typography.bodySmall)
                    OutlinedButton(onClick = {
                        openFailed = try {
                            context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(WEATHER_CN_PORTAL))
                                .addCategory(Intent.CATEGORY_BROWSABLE))
                            false
                        } catch (_: ActivityNotFoundException) { true }
                          catch (_: SecurityException) { true }
                    }, modifier = Modifier.fillMaxWidth()) { Text("在浏览器打开 API 平台") }
                    if (openFailed) Text("无法打开浏览器，可手动访问上面的地址。",
                        color = colors.error, style = MaterialTheme.typography.bodySmall)
                }
            }
            Column(verticalArrangement = Arrangement.spacedBy(5.dp)) {
                Button(onClick = onContinue, modifier = Modifier.fillMaxWidth()) { Text("开始使用") }
                Text("没有 API Key 也可以直接使用，默认数据源是 Open-Meteo。",
                    color = colors.onSurfaceVariant, style = MaterialTheme.typography.bodySmall)
            }
        }
    }
}

@Composable
private fun WelcomeStep(number: String, instruction: String) {
    Row(verticalAlignment = Alignment.Top, horizontalArrangement = Arrangement.spacedBy(9.dp)) {
        Surface(shape = RoundedCornerShape(8.dp), color = MaterialTheme.colorScheme.primaryContainer,
            contentColor = MaterialTheme.colorScheme.onPrimaryContainer) {
            Text(number, Modifier.padding(horizontal = 8.dp, vertical = 2.dp),
                style = MaterialTheme.typography.labelMedium)
        }
        Text(instruction, Modifier.weight(1f), style = MaterialTheme.typography.bodyMedium)
    }
}
