using System.Globalization;
using System.Net;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace Qingyu;
public sealed record City(string Name, string Region, double Lat, double Lon, string? Id = null);
public sealed record Current(int Temp, int? Feels, int? Humidity, int? Wind, string Text, string Icon, string Updated);
public sealed record Day(string Date, int Low, int High, string Text, string Icon, int? Rain);
public sealed record Forecast(Current Current, IReadOnlyList<Day> Days, string Source, IReadOnlyList<string> Alerts, string? AlertError = null);

public static class WeatherService
{
    private const string China = "https://openapi.weathercn.com";
    private static readonly HttpClient Http = new(new HttpClientHandler
    { AllowAutoRedirect = false, AutomaticDecompression = DecompressionMethods.All }) { Timeout = TimeSpan.FromSeconds(15) };
    private static readonly (City City, string Pinyin)[] Places = {
        (new("西宁","青海",36.62,101.78),"xining"),(new("咸阳","陕西",34.33,108.71),"xianyang"),
        (new("西安","陕西",34.26,108.94),"xian"),(new("北京","北京",39.9,116.41),"beijing"),
        (new("上海","上海",31.23,121.47),"shanghai"),(new("广州","广东",23.13,113.26),"guangzhou"),
        (new("深圳","广东",22.54,114.06),"shenzhen"),(new("成都","四川",30.66,104.07),"chengdu"),
        (new("重庆","重庆",29.56,106.55),"chongqing"),(new("杭州","浙江",30.27,120.15),"hangzhou"),
        (new("兰州","甘肃",36.06,103.83),"lanzhou"),(new("武汉","湖北",30.59,114.30),"wuhan"),
        (new("南京","江苏",32.06,118.80),"nanjing"),(new("哈尔滨","黑龙江",45.80,126.53),"haerbin"),
        (new("乌鲁木齐","新疆",43.83,87.62),"wulumuqi"),(new("海东","青海",36.50,102.10),"haidong"),
        (new("格尔木","青海",36.40,94.90),"geermu"),(new("拉萨","西藏",29.65,91.14),"lasa")
    };
    public static IReadOnlyList<City> Cities { get; } = Array.AsReadOnly(Places.Select(x => x.City).ToArray());

    private static async Task<JsonElement> Get(string origin, string path, CancellationToken ct, params (string Key, string Value)[] args)
    {
        if (origin != China && origin != "https://api.open-meteo.com" && origin != "https://geocoding-api.open-meteo.com")
            throw new InvalidOperationException();
        var url = origin + path + "?" + string.Join("&", args.Select(x => Uri.EscapeDataString(x.Key) + "=" + Uri.EscapeDataString(x.Value)));
        using var limit = CancellationTokenSource.CreateLinkedTokenSource(ct);
        limit.CancelAfter(TimeSpan.FromSeconds(13));
        using var response = await Http.GetAsync(url, HttpCompletionOption.ResponseHeadersRead, limit.Token).ConfigureAwait(false);
        if (!response.IsSuccessStatusCode) throw new IOException((int)response.StatusCode switch {
            401 or 403 => "天气服务未授权，请检查密钥和接口权限。",
            429 => "请求太多或额度已用完，请稍后重试。",
            int value => $"天气服务暂不可用（HTTP {value}）。"
        });
        if (response.Content.Headers.ContentLength is > 2_000_000) throw new IOException("天气数据超出大小限制。");
        using var stream = await response.Content.ReadAsStreamAsync(limit.Token).ConfigureAwait(false);
        using var buffer = new MemoryStream();
        byte[] chunk = new byte[8192];
        for (int n; (n = await stream.ReadAsync(chunk.AsMemory(), limit.Token).ConfigureAwait(false)) > 0;)
        {
            if (buffer.Length + n > 2_000_000) throw new IOException("天气数据超出大小限制。");
            buffer.Write(chunk, 0, n);
        }
        using var doc = JsonDocument.Parse(buffer.ToArray());
        return doc.RootElement.Clone();
    }

