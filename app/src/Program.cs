using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Globalization;
using System.IO;
using System.Net;
using System.Net.Sockets;
using System.Reflection;
using System.Security.Cryptography;
using System.Text;
using System.Threading;
using System.Web.Script.Serialization;
using System.Windows.Forms;

[assembly: AssemblyTitle("FURYBENCH PRO")]
[assembly: AssemblyDescription("Suite Corporativa de Diagnostico, Telemetria de Hardware e Homologacao")]
[assembly: AssemblyCompany("FURYBENCH PRO")]
[assembly: AssemblyProduct("FURYBENCH PRO")]
[assembly: AssemblyVersion("1.0.0.0")]
[assembly: AssemblyFileVersion("1.0.0.0")]

namespace FuryBenchApp
{
    internal static class Program
    {
        private static string _kitRoot;
        private static string _token;
        private static string _baseUrl;
        private static TelemetryService _telemetry;
        private static NetworkService _network;
        private static KitService _kit;
        private static JobRunner _runner;
        private static HttpListener _listener;
        private static volatile bool _shuttingDown;
        private static readonly JavaScriptSerializer _json = new JavaScriptSerializer();

        private static string _edgeProfileDir;
        private static Process _browserProc;
        private static DateTime _lastUiPingUtc = DateTime.UtcNow;
        private static bool _uiEverConnected;
        private static ApplicationContext _trayCtx;
        private static NotifyIcon _trayIcon;

        [STAThread]
        private static int Main(string[] args)
        {
            _json.MaxJsonLength = 16 * 1024 * 1024;
            _kitRoot = AppDomain.CurrentDomain.BaseDirectory.TrimEnd('\\', '/');

            bool isSelfTest = false;
            string selfTestOut = "";
            bool isServeOnly = false;
            string urlFile = "";
            int serveTimeoutSec = 300;
            bool hasOtherArgs = false;

            for (int i = 0; i < args.Length; i++)
            {
                string a = args[i];
                if (string.Equals(a, "--self-test", StringComparison.OrdinalIgnoreCase))
                {
                    isSelfTest = true;
                }
                else if (string.Equals(a, "--out", StringComparison.OrdinalIgnoreCase) && i + 1 < args.Length)
                {
                    selfTestOut = args[++i];
                }
                else if (string.Equals(a, "--serve-only", StringComparison.OrdinalIgnoreCase))
                {
                    isServeOnly = true;
                }
                else if (string.Equals(a, "--url-file", StringComparison.OrdinalIgnoreCase) && i + 1 < args.Length)
                {
                    urlFile = args[++i];
                }
                else if (string.Equals(a, "--timeout", StringComparison.OrdinalIgnoreCase) && i + 1 < args.Length)
                {
                    int t;
                    if (int.TryParse(args[++i], out t) && t > 5) serveTimeoutSec = t;
                }
                else
                {
                    hasOtherArgs = true;
                }
            }

            if (hasOtherArgs && !isSelfTest && !isServeOnly)
            {
                return RunCliPassthrough(args);
            }

            _token = GenerateSessionToken();
            _telemetry = new TelemetryService(_kitRoot);
            _telemetry.InitializeLiveCountersAsync();
            _network = new NetworkService();
            _kit = new KitService(_kitRoot);
            _runner = new JobRunner(_kitRoot);

            if (!StartHttpServer())
            {
                if (!isSelfTest && !isServeOnly)
                {
                    MessageBox.Show("Nao foi possivel iniciar o servidor local do FURYBENCH PRO.", "FURYBENCH PRO", MessageBoxButtons.OK, MessageBoxIcon.Error);
                }
                return 1;
            }

            if (isSelfTest)
            {
                int rc = ExecuteSelfTest(selfTestOut);
                StopServerAndCleanup();
                return rc;
            }

            if (isServeOnly)
            {
                if (!string.IsNullOrEmpty(urlFile))
                {
                    File.WriteAllText(urlFile, _baseUrl + "?token=" + _token, new UTF8Encoding(false));
                }
                else
                {
                    Console.WriteLine(_baseUrl + "?token=" + _token);
                }

                DateTime deadline = DateTime.UtcNow.AddSeconds(serveTimeoutSec);
                while (!_shuttingDown && DateTime.UtcNow < deadline)
                {
                    Thread.Sleep(250);
                }
                StopServerAndCleanup();
                return 0;
            }

            // Modo Aplicativo Desktop Completo
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);

