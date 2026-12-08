package com.dreamjiaozi.weather

import org.json.JSONArray
import org.json.JSONObject
import java.io.IOException
import java.util.Locale

internal object WeatherCn {
    private const val host="openapi.weathercn.com"
    private fun fetch(path:String,config:Config,vararg options:Pair<String,String>):Any =
        request(host,path,listOf("apikey" to config.key.trim(),"language" to "zh-cn")+options)
    private fun city(item:JSONObject):City? {
        val point=item.optJSONObject("GeoPosition") ?: return null
        val lat=point.optDouble("Latitude"); val lon=point.optDouble("Longitude")
        val id=item.optString("Key"); val name=item.optString("LocalizedName").ifBlank { item.optString("EnglishName") }
        if(!lat.isFinite() || !lon.isFinite() || name.isBlank() || !id.matches(Regex("[A-Za-z0-9_-]{1,64}"))) return null
        val country=item.optJSONObject("Country")?.optString("ID")
        if(country !in listOf(null,"","CN")) return null
        return City(name,item.optJSONObject("AdministrativeArea")?.optString("LocalizedName").orEmpty(),lat,lon,id)
    }
    fun search(term:String, config:Config):List<City> {
        val result=fetch("/locations/v1/cities/translate",config,"q" to term,"details" to "false")
        return (result as? JSONArray).objects().mapNotNull(::city)
    }
    fun load(city:City,config:Config):Forecast {
        val location=city.id?.takeIf { it.matches(Regex("[A-Za-z0-9_-]{1,64}")) } ?: run {
            val coords=String.format(Locale.US,"%.3f,%.3f",city.lat,city.lon)
            val found=fetch("/locations/v1/cities/geoposition/search.json",config,"q" to coords)
            (found as? JSONObject)?.let(::city)?.id ?: throw IOException("中国天气通无法识别该城市，请重新搜索。")
        }
        val nowDoc=fetch("/currentconditions/v1/$location.json",config,"details" to "true")
        val n=(nowDoc as? JSONArray)?.optJSONObject(0) ?: throw IOException("中国天气通没有返回实况。")
        val forecast=fetch("/forecasts/v1/daily/5day/$location.json",config,"details" to "true","metric" to "true")
        return parse(n,forecast as? JSONObject ?: throw IOException("中国天气通没有返回逐日预报。")).copy(locationKey=location)
    }
    fun alerts(id:String,config:Config):List<WeatherAlert> {
        require(id.matches(Regex("[A-Za-z0-9_-]{1,64}")))
        val now=System.currentTimeMillis()/1000
        return (fetch("/alerts/v1/$id.json",config,"details" to "true") as? JSONArray).objects()
            .distinctBy { it.optString("AlertID") }.mapNotNull { item ->
                val title=item.optJSONObject("Description")?.optString("Localized").orEmpty()
                if(title.isBlank()) return@mapNotNull null
                val areas=item.optJSONArray("Area").objects()
                val active=areas.firstOrNull { area ->
                    val begin=area.optLong("EpochStartTime",0)
                    val end=area.optLong("EpochEndTime",0)
                    val action=area.optJSONObject("LastAction")
                    val english=action?.optString("English").orEmpty()
                    val chinese=action?.optString("Localized").orEmpty()
                    begin<=now && (end<=0 || end>now) && !english.contains("cancel",true) &&
                        !english.contains("expired",true) && !chinese.contains("解除") && !chinese.contains("取消")
                }
                if(areas.isNotEmpty() && active==null) return@mapNotNull null
                val summary = active?.optString("Summary").orEmpty()
                val detail = alertDetail(summary, active?.optLong("EpochEndTime",0) ?: 0, item.optString("Source"))
                WeatherAlert(title,detail)
            }.take(8)
    }
    internal fun parse(n:JSONObject,d:JSONObject):Forecast {
        val src = n.localSource()
        val temp=src?.number("Temperature") ?: n.metric("Temperature") ?: throw IOException("天气服务返回了不完整的温度数据。")
        val isDay=n.optBoolean("IsDayTime",true)
        val local=localCondition(src,isDay)
        val text=local?.first ?: n.optString("WeatherText","未知")
        val icon=n.optInt("WeatherIcon",-1)
        val current=Current(temp,n.metric("RealFeelTemperature"),n.number("RelativeHumidity"),
            n.optJSONObject("Wind")?.metric("Speed"),text,local?.second ?: glyph(icon,isDay),
            n.optString("LocalObservationDateTime").displayTime())
        val days=d.optJSONArray("DailyForecasts").objects().mapNotNull { item ->
            val t=item.optJSONObject("Temperature") ?: return@mapNotNull null
            val daytime=item.optJSONObject("Day") ?: JSONObject()
            val night=item.optJSONObject("Night")
            val low=t.optJSONObject("Minimum")?.number("Value") ?: return@mapNotNull null
            val high=t.optJSONObject("Maximum")?.number("Value") ?: return@mapNotNull null
            val localDay=localCondition(daytime.localSource(),true)
            val dayText=localDay?.first ?: daytime.optString("IconPhrase").ifBlank { "未知" }
            val chance=listOfNotNull(daytime.number("PrecipitationProbability"),night?.number("PrecipitationProbability")).maxOrNull()
            Day(item.optString("Date").take(10),low,high,dayText,localDay?.second ?: glyph(daytime.optInt("Icon",-1)),chance)
        }
        if(days.isEmpty()) throw IOException("中国天气通没有返回有效的逐日预报。")
        val credits=(listOfNotNull(src?.optString("PubName"))+d.optJSONArray("DailyForecasts").objects().flatMap { item ->
            listOfNotNull(item.optJSONObject("Day")?.optJSONObject("LocalSource")?.optString("PubName")) +
                (item.optJSONArray("Sources")?.let { names -> (0 until names.length()).map { names.optString(it) } } ?: emptyList())
        }).map { it.trim() }.filter { it.isNotEmpty() && it !in listOf("华风爱科","中国天气通") }.distinct().take(3)
        return Forecast(current,days,(listOf("华风爱科 · 中国天气通")+credits).joinToString(" · "))
    }
    private fun JSONObject.localSource()=optJSONObject("LocalSource")?.takeIf {
        it.optInt("Id",it.optInt("id",it.optInt("ID",-1)))==7
    }
    private fun localCondition(src:JSONObject?,day:Boolean):Pair<String,String>? {
        val code=src?.optString("WeatherCode")?.toIntOrNull() ?: return null
        val names=listOf("晴","多云","阴","阵雨","雷阵雨","雷阵雨伴有冰雹","雨夹雪","小雨","中雨","大雨","暴雨",
            "大暴雨","特大暴雨","阵雪","小雪","中雪","大雪","暴雪","雾","冻雨","沙尘暴","小到中雨","中到大雨",
            "大到暴雨","暴雨到大暴雨","大暴雨到特大暴雨","小到中雪","中到大雪","大到暴雪","浮尘","扬沙","强沙尘暴","浓雾","龙卷风")
        val name=names.getOrNull(code) ?: when(code) {
            49 -> "强浓雾"; 53 -> "霾"; 54 -> "中度霾"; 55 -> "重度霾"; 56 -> "严重霾"
            57 -> "大雾"; 58 -> "特强浓雾"; 301 -> "雨"; 302 -> "雪"; else -> return null
        }
        return name to when(code) {
            0 -> if(day) "sun" else "night"
            4,5,33 -> "storm"
            3,in 7..12,19,in 21..25,301 -> "rain"
            6,in 13..17,in 26..28,302 -> "snow"
            18,20,in 29..32,49,in 53..58 -> "fog"
            else -> "cloud"
        }
    }
    private fun JSONObject.metric(name:String)=optJSONObject(name)?.optJSONObject("Metric")?.number("Value")
    private fun glyph(code:Int,day:Boolean=true):String = when(code) {
        1,2,30 -> if(day)"sun" else "night"
        33,34 -> "night"
        11 -> "fog"
        15,16,17,41,42 -> "storm"
        12,13,14,18,24,25,26,29,39,40 -> "rain"
        19,20,21,22,23,43,44 -> "snow"
        else -> "cloud"
    }
}