    private static Task<JsonElement> Cn(string path, string key, CancellationToken ct, params (string Key, string Value)[] args) =>
        Get(China, path, ct, args.Concat(new[]{("apikey", key.Trim()), ("language","zh-cn")}).ToArray());

    public static async Task<IReadOnlyList<City>> SearchAsync(string query, string? apiKey = null, CancellationToken ct = default)
    {
        string q = string.Concat(query.Trim().Take(80));
        if (q.Length == 0) return Cities;
        var term = q.TrimEnd('市');
        var local = Places.Where(x => (term.Length > 0 && x.City.Name.Contains(term)) || x.Pinyin.Contains(q,StringComparison.OrdinalIgnoreCase)).Select(x => x.City).ToArray();
        if (q.Length == 1) return local;
        try
        {
            IEnumerable<City?> remote;
            if (string.IsNullOrWhiteSpace(apiKey))
            {
                var root = await Get("https://geocoding-api.open-meteo.com", "/v1/search", ct,
                    ("name", q), ("count","15"), ("language","zh"), ("countryCode","CN")).ConfigureAwait(false);
                remote = Arr(P(root,"results")).Where(x => S(x,"country_code")=="CN")
                    .Select(x => CityFrom(S(x,"name"),S(x,"admin1"),N(P(x,"latitude")),N(P(x,"longitude"))));
            }
            else remote = Arr(await Cn("/locations/v1/cities/translate",apiKey,ct,("q",q),("details","false")).ConfigureAwait(false)).Select(CnCity);
            return remote.OfType<City>().Concat(local).DistinctBy(c => (c.Name.TrimEnd('市'), Math.Round(c.Lat,1), Math.Round(c.Lon,1))).Take(16).ToArray();
        }
        catch (Exception e) when (local.Length>0 && !ct.IsCancellationRequested &&
            (e is IOException or HttpRequestException or JsonException or OperationCanceledException)) { return local; }
    }

    public static Task<Forecast> LoadAsync(City city, string? apiKey = null, CancellationToken ct = default) =>
        string.IsNullOrWhiteSpace(apiKey) ? OpenWeather(city, ct) : ChinaWeather(city, apiKey, ct);

    private static async Task<Forecast> OpenWeather(City city,CancellationToken ct)
    {
        var root=await Get("https://api.open-meteo.com","/v1/forecast",ct,
            ("latitude",city.Lat.ToString(CultureInfo.InvariantCulture)),("longitude",city.Lon.ToString(CultureInfo.InvariantCulture)),
            ("timezone","Asia/Shanghai"),("forecast_days","7"),("current","temperature_2m,apparent_temperature,relative_humidity_2m,wind_speed_10m,weather_code,is_day"),
            ("daily","weather_code,temperature_2m_min,temperature_2m_max,precipitation_probability_max")).ConfigureAwait(false);
        var now=P(root,"current");
        var daily=P(root,"daily");
        var (name, icon) = Wmo(I(now,"weather_code"),I(now,"is_day")==0);
        var current = new Current(I(now,"temperature_2m")??throw new IOException("天气服务没有返回温度。"),
            I(now,"apparent_temperature"),I(now,"relative_humidity_2m"),I(now,"wind_speed_10m"),name,icon,Time(S(now,"time")));
        var days=new List<Day>();
        var dates=Arr(P(daily,"time"));
        for(int i=0;i<dates.Length;i++)
        {
            if (Int(At(P(daily,"temperature_2m_min"),i)) is not int lo || Int(At(P(daily,"temperature_2m_max"),i)) is not int hi) continue;
            var (phrase,sym)=Wmo(Int(At(P(daily,"weather_code"),i)));
            days.Add(new(Str(dates[i]),lo,hi,phrase,sym,Int(At(P(daily,"precipitation_probability_max"),i))));
        }
        if(days.Count==0) throw new IOException("天气服务没有返回有效预报。");
        return new(current,days,"Open-Meteo",Array.Empty<string>());
    }

