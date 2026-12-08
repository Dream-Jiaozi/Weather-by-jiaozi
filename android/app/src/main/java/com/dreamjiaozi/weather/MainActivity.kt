package com.dreamjiaozi.weather

import android.os.Bundle
import android.os.Build
import android.content.Intent
import android.net.Uri
import androidx.activity.ComponentActivity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.repeatOnLifecycle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.*
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.graphics.drawscope.Stroke
import kotlinx.coroutines.ensureActive
import kotlin.coroutines.coroutineContext
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.testTagsAsResourceId
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlin.math.cos
import kotlin.math.sin

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        setContent {
            val dark = isSystemInDarkTheme()
            val scheme = if (dark) darkColorScheme(primary=Color(0xFFADC8FF), surface=Color(0xFF111A2C), background=Color(0xFF101726),
                surfaceVariant=Color(0xFF24344F), primaryContainer=Color(0xFF244475), onPrimaryContainer=Color(0xFFDCE8FF))
            else lightColorScheme(primary=Color(0xFF28599B), surface=Color(0xFFF8FAFF), background=Color(0xFFF0F4FB),
                surfaceVariant=Color(0xFFE2EAFA), primaryContainer=Color(0xFFD8E7FF), onPrimaryContainer=Color(0xFF112F59))
            MaterialTheme(colorScheme = scheme) { WeatherScreen(this@MainActivity) }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class, ExperimentalComposeUiApi::class, ExperimentalLayoutApi::class)
