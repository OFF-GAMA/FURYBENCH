using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;

namespace FuryBenchApp
{
    public sealed class JobRunner
    {
        private sealed class LogEntry
        {
            public int Id;
            public string Ts;
            public string Level;
            public string Text;
        }

        private readonly string _kitRoot;
        private readonly object _lock = new object();
        private readonly List<LogEntry> _logs = new List<LogEntry>();

        private Process _proc;
        private int _jobSeq;
        private int _lineSeq;
        private bool _running;
        private bool _stoppedByUser;
        private int _exitCode = -1;
        private string _jobKind = "";
        private string _jobTitle = "";
        private string _phase = "Aguardando inicio";
        private int _progressPct;
        private DateTime _startUtc;
        private DateTime _endUtc;
        private string _reportFile = "";
        private bool _dashboardReady;
        private double _lastTempC = -1.0;
        private int _lastFanRpm = -1;
        private double _lastCpuWatts = -1.0;
        private double _lastGpuWatts = -1.0;

        public JobRunner(string kitRoot)
        {
            _kitRoot = kitRoot;
        }

        public bool IsRunning
        {
            get { lock (_lock) { return _running; } }
        }

        public double LastJobTempC
        {
            get { lock (_lock) { return _lastTempC; } }
        }

        public int LastJobFanRpm
        {
            get { lock (_lock) { return _lastFanRpm; } }
        }

        public double LastJobCpuWatts
        {
            get { lock (_lock) { return _lastCpuWatts; } }
        }

        public double LastJobGpuWatts
        {
            get { lock (_lock) { return _lastGpuWatts; } }
        }

        public Dictionary<string, object> StartBenchmark(Dictionary<string, object> p)
        {
            string benchScript = Path.Combine(_kitRoot, @"scripts\benchmark.ps1");
            if (!File.Exists(benchScript))
            {
                return ErrorResult("Modulo scripts\\benchmark.ps1 nao localizado.");
            }

            string tipoEstacao = SanitizeChoice(GetStr(p, "tipoEstacao", "Auto"), new string[] { "Auto", "Notebook", "Desktop" }, "Auto");
            string modoRaw = GetStr(p, "modo", "Corporativo");
            bool isRaioX = string.Equals(modoRaw, "Raio-X", StringComparison.OrdinalIgnoreCase) ||
                           string.Equals(modoRaw, "RaioX", StringComparison.OrdinalIgnoreCase);

            List<string> args = new List<string>();
            args.Add("-STA");
            args.Add("-NoProfile");
            args.Add("-ExecutionPolicy");
            args.Add("Bypass");
            args.Add("-File");
            args.Add(QuoteArg(benchScript));
            args.Add("-TipoEstacao");
            args.Add(tipoEstacao);
            args.Add("-NoBrowser");

            string title;
            if (isRaioX)
            {
                args.Add("-SomenteAuditoria");
                title = string.Format("Diagnostico Rapido Raio-X ({0})", tipoEstacao);
            }
            else
            {
                string modoNorm = string.Equals(modoRaw, "Pesado", StringComparison.OrdinalIgnoreCase) ? "Pesado" : "Corporativo";
                args.Add("-Modo");
                args.Add(modoNorm);

                int dur = GetInt(p, "duracaoMinutos", 0);
                if (dur > 0 && dur <= 120)
                {
                    args.Add("-DuracaoMinutos");
                    args.Add(dur.ToString(CultureInfo.InvariantCulture));
                }
                if (GetBool(p, "quick", false)) args.Add("-Quick");
                if (GetBool(p, "prepararTudo", false)) args.Add("-PrepararTudo");

                bool limpeza = GetBool(p, "limpeza", true);
                bool outrosUsuarios = GetBool(p, "outrosUsuarios", true);
                if (!limpeza) args.Add("-SemLimpeza");
                else if (!outrosUsuarios) args.Add("-SomenteUsuarioAtual");

                if (!GetBool(p, "altoDesempenho", true)) args.Add("-SemAltoDesempenho");
                if (!GetBool(p, "navegadorAbas", true)) args.Add("-SemNavegadorAbas");
                if (!GetBool(p, "furMarkOficial", true)) args.Add("-SemFurMarkOficial");

                title = string.Format("Protocolo {0} ({1})", modoNorm, tipoEstacao);
            }

            AddCommonArg(args, "-Patrimonio", GetStr(p, "patrimonio", ""));
            AddCommonArg(args, "-Setor", GetStr(p, "setor", ""));
            AddCommonArg(args, "-Tecnico", GetStr(p, "tecnico", ""));
            AddCommonArg(args, "-PastaCentral", GetStr(p, "pastaCentral", ""));
            AddCommonArg(args, "-WebhookUrl", GetStr(p, "webhookUrl", ""));
            AddCommonArg(args, "-UrlPesados", GetStr(p, "urlPesados", ""));
            if (GetBool(p, "alertarSempre", false)) args.Add("-AlertarSempre");

            return LaunchPowerShellJob(isRaioX ? "raiox" : "benchmark", title, args);
        }