    private static async Task<Forecast> ChinaWeather(City city,string key,CancellationToken ct)
    {
        var id=city.Id;
        if (!ValidId(id))
        {
            var coords=FormattableString.Invariant($"{city.Lat:F3},{city.Lon:F3}");
            id=CnCity(await Cn("/locations/v1/cities/geoposition/search.json",key,ct,("q",coords)).ConfigureAwait(false))?.Id;
        }
        if(!ValidId(id)) throw new IOException("华风爱科无法识别该城市，请重新选择。");
        var real=Cn($"/currentconditions/v1/{id}.json",key,ct,("details","true"));
        var future=Cn($"/forecasts/v1/daily/5day/{id}.json",key,ct,("details","true"),("metric","true"));
        await Task.WhenAll(real,future).ConfigureAwait(false);
        var now=At(await real.ConfigureAwait(false),0);
        var details=P(now,"LocalSource");
        var local=(I(details,"Id")??I(details,"id")??I(details,"ID"))==7 ? details : default;
        string title=S(now,"WeatherText");
        bool daytime=P(now,"IsDayTime").ValueKind!=JsonValueKind.False;
        var current=new Current(I(local,"Temperature")??Metric(now,"Temperature")??throw new IOException("华风爱科没有返回实况温度。"),
            Metric(now,"RealFeelTemperature"),I(now,"RelativeHumidity"),Metric(P(now,"Wind"),"Speed"),title.Length>0?title:"未知",
            ChinaIcon(I(now,"WeatherIcon"),daytime),Time(S(now,"LocalObservationDateTime")));
        var days=new List<Day>();
        var sources=new List<string>{"华风爱科","中国天气通",S(local,"PubName")};
        foreach(var item in Arr(P(await future.ConfigureAwait(false),"DailyForecasts")))
        {
            var temp=P(item,"Temperature");
            if (I(P(temp,"Minimum"),"Value") is not int lo || I(P(temp,"Maximum"),"Value") is not int hi) continue;
            var day=P(item,"Day");
            var possibilities=new[]{I(day,"PrecipitationProbability"),I(P(item,"Night"),"PrecipitationProbability")};
            days.Add(new(S(item,"Date").Split('T')[0],lo,hi,S(day,"IconPhrase"),ChinaIcon(I(day,"Icon")),possibilities.Max()));
            sources.AddRange(Arr(P(item,"Sources")).Select(Str));
        }
        if(days.Count==0) throw new IOException("华风爱科没有返回有效预报。");
        string? warning=null;
        string[] alerts=Array.Empty<string>();
        try { alerts=ParseAlerts(await Cn($"/alerts/v1/{id}.json",key,ct,("details","true")).ConfigureAwait(false)); }
        catch (Exception e) when(!ct.IsCancellationRequested && (e is IOException or HttpRequestException or JsonException or OperationCanceledException))
        { warning="当前无法获取气象预警。"; }
        return new(current,days,string.Join(" · ",sources.Where(x=>x.Length>0).Distinct().Take(6)),alerts,warning);
    }

    private static string[] ParseAlerts(JsonElement root)
    {
        if(root.ValueKind!=JsonValueKind.Array) throw new IOException("无效的预警数据。");
        long now=DateTimeOffset.UtcNow.ToUnixTimeSeconds();
        var result=new List<string>();
        foreach(var alert in Arr(root))
        {
            var title=S(P(alert,"Description"),"Localized");
            if(title.Length==0) continue;
            var areas=Arr(P(alert,"Area"));
            var active=areas.FirstOrDefault(a=>{
                var action=P(a,"LastAction");
                var start=N(P(a,"EpochStartTime"))??0;
                var end=N(P(a,"EpochEndTime"))??0;
                return start<=now && (end<=0 || end>now) && !Regex.IsMatch(S(action,"English"),"cancel|expired",RegexOptions.IgnoreCase)
                    && !Regex.IsMatch(S(action,"Localized"),"取消|解除|结束");
            });
            if(areas.Length>0 && active.ValueKind==JsonValueKind.Undefined) continue;
            result.Add(string.Join("\n",new[]{title,S(active,"Summary"),S(alert,"Source")}.Where(x=>x.Length>0)));
        }
        return result.Distinct().Take(8).ToArray();
    }