@Composable
private fun WeatherScreen(activity: ComponentActivity) {
    val context=LocalContext.current
    val prefs=remember { context.getSharedPreferences("qingyu",0) }
    var savedCity by remember {
        val default=WeatherApi.cities.first()
        mutableStateOf(runCatching {
            if (!prefs.contains("city_name")) default else City(
                prefs.getString("city_name","")!!,prefs.getString("city_region","")!!,
                prefs.getString("city_lat","")!!.toDouble(),prefs.getString("city_lon","")!!.toDouble(),
                prefs.getString("city_id",null))
        }.getOrDefault(default))
    }
    var useLocation by rememberSaveable { mutableStateOf(true) }
    var locatedCity by remember { mutableStateOf<City?>(null) }
    var locationState by remember { mutableStateOf("允许定位后优先显示当前位置") }
    var locationRefresh by remember { mutableIntStateOf(0) }
    val launcher = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        if (granted) locationRefresh++ else locationState = "未启用定位，暂显示手动城市"
    }
    val city = (if (useLocation) locatedCity else null) ?: savedCity
    LaunchedEffect(useLocation, locationRefresh) {
        if (!useLocation) return@LaunchedEffect
        activity.lifecycle.repeatOnLifecycle(Lifecycle.State.RESUMED) {
            if (!hasCoarseLocation(context)) {
                locatedCity = null
                locationState = "未启用定位，暂显示手动城市"
            } else {
                locationState = "定位中，暂显示手动城市"
                locatedCity = currentCity(context)
                if (locatedCity == null) locationState = "暂时无法定位，显示手动城市"
            }
        }
    }
    var config by remember { mutableStateOf(Config(KeyVault.read(prefs))) }
    var refresh by remember { mutableIntStateOf(0) }
    var page by rememberSaveable { mutableStateOf("") }
    var forecast by remember { mutableStateOf<Forecast?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(true) }
    var moreOpen by remember { mutableStateOf(false) }
    val generation = remember { java.util.concurrent.atomic.AtomicLong() }
    val requestRefresh: () -> Unit = {
        if (!busy) {
            busy = true
            refresh++
        }
    }
    var alerts by remember { mutableStateOf<List<WeatherAlert>>(emptyList()) }
    var lastTarget by remember { mutableStateOf<Pair<City,Config>?>(null) }
    LaunchedEffect(city,config,refresh) {
        val ticket = generation.incrementAndGet()
        busy=true
        error=null
        val target = city to config
        if(lastTarget != target) { forecast=null; alerts=emptyList() }
        try {
            val fresh=WeatherApi.load(city,config)
            coroutineContext.ensureActive()
            forecast=fresh
            lastTarget=target
            val newAlerts=fresh.locationKey?.let { WeatherApi.alerts(it,config) }.orEmpty()
            coroutineContext.ensureActive()
            alerts=newAlerts
        }
        catch (e:CancellationException) { throw e }
        catch (e:Exception) { if (generation.get()==ticket) error=presentError(e) }
        finally { if (generation.get()==ticket) busy=false }
    }
    val scheme = MaterialTheme.colorScheme
    val tint = when (forecast?.current?.icon) {
        "night" -> scheme.tertiaryContainer
        "rain", "storm", "fog" -> scheme.secondaryContainer
        else -> scheme.primaryContainer
    }
    val sky = Brush.verticalGradient(listOf(
        lerp(scheme.background, tint, .34f),
        lerp(scheme.background, tint, .12f),
        lerp(scheme.background, tint, .25f)
    ))
    Box(Modifier.fillMaxSize().background(sky)) {
    Scaffold(containerColor = Color.Transparent, contentWindowInsets = WindowInsets.safeDrawing, topBar={
        Column(Modifier.fillMaxWidth()
            .windowInsetsPadding(WindowInsets.safeDrawing.only(WindowInsetsSides.Top + WindowInsetsSides.Horizontal))
            .padding(start=20.dp,end=16.dp,top=8.dp,bottom=4.dp)) {
            Row(verticalAlignment=Alignment.CenterVertically) {
                IconButton(onClick={page="city"}, modifier=Modifier.semantics { contentDescription="搜索城市" }) {
                    val ink=MaterialTheme.colorScheme.onSurface
                    Canvas(Modifier.size(23.dp)) {
                        drawCircle(ink,size.width*.26f,Offset(size.width*.41f,size.height*.41f),style=Stroke(width=2.dp.toPx()))
                        drawLine(ink,Offset(size.width*.60f,size.height*.60f),Offset(size.width*.86f,size.height*.86f),strokeWidth=2.dp.toPx(),cap=StrokeCap.Round)
                    }
                }
                Column(Modifier.weight(1f).padding(start=4.dp)) {
                    Text("晴屿天气",style=MaterialTheme.typography.titleLarge,fontWeight=FontWeight.Bold)
                    Text("中国城市天气",style=MaterialTheme.typography.labelMedium,color=MaterialTheme.colorScheme.onSurfaceVariant)
                }
                Box {
                    IconButton(onClick={moreOpen=true},modifier=Modifier.semantics { contentDescription="更多" }) {
                        val ink=MaterialTheme.colorScheme.onSurface
                        Canvas(Modifier.size(24.dp)) {
                            listOf(.24f,.5f,.76f).forEach { f -> drawCircle(ink,2.dp.toPx(),Offset(size.width*.5f,size.height*f)) }
                        }
                    }
                    DropdownMenu(expanded=moreOpen,onDismissRequest={moreOpen=false}) {
                        DropdownMenuItem(text={Text("刷新天气")},enabled=!busy,onClick={moreOpen=false; requestRefresh()})
                        DropdownMenuItem(text={Text("数据源")},onClick={moreOpen=false; page="settings"})
                    }
                }
            }
        }
    }) { inset ->
        val direction = LocalLayoutDirection.current
        val nav = WindowInsets.navigationBarsIgnoringVisibility.asPaddingValues()
        val gestures = WindowInsets.mandatorySystemGestures.asPaddingValues()
        val taps = WindowInsets.tappableElement.asPaddingValues()
        val sideNavigation = nav.calculateStartPadding(direction) > 0.dp ||
            nav.calculateEndPadding(direction) > 0.dp
        // Some gesture-navigation OEM builds report a smaller visible bar.
        // Reserve a floor at the bottom, but do not add it for a side bar.
        val gestureFloor = if (Build.VERSION.SDK_INT >= 29 && !sideNavigation) 28.dp else 0.dp
        val bottomClearance = maxOf(inset.calculateBottomPadding(), nav.calculateBottomPadding(),
            gestures.calculateBottomPadding(), taps.calculateBottomPadding(), gestureFloor)
        val immersive = Build.VERSION.SDK_INT >= 29 && !sideNavigation && taps.calculateBottomPadding() < 32.dp
        val listState = rememberLazyListState()
        val fadeMask = if (immersive && bottomClearance > 0.dp) {
            Modifier.graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen }
                .drawWithCache {
                    // Fade the list itself, not a solid slab over the app.
                    // The sky stays continuous behind the transparent gesture bar.
                    val bottomPx = bottomClearance.toPx()
                    val endY = (size.height - bottomPx * .58f).coerceAtLeast(1f)
                    val startY = (size.height - bottomPx - 22.dp.toPx()).coerceIn(0f, endY - 1f)
                    val fade = Brush.verticalGradient(listOf(Color.White, Color.Transparent),
                        startY = startY, endY = endY)
                    onDrawWithContent {
                        drawContent()
                        drawRect(fade, blendMode = BlendMode.DstIn)
                    }
                }
        } else Modifier
        Box(Modifier.fillMaxSize().padding(
            start = maxOf(inset.calculateStartPadding(direction), nav.calculateStartPadding(direction)),
            top = inset.calculateTopPadding(),
            end = maxOf(inset.calculateEndPadding(direction), nav.calculateEndPadding(direction)),
            bottom = if (immersive) 0.dp else bottomClearance
        ).clipToBounds().consumeWindowInsets(inset)) {
        PullToRefreshBox(isRefreshing=busy,onRefresh=requestRefresh,modifier=Modifier.fillMaxSize()) {
        LazyColumn(state=listState,
            contentPadding=PaddingValues(start=18.dp,top=12.dp,end=18.dp,
                bottom=if (immersive) bottomClearance + 26.dp else 14.dp),
            modifier=Modifier.fillMaxSize().then(fadeMask).semantics { testTagsAsResourceId = true }.testTag("qingyu-weather-viewport"),
            verticalArrangement=Arrangement.spacedBy(14.dp)) {
            item {
                if(useLocation && locatedCity == null) {
                    TextButton(onClick={
                        if(hasCoarseLocation(context)) locationRefresh++ else launcher.launch(locationPermission)
                    }) { Text(locationState + " · 定位") }
                }
                val title = if(useLocation && locatedCity != null) "当前位置 · " + locationText(city) else locationText(city)
                Text(title, style=MaterialTheme.typography.labelLarge,
                    color=MaterialTheme.colorScheme.primary, modifier=Modifier.padding(start=4.dp))
            }
            error?.let { message -> item {
                Card(colors=CardDefaults.cardColors(containerColor=MaterialTheme.colorScheme.errorContainer)) {
                    Column(Modifier.padding(16.dp)) {
                        Text(if (forecast==null) "暂时没取到天气" else "刷新失败 · 仍显示上次数据",
                            style=MaterialTheme.typography.titleMedium,fontWeight=FontWeight.SemiBold)
                        Text(message,style=MaterialTheme.typography.bodyMedium)
                        TextButton(onClick=requestRefresh,enabled=!busy){Text("重试")}
                    }
                }
            } }
            val current=forecast
            if (current!=null) {
                item { Hero(current.current) }
                if(alerts.isNotEmpty()) item {
                    Card(colors=CardDefaults.cardColors(containerColor=MaterialTheme.colorScheme.errorContainer)) {
                        Column(Modifier.padding(16.dp),verticalArrangement=Arrangement.spacedBy(6.dp)) {
                            Text("当前气象预警",fontWeight=FontWeight.Bold)
                            alerts.forEach { a ->
                                Text(a.title,style=MaterialTheme.typography.titleSmall)
                                if(a.detail.isNotBlank()) Text(a.detail,style=MaterialTheme.typography.bodySmall)
                            }
                        }
                    }
                }
                item { Metrics(current.current) }
                item { Week(current.days) }
            } else if (busy) item {
                Card(Modifier.fillMaxWidth()) {
                    Text("正在获取 ${city.name} 的天气…",modifier=Modifier.padding(22.dp),style=MaterialTheme.typography.bodyLarge)
                }
            }
            item {
                Row(Modifier.fillMaxWidth().padding(start=4.dp),verticalAlignment=Alignment.CenterVertically) {
                    val label=current?.source ?: if(config.active) "华风爱科 · 中国天气通" else "Open-Meteo"
                    val url=if(config.active) "https://platform.weathercn.com/" else "https://open-meteo.com/"
                    Text("数据：$label",modifier=Modifier.weight(1f).clickable {
                        runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url))) }
                    }.padding(vertical=10.dp),style=MaterialTheme.typography.labelMedium,color=MaterialTheme.colorScheme.primary)
                }
            }
        }
        }
        }
    }
    }
    if(page=="city") CityDialog(config,onDismiss={page=""},onLocation={
        useLocation=true
        page=""
        if(hasCoarseLocation(context)) locationRefresh++ else launcher.launch(locationPermission)
    }) { selected ->
        if(city!=selected) forecast=null
        useLocation=false
        savedCity=selected
        if(!config.active) prefs.edit().putString("city_name",selected.name).putString("city_region",selected.region)
            .putString("city_lat",selected.lat.toString()).putString("city_lon",selected.lon.toString())
            .putString("city_id",selected.id).apply()
        page=""
    }
    if(page=="settings") ProviderDialog(config,onDismiss={page=""}) { next ->
        if(config!=next) forecast=null
        config=next
        if(!KeyVault.write(prefs,next.key)) {
            android.widget.Toast.makeText(context,"密钥未保存，关闭应用后需要重新填写",android.widget.Toast.LENGTH_LONG).show()
        }
        page=""
        refresh++
    }
}