            _trayCtx = new ApplicationContext();
            SetupTrayIcon();
            LaunchAppWindow();

            Thread watchdog = new Thread(WatchdogWorker);
            watchdog.IsBackground = true;
            watchdog.Name = "FuryWatchdog";
            watchdog.Start();

            Application.Run(_trayCtx);
            StopServerAndCleanup();
            return 0;
        }

        private static int RunCliPassthrough(string[] args)
        {
            string benchScript = Path.Combine(_kitRoot, @"scripts\benchmark.ps1");
            if (!File.Exists(benchScript)) return 1;

            List<string> psArgs = new List<string>();
            psArgs.Add("-STA");
            psArgs.Add("-NoProfile");
            psArgs.Add("-ExecutionPolicy");
            psArgs.Add("Bypass");
            psArgs.Add("-File");
            psArgs.Add("\"" + benchScript + "\"");
            for (int i = 0; i < args.Length; i++)
            {
                string v = args[i];
                if (v.IndexOf(' ') >= 0 && !v.StartsWith("\""))
                {
                    psArgs.Add("\"" + v + "\"");
                }
                else
                {
                    psArgs.Add(v);
                }
            }

            ProcessStartInfo psi = new ProcessStartInfo("powershell.exe", string.Join(" ", psArgs.ToArray()));
            psi.WorkingDirectory = _kitRoot;
            psi.UseShellExecute = true;
            using (Process p = Process.Start(psi))
            {
                p.WaitForExit();
                return p.ExitCode;
            }
        }

        private static bool StartHttpServer()
        {
            string[] hosts = new string[] { "127.0.0.1", "localhost" };
            for (int h = 0; h < hosts.Length; h++)
            {
                for (int attempt = 0; attempt < 3; attempt++)
                {
                    int port = FindFreeTcpPort();
                    string prefix = string.Format("http://{0}:{1}/", hosts[h], port);
                    HttpListener hl = new HttpListener();
                    hl.Prefixes.Add(prefix);
                    try
                    {
                        hl.Start();
                        _listener = hl;
                        _baseUrl = prefix;
                        Thread srvThread = new Thread(HttpAcceptLoop);
                        srvThread.IsBackground = true;
                        srvThread.Name = "FuryHttpServer";
                        srvThread.Start();
                        return true;
                    }
                    catch
                    {
                        try { hl.Close(); } catch { }
                    }
                }
            }
            return false;
        }

        private static int FindFreeTcpPort()
        {
            TcpListener tl = new TcpListener(IPAddress.Loopback, 0);
            tl.Start();
            int port = ((IPEndPoint)tl.LocalEndpoint).Port;
            tl.Stop();
            return port;
        }

        private static void HttpAcceptLoop()
        {
            while (!_shuttingDown && _listener != null && _listener.IsListening)
            {
                try
                {
                    HttpListenerContext ctx = _listener.GetContext();
                    ThreadPool.QueueUserWorkItem(delegate(object state)
                    {
                        HandleHttpContext((HttpListenerContext)state);
                    }, ctx);
                }
                catch
                {
                    if (_shuttingDown) break;
                }
            }
        }