    private static City? CityFrom(string name,string region,double? lat,double? lon,string? id=null) =>
        name.Length>0 && lat is double x && lon is double y && Math.Abs(x)<=90 && Math.Abs(y)<=180 ? new(name,region,x,y,id) : null;
    private static City? CnCity(JsonElement j)
    {
        string country=S(P(j,"Country"),"ID"), id=S(j,"Key"), title=S(j,"LocalizedName");
        var pos=P(j,"GeoPosition");
        return (country is "" or "CN") && ValidId(id) ? CityFrom(title.Length>0?title:S(j,"EnglishName"),S(P(j,"AdministrativeArea"),"LocalizedName"),
            N(P(pos,"Latitude")),N(P(pos,"Longitude")),id) : null;
    }
    private static bool ValidId(string? id) => id is {Length:>0 and <=64} && id.All(x=>char.IsAsciiLetterOrDigit(x)||x=='_'||x=='-');
    private static string Time(string dt)=>dt.Length>=16?dt.Replace('T',' ')[..16]:dt;
    private static JsonElement P(JsonElement el,string k)=>el.ValueKind==JsonValueKind.Object&&el.TryGetProperty(k,out var v)?v:default;
    private static JsonElement At(JsonElement el,int i)=>el.ValueKind==JsonValueKind.Array&&i<el.GetArrayLength()?el[i]:default;
    private static JsonElement[] Arr(JsonElement el)=>el.ValueKind==JsonValueKind.Array?el.EnumerateArray().ToArray():Array.Empty<JsonElement>();
    private static string Str(JsonElement e)=>e.ValueKind==JsonValueKind.String?e.GetString()??"":e.ValueKind==JsonValueKind.Number?e.GetRawText():"";
    private static string S(JsonElement e,string k)=>Str(P(e,k));
    private static double? N(JsonElement e)=>double.TryParse(Str(e),NumberStyles.Float,CultureInfo.InvariantCulture,out double d)&&double.IsFinite(d)?d:null;
    private static int? Int(JsonElement e)=>N(e) is double d && Math.Abs(d)<1_000_000 ? (int)Math.Round(d,MidpointRounding.AwayFromZero):null;
    private static int? I(JsonElement e,string k)=>Int(P(e,k));
    private static int? Metric(JsonElement el,string k)=>I(P(P(el,k),"Metric"),"Value");
    private static string ChinaIcon(int? i,bool daytime=true)=>i switch {
        1 or 2 or 30=>daytime?"sun":"night",33 or 34=>"night",11=>"fog",15 or 16 or 17 or 41 or 42=>"storm",
        12 or 13 or 14 or 18 or 24 or 25 or 26 or 29 or 39 or 40=>"rain",19 or 20 or 21 or 22 or 23 or 43 or 44=>"snow",_=>"cloud"};
    private static (string,string) Wmo(int? i,bool night=false)=>i switch {
        0=>("晴",night?"night":"sun"),1=>("大部晴朗",night?"night":"sun"),2=>("多云","cloud"),3=>("阴","cloud"),
        45 or 48=>("雾","fog"),51 or 53 or 55=>("毛毛雨","rain"),56 or 57 or 66 or 67=>("冻雨","rain"),
        61 or 80=>("小雨","rain"),63 or 81=>("中雨","rain"),65 or 82=>("大雨","rain"),
        71 or 73 or 75 or 77 or 85 or 86=>("降雪","snow"),95 or 96 or 99=>("雷暴","storm"),_=>("未知","cloud")};
}