        public Dictionary<string, object> StartPrep(string acao, Dictionary<string, object> cfg)
        {
            string prepScript = Path.Combine(_kitRoot, @"scripts\preparar_kit.ps1");
            if (!File.Exists(prepScript))
            {
                return ErrorResult("Modulo scripts\\preparar_kit.ps1 nao localizado.");
            }

            string acaoNorm = SanitizeChoice(acao, new string[] { "Tudo", "Ferramentas", "Pesados", "PawnIO", "CopiarLocal", "SomenteVerificar" }, "Tudo");
            List<string> args = new List<string>();
            args.Add("-NoProfile");
            args.Add("-ExecutionPolicy");
            args.Add("Bypass");
            args.Add("-File");
            args.Add(QuoteArg(prepScript));
            args.Add("-Acao");
            args.Add(acaoNorm);

            if (cfg != null)
            {
                AddCommonArg(args, "-PastaCentral", GetStr(cfg, "pastaCentral", GetStr(cfg, "PastaCentral", "")));
                AddCommonArg(args, "-UrlPesados", GetStr(cfg, "urlPesados", GetStr(cfg, "UrlPesados", "")));
            }

            string title = string.Format("Provisionamento do Kit ({0})", acaoNorm);
            return LaunchPowerShellJob("prep", title, args);
        }

        private Dictionary<string, object> LaunchPowerShellJob(string kind, string title, List<string> psArgs)
        {
            lock (_lock)
            {
                if (_running)
                {
                    return ErrorResult("Ja existe uma execucao em andamento. Aguarde a conclusao ou interrompa a tarefa atual.");
                }

                _logs.Clear();
                _jobSeq++;
                _lineSeq = 0;
                _running = true;
                _stoppedByUser = false;
                _exitCode = -1;
                _jobKind = kind;
                _jobTitle = title;
                _phase = "Inicializando motor PowerShell...";
                _progressPct = 4;
                _startUtc = DateTime.UtcNow;
                _endUtc = DateTime.MinValue;
                _reportFile = "";
                _dashboardReady = false;
                _lastTempC = -1.0;
                _lastFanRpm = -1;
                _lastCpuWatts = -1.0;
                _lastGpuWatts = -1.0;

                AppendLineLocked("sec", string.Format("Iniciando: {0}", title));
            }

            try
            {
                ProcessStartInfo psi = new ProcessStartInfo();
                psi.FileName = "powershell.exe";
                psi.Arguments = string.Join(" ", psArgs.ToArray());
                psi.WorkingDirectory = _kitRoot;
                psi.UseShellExecute = false;
                psi.CreateNoWindow = true;
                psi.RedirectStandardOutput = true;
                psi.RedirectStandardError = true;
                psi.StandardOutputEncoding = Encoding.UTF8;
                psi.StandardErrorEncoding = Encoding.UTF8;

                Process proc = new Process();
                proc.StartInfo = psi;
                proc.EnableRaisingEvents = true;

                int myJobId;
                lock (_lock) { myJobId = _jobSeq; _proc = proc; }

                proc.OutputDataReceived += delegate(object s, DataReceivedEventArgs e)
                {
                    if (e.Data != null) HandleProcessLine(myJobId, e.Data, false);
                };
                proc.ErrorDataReceived += delegate(object s, DataReceivedEventArgs e)
                {
                    if (e.Data != null) HandleProcessLine(myJobId, e.Data, true);
                };
                proc.Exited += delegate(object s, EventArgs e)
                {
                    HandleProcessExited(myJobId, proc);
                };

                proc.Start();
                proc.BeginOutputReadLine();
                proc.BeginErrorReadLine();

                Dictionary<string, object> ok = new Dictionary<string, object>();
                ok["ok"] = true;
                ok["jobId"] = myJobId;
                ok["jobKind"] = kind;
                ok["jobTitle"] = title;
                return ok;
            }
            catch (Exception ex)
            {
                lock (_lock)
                {
                    _running = false;
                    _exitCode = 1;
                    _phase = "Falha ao iniciar processo";
                    _endUtc = DateTime.UtcNow;
                    AppendLineLocked("err", "Erro ao iniciar powershell.exe: " + ex.Message);
                }
                return ErrorResult(ex.Message);
            }
        }