private fun presentError(e:Exception):String = when(e) {
    is java.net.UnknownHostException -> "无法连接天气服务，请检查网络。"
    is java.net.SocketTimeoutException -> "天气服务响应超时，请稍后重试。"
    else -> e.message?.takeIf { it.any { c -> c in '\u4e00'..'\u9fff' } }?.take(140)
        ?: "天气服务暂不可用，请检查网络或数据源设置。"
}
private fun locationText(city:City)= listOf(city.name,city.region).filter { it.isNotBlank() }.distinct().joinToString(" · ")

@Composable
private fun Hero(current:Current) {
    val hero = Brush.linearGradient(when(current.icon) {
        "night" -> listOf(Color(0xFF152744),Color(0xFF3A477F))
        "rain","storm","fog" -> listOf(Color(0xFF243351),Color(0xFF435C80))
        "snow" -> listOf(Color(0xFF23456A),Color(0xFF4A6488))
        else -> listOf(Color(0xFF0E2D61),Color(0xFF2F69B5))
    })
    Column(Modifier.fillMaxWidth().background(hero,RoundedCornerShape(32.dp)).padding(22.dp)) {
        Surface(shape=RoundedCornerShape(20.dp),color=Color.White.copy(alpha=.15f)) {
            Text("当前天气",Modifier.padding(horizontal=12.dp,vertical=6.dp),
                style=MaterialTheme.typography.labelLarge,color=Color.White)
        }
        Row(Modifier.fillMaxWidth().padding(top=10.dp),verticalAlignment=Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text("${current.temp}°",color=Color.White,fontSize=66.sp,letterSpacing=(-4).sp,
                    fontWeight=FontWeight.Light,lineHeight=72.sp,maxLines=1)
                Text(current.text,color=Color(0xFFF5F8FF),style=MaterialTheme.typography.titleLarge,fontWeight=FontWeight.Medium)
            }
            WeatherGlyph(current.icon,Modifier.size(94.dp))
        }
        if(current.updated.isNotBlank()) {
            Spacer(Modifier.height(16.dp))
            Text("数据时间 ${current.updated}",style=MaterialTheme.typography.labelMedium,color=Color(0xFFDEEBFF))
        }
    }
}

