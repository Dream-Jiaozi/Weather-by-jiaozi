using System;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Security.Cryptography;
using System.Security.Cryptography.Pkcs;
using System.Text;
using System.Text.RegularExpressions;
using System.Windows.Forms;
using System.Xml;
using System.Xml.Linq;

internal static class Program
{
    private const string App = "com.dreamjiaozi.qingyu";
    private const string Widget = App + ".widget";
    private const string GroupSuffix = App + ".widget-sync";
    private const string ExpectedHash = "32f1565d5e37f4189996d2c15c2b07e7f8040c56cd59826cd9ff1e0693a61fac";
    private const string ApplicationId = "application-identifier";
    private const string Groups = "keychain-access-groups";
    private const string TeamId = "com.apple.developer.team-identifier";

    private sealed class Profile
    {
        public string Path, Prefix, Team, AppRule;
        public string[] KeyRules;
        public bool CanDebug;
        public string Shared { get { return Prefix + "." + GroupSuffix; } }
        public bool Supports(string bundleId)
        {
            string appId = Prefix + "." + bundleId;
            return Allows(AppRule, appId) && KeyRules.Any(k => Allows(k, appId)) && KeyRules.Any(k => Allows(k, Shared));
        }
    }

    [STAThread]
    private static int Main(string[] args)
    {
        Console.OutputEncoding = new UTF8Encoding(false);
        if (args.Length == 1 && args[0] == "--self-test") { SelfTest(); return 0; }

        string temporary = null;
        try
        {
            Console.Title = "晴屿天气 · Windows 本地签名";
            Console.WriteLine("仅给晴屿天气 1.4.1 签名。证书、密码、描述文件不上传。");
            string here = AppDomain.CurrentDomain.BaseDirectory;
            string ipa = Path.Combine(here, "Qingyu-iOS-1.4.1-unsigned.ipa");
            string engine = Path.Combine(here, "zsign-cli.exe");
            if (!File.Exists(ipa) || !File.Exists(engine))
                throw new InvalidOperationException("请完整解压 ZIP，再双击 QingyuSign.exe。");
            using (var sum = SHA256.Create())
            using (var stream = File.OpenRead(ipa))
            {
                string actual = BitConverter.ToString(sum.ComputeHash(stream)).Replace("-", "");
                if (!String.Equals(actual, ExpectedHash, StringComparison.OrdinalIgnoreCase))
                    throw new InvalidOperationException("原始 IPA 校验失败，不会签名。");
            }

            string mainFile = Pick("选择主 App 的 .mobileprovision 描述文件", "Apple 描述文件|*.mobileprovision");
            if (mainFile == null) return 0;
            Profile main = ReadProfile(mainFile);
            if (!main.Supports(App))
                throw new InvalidOperationException("这个主 App 描述文件没有同时授权晴屿天气的包名和共享钥匙串。P12 本身不能补授权。");
            Profile widget = main;
            if (!widget.Supports(Widget))
            {
                Console.WriteLine("此描述文件只覆盖主 App，需要再选小组件自己的描述文件。");
                string widgetFile = Pick("选择小组件 QingyuWidget 的 .mobileprovision", "Apple 描述文件|*.mobileprovision");
                if (widgetFile == null) return 0;
                widget = ReadProfile(widgetFile);
            }
            if (!widget.Supports(Widget) || main.Prefix != widget.Prefix || main.Team != widget.Team)
                throw new InvalidOperationException("小组件需要同一个团队、同一个 App ID 前缀，以及允许同一共享钥匙串的描述文件。");

            string p12 = Pick("选择你原来的 P12 证书", "P12 证书|*.p12;*.pfx");
            if (p12 == null) return 0;
            string dest;
            using (var dialog = new SaveFileDialog { Title = "保存已签名 IPA", FileName = "Qingyu-iOS-1.4.1-signed.ipa",
                       DefaultExt = "ipa", Filter = "iOS 安装包|*.ipa", OverwritePrompt = true, AddExtension = true })
            {
                if (dialog.ShowDialog() != DialogResult.OK) return 0;
                dest = dialog.FileName;
            }
            // Do not overwrite any existing file, including the input IPA.
            if (File.Exists(dest)) throw new InvalidOperationException("请选择一个新的文件名，不会覆盖现有文件。");
            temporary = Path.Combine(Path.GetTempPath(), "Qingyu-sign-" + Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(temporary);
            SaveEntitlements(temporary, main, App);
            SaveEntitlements(temporary, widget, Widget);
            string signed = Path.Combine(temporary, "signed.ipa");
            Console.WriteLine("描述文件检查通过。接下来签名程序会在本机询问 P12 密码。");
            Run(engine, new[] { "--pkcs12", p12, "--profile", main.Path,
                "--profile-map", Widget + "=" + widget.Path,
                "--entitlements-dir", temporary, "--output", signed, ipa });
            Run(engine, new[] { "--verify", signed });
            using (var zip = ZipFile.OpenRead(signed))
            {
                CheckMachO(zip, "Payload/Qingyu.app/Qingyu", main, App);
                CheckMachO(zip, "Payload/Qingyu.app/PlugIns/QingyuWidget.appex/QingyuWidget", widget, Widget);
            }
            File.Copy(signed, dest, false);
            Console.WriteLine("已验证 App 和小组件的签名权限。输出：" + dest);
            Console.WriteLine("按你的本地安装方式安装这个已签名 IPA，不要再让 Xsign 重签。");
            Pause();
            return 0;
        }
        catch (Exception ex)
        {
            Console.WriteLine("没有生成可安装文件：" + ex.Message);
            Pause();
            return 1;
        }
        finally
        {
            if (temporary != null && Directory.Exists(temporary))
                try { Directory.Delete(temporary, true); } catch (IOException) { } catch (UnauthorizedAccessException) { }
        }
    }

    private static void Pause()
    {
        if (!Console.IsInputRedirected) { Console.WriteLine("按回车关闭。"); Console.ReadLine(); }
    }

    private static string Pick(string title, string filter)
    {
        using (var dialog = new OpenFileDialog { Title = title, Filter = filter, CheckFileExists = true, Multiselect = false })
            return dialog.ShowDialog() == DialogResult.OK ? dialog.FileName : null;
    }

    private static XDocument ReadXml(byte[] data)
    {
        var settings = new XmlReaderSettings { DtdProcessing = DtdProcessing.Ignore, XmlResolver = null, MaxCharactersInDocument = 6000000 };
        using (var stream = new MemoryStream(data))
        using (var reader = XmlReader.Create(stream, settings)) return XDocument.Load(reader);
    }

    private static XElement Value(XElement dictionary, string key)
    {
        if (dictionary == null || dictionary.Name.LocalName != "dict") return null;
        var children = dictionary.Elements().ToArray();
        for (int i = 0; i + 1 < children.Length; i += 2)
            if (children[i].Name.LocalName == "key" && children[i].Value == key) return children[i + 1];
        return null;
    }

    private static string StringValue(XElement d, string k)
    {
        var value = Value(d, k);
        return value != null && value.Name.LocalName == "string" ? value.Value : "";
    }

    private static string[] Strings(XElement d, string k)
    {
        var list = Value(d, k);
        return list != null && list.Name.LocalName == "array" ? list.Elements("string").Select(x => x.Value).ToArray() : new string[0];
    }

    private static bool Allows(string rule, string needs)
    {
        if (rule == needs) return true;
        if (String.IsNullOrEmpty(rule) || !rule.EndsWith(".*", StringComparison.Ordinal)) return false;
        string prefix = rule.Substring(0, rule.Length - 1);
        return prefix.IndexOf('*') < 0 && needs.StartsWith(prefix, StringComparison.Ordinal) && needs.Length > prefix.Length;
    }

    private static Profile ReadProfile(string file)
    {
        if (new FileInfo(file).Length > 4000000) throw new InvalidOperationException("描述文件大小不符合预期。");
        var cms = new SignedCms();
        cms.Decode(File.ReadAllBytes(file));
        cms.CheckSignature(true);
        return ParseProfile(ReadXml(cms.ContentInfo.Content).Root.Element("dict"), file);
    }

    private static Profile ParseProfile(XElement root, string file)
    {
        var expiry = Value(root, "ExpirationDate");
        DateTime expires;
        if (expiry == null || !DateTime.TryParse(expiry.Value, CultureInfo.InvariantCulture,
                  DateTimeStyles.AdjustToUniversal | DateTimeStyles.AssumeUniversal, out expires) || expires <= DateTime.UtcNow)
            throw new InvalidOperationException("描述文件过期或有效期无法读取。");
        var e = Value(root, "Entitlements");
        string appRule = StringValue(e, ApplicationId);
        int dot = appRule.IndexOf('.');
        string prefix = dot > 0 ? appRule.Substring(0, dot) : "";
        string team = StringValue(e, TeamId);
        if (String.IsNullOrEmpty(team)) team = Strings(root, "TeamIdentifier").FirstOrDefault() ?? "";
        if (!Regex.IsMatch(prefix, "^[A-Z0-9]{10}$") || !Regex.IsMatch(team, "^[A-Z0-9]{10}$") ||
            !Strings(root, "ApplicationIdentifierPrefix").Contains(prefix))
            throw new InvalidOperationException("描述文件没有可验证的 Apple App ID 前缀。");
        var debug = Value(e, "get-task-allow");
        return new Profile { Path = file, Prefix = prefix, Team = team, AppRule = appRule,
            KeyRules = Strings(e, Groups), CanDebug = debug != null && debug.Name.LocalName == "true" };
    }

    private static void SaveEntitlements(string directory, Profile p, string bundle)
    {
        string own = p.Prefix + "." + bundle;
        var dict = new XElement("dict",
            new XElement("key", ApplicationId), new XElement("string", own),
            new XElement("key", TeamId), new XElement("string", p.Team),
            new XElement("key", Groups), new XElement("array", new XElement("string", own), new XElement("string", p.Shared)));
        if (p.CanDebug) { dict.Add(new XElement("key", "get-task-allow")); dict.Add(new XElement("true")); }
        var doc = new XDocument(new XDeclaration("1.0", "UTF-8", null),
            new XElement("plist", new XAttribute("version", "1.0"), dict));
        doc.Save(Path.Combine(directory, bundle + ".plist"));
    }

    private static void Run(string exe, string[] args)
    {
        var start = new ProcessStartInfo(exe, String.Join(" ", args.Select(x => "\"" + x.Replace("\"", "\\\"") + "\"")));
        start.UseShellExecute = false;
        // Let the upstream console prompt read the password; never store or log it here.
        start.EnvironmentVariables.Remove("ZSIGN_PASSWORD");
        using (var proc = Process.Start(start))
        {
            proc.WaitForExit();
            if (proc.ExitCode != 0) throw new InvalidOperationException("本地签名或验签失败（退出码 " + proc.ExitCode + "）。请核对证书密码和描述文件。");
        }
    }

    private static uint U32(byte[] a, long p, bool be)
    {
        if (p < 0 || p > a.LongLength - 4) throw new InvalidDataException("签名数据越界。");
        uint x = BitConverter.ToUInt32(a, (int)p);
        return be ? ((x & 0xff) << 24) | ((x & 0xff00) << 8) | ((x >> 8) & 0xff00) | (x >> 24) : x;
    }

    private static void CheckMachO(ZipArchive zip, string path, Profile profile, string bundle)
    {
        var entry = zip.GetEntry(path);
        if (entry == null || entry.Length > 10000000) throw new InvalidDataException("找不到 App 或小组件可执行文件。");
        byte[] data;
        using (var input = entry.Open())
        using (var mem = new MemoryStream()) { input.CopyTo(mem); data = mem.ToArray(); }

        if (U32(data, 0, false) != 0xfeedfacf || U32(data, 4, false) != 0x0100000c)
            throw new InvalidDataException("不是预期的 ARM64 iPhone 可执行文件。");
        int n = checked((int)U32(data, 16, false));
        if (n > 2000) throw new InvalidDataException("Mach-O 元数据异常。");
        long cmd = 32;
        for (int i = 0; i < n; i++)
        {
            uint kind = U32(data, cmd, false), size = U32(data, cmd + 4, false);
            if (size < 8 || cmd + size > data.LongLength) throw new InvalidDataException("Mach-O 元数据异常。");
            if (kind == 0x1d && size >= 16)
            {
                long blob = U32(data, cmd + 8, false), length = U32(data, cmd + 12, false);
                if (length < 12 || blob + length > data.LongLength || U32(data, blob, true) != 0xfade0cc0) break;
                uint count = U32(data, blob + 8, true);
                if (count > 100 || 12 + 8L * count > length) break;
                for (int j = 0; j < count; j++)
                {
                    long at = blob + 12 + 8L * j;
                    if (U32(data, at, true) != 5) continue;
                    long ent = blob + U32(data, at + 4, true);
                    if (ent + 8 > blob + length || U32(data, ent, true) != 0xfade7171) break;
                    long entLen = U32(data, ent + 4, true);
                    if (entLen < 8 || entLen > 100000 || ent + entLen > blob + length) break;
                    var bytes = new byte[(int)entLen - 8];
                    Array.Copy(data, (int)ent + 8, bytes, 0, bytes.Length);
                    var e = ReadXml(bytes).Root.Element("dict");
                    var groups = Strings(e, Groups);
                    if (StringValue(e, ApplicationId) != profile.Prefix + "." + bundle ||
                        groups.Length == 0 || groups[0] != profile.Prefix + "." + bundle || !groups.Contains(profile.Shared))
                        throw new InvalidDataException("签名结果没有保留正确的私有组和共享组。");
                    Console.WriteLine((bundle == App ? "主 App" : "小组件") + "：共享权限验证通过。");
                    return;
                }
            }
            cmd += size;
        }
        throw new InvalidDataException("签名结果缺少小组件同步所需的权限。");
    }

    private static void SelfTest()
    {
        const string p = "TESTTEAM01";
        foreach (bool wildcard in new[] { true, false })
        {
            var root = XElement.Parse("<dict><key>ExpirationDate</key><date>2099-12-01T00:00:00Z</date>" +
                "<key>ApplicationIdentifierPrefix</key><array><string>" + p + "</string></array>" +
                "<key>TeamIdentifier</key><array><string>" + p + "</string></array><key>Entitlements</key><dict>" +
                "<key>application-identifier</key><string>" + p + "." + (wildcard ? "*" : App) + "</string>" +
                "<key>keychain-access-groups</key><array><string>" + p + ".*</string></array></dict></dict>");
            var profile = ParseProfile(root, "fixture");
            if (!profile.Supports(App) || profile.Supports(Widget) != wildcard) throw new Exception("App ID rule regression");
            Value(Value(root, "Entitlements"), Groups).ReplaceAll(new XElement("string", p + "." + App));
            if (ParseProfile(root, "fixture").Supports(App)) throw new Exception("Shared group must be authorized");
        }
        if (Allows("TESTTEAM01.*", "OTHERTEAM1.test") || Allows("TESTTEAM01.c*", "TESTTEAM01.com.a") ||
            !Allows("TESTTEAM01.*", "TESTTEAM01.com.a")) throw new Exception("Wildcard prefix regression");
        Console.WriteLine("PASS: wildcard permits both bundles; explicit App ID requires a widget profile; missing group rejected.");
    }
}