        private static void HandleHttpContext(HttpListenerContext ctx)
        {
            HttpListenerRequest req = ctx.Request;
            HttpListenerResponse resp = ctx.Response;
            try
            {
                resp.Headers["X-Content-Type-Options"] = "nosniff";
                string path = req.Url != null ? req.Url.AbsolutePath : "/";
                string method = req.HttpMethod != null ? req.HttpMethod.ToUpperInvariant() : "GET";

                if (method == "GET")
                {
                    if (path == "/" || path == "/index.html")
                    {
                        string html = ReadEmbeddedText("ui.index.html");
                        string bootScript = string.Format(
                            "<script>window.__FURY_TOKEN__={0};</script>",
                            _json.Serialize(_token));
                        html = html.Replace("<!--FURY_BOOTSTRAP-->", bootScript);
                        WriteTextResponse(resp, 200, "text/html; charset=utf-8", html, false);
                        return;
                    }
                    if (path == "/styles.css")
                    {
                        WriteTextResponse(resp, 200, "text/css; charset=utf-8", ReadEmbeddedText("ui.styles.css"), false);
                        return;
                    }
                    if (path == "/app.js")
                    {
                        WriteTextResponse(resp, 200, "application/javascript; charset=utf-8", ReadEmbeddedText("ui.app.js"), false);
                        return;
                    }
                    if (path == "/favicon.ico")
                    {
                        byte[] ico = ReadEmbeddedBytes("ui.favicon.ico");
                        resp.StatusCode = 200;
                        resp.ContentType = "image/x-icon";
                        resp.ContentLength64 = ico.Length;
                        resp.OutputStream.Write(ico, 0, ico.Length);
                        resp.Close();
                        return;
                    }
                    if (path == "/api/system")
                    {
                        bool force = string.Equals(req.QueryString["refresh"], "1", StringComparison.OrdinalIgnoreCase);
                        WriteJsonResponse(resp, 200, _telemetry.GetSystemSnapshot(force));
                        return;
                    }
                    if (path == "/api/telemetry")
                    {
                        WriteJsonResponse(resp, 200, _telemetry.GetLiveSample(_runner));
                        return;
                    }
                    if (path == "/api/inventory")
                    {
                        bool forceInv = string.Equals(req.QueryString["refresh"], "1", StringComparison.OrdinalIgnoreCase);
                        WriteJsonResponse(resp, 200, _telemetry.GetDeepInventory(forceInv));
                        return;
                    }
                    if (path == "/api/physical-sensors")
                    {
                        WriteJsonResponse(resp, 200, _telemetry.ProbePhysicalSensors(_runner));
                        return;
                    }
                    if (path == "/api/network")
                    {
                        WriteJsonResponse(resp, 200, _network.GetNetworkSnapshot());
                        return;
                    }
                    if (path == "/api/benchcheck")
                    {
                        WriteJsonResponse(resp, 200, _kit.LoadBenchChecklist());
                        return;
                    }
                    if (path == "/api/kit")
                    {
                        WriteJsonResponse(resp, 200, _kit.GetKitStatus());
                        return;
                    }
                    if (path == "/api/config")
                    {
                        WriteJsonResponse(resp, 200, _kit.LoadConfig());
                        return;
                    }
                    if (path == "/api/reports")
                    {
                        WriteJsonResponse(resp, 200, _kit.ListReports());
                        return;
                    }
                    if (path == "/api/job/status")
                    {
                        int sinceId = 0;
                        int.TryParse(req.QueryString["sinceId"], out sinceId);
                        WriteJsonResponse(resp, 200, _runner.GetStatus(sinceId));
                        return;
                    }
                    if (path.StartsWith("/reports/", StringComparison.OrdinalIgnoreCase))
                    {
                        ServeReportFile(resp, path.Substring("/reports/".Length));
                        return;
                    }

                    WriteJsonError(resp, 404, "Endpoint nao encontrado.");
                    return;
                }

                if (method == "POST")
                {
                    string hdrToken = req.Headers["X-Fury-Token"];
                    if (!FixedTimeEquals(hdrToken, _token))
                    {
                        WriteJsonError(resp, 403, "Token de sessao ausente ou invalido.");
                        return;
                    }

                    Dictionary<string, object> body = ReadJsonBody(req);

                    if (path == "/api/ping")
                    {
                        _lastUiPingUtc = DateTime.UtcNow;
                        _uiEverConnected = true;
                        Dictionary<string, object> ok = new Dictionary<string, object>();
                        ok["ok"] = true;
                        WriteJsonResponse(resp, 200, ok);
                        return;
                    }
                    if (path == "/api/config")
                    {
                        WriteJsonResponse(resp, 200, _kit.SaveConfig(body));
                        return;
                    }
                    if (path == "/api/webhook/test")
                    {
                        string url = GetBodyStr(body, "webhookUrl");
                        if (string.IsNullOrEmpty(url)) url = GetBodyStr(body, "WebhookUrl");
                        WriteJsonResponse(resp, 200, _kit.TestWebhook(url));
                        return;
                    }
                    if (path == "/api/network/test")
                    {
                        WriteJsonResponse(resp, 200, _network.RunQualityTest());
                        return;
                    }
                    if (path == "/api/benchcheck")
                    {
                        WriteJsonResponse(resp, 200, _kit.SaveBenchChecklist(body));
                        return;
                    }
                    if (path == "/api/job/start")
                    {
                        string jobType = GetBodyStr(body, "jobType");
                        if (string.Equals(jobType, "prep", StringComparison.OrdinalIgnoreCase))
                        {
                            string acao = GetBodyStr(body, "acao");
                            WriteJsonResponse(resp, 200, _runner.StartPrep(acao, body));
                        }
                        else
                        {
                            WriteJsonResponse(resp, 200, _runner.StartBenchmark(body));
                        }
                        return;
                    }
                    if (path == "/api/job/stop")
                    {
                        WriteJsonResponse(resp, 200, _runner.StopCurrentJob());
                        return;
                    }
                    if (path == "/api/action")
                    {
                        WriteJsonResponse(resp, 200, ExecuteDesktopAction(body));
                        return;
                    }
                    if (path == "/api/shutdown")
                    {
                        Dictionary<string, object> bye = new Dictionary<string, object>();
                        bye["ok"] = true;
                        WriteJsonResponse(resp, 200, bye);
                        RequestShutdown();
                        return;
                    }

                    WriteJsonError(resp, 404, "Endpoint POST nao encontrado.");
                    return;
                }

                WriteJsonError(resp, 405, "Metodo HTTP nao suportado.");
            }
            catch (Exception ex)
            {
                try { WriteJsonError(resp, 500, ex.Message); } catch { }
            }
        }