@Composable
private fun Metrics(current:Current) {
    Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(8.dp)) {
        Metric("体感",current.feels?.let{"$it°"} ?: "—",Modifier.weight(1f))
        Metric("湿度",current.humidity?.let{"$it%"} ?: "—",Modifier.weight(1f))
        Metric("风速",current.wind?.let{"$it km/h"} ?: "—",Modifier.weight(1f))
    }
}
@Composable
private fun Metric(title:String,value:String,modifier:Modifier=Modifier) {
    Surface(modifier,shape=RoundedCornerShape(22.dp),color=MaterialTheme.colorScheme.primaryContainer) {
        Column(Modifier.padding(horizontal=12.dp,vertical=14.dp)) {
            Text(title,style=MaterialTheme.typography.labelMedium,color=MaterialTheme.colorScheme.onPrimaryContainer)
            Spacer(Modifier.height(4.dp))
            Text(value,style=MaterialTheme.typography.bodyLarge,fontWeight=FontWeight.SemiBold,color=MaterialTheme.colorScheme.onPrimaryContainer)
        }
    }
}

@Composable
private fun Week(days:List<Day>) {
    if(days.isEmpty()) return
    ElevatedCard(Modifier.fillMaxWidth(),shape=RoundedCornerShape(26.dp),
        colors=CardDefaults.elevatedCardColors(containerColor=MaterialTheme.colorScheme.surface)) {
        Column(Modifier.padding(horizontal=15.dp,vertical=14.dp)) {
            Text("未来 ${days.size} 天",style=MaterialTheme.typography.titleMedium,fontWeight=FontWeight.Bold,
                modifier=Modifier.padding(start=4.dp,bottom=8.dp))
            days.forEachIndexed { i,day ->
                if(i>0) HorizontalDivider(color=MaterialTheme.colorScheme.outlineVariant.copy(alpha=.55f))
                Row(Modifier.fillMaxWidth().heightIn(min=47.dp).padding(horizontal=3.dp,vertical=5.dp),verticalAlignment=Alignment.CenterVertically) {
                    Text(if(i==0) "今天" else shortDate(day.date),modifier=Modifier.width(51.dp),
                        style=MaterialTheme.typography.labelLarge,fontWeight=FontWeight.Medium)
                    Surface(shape=RoundedCornerShape(10.dp),color=Color(0xFF2F5188)) {
                        WeatherGlyph(day.icon,Modifier.padding(2.dp).size(25.dp))
                    }
                    Spacer(Modifier.width(8.dp))
                    Column(Modifier.weight(1f)) {
                        Text(day.text,style=MaterialTheme.typography.bodySmall)
                        if((day.rain?:0)>0) Text("降水 ${day.rain}%",style=MaterialTheme.typography.labelSmall,color=MaterialTheme.colorScheme.primary)
                    }
                    Text("${day.low}°",Modifier.width(39.dp),textAlign=TextAlign.End,style=MaterialTheme.typography.bodyMedium,color=MaterialTheme.colorScheme.onSurfaceVariant)
                    Text("${day.high}°",Modifier.width(42.dp),textAlign=TextAlign.End,fontWeight=FontWeight.SemiBold,style=MaterialTheme.typography.bodyMedium)
                }
            }
        }
    }
}

