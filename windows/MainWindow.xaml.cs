using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Input;
using Microsoft.UI.Xaml.Media;
using Windows.Devices.Geolocation;
using Windows.Graphics;
using Windows.UI;

namespace Qingyu;

public sealed partial class MainWindow : Window
{
    private readonly string _data = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "QingyuWeather");
    private City _manual = WeatherService.Cities[0];
    private City? _local;
    private City Effective => _local ?? _manual;
    private string _key = "";
    private Forecast? _last;
    private City? _lastCity;
    private CancellationTokenSource? _load;
    private CancellationTokenSource? _search;
    private bool _ready;
    private bool _locating;
    private uint? _mousePullId;
    private Windows.Foundation.Point _mouseOrigin;
    private const double MousePullThreshold = 72;
    private string LocationChoice => Path.Combine(_data, "use-location");

    public MainWindow()
    {
        InitializeComponent();
        AppWindow.Resize(new SizeInt32(1080, 780));
        Root.SizeChanged += (_, e) => LayoutDetails(e.NewSize.Width);
        Closed += (_, _) => { _ready = false; _load?.Cancel(); _search?.Cancel(); };
    }

    private async void OnLoaded(object sender, RoutedEventArgs e)
    {
        if (_ready) return;
        _ready = true;
        ReadSettings();
        ApiKey.Password = _key;
        OpenRadio.IsChecked = _key.Length == 0;
        ChinaRadio.IsChecked = _key.Length != 0;
        Nav.SelectedItem = WeatherTab;
        FillCities(WeatherService.Cities);
        LayoutDetails(Root.ActualWidth);
        if (Environment.GetEnvironmentVariable("QINGYU_SMOKE_FILE") is { Length: > 0 } path)
        {
            Navigate("cities");
            bool cityTab = CitiesPage.Visibility == Visibility.Visible;
            Navigate("settings");
            bool settingsTab = SettingsPage.Visibility == Visibility.Visible;
            Navigate("weather");
            try
            {
                if (cityTab && settingsTab && WeatherPage.Visibility == Visibility.Visible &&
                    RefreshMenuItem.Text == "刷新天气" && SourceMenuItem.Text == "数据源" &&
                    ValidPull(74, 8) && !ValidPull(50, 3) && !ValidPull(80, 60))
                    File.WriteAllText(path, "WinUI weather, city, settings, refresh menu and drag threshold verified");
            }
            catch (IOException) { }
        }
        else if (File.Exists(LocationChoice) && await Locate()) return;
        await Load();
    }

    private void LayoutDetails(double width)
    {
        bool narrow = width < 700;
        Grid.SetRow(MetricRows, narrow ? 1 : 0);
        Grid.SetColumn(MetricRows, narrow ? 0 : 1);
        MetricRows.Width = narrow ? double.NaN : 180;
        MetricRows.Margin = narrow ? new Thickness(0, 12, 0, 0) : new Thickness(0);
        WeatherMark.Visibility = width < 540 ? Visibility.Collapsed : Visibility.Visible;
    }

    private void OnNavigate(NavigationView sender, NavigationViewSelectionChangedEventArgs e)
    {
        if (e.SelectedItem is not NavigationViewItem item) return;
        Navigate(item.Tag?.ToString() ?? "weather");
    }

    private void Navigate(string tag)
    {
        WeatherPage.Visibility = tag == "weather" ? Visibility.Visible : Visibility.Collapsed;
        CitiesPage.Visibility = tag == "cities" ? Visibility.Visible : Visibility.Collapsed;
        SettingsPage.Visibility = tag == "settings" ? Visibility.Visible : Visibility.Collapsed;
    }

    private void OnOpenSearch(object sender, RoutedEventArgs e)
    {
        Nav.SelectedItem = CitiesTab;
        Navigate("cities");
        CitySearch.Focus(FocusState.Programmatic);
    }

    private void OnOpenSource(object sender, RoutedEventArgs e)
    {
        Nav.SelectedItem = null;
        Navigate("settings");
    }

    private void OnRefresh(object sender, RoutedEventArgs e)
    {
        if (!_ready || _load is not null) return;
        Nav.SelectedItem = WeatherTab;
        Navigate("weather");
        WeatherPage.RequestRefresh();
    }

    private async void OnPullRefresh(RefreshContainer sender, RefreshRequestedEventArgs args)
    {
        var deferral = args.GetDeferral();
        try { if (_ready && _load is null) await Load(); }
        finally { deferral.Complete(); }
    }

    private void OnMousePullStart(object sender, PointerRoutedEventArgs args)
    {
        if (!_ready || _load is not null || WeatherScroll.VerticalOffset > 1 ||
            args.Pointer.PointerDeviceType != PointerDeviceType.Mouse) return;
        var point = args.GetCurrentPoint(Root);
        if (!point.Properties.IsLeftButtonPressed || !Hero.CapturePointer(args.Pointer)) return;
        _mousePullId = args.Pointer.PointerId;
        _mouseOrigin = point.Position;
    }

    private static bool ValidPull(double deltaY, double deltaX) =>
        deltaY >= MousePullThreshold && Math.Abs(deltaX) < deltaY * .6;

    private void OnMousePullMove(object sender, PointerRoutedEventArgs args)
    {
        if (_mousePullId != args.Pointer.PointerId) return;
        var p = args.GetCurrentPoint(Root).Position;
        PullHint.Text = ValidPull(p.Y - _mouseOrigin.Y, p.X - _mouseOrigin.X)
            ? "松开刷新" : "从顶部下拉刷新";
    }

    private void OnMousePullEnd(object sender, PointerRoutedEventArgs args)
    {
        if (_mousePullId != args.Pointer.PointerId) return;
        var p = args.GetCurrentPoint(Root).Position;
        bool triggered = ValidPull(p.Y - _mouseOrigin.Y, p.X - _mouseOrigin.X);
        ResetMousePull();
        Hero.ReleasePointerCapture(args.Pointer);
        if (triggered && _load is null && WeatherScroll.VerticalOffset <= 1)
            WeatherPage.RequestRefresh();
    }

    private void OnMousePullCanceled(object sender, PointerRoutedEventArgs args)
    {
        if (_mousePullId == args.Pointer.PointerId) ResetMousePull();
    }

    private void ResetMousePull()
    {
        _mousePullId = null;
        PullHint.Text = "从顶部下拉刷新";
    }

    private static string UserError(Exception e)
    {
        if (e is OperationCanceledException) return "天气服务响应超时，请稍后重试。";
        if (e is IOException && e.Message.Any(c => c is >= '\u4e00' and <= '\u9fff')) return e.Message;
        return "暂时无法连接天气服务。请检查网络或切换数据源。";
    }

    private async Task Load()
    {
        _load?.Cancel();
        using var request = new CancellationTokenSource(TimeSpan.FromSeconds(32));
        _load = request;
        var city = Effective;
        string key = _key;
        var same = _lastCity == city;
        if (!same) { _last = null; Paint(null); }
        PlaceName.Text = city.Name;
        PlaceMode.Text = _local is null ? (city.Region.Length > 0 ? city.Region : "手动城市") : "当前位置";
        Loading.Visibility = Visibility.Visible;
        RefreshMenuItem.IsEnabled = false;
        WeatherError.IsOpen = false;
        try
        {
            var report = await WeatherService.LoadAsync(city, key, request.Token);
            if (_load != request || !_ready) return;
            _lastCity = city;
            _last = report;
            Paint(report);
        }
        catch (Exception ex)
        {
            if (_load != request || !_ready) return;
            WeatherError.Title = _last is null ? "未能获取天气" : "刷新失败，显示上次天气";
            WeatherError.Message = UserError(ex);
            WeatherError.IsOpen = true;
            if (_last is null) Conditions.Text = "天气暂不可用";
        }
        finally
        {
            if (_load == request)
            {
                _load = null;
                Loading.Visibility = Visibility.Collapsed;
                RefreshMenuItem.IsEnabled = true;
            }
        }
    }

    private async void OnLocate(object sender, RoutedEventArgs e) => await Locate();

    private async Task<bool> Locate()
    {
        if (_locating) return false;
        _locating = true;
        LocateButton.IsEnabled = false;
        LocateStatus.Text = "正在获取位置…";
        try
        {
            var access = await Geolocator.RequestAccessAsync();
            if (!_ready) return false;
            if (access != GeolocationAccessStatus.Allowed)
            {
                LocateStatus.Text = "未开启定位。可以手动选城市，或在 Windows 隐私设置中允许桌面应用访问位置。";
                return false;
            }
            var locator = new Geolocator { DesiredAccuracyInMeters = 2000 };
            var point = (await locator.GetGeopositionAsync(TimeSpan.FromMinutes(3), TimeSpan.FromSeconds(10))).Coordinate.Point.Position;
            if (!_ready) return false;
            var lat = Math.Round(point.Latitude, 2);
            var lon = Math.Round(point.Longitude, 2);
            if (!double.IsFinite(lat) || !double.IsFinite(lon) || Math.Abs(lat) > 90 || Math.Abs(lon) > 180)
                throw new InvalidOperationException("Invalid location");
            var nearest = WeatherService.Cities.OrderBy(c => Math.Pow(c.Lat - lat, 2) + Math.Pow(c.Lon - lon, 2)).First();
            bool matches = Math.Abs(nearest.Lat - lat) < .18 && Math.Abs(nearest.Lon - lon) < .18;
            _local = new City(matches ? nearest.Name : "本地天气", matches ? nearest.Region : "", lat, lon);
            try { Directory.CreateDirectory(_data); File.WriteAllText(LocationChoice, "on"); } catch { }
            LocateStatus.Text = "";
            Nav.SelectedItem = WeatherTab;
            Navigate("weather");
            await Load();
            return true;
        }
        catch { if (_ready) LocateStatus.Text = "没取到定位。可以直接搜索城市。"; return false; }
        finally { _locating = false; LocateButton.IsEnabled = true; }
    }

    private async void OnSearch(object sender, TextChangedEventArgs e)
    {
        if (!_ready) return;
        _search?.Cancel();
        var query = CitySearch.Text.Trim();
        if (query.Length == 0) { _search = null; FillCities(WeatherService.Cities); SearchStatus.Text = ""; return; }
        using var request = new CancellationTokenSource(TimeSpan.FromSeconds(17));
        _search = request;
        SearchStatus.Text = "正在搜索…";
        try
        {
            await Task.Delay(260, request.Token);
            var hits = await WeatherService.SearchAsync(query, _key, request.Token);
            if (_search != request || !_ready) return;
            FillCities(hits);
            SearchStatus.Text = hits.Count == 0 ? "没找到城市，试试全名或拼音。" : "";
        }
        catch (Exception ex)
        {
            if (_search != request || !_ready) return;
            FillCities(WeatherService.Cities.Where(c => c.Name.Contains(query)).ToArray());
            SearchStatus.Text = UserError(ex);
        }
        finally { if (_search == request) _search = null; }
    }

    private void FillCities(IReadOnlyList<City> choices)
    {
        CityResults.Children.Clear();
        foreach (var city in choices)
        {
            var name = city.Region == city.Name || city.Region.Length == 0 ? city.Name : city.Name + "   ·   " + city.Region;
            var button = new Button { Content = name, HorizontalAlignment = HorizontalAlignment.Stretch, HorizontalContentAlignment = HorizontalAlignment.Left };
            button.Click += async (_, _) =>
            {
                _manual = city;
                _local = null;
                try { File.Delete(LocationChoice); } catch { }
                if (city.Id is null && _key.Length == 0)
                {
                    try
                    {
                        Directory.CreateDirectory(_data);
                        File.WriteAllText(Path.Combine(_data, "city.json"), JsonSerializer.Serialize(city));
                    }
                    catch (IOException) { }
                    catch (UnauthorizedAccessException) { }
                }
                Nav.SelectedItem = WeatherTab;
                Navigate("weather");
                await Load();
            };
            CityResults.Children.Add(button);
        }
    }

    private async void OnSaveProvider(object sender, RoutedEventArgs e)
    {
        string key = ChinaRadio.IsChecked == true ? ApiKey.Password.Trim() : "";
        if (ChinaRadio.IsChecked == true && (key.Length is < 4 or > 256 || key.Any(char.IsWhiteSpace)))
        { SaveStatus.Text = "请输入有效的 OpenAPI Key。"; return; }
        try
        {
            Directory.CreateDirectory(_data);
            string path = Path.Combine(_data, "weathercn.dpapi");
            if (key.Length == 0) File.Delete(path);
            else File.WriteAllBytes(path, ProtectedData.Protect(Encoding.UTF8.GetBytes(key), null, DataProtectionScope.CurrentUser));
        }
        catch { SaveStatus.Text = "未能保存到当前 Windows 账户，数据源没有更改。"; return; }
        _key = key;
        ApiKey.Password = key;
        _lastCity = null;
        SaveStatus.Text = "数据源已保存。";
        Nav.SelectedItem = WeatherTab;
        Navigate("weather");
        await Load();
    }

    private void ReadSettings()
    {
        try
        {
            string path = Path.Combine(_data, "city.json");
            if (File.Exists(path) && JsonSerializer.Deserialize<City>(File.ReadAllText(path)) is { } c &&
                c.Name.Length is >0 and <90 && Math.Abs(c.Lat)<=90 && Math.Abs(c.Lon)<=180) _manual = c with { Id = null };
        }
        catch { }
        try
        {
            var path = Path.Combine(_data, "weathercn.dpapi");
            if (File.Exists(path)) _key = Encoding.UTF8.GetString(ProtectedData.Unprotect(File.ReadAllBytes(path), null, DataProtectionScope.CurrentUser));
        }
        catch { }
    }

    private static Color Rgb(uint value) => Color.FromArgb(255, (byte)(value >> 16), (byte)(value >> 8), (byte)value);
    private static SolidColorBrush Solid(uint rgb) => new(Rgb(rgb));
    private static TextBlock Text(string value, double size = 15) =>
        new() { Text = value, FontSize = size, VerticalAlignment = VerticalAlignment.Center, TextWrapping = TextWrapping.Wrap };
    private static string Glyph(string icon) => icon switch
    { "sun" => "☀", "night" => "☾", "rain" => "☂", "storm" => "ϟ", "snow" => "❄", "fog" => "≋", _ => "☁" };

    private static LinearGradientBrush Sky(string icon)
    {
        var (start, middle, end) = icon switch
        {
            "sun" => (0x234B95u, 0x3A7DAEu, 0x2C5C99u),
            "night" => (0x151D43u, 0x263A6Bu, 0x142B51u),
            "rain" or "storm" => (0x1D2F47u, 0x385A74u, 0x21334Eu),
            "snow" or "fog" => (0x31516Eu, 0x557A92u, 0x375775u),
            _ => (0x264C81u, 0x406FA0u, 0x294E80u)
        };
        var brush = new LinearGradientBrush { StartPoint = new Windows.Foundation.Point(0, 0), EndPoint = new Windows.Foundation.Point(1, 1) };
        brush.GradientStops.Add(new GradientStop { Color = Rgb(start), Offset = 0 });
        brush.GradientStops.Add(new GradientStop { Color = Rgb(middle), Offset = .58 });
        brush.GradientStops.Add(new GradientStop { Color = Rgb(end), Offset = 1 });
        return brush;
    }

    private void Paint(Forecast? report)
    {
        ForecastRows.Children.Clear();
        MetricRows.Children.Clear();
        AlertCards.Children.Clear();
        var current = report?.Current;
        Hero.Background = Sky(current?.Icon ?? "cloud");
        WeatherMark.Text = Glyph(current?.Icon ?? "cloud");
        Temperature.Text = current is null ? "—" : current.Temp + "°";
        Conditions.Text = current?.Text ?? "正在读取天气";
        TodayRange.Text = report?.Days.FirstOrDefault() is { } today ? $"最高 {today.High}°   最低 {today.Low}°" : "";
        Credits.Text = "数据：" + (report?.Source ?? (_key.Length == 0 ? "Open-Meteo" : "华风爱科"))
            + (current?.Updated is { Length: > 0 } at ? $"  ·  更新于 {at}" : "");
        Details.Visibility = current is null ? Visibility.Collapsed : Visibility.Visible;
        if (report is null || current is null) return;

        foreach (string alert in report.Alerts)
        {
            var box = new InfoBar { IsOpen = true, IsClosable = false, Title = "气象预警", Message = alert, Severity = InfoBarSeverity.Warning };
            AlertCards.Children.Add(box);
        }
        if (report.AlertError is { Length: > 0 } error)
            AlertCards.Children.Add(Text(error, 13));
        AddMetric("体感温度", current.Feels is int f ? f + "°" : "—");
        AddMetric("相对湿度", current.Humidity is int h ? h + "%" : "—");
        AddMetric("风速", current.Wind is int w ? w + " km/h" : "—");
        ForecastRows.Children.Add(Text($"未来 {report.Days.Count} 天", 18));
        if (report.Days.Count == 0) return;
        int lower = report.Days.Min(d => d.Low), upper = Math.Max(lower + 1, report.Days.Max(d => d.High));
        for (int i = 0; i < report.Days.Count; i++)
        {
            var day = report.Days[i];
            var row = new Grid { MinHeight = 48, ColumnSpacing = 10 };
            foreach (double w0 in new double[] { 51, 40, 33, -1, 35 })
                row.ColumnDefinitions.Add(new ColumnDefinition { Width = w0 < 0 ? new GridLength(1, GridUnitType.Star) : new GridLength(w0) });
            var date = i == 0 ? "今天" : DateTime.TryParse(day.Date, out var p) ? p.ToString("M/d") : day.Date;
            Put(row, Text(date, 14), 0);
            var sym = Text(Glyph(day.Icon), 21);
            sym.FontFamily = new FontFamily("Segoe UI Symbol");
            Microsoft.UI.Xaml.Automation.AutomationProperties.SetName(sym, day.Text + (day.Rain is > 0 ? $"，降水概率 {day.Rain}%" : ""));
            ToolTipService.SetToolTip(sym, day.Text + (day.Rain is > 0 ? $" · 降水 {day.Rain}%" : ""));
            Put(row, sym, 1);
            Put(row, Text(day.Low + "°", 14), 2);
            var bar = new Grid { Height = 5, VerticalAlignment = VerticalAlignment.Center };
            bar.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(Math.Max(0, day.Low - lower), GridUnitType.Star) });
            bar.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(Math.Max(.6, day.High - day.Low), GridUnitType.Star) });
            bar.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(Math.Max(0, upper - day.High), GridUnitType.Star) });
            var track = new Border { Background = Solid(0x17263A), CornerRadius = new CornerRadius(3) };
            Grid.SetColumnSpan(track, 3);
            bar.Children.Add(track);
            Put(bar, new Border { Background = Solid(day.High <= 0 ? 0x8DD6F8u : 0x78DEBAu), CornerRadius = new CornerRadius(3) }, 1);
            Put(row, bar, 3);
            Put(row, Text(day.High + "°", 14), 4);
            ForecastRows.Children.Add(row);
        }
    }

    private static void Put(Grid grid, FrameworkElement element, int column)
    {
        Grid.SetColumn(element, column);
        grid.Children.Add(element);
    }

    private void AddMetric(string title, string value)
    {
        var panel = new StackPanel { Padding = new Thickness(16), Spacing = 7 };
        var label = Text(title, 13);
        label.Foreground = Solid(0xBACFEA);
        panel.Children.Add(label);
        panel.Children.Add(Text(value, 21));
        MetricRows.Children.Add(new Border { Child = panel, CornerRadius = new CornerRadius(20), Background = Solid(0x26384F) });
    }
}
