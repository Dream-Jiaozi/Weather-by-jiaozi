package com.dreamjiaozi.weather

import android.net.Uri
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import org.json.JSONTokener
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.util.Locale
import java.util.zip.GZIPInputStream
import kotlin.math.roundToInt

data class City(val name:String,val region:String,val lat:Double,val lon:Double,val id:String?=null)
data class Config(val key:String="") {
    val active get() = key.isNotBlank()
    val isValid get() = !active || key.trim().let { it.length in 4..256 && it.none(Char::isWhitespace) }
}
data class Current(val temp:Int,val feels:Int?,val humidity:Int?,val wind:Int?,val text:String,val icon:String,val updated:String)
data class Day(val date:String,val low:Int,val high:Int,val text:String,val icon:String,val rain:Int?)
data class Forecast(val current:Current,val days:List<Day>,val source:String,val locationKey:String?=null)

data class WeatherAlert(val title:String,val detail:String)

object WeatherApi {
    suspend fun alerts(id:String,config:Config):List<WeatherAlert> = withContext(Dispatchers.IO) {
        if(!config.active || !config.isValid) emptyList()
        else try { WeatherCn.alerts(id,config) }
        catch(e:Exception) {
            if(e is kotlinx.coroutines.CancellationException) throw e
            emptyList()
        }
    }

    private val local = listOf(
        "西宁|青海|36.62|101.78|xining","咸阳|陕西|34.33|108.71|xianyang",
        "西安|陕西|34.26|108.94|xian","兰州|甘肃|36.06|103.83|lanzhou","北京|北京|39.90|116.41|beijing",
        "上海|上海|31.23|121.47|shanghai","广州|广东|23.13|113.26|guangzhou","深圳|广东|22.54|114.06|shenzhen",
        "成都|四川|30.66|104.07|chengdu","重庆|重庆|29.56|106.55|chongqing","杭州|浙江|30.27|120.15|hangzhou",
        "南京|江苏|32.06|118.80|nanjing","武汉|湖北|30.59|114.30|wuhan","长沙|湖南|28.23|112.94|changsha",
        "郑州|河南|34.75|113.62|zhengzhou","济南|山东|36.65|117.12|jinan","青岛|山东|36.07|120.38|qingdao",
        "天津|天津|39.08|117.20|tianjin","沈阳|辽宁|41.81|123.43|shenyang","哈尔滨|黑龙江|45.80|126.53|harbin",
        "长春|吉林|43.82|125.32|changchun","石家庄|河北|38.04|114.51|shijiazhuang","太原|山西|37.87|112.55|taiyuan",
        "呼和浩特|内蒙古|40.84|111.75|hohhot","银川|宁夏|38.49|106.23|yinchuan","乌鲁木齐|新疆|43.83|87.62|urumqi",
        "拉萨|西藏|29.65|91.14|lhasa","昆明|云南|25.04|102.71|kunming","贵阳|贵州|26.65|106.63|guiyang",
        "南宁|广西|22.82|108.37|nanning","海口|海南|20.04|110.33|haikou","福州|福建|26.08|119.30|fuzhou",
        "厦门|福建|24.48|118.09|xiamen","南昌|江西|28.68|115.86|nanchang","合肥|安徽|31.82|117.23|hefei",
        "苏州|江苏|31.30|120.59|suzhou","宁波|浙江|29.87|121.55|ningbo","大连|辽宁|38.91|121.61|dalian",
        "格尔木|青海|36.40|94.90|golmud","海东|青海|36.50|102.10|haidong"
    ).map { val p=it.split('|'); City(p[0],p[1],p[2].toDouble(),p[3].toDouble()) to p[4] }
    val cities=local.map { it.first }