        private static Dictionary<string, object> ExecuteDesktopAction(Dictionary<string, object> body)
        {
            string action = GetBodyStr(body, "action").ToLowerInvariant();
            Dictionary<string, object> res = new Dictionary<string, object>();

            if (action == "open_results")
            {
                string dir = Path.Combine(_kitRoot, "resultados");
                if (!Directory.Exists(dir)) Directory.CreateDirectory(dir);
                Process.Start("explorer.exe", "\"" + dir + "\"");
                res["ok"] = true;
                res["message"] = "Pasta de resultados aberta no Explorador.";
                return res;
            }
            if (action == "open_report_external")
            {
                string file = Path.GetFileName(GetBodyStr(body, "file"));
                string full = Path.Combine(Path.Combine(_kitRoot, "resultados"), file);
                if (!string.IsNullOrEmpty(file) && File.Exists(full))
                {
                    Process.Start(new ProcessStartInfo(full) { UseShellExecute = true });
                    res["ok"] = true;
                    res["message"] = "Relatorio aberto no navegador padrao.";
                    return res;
                }
                res["ok"] = false;
                res["error"] = "Arquivo de relatorio nao encontrado.";
                return res;
            }
            if (action == "open_furmark")
            {
                string gui = Path.Combine(_kitRoot, @"ferramentas\FurMark\FurMark_GUI.exe");
                string cli = Path.Combine(_kitRoot, @"ferramentas\FurMark\furmark.exe");
                string target = File.Exists(gui) ? gui : (File.Exists(cli) ? cli : "");
                if (!string.IsNullOrEmpty(target))
                {
                    Process.Start(new ProcessStartInfo(target) { WorkingDirectory = Path.GetDirectoryName(target), UseShellExecute = true });
                    res["ok"] = true;
                    res["message"] = "FurMark 2 iniciado.";
                    return res;
                }
                res["ok"] = false;
                res["error"] = "FurMark 2 nao localizado em ferramentas\\FurMark.";
                return res;
            }
            if (action == "open_lhm")
            {
                string exe = Path.Combine(_kitRoot, @"ferramentas\LibreHardwareMonitor\LibreHardwareMonitor.exe");
                if (File.Exists(exe))
                {
                    Process.Start(new ProcessStartInfo(exe) { WorkingDirectory = Path.GetDirectoryName(exe), UseShellExecute = true });
                    res["ok"] = true;
                    res["message"] = "LibreHardwareMonitor iniciado.";
                    return res;
                }
                res["ok"] = false;
                res["error"] = "LibreHardwareMonitor nao localizado em ferramentas\\LibreHardwareMonitor.";
                return res;
            }
            if (action == "elevate_admin")
            {
                if (_runner.IsRunning)
                {
                    res["ok"] = false;
                    res["error"] = "Interrompa ou conclua o ensaio em andamento antes de elevar privilegios.";
                    return res;
                }
                try
                {
                    string selfExe = Assembly.GetExecutingAssembly().Location;
                    ProcessStartInfo psi = new ProcessStartInfo(selfExe);
                    psi.WorkingDirectory = _kitRoot;
                    psi.UseShellExecute = true;
                    psi.Verb = "runas";
                    Process.Start(psi);
                    res["ok"] = true;
                    res["restarting"] = true;
                    Thread delayedExit = new Thread(delegate()
                    {
                        Thread.Sleep(450);
                        RequestShutdown();
                    });
                    delayedExit.IsBackground = true;
                    delayedExit.Start();
                    return res;
                }
                catch (Exception ex)
                {
                    res["ok"] = false;
                    res["error"] = "Elevacao para Administrador cancelada: " + ex.Message;
                    return res;
                }
            }

            res["ok"] = false;
            res["error"] = "Acao desconhecida: " + action;
            return res;
        }