private fun shortDate(date:String):String = runCatching {
    LocalDate.parse(date).format(DateTimeFormatter.ofPattern("M/d",Locale.SIMPLIFIED_CHINESE))
}.getOrDefault(date.takeLast(5))

@Composable
private fun WeatherGlyph(icon:String,modifier:Modifier=Modifier) {
    Canvas(modifier) {
        val w=size.width
        val h=size.height
        val pale=Color(0xFFEAF4FF)
        val gold=Color(0xFFFFD178)
        fun cloud(col:Color=pale) {
            drawRoundRect(col,Offset(w*.22f,h*.57f),Size(w*.68f,h*.20f),androidx.compose.ui.geometry.CornerRadius(w*.09f))
            drawCircle(col,w*.14f,Offset(w*.38f,h*.55f))
            drawCircle(col,w*.20f,Offset(w*.59f,h*.53f))
            drawCircle(col,w*.11f,Offset(w*.78f,h*.61f))
        }
        fun sun(center:Offset,r:Float) {
            drawCircle(gold,r,center)
            (0..7).forEach { i ->
                val a=i*Math.PI/4
                val x=cos(a).toFloat()
                val y=sin(a).toFloat()
                drawLine(gold,center+Offset(x*r*1.28f,y*r*1.28f),center+Offset(x*r*1.57f,y*r*1.57f),w*.026f,StrokeCap.Round)
            }
        }
        when(icon) {
            "sun","clear" -> sun(Offset(w*.5f,h*.49f),w*.23f)
            "night" -> {
                drawArc(gold,40f,277f,true,Offset(w*.24f,h*.19f),Size(w*.51f,h*.51f))
                drawCircle(gold,w*.037f,Offset(w*.78f,h*.25f))
                drawCircle(pale,w*.026f,Offset(w*.84f,h*.43f))
            }
            "rain","storm","snow" -> {
                cloud()
                (0..2).forEach {
                    val x=w*(.40f+it*.16f)
                    if(icon=="snow") drawCircle(pale,w*.035f,Offset(x,h*.87f))
                    else drawLine(if(icon=="storm")gold else Color(0xFF8AC4FF),Offset(x,h*.82f),Offset(x-w*.035f,h*.92f),w*.033f,StrokeCap.Round)
                }
            }
            "fog" -> { cloud(Color(0xFFD4E2F6)); drawLine(pale,Offset(w*.20f,h*.87f),Offset(w*.76f,h*.87f),w*.028f,StrokeCap.Round) }
            else -> { sun(Offset(w*.38f,h*.35f),w*.15f); cloud() }
        }
    }
}