    suspend fun search(query:String,config:Config):List<City> = withContext(Dispatchers.IO) {
        requireValid(config)
        val term=query.trim().take(80)
        if(term.isBlank()) return@withContext cities.take(10)
        val bare=term.removeSuffix("市")
        val normalized=term.lowercase(Locale.ROOT).filter { it.isLetterOrDigit() }
        val nearby=local.filter { (c,alias) ->
            (bare.isNotEmpty() && c.name.contains(bare)) || (normalized.isNotEmpty() && alias.contains(normalized))
        }.map { it.first }
        if(term.length<2) return@withContext nearby
        val other=try {
            if(config.active) WeatherCn.search(term,config)
            else {
                val doc=request("geocoding-api.open-meteo.com","/v1/search",listOf("name" to term,"count" to "15","language" to "zh","countryCode" to "CN")) as JSONObject
                doc.optJSONArray("results").objects().mapNotNull {
                    val lat=it.optDouble("latitude"); val lon=it.optDouble("longitude"); val name=it.optString("name")
                    if(it.optString("country_code")!="CN" || !lat.isFinite() || !lon.isFinite() || name.isBlank()) null
                    else City(name,it.optString("admin1"),lat,lon)
                }
            }
        } catch (e:IOException) { if(nearby.isEmpty()) throw e else emptyList() }
        (other+nearby).distinctBy { Triple(it.name.removeSuffix("市"),(it.lat*10).roundToInt(),(it.lon*10).roundToInt()) }.take(16)
    }
    suspend fun load(city:City,config:Config):Forecast=withContext(Dispatchers.IO) {
        requireValid(config)
        if(config.active) return@withContext WeatherCn.load(city,config)
        val doc=request("api.open-meteo.com","/v1/forecast",listOf(
            "latitude" to city.lat.toString(),"longitude" to city.lon.toString(),"timezone" to "Asia/Shanghai",
            "forecast_days" to "7","current" to "temperature_2m,apparent_temperature,relative_humidity_2m,wind_speed_10m,weather_code,is_day",
            "daily" to "weather_code,temperature_2m_min,temperature_2m_max,precipitation_probability_max"
        )) as JSONObject
        val n=doc.getJSONObject("current"); val d=doc.getJSONObject("daily")
        val (label,icon)=wmo(n.optInt("weather_code",-1),n.optInt("is_day",1)==0)
        val current=Current(n.needInt("temperature_2m"),n.number("apparent_temperature"),n.number("relative_humidity_2m"),
            n.number("wind_speed_10m"),label,icon,n.optString("time").displayTime())
        val dates=d.getJSONArray("time"); val low=d.getJSONArray("temperature_2m_min")
        val high=d.getJSONArray("temperature_2m_max"); val codes=d.getJSONArray("weather_code")
        val days=(0 until dates.length()).mapNotNull { i ->
            val min=low.number(i) ?: return@mapNotNull null
            val max=high.number(i) ?: return@mapNotNull null
            val (desc,symbol)=wmo(codes.optInt(i,-1))
            Day(dates.getString(i),min,max,desc,symbol,d.optJSONArray("precipitation_probability_max")?.number(i))
        }
        Forecast(current,days,"Open-Meteo")
    }
    private fun requireValid(config:Config) {
        if(!config.isValid) throw IOException("请检查华风爱科 OpenAPI Key。")
    }
    private fun wmo(c:Int,night:Boolean=false):Pair<String,String> = when(c) {
        0 -> "晴" to if(night) "night" else "sun"
        1 -> "大部晴朗" to if(night) "night" else "sun"
        2 -> "多云" to "cloud"
        3 -> "阴" to "cloud"
        45,48 -> "雾" to "fog"
        51,53,55 -> "毛毛雨" to "rain"
        56,57,66,67 -> "冻雨" to "rain"
        61,80 -> "小雨" to "rain"
        63,81 -> "中雨" to "rain"
        65,82 -> "大雨" to "rain"
        71,73,75,77,85,86 -> "降雪" to "snow"
        95,96,99 -> "雷暴" to "storm"
        else -> "未知" to "cloud"
    }
}

internal fun request(host:String,path:String,args:List<Pair<String,String>>):Any {
    val url=Uri.Builder().scheme("https").authority(host).path(path)
        .apply { args.forEach { (key,value) -> appendQueryParameter(key,value) } }.build().toString()
    val c=URL(url).openConnection() as HttpURLConnection
    try {
        c.connectTimeout=8000; c.readTimeout=10000; c.instanceFollowRedirects=false
        c.setRequestProperty("Accept","application/json")
        c.setRequestProperty("Accept-Encoding","gzip")
        val status=c.responseCode
        if(status !in 200..299) throw IOException(when(status) {
            401,403 -> "天气服务未授权，请检查密钥、服务权限和设备时间。"
            429 -> "请求过多或额度已用完，请稍后重试。"
            else -> "天气服务暂不可用（HTTP $status）。"
        })
        val input=if(c.contentEncoding.equals("gzip",true)) GZIPInputStream(c.inputStream) else c.inputStream
        return input.bufferedReader(Charsets.UTF_8).use { JSONTokener(it.readText()).nextValue() }
    } finally { c.disconnect() }
}

internal fun JSONArray?.objects():List<JSONObject> =
    if(this==null) emptyList() else (0 until length()).mapNotNull { optJSONObject(it) }
internal fun JSONObject.number(key:String):Int? = optDouble(key).takeIf { it.isFinite() }?.roundToInt()
internal fun JSONObject.needInt(key:String):Int = number(key) ?: throw IOException("天气服务返回了不完整的温度数据。")
internal fun JSONArray.number(i:Int):Int? = optDouble(i).takeIf { it.isFinite() }?.roundToInt()
internal fun String.displayTime():String = if(contains('T')) replace('T',' ').take(16) else take(16)