        private static void ServeReportFile(HttpListenerResponse resp, string rawFile)
        {
            string decoded = Uri.UnescapeDataString(rawFile ?? "").Trim();
            if (string.IsNullOrEmpty(decoded) ||
                decoded.Contains("..") ||
                decoded.Contains("/") ||
                decoded.Contains("\\") ||
                decoded.Contains(":") ||
                decoded.IndexOfAny(Path.GetInvalidFileNameChars()) >= 0)
            {
                WriteJsonError(resp, 400, "Nome de relatorio invalido.");
                return;
            }

            string ext = Path.GetExtension(decoded).ToLowerInvariant();
            if (ext != ".html" && ext != ".csv")
            {
                WriteJsonError(resp, 403, "Tipo de arquivo nao permitido.");
                return;
            }

            string resDir = Path.GetFullPath(Path.Combine(_kitRoot, "resultados"));
            string target = Path.GetFullPath(Path.Combine(resDir, decoded));
            if (!target.StartsWith(resDir + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase))
            {
                WriteJsonError(resp, 403, "Acesso negado.");
                return;
            }

            if (!File.Exists(target))
            {
                WriteJsonError(resp, 404, "Relatorio nao encontrado.");
                return;
            }

            byte[] data = File.ReadAllBytes(target);
            resp.StatusCode = 200;
            resp.ContentType = ext == ".html" ? "text/html; charset=utf-8" : "text/csv; charset=utf-8";
            resp.Headers["Cache-Control"] = "no-store";
            resp.ContentLength64 = data.Length;
            resp.OutputStream.Write(data, 0, data.Length);
            resp.Close();
        }

        private static void SetupTrayIcon()
        {
            _trayIcon = new NotifyIcon();
            try
            {
                _trayIcon.Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
            }
            catch
            {
                _trayIcon.Icon = SystemIcons.Application;
            }
            _trayIcon.Text = "FURYBENCH PRO";
            _trayIcon.Visible = true;

            ContextMenuStrip menu = new ContextMenuStrip();
            menu.Items.Add("Abrir FURYBENCH PRO", null, delegate(object s, EventArgs e) { LaunchAppWindow(); });
            menu.Items.Add("Abrir Pasta de Laudos", null, delegate(object s, EventArgs e)
            {
                string dir = Path.Combine(_kitRoot, "resultados");
                if (!Directory.Exists(dir)) Directory.CreateDirectory(dir);
                Process.Start("explorer.exe", "\"" + dir + "\"");
            });
            menu.Items.Add(new ToolStripSeparator());
            menu.Items.Add("Encerrar Aplicativo", null, delegate(object s, EventArgs e) { RequestShutdown(); });
            _trayIcon.ContextMenuStrip = menu;
            _trayIcon.DoubleClick += delegate(object s, EventArgs e) { LaunchAppWindow(); };
        }

        private static void LaunchAppWindow()
        {
            string url = _baseUrl;
            string edge = FindBrowserExe(new string[]
            {
                @"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
                @"C:\Program Files\Microsoft\Edge\Application\msedge.exe"
            });
            string chrome = FindBrowserExe(new string[]
            {
                @"C:\Program Files\Google\Chrome\Application\chrome.exe",
                @"C:\Program Files (x86)\Google\Chrome\Application\chrome.exe"
            });

            string browser = !string.IsNullOrEmpty(edge) ? edge : chrome;
            if (!string.IsNullOrEmpty(browser))
            {
                if (string.IsNullOrEmpty(_edgeProfileDir))
                {
                    _edgeProfileDir = Path.Combine(Path.GetTempPath(), "FuryBenchApp_" + Process.GetCurrentProcess().Id.ToString(CultureInfo.InvariantCulture));
                }
                if (!Directory.Exists(_edgeProfileDir)) Directory.CreateDirectory(_edgeProfileDir);

                string args = string.Format(
                    "--app=\"{0}\" --user-data-dir=\"{1}\" --window-size=1340,860 --no-first-run --no-default-browser-check --disable-features=msEdgeSidebarV2",
                    url, _edgeProfileDir);

                try
                {
                    ProcessStartInfo psi = new ProcessStartInfo(browser, args);
                    psi.UseShellExecute = false;
                    _browserProc = Process.Start(psi);
                    _lastUiPingUtc = DateTime.UtcNow;
                    return;
                }
                catch { }
            }

            try
            {
                Process.Start(new ProcessStartInfo(url) { UseShellExecute = true });
                _lastUiPingUtc = DateTime.UtcNow;
            }
            catch { }
        }