        public Dictionary<string, object> StopCurrentJob()
        {
            Process target = null;
            int pid = -1;
            lock (_lock)
            {
                if (!_running || _proc == null)
                {
                    Dictionary<string, object> none = new Dictionary<string, object>();
                    none["ok"] = true;
                    none["stopped"] = false;
                    none["message"] = "Nenhuma execucao ativa no momento.";
                    return none;
                }
                _stoppedByUser = true;
                target = _proc;
                try { pid = target.Id; } catch { pid = -1; }
                _phase = "Interrompendo processo a pedido do operador...";
                AppendLineLocked("warn", "Solicitacao de interrupcao recebida. Encerrando arvore de processos...");
            }

            if (pid > 0)
            {
                try
                {
                    ProcessStartInfo tk = new ProcessStartInfo("taskkill.exe", string.Format("/PID {0} /T /F", pid));
                    tk.UseShellExecute = false;
                    tk.CreateNoWindow = true;
                    tk.RedirectStandardOutput = true;
                    tk.RedirectStandardError = true;
                    using (Process kp = Process.Start(tk))
                    {
                        kp.WaitForExit(15000);
                    }
                }
                catch { }
            }

            if (target != null)
            {
                try { if (!target.HasExited) target.Kill(); } catch { }
            }

            Dictionary<string, object> res = new Dictionary<string, object>();
            res["ok"] = true;
            res["stopped"] = true;
            res["message"] = "Sinal de interrupcao enviado ao processo de ensaio.";
            return res;
        }

        public Dictionary<string, object> GetBriefStatus()
        {
            lock (_lock)
            {
                Dictionary<string, object> res = new Dictionary<string, object>();
                res["running"] = _running;
                res["jobId"] = _jobSeq;
                res["jobKind"] = _jobKind;
                res["jobTitle"] = _jobTitle;
                res["phase"] = _phase;
                res["progressPct"] = _progressPct;
                res["elapsedSec"] = GetElapsedSecondsLocked();
                return res;
            }
        }

        public Dictionary<string, object> GetStatus(int sinceId)
        {
            lock (_lock)
            {
                List<Dictionary<string, object>> delta = new List<Dictionary<string, object>>();
                for (int i = 0; i < _logs.Count; i++)
                {
                    LogEntry le = _logs[i];
                    if (le.Id > sinceId)
                    {
                        Dictionary<string, object> row = new Dictionary<string, object>();
                        row["id"] = le.Id;
                        row["ts"] = le.Ts;
                        row["level"] = le.Level;
                        row["text"] = le.Text;
                        delta.Add(row);
                    }
                }

                Dictionary<string, object> res = new Dictionary<string, object>();
                res["running"] = _running;
                res["jobId"] = _jobSeq;
                res["jobKind"] = _jobKind;
                res["jobTitle"] = _jobTitle;
                res["phase"] = _phase;
                res["progressPct"] = _progressPct;
                res["elapsedSec"] = GetElapsedSecondsLocked();
                res["exitCode"] = _exitCode;
                res["stoppedByUser"] = _stoppedByUser;
                res["reportFile"] = _reportFile;
                res["dashboardReady"] = _dashboardReady;
                res["lastTempC"] = _lastTempC;
                res["lastId"] = _lineSeq;
                res["lines"] = delta;
                return res;
            }
        }