@Composable
private fun CityDialog(config:Config,onDismiss:()->Unit,onLocation:()->Unit,onSelect:(City)->Unit) {
    var query by rememberSaveable { mutableStateOf("") }
    var remote by remember { mutableStateOf<List<City>?>(null) }
    var failure by remember { mutableStateOf<String?>(null) }
    val term=query.trim()
    val instant=if(term.isEmpty()) WeatherApi.cities.take(10) else
        WeatherApi.cities.filter { it.name.contains(term.removeSuffix("市"),true) && term.removeSuffix("市").isNotBlank() }
    LaunchedEffect(term,config) {
        remote=null
        failure=null
        if(term.length>=2) {
            delay(320)
            try { remote=WeatherApi.search(term,config) }
            catch(e:CancellationException) { throw e }
            catch(e:Exception) { failure=presentError(e) }
        }
    }
    AlertDialog(onDismissRequest=onDismiss,title={Text("切换城市")},text={
        Column {
            TextButton(onClick=onLocation){ Text("当前位置") }
            OutlinedTextField(value=query,onValueChange={query=it.take(80)},singleLine=true,
                label={Text("城市或拼音")},placeholder={Text("如 西宁 / Xining")},modifier=Modifier.fillMaxWidth())
            Spacer(Modifier.height(10.dp))
            val choices=remote ?: instant
            if(choices.isEmpty()) Text(
                failure ?: if(term.length>=2 && remote==null) "正在搜索…" else if(term.length<2) "请输入至少两个字符" else "没有找到城市，试试全名或拼音。",
                style=MaterialTheme.typography.bodyMedium,
                modifier=Modifier.padding(vertical=10.dp))
            else LazyColumn(Modifier.fillMaxWidth().heightIn(max=292.dp)) {
                items(choices) { result ->
                    ListItem(headlineContent={Text(result.name)},supportingContent={if(result.region!=result.name)Text(result.region)},
                        colors=ListItemDefaults.colors(containerColor=Color.Transparent),
                        modifier=Modifier.clickable { onSelect(result) })
                }
            }
        }
    },confirmButton={ TextButton(onClick=onDismiss){Text("关闭")} })
}

@Composable
private fun ProviderDialog(config:Config,onDismiss:()->Unit,onConfirm:(Config)->Unit) {
    var factory by remember { mutableStateOf(!config.active) }
    var key by remember { mutableStateOf(config.key) }
    var touched by remember { mutableStateOf(false) }
    val next=if(factory) Config() else Config(key.trim())
    val context=LocalContext.current
    AlertDialog(onDismissRequest=onDismiss,title={Text("天气数据源")},text={
        Column(Modifier.fillMaxWidth()) {
            Row(Modifier.fillMaxWidth().clickable { factory=true; touched=false }, verticalAlignment=Alignment.CenterVertically) {
                RadioButton(selected=factory,onClick={factory=true;touched=false})
                Text("Open-Meteo · 免密钥")
            }
            Row(Modifier.fillMaxWidth().clickable { factory=false; touched=false }, verticalAlignment=Alignment.CenterVertically) {
                RadioButton(selected=!factory,onClick={factory=false;touched=false})
                Text("华风爱科 · 中国天气通")
            }
            if(factory) Text("可直接查询中国城市天气。免费接口用于个人非商业用途。",style=MaterialTheme.typography.bodyMedium)
            else {
                Spacer(Modifier.height(4.dp))
                Text("在中国天气通开发者平台获取标准能力 OpenAPI Key。密钥在本机加密保存，不内置到安装包。",style=MaterialTheme.typography.bodySmall)
                OutlinedTextField(key,{key=it.take(256);touched=false},label={Text("API Key")},
                    visualTransformation=PasswordVisualTransformation(),keyboardOptions=KeyboardOptions(keyboardType=KeyboardType.Password),
                    singleLine=true,modifier=Modifier.fillMaxWidth())
                if(touched && (!next.active || !next.isValid)) Text("请填写有效的华风爱科 OpenAPI Key。",color=MaterialTheme.colorScheme.error,style=MaterialTheme.typography.labelMedium)
                TextButton(onClick={
                    runCatching { context.startActivity(Intent(Intent.ACTION_VIEW,Uri.parse("https://platform.weathercn.com/doc/api/"))) }
                }){ Text("查看华风爱科接口文档") }
            }
        }
    },confirmButton={TextButton(onClick={if(factory||(next.active&&next.isValid))onConfirm(next) else touched=true}){Text("保存")}},
        dismissButton={TextButton(onClick=onDismiss){Text("取消")}})
}