        private static void WatchdogWorker()
        {
            bool balloonShown = false;
            Thread.Sleep(2500);
            while (!_shuttingDown)
            {
                Thread.Sleep(1000);
                if (_shuttingDown) break;

                bool procAlive = false;
                if (_browserProc != null)
                {
                    try { procAlive = !_browserProc.HasExited; }
                    catch { procAlive = false; }
                }

                double pingAgeSec = (DateTime.UtcNow - _lastUiPingUtc).TotalSeconds;
                bool uiAlive = procAlive || (_uiEverConnected && pingAgeSec < 12.0);

                if (!uiAlive && (_browserProc != null || _uiEverConnected))
                {
                    if (_runner.IsRunning)
                    {
                        if (!balloonShown && _trayIcon != null)
                        {
                            balloonShown = true;
                            try
                            {
                                _trayIcon.ShowBalloonTip(4000, "FURYBENCH PRO", "Ensaio em execucao em segundo plano. Clique no icone para reabrir o painel.", ToolTipIcon.Info);
                            }
                            catch { }
                        }
                    }
                    else
                    {
                        RequestShutdown();
                        break;
                    }
                }
                else
                {
                    balloonShown = false;
                }
            }
        }

        private static void RequestShutdown()
        {
            _shuttingDown = true;
            if (_trayIcon != null)
            {
                try { _trayIcon.Visible = false; } catch { }
            }
            if (_trayCtx != null)
            {
                try { _trayCtx.ExitThread(); } catch { }
            }
        }

        private static void StopServerAndCleanup()
        {
            _shuttingDown = true;
            if (_runner != null && _runner.IsRunning)
            {
                try { _runner.StopCurrentJob(); } catch { }
            }
            if (_browserProc != null)
            {
                try
                {
                    if (!_browserProc.HasExited) _browserProc.CloseMainWindow();
                }
                catch { }
            }
            if (_listener != null)
            {
                try { _listener.Stop(); _listener.Close(); } catch { }
                _listener = null;
            }
            if (_telemetry != null)
            {
                try { _telemetry.Dispose(); } catch { }
            }
            if (_trayIcon != null)
            {
                try { _trayIcon.Visible = false; _trayIcon.Dispose(); } catch { }
                _trayIcon = null;
            }

            if (!string.IsNullOrEmpty(_edgeProfileDir) && Directory.Exists(_edgeProfileDir))
            {
                for (int i = 0; i < 10; i++)
                {
                    try
                    {
                        Directory.Delete(_edgeProfileDir, true);
                        break;
                    }
                    catch
                    {
                        Thread.Sleep(500);
                    }
                }
            }
        }