        private void HandleProcessLine(int jobId, string rawLine, bool isStderr)
        {
            if (rawLine == null) return;
            string line = rawLine.TrimEnd('\r', '\n');
            if (string.IsNullOrEmpty(line.Trim()) && !isStderr) return;

            lock (_lock)
            {
                if (jobId != _jobSeq) return;

                string trimmed = line.Trim();
                string lvl = isStderr ? "err" : "info";
                if (!isStderr)
                {
                    if (trimmed.StartsWith("[OK]", StringComparison.OrdinalIgnoreCase)) lvl = "ok";
                    else if (trimmed.StartsWith("[AVISO]", StringComparison.OrdinalIgnoreCase)) lvl = "warn";
                    else if (trimmed.StartsWith("[ERRO]", StringComparison.OrdinalIgnoreCase)) lvl = "err";
                    else if (trimmed.StartsWith("[") && trimmed.EndsWith("]") && trimmed.IndexOf('/') > 0) lvl = "sec";
                }

                AppendLineLocked(lvl, line);

                // Atualiza fase e estimativa de progresso
                if (lvl == "sec" && trimmed.Length >= 4)
                {
                    string secText = trimmed.Substring(1, trimmed.Length - 2);
                    _phase = secText;
                    Match mp = Regex.Match(secText, @"^(\d+)/(\d+)");
                    if (mp.Success)
                    {
                        int cur;
                        int tot;
                        if (int.TryParse(mp.Groups[1].Value, out cur) && int.TryParse(mp.Groups[2].Value, out tot) && tot > 0)
                        {
                            int pct = 10 + (int)Math.Round(((double)cur / tot) * 82.0);
                            if (pct > _progressPct && pct < 96) _progressPct = pct;
                        }
                    }
                }

                // Captura arquivo HTML salvo
                Match mRep = Regex.Match(line, @"Relatorio HTML[^:]*salvo:\s*(.+)$", RegexOptions.IgnoreCase);
                if (mRep.Success)
                {
                    string full = mRep.Groups[1].Value.Trim();
                    _reportFile = Path.GetFileName(full);
                    if (_progressPct < 96) _progressPct = 96;
                }

                if (line.IndexOf("Dashboard Geral Offline atualizado:", StringComparison.OrdinalIgnoreCase) >= 0)
                {
                    _dashboardReady = true;
                    if (_progressPct < 98) _progressPct = 98;
                }

                // Captura temperatura, RPM e Watts reportados no log
                Match mTemp = Regex.Match(line, @"(?:Temp:|Pico Termico Medido\s*:|Temperatura\s*Max[^:]*:)\s*([0-9]+(?:[.,][0-9])?)\s*(?:C|°C)", RegexOptions.IgnoreCase);
                if (mTemp.Success)
                {
                    string num = mTemp.Groups[1].Value.Replace(',', '.');
                    double tc;
                    if (double.TryParse(num, NumberStyles.Any, CultureInfo.InvariantCulture, out tc) && tc >= 15.0 && tc <= 125.0)
                    {
                        _lastTempC = Math.Round(tc, 1);
                    }
                }
                Match mFan = Regex.Match(line, @"Fan:\s*(\d+)\s*RPM", RegexOptions.IgnoreCase);
                if (mFan.Success)
                {
                    int rpm;
                    if (int.TryParse(mFan.Groups[1].Value, out rpm) && rpm > 0) _lastFanRpm = rpm;
                }
                Match mCpuW = Regex.Match(line, @"CPU\s*([0-9]+(?:[.,][0-9])?)\s*W", RegexOptions.IgnoreCase);
                if (mCpuW.Success)
                {
                    double cw;
                    if (double.TryParse(mCpuW.Groups[1].Value.Replace(',', '.'), NumberStyles.Any, CultureInfo.InvariantCulture, out cw)) _lastCpuWatts = Math.Round(cw, 1);
                }
                Match mGpuW = Regex.Match(line, @"GPU\s*([0-9]+(?:[.,][0-9])?)\s*W", RegexOptions.IgnoreCase);
                if (mGpuW.Success)
                {
                    double gw;
                    if (double.TryParse(mGpuW.Groups[1].Value.Replace(',', '.'), NumberStyles.Any, CultureInfo.InvariantCulture, out gw)) _lastGpuWatts = Math.Round(gw, 1);
                }
            }
        }

        private void HandleProcessExited(int jobId, Process proc)
        {
            int code = 1;
            try { proc.WaitForExit(); code = proc.ExitCode; } catch { }

            lock (_lock)
            {
                if (jobId != _jobSeq) return;
                _running = false;
                _exitCode = code;
                _endUtc = DateTime.UtcNow;

                if (_stoppedByUser)
                {
                    _phase = "Execucao interrompida pelo operador";
                    AppendLineLocked("warn", "Execucao encerrada mediante interrupcao do operador.");
                }
                else if (code == 0)
                {
                    _progressPct = 100;
                    _phase = "Concluido com exito";
                    AppendLineLocked("ok", "Processo finalizado com exito (codigo 0).");
                }
                else
                {
                    _phase = string.Format("Encerrado com codigo {0}", code);
                    AppendLineLocked("err", string.Format("Processo finalizado com codigo de retorno {0}.", code));
                }

                try { proc.Dispose(); } catch { }
                if (object.ReferenceEquals(_proc, proc)) _proc = null;
            }
        }

        private void AppendLineLocked(string level, string text)
        {
            _lineSeq++;
            LogEntry e = new LogEntry();
            e.Id = _lineSeq;
            e.Ts = DateTime.Now.ToString("HH:mm:ss", CultureInfo.InvariantCulture);
            e.Level = level;
            e.Text = text;
            _logs.Add(e);
            if (_logs.Count > 4000)
            {
                _logs.RemoveRange(0, _logs.Count - 3500);
            }
        }

        private int GetElapsedSecondsLocked()
        {
            if (_startUtc == DateTime.MinValue) return 0;
            DateTime endRef = _running || _endUtc == DateTime.MinValue ? DateTime.UtcNow : _endUtc;
            return (int)Math.Max(0, Math.Round((endRef - _startUtc).TotalSeconds));
        }

        private static void AddCommonArg(List<string> args, string flag, string val)
        {
            if (string.IsNullOrEmpty(val)) return;
            string clean = val.Trim().Replace("\"", "").Replace("\r", "").Replace("\n", "");
            if (string.IsNullOrEmpty(clean)) return;
            args.Add(flag);
            args.Add(QuoteArg(clean));
        }

        private static string QuoteArg(string val)
        {
            return "\"" + val.Replace("\"", "") + "\"";
        }

        private static string SanitizeChoice(string val, string[] allowed, string fallback)
        {
            if (string.IsNullOrEmpty(val)) return fallback;
            for (int i = 0; i < allowed.Length; i++)
            {
                if (string.Equals(val.Trim(), allowed[i], StringComparison.OrdinalIgnoreCase)) return allowed[i];
            }
            return fallback;
        }

        private static string GetStr(Dictionary<string, object> p, string key, string def)
        {
            if (p == null) return def;
            object v;
            if (p.TryGetValue(key, out v) && v != null) return v.ToString();
            return def;
        }

        private static bool GetBool(Dictionary<string, object> p, string key, bool def)
        {
            if (p == null) return def;
            object v;
            if (!p.TryGetValue(key, out v) || v == null) return def;
            if (v is bool) return (bool)v;
            bool b;
            return bool.TryParse(v.ToString(), out b) ? b : def;
        }

        private static int GetInt(Dictionary<string, object> p, string key, int def)
        {
            if (p == null) return def;
            object v;
            if (!p.TryGetValue(key, out v) || v == null) return def;
            try { return Convert.ToInt32(v, CultureInfo.InvariantCulture); }
            catch { return def; }
        }

        private static Dictionary<string, object> ErrorResult(string msg)
        {
            Dictionary<string, object> d = new Dictionary<string, object>();
            d["ok"] = false;
            d["error"] = msg;
            return d;
        }
    }
}