        private static int ExecuteSelfTest(string outPath)
        {
            try
            {
                // 1. Testa GET /
                string html = HttpGetText(_baseUrl);
                if (!html.Contains("FURYBENCH PRO") || !html.Contains(_token))
                {
                    throw new InvalidOperationException("GET / nao retornou HTML esperado com token de sessao.");
                }

                // 2. Testa endpoints GET de API
                Dictionary<string, object> sys = _json.Deserialize<Dictionary<string, object>>(HttpGetText(_baseUrl + "api/system"));
                Dictionary<string, object> tel = _json.Deserialize<Dictionary<string, object>>(HttpGetText(_baseUrl + "api/telemetry"));
                Dictionary<string, object> inv = _json.Deserialize<Dictionary<string, object>>(HttpGetText(_baseUrl + "api/inventory"));
                Dictionary<string, object> net = _json.Deserialize<Dictionary<string, object>>(HttpGetText(_baseUrl + "api/network"));
                Dictionary<string, object> bchk = _json.Deserialize<Dictionary<string, object>>(HttpGetText(_baseUrl + "api/benchcheck"));
                Dictionary<string, object> kit = _json.Deserialize<Dictionary<string, object>>(HttpGetText(_baseUrl + "api/kit"));
                Dictionary<string, object> cfg = _json.Deserialize<Dictionary<string, object>>(HttpGetText(_baseUrl + "api/config"));
                Dictionary<string, object> rep = _json.Deserialize<Dictionary<string, object>>(HttpGetText(_baseUrl + "api/reports"));

                // 3. Verifica bloqueio CSRF 403 em POST sem X-Fury-Token
                int statusNoToken = PostExpectStatus(_baseUrl + "api/config", null, "{}");
                if (statusNoToken != 403)
                {
                    throw new InvalidOperationException(string.Format("Esperado HTTP 403 sem X-Fury-Token, obtido {0}.", statusNoToken));
                }

                // 4. Verifica POST autenticado em /api/ping
                int statusPing = PostExpectStatus(_baseUrl + "api/ping", _token, "{}");
                if (statusPing != 200)
                {
                    throw new InvalidOperationException(string.Format("Esperado HTTP 200 em /api/ping autenticado, obtido {0}.", statusPing));
                }

                Dictionary<string, object> sysRam = sys["ram"] as Dictionary<string, object>;
                Dictionary<string, object> invProd = inv["product"] as Dictionary<string, object>;
                Dictionary<string, object> invMem = inv["memory"] as Dictionary<string, object>;
                System.Collections.IList invMons = inv["monitors"] as System.Collections.IList;
                System.Collections.IList invSlots = invMem != null ? (invMem["slots"] as System.Collections.IList) : null;
                Dictionary<string, object> netPrimary = net["primary"] as Dictionary<string, object>;

                Dictionary<string, object> summary = new Dictionary<string, object>();
                summary["status"] = "APP_SELF_TEST_OK";
                summary["product"] = "FURYBENCH PRO";
                summary["baseUrl"] = _baseUrl;
                summary["appMode"] = sys["appMode"];
                summary["detectedStation"] = sys["detectedStation"];
                summary["isAdmin"] = sys["isAdmin"];
                summary["csrf403Verified"] = true;
                summary["ping200Verified"] = true;
                summary["cpuPct"] = tel["cpuPct"];
                summary["cpuClockGhz"] = tel["cpuClockGhz"];
                summary["ramInstalledGb"] = sysRam != null ? sysRam["installedGb"] : tel["ramInstalledGb"];
                summary["ramUsableGb"] = sysRam != null ? sysRam["totalGb"] : tel["ramTotalGb"];
                summary["ramUsedPct"] = tel["ramPct"];
                summary["serviceTag"] = invProd != null ? invProd["serviceTag"] : "N/D";
                summary["slotCount"] = invSlots != null ? invSlots.Count : 0;
                summary["freeSlots"] = invMem != null ? invMem["freeSlots"] : 0;
                summary["monitorCount"] = invMons != null ? invMons.Count : 0;
                summary["netSpeedMbps"] = netPrimary != null ? netPrimary["speedMbps"] : 0;
                summary["benchCheckSummary"] = bchk["summary"];
                summary["toolsReady"] = kit["toolsReady"];
                summary["heavyCount"] = kit["heavyCount"];
                summary["configEffectivePath"] = cfg["effectivePath"];
                summary["reportCount"] = rep["reportCount"];

                string jsonText = _json.Serialize(summary);
                if (!string.IsNullOrEmpty(outPath))
                {
                    File.WriteAllText(outPath, jsonText, new UTF8Encoding(false));
                }
                Console.WriteLine("APP_SELF_TEST_OK " + jsonText);
                return 0;
            }
            catch (Exception ex)
            {
                string err = "APP_SELF_TEST_FAIL: " + ex.Message;
                if (!string.IsNullOrEmpty(outPath))
                {
                    try { File.WriteAllText(outPath, err, new UTF8Encoding(false)); } catch { }
                }
                Console.Error.WriteLine(err);
                return 1;
            }
        }

        private static string HttpGetText(string url)
        {
            HttpWebRequest req = (HttpWebRequest)WebRequest.Create(url);
            req.Method = "GET";
            req.Timeout = 10000;
            using (HttpWebResponse resp = (HttpWebResponse)req.GetResponse())
            using (StreamReader sr = new StreamReader(resp.GetResponseStream(), Encoding.UTF8))
            {
                return sr.ReadToEnd();
            }
        }

        private static int PostExpectStatus(string url, string token, string jsonBody)
        {
            byte[] bytes = Encoding.UTF8.GetBytes(jsonBody ?? "{}");
            HttpWebRequest req = (HttpWebRequest)WebRequest.Create(url);
            req.Method = "POST";
            req.Timeout = 5000;
            req.ContentType = "application/json; charset=utf-8";
            req.ContentLength = bytes.Length;
            if (!string.IsNullOrEmpty(token)) req.Headers["X-Fury-Token"] = token;
            using (Stream st = req.GetRequestStream()) st.Write(bytes, 0, bytes.Length);
            try
            {
                using (HttpWebResponse resp = (HttpWebResponse)req.GetResponse())
                {
                    return (int)resp.StatusCode;
                }
            }
            catch (WebException wex)
            {
                HttpWebResponse err = wex.Response as HttpWebResponse;
                if (err != null) return (int)err.StatusCode;
                return 0;
            }
        }

        private static string FindBrowserExe(string[] candidates)
        {
            for (int i = 0; i < candidates.Length; i++)
            {
                if (File.Exists(candidates[i])) return candidates[i];
            }
            return "";
        }

        private static string ReadEmbeddedText(string name)
        {
            byte[] bytes = ReadEmbeddedBytes(name);
            return Encoding.UTF8.GetString(bytes);
        }

        private static byte[] ReadEmbeddedBytes(string name)
        {
            Assembly asm = Assembly.GetExecutingAssembly();
            using (Stream st = asm.GetManifestResourceStream(name))
            {
                if (st == null) throw new FileNotFoundException("Recurso embutido nao encontrado: " + name);
                using (MemoryStream ms = new MemoryStream())
                {
                    byte[] buf = new byte[16384];
                    int read;
                    while ((read = st.Read(buf, 0, buf.Length)) > 0) ms.Write(buf, 0, read);
                    return ms.ToArray();
                }
            }
        }

        private static Dictionary<string, object> ReadJsonBody(HttpListenerRequest req)
        {
            if (req.InputStream == null) return new Dictionary<string, object>();
            using (StreamReader sr = new StreamReader(req.InputStream, Encoding.UTF8))
            {
                string raw = sr.ReadToEnd();
                if (string.IsNullOrEmpty(raw.Trim())) return new Dictionary<string, object>();
                Dictionary<string, object> res = _json.Deserialize<Dictionary<string, object>>(raw);
                return res ?? new Dictionary<string, object>();
            }
        }

        private static string GetBodyStr(Dictionary<string, object> body, string key)
        {
            if (body == null) return "";
            object v;
            if (body.TryGetValue(key, out v) && v != null) return v.ToString();
            return "";
        }

        private static void WriteJsonResponse(HttpListenerResponse resp, int statusCode, object obj)
        {
            WriteTextResponse(resp, statusCode, "application/json; charset=utf-8", _json.Serialize(obj), true);
        }

        private static void WriteJsonError(HttpListenerResponse resp, int statusCode, string msg)
        {
            Dictionary<string, object> err = new Dictionary<string, object>();
            err["ok"] = false;
            err["error"] = msg;
            WriteJsonResponse(resp, statusCode, err);
        }

        private static void WriteTextResponse(HttpListenerResponse resp, int statusCode, string contentType, string body, bool noStore)
        {
            byte[] data = Encoding.UTF8.GetBytes(body ?? "");
            resp.StatusCode = statusCode;
            resp.ContentType = contentType;
            if (noStore) resp.Headers["Cache-Control"] = "no-store";
            resp.ContentLength64 = data.Length;
            resp.OutputStream.Write(data, 0, data.Length);
            resp.Close();
        }

        private static string GenerateSessionToken()
        {
            byte[] bytes = new byte[16];
            using (RNGCryptoServiceProvider rng = new RNGCryptoServiceProvider())
            {
                rng.GetBytes(bytes);
            }
            StringBuilder sb = new StringBuilder(32);
            for (int i = 0; i < bytes.Length; i++) sb.Append(bytes[i].ToString("x2", CultureInfo.InvariantCulture));
            return sb.ToString();
        }

        private static bool FixedTimeEquals(string a, string b)
        {
            if (a == null || b == null || a.Length != b.Length) return false;
            int diff = 0;
            for (int i = 0; i < a.Length; i++) diff |= (a[i] ^ b[i]);
            return diff == 0;
        }
    }
}
