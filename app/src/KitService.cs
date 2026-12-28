using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Net;
using System.Text;
using System.Web.Script.Serialization;
using Microsoft.Win32;

namespace FuryBenchApp
{
    public sealed class KitService
    {
        private readonly string _kitRoot;
        private readonly string _scriptsDir;
        private readonly string _resDir;
        private readonly JavaScriptSerializer _json = new JavaScriptSerializer();

        public KitService(string kitRoot)
        {
            _kitRoot = kitRoot;
            _scriptsDir = Path.Combine(kitRoot, "scripts");
            _resDir = Path.Combine(kitRoot, "resultados");
            _json.MaxJsonLength = 8 * 1024 * 1024;
        }

        public static string GetAppDataConfigPath()
        {
            string appData = Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData);
            return Path.Combine(Path.Combine(appData, "FURYBENCH PRO"), "furybench_config.json");
        }

        public string GetPrimaryConfigPath()
        {
            return Path.Combine(_scriptsDir, "furybench_config.json");
        }

        public string GetExistingConfigPath()
        {
            string p1 = GetPrimaryConfigPath();
            if (File.Exists(p1)) return p1;
            string p2 = Path.Combine(_kitRoot, "furybench_config.json");
            if (File.Exists(p2)) return p2;
            string p3 = GetAppDataConfigPath();
            if (File.Exists(p3)) return p3;
            return p1;
        }

        public static bool TestPawnIoInstalled()
        {
            try
            {
                string pf = Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles);
                if (!string.IsNullOrEmpty(pf) && File.Exists(Path.Combine(pf, @"PawnIO\PawnIO.sys"))) return true;
                string pf64 = Environment.GetEnvironmentVariable("ProgramW6432");
                if (!string.IsNullOrEmpty(pf64) && File.Exists(Path.Combine(pf64, @"PawnIO\PawnIO.sys"))) return true;
                string winDir = Environment.GetFolderPath(Environment.SpecialFolder.Windows);
                if (!string.IsNullOrEmpty(winDir) && File.Exists(Path.Combine(winDir, @"System32\drivers\PawnIO.sys"))) return true;
                using (RegistryKey k = Registry.LocalMachine.OpenSubKey(@"SYSTEM\CurrentControlSet\Services\PawnIO"))
                {
                    if (k != null) return true;
                }
            }
            catch { }
            return false;
        }

        public Dictionary<string, object> GetKitStatus()
        {
            string furCli = Path.Combine(_kitRoot, @"ferramentas\FurMark\furmark.exe");
            string furGui = Path.Combine(_kitRoot, @"ferramentas\FurMark\FurMark_GUI.exe");
            string lhmDll = Path.Combine(_kitRoot, @"ferramentas\LibreHardwareMonitor\LibreHardwareMonitorLib.dll");
            string lhmExe = Path.Combine(_kitRoot, @"ferramentas\LibreHardwareMonitor\LibreHardwareMonitor.exe");

            bool furOk = File.Exists(furCli);
            bool furGuiOk = File.Exists(furGui);
            bool lhmOk = File.Exists(lhmDll);
            bool lhmExeOk = File.Exists(lhmExe);
            bool pawnOk = TestPawnIoInstalled();

            string arqDir = Path.Combine(_kitRoot, "arquivos_pesados");
            string csvP = Path.Combine(arqDir, @"01_planilhas_e_dados\dados_vendas_2M_linhas.csv");
            string jsonlP = Path.Combine(arqDir, @"04_dev_banco_e_compactacao\dataset_logs_json_250MB.jsonl");
            string zipP = Path.Combine(arqDir, @"04_dev_banco_e_compactacao\projeto_dev_15000_arquivos.zip");
            string tifP = Path.Combine(arqDir, @"02_design_imagem_e_video\imagem_ultra_alta_res_12000x8000.tif");
            string mp4P = Path.Combine(arqDir, @"02_design_imagem_e_video\video_4k_60fps_alto_bitrate.mp4");
            string binP = Path.Combine(arqDir, @"02_design_imagem_e_video\video_4k_streaming_pesado_270MB.bin");

            bool coreOk = File.Exists(csvP) && File.Exists(jsonlP) && File.Exists(zipP) && File.Exists(tifP) && (File.Exists(mp4P) || File.Exists(binP));

            string[] candidates = new string[]
            {
                csvP,
                Path.Combine(arqDir, @"01_planilhas_e_dados\planilha_financeira_pesada.xlsx"),
                tifP,
                Path.Combine(arqDir, @"02_design_imagem_e_video\arte_vetorial_complexa_100k_objetos.svg"),
                Path.Combine(arqDir, @"02_design_imagem_e_video\catalogo_pesado_50_paginas_alta_res.pdf"),
                Path.Combine(arqDir, @"03_3d_arquitetura_e_cad\modelo_3d_alta_densidade_1_5M_triangulos.stl"),
                Path.Combine(arqDir, @"03_3d_arquitetura_e_cad\cena_arquitetura_complexa.obj"),
                Path.Combine(arqDir, @"03_3d_arquitetura_e_cad\planta_industrial_pesada_200k_entidades.dxf"),
                jsonlP,
                zipP,
                Path.Combine(arqDir, @"04_dev_banco_e_compactacao\banco_erp_empresa.sqlite")
            };

            int cnt = 0;
            for (int i = 0; i < candidates.Length; i++)
            {
                if (FileIsValid(candidates[i])) cnt++;
            }
            if (FileIsValid(mp4P) || FileIsValid(binP)) cnt++;

            long totalBytes = 0;
            if (Directory.Exists(arqDir))
            {
                try
                {
                    string[] files = Directory.GetFiles(arqDir, "*", SearchOption.AllDirectories);
                    for (int i = 0; i < files.Length; i++)
                    {
                        try { totalBytes += new FileInfo(files[i]).Length; } catch { }
                    }
                }
                catch { }
            }
            double heavyGb = Math.Round(totalBytes / (1024.0 * 1024.0 * 1024.0), 2);

            bool hasDashboard = File.Exists(Path.Combine(_resDir, "DASHBOARD_FURYBENCH.html"));
            int reportCount = 0;
            if (Directory.Exists(_resDir))
            {
                try
                {
                    string[] htmls = Directory.GetFiles(_resDir, "*.html", SearchOption.TopDirectoryOnly);
                    for (int i = 0; i < htmls.Length; i++)
                    {
                        if (!string.Equals(Path.GetFileName(htmls[i]), "DASHBOARD_FURYBENCH.html", StringComparison.OrdinalIgnoreCase))
                        {
                            reportCount++;
                        }
                    }
                }
                catch { }
            }

            Dictionary<string, object> res = new Dictionary<string, object>();
            res["furInstalled"] = furOk;
            res["furGuiInstalled"] = furGuiOk;
            res["lhmInstalled"] = lhmOk;
            res["lhmGuiInstalled"] = lhmExeOk;
            res["toolsReady"] = (furOk && lhmOk);
            res["pawnIoInstalled"] = pawnOk;
            res["coreHeavyOk"] = coreOk;
            res["heavyCount"] = cnt;
            res["heavyGb"] = heavyGb;
            res["hasDashboard"] = hasDashboard;
            res["reportCount"] = reportCount;
            res["configPath"] = GetExistingConfigPath();
            return res;
        }

        public Dictionary<string, object> LoadConfig()
        {
            Dictionary<string, object> res = new Dictionary<string, object>();
            res["tecnicoPadrao"] = "";
            res["pastaCentral"] = "";
            res["webhookUrl"] = "";
            res["urlPesados"] = "";
            res["alertarSempre"] = false;

            string chosen = GetExistingConfigPath();
            res["effectivePath"] = chosen;

            if (File.Exists(chosen))
            {
                try
                {
                    string raw = File.ReadAllText(chosen, Encoding.UTF8);
                    Dictionary<string, object> map = _json.Deserialize<Dictionary<string, object>>(raw);
                    if (map != null)
                    {
                        res["tecnicoPadrao"] = PickString(map, "TecnicoPadrao", "tecnicoPadrao");
                        res["pastaCentral"] = PickString(map, "PastaCentral", "pastaCentral");
                        res["webhookUrl"] = PickString(map, "WebhookUrl", "webhookUrl");
                        res["urlPesados"] = PickString(map, "UrlPesados", "urlPesados");
                        res["alertarSempre"] = PickBool(map, "AlertarSempre", "alertarSempre");
                    }
                }
                catch { }
            }
            return res;
        }

        public Dictionary<string, object> SaveConfig(Dictionary<string, object> payload)
        {
            Dictionary<string, object> diskObj = new Dictionary<string, object>();
            diskObj["TecnicoPadrao"] = PickString(payload, "TecnicoPadrao", "tecnicoPadrao").Trim();
            diskObj["PastaCentral"] = PickString(payload, "PastaCentral", "pastaCentral").Trim();
            diskObj["WebhookUrl"] = PickString(payload, "WebhookUrl", "webhookUrl").Trim();
            diskObj["UrlPesados"] = PickString(payload, "UrlPesados", "urlPesados").Trim();
            diskObj["AlertarSempre"] = PickBool(payload, "AlertarSempre", "alertarSempre");

            string jsonOut = FormatPrettyJson(diskObj);
            Encoding utf8Bom = new UTF8Encoding(true);

            string primaryPath = GetPrimaryConfigPath();
            string savedPath = primaryPath;
            bool fallbackUsed = false;

            try
            {
                if (!Directory.Exists(_scriptsDir)) Directory.CreateDirectory(_scriptsDir);
                File.WriteAllText(primaryPath, jsonOut, utf8Bom);
            }
            catch (Exception ex)
            {
                if (ex is UnauthorizedAccessException || ex is IOException)
                {
                    string appPath = GetAppDataConfigPath();
                    string dir = Path.GetDirectoryName(appPath);
                    if (!Directory.Exists(dir)) Directory.CreateDirectory(dir);
                    File.WriteAllText(appPath, jsonOut, utf8Bom);
                    savedPath = appPath;
                    fallbackUsed = true;
                }
                else
                {
                    throw;
                }
            }

            Dictionary<string, object> res = new Dictionary<string, object>();
            res["ok"] = true;
            res["savedPath"] = savedPath;
            res["fallbackUsed"] = fallbackUsed;
            res["message"] = fallbackUsed
                ? string.Format("Configuracao gravada em perfil do usuario ({0}).", savedPath)
                : "Configuracoes gravadas em scripts\\furybench_config.json.";
            return res;
        }

        public Dictionary<string, object> ListReports()
        {
            bool hasDashboard = File.Exists(Path.Combine(_resDir, "DASHBOARD_FURYBENCH.html"));
            string csvPath = Path.Combine(_resDir, "comparativo_maquinas.csv");
            bool hasCsv = File.Exists(csvPath);

            Dictionary<string, Dictionary<string, string>> csvByFile = new Dictionary<string, Dictionary<string, string>>(StringComparer.OrdinalIgnoreCase);
            if (hasCsv)
            {
                try
                {
                    string[] lines = File.ReadAllLines(csvPath, Encoding.UTF8);
                    if (lines.Length >= 2)
                    {
                        string[] headers = lines[0].Split(';');
                        Dictionary<string, int> colIdx = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase);
                        for (int i = 0; i < headers.Length; i++)
                        {
                            string h = headers[i].Trim();
                            if (!colIdx.ContainsKey(h)) colIdx[h] = i;
                        }
                        int idxRel = colIdx.ContainsKey("Relatorio_HTML") ? colIdx["Relatorio_HTML"] : -1;
                        if (idxRel >= 0)
                        {
                            for (int r = 1; r < lines.Length; r++)
                            {
                                if (string.IsNullOrEmpty(lines[r].Trim())) continue;
                                string[] cols = lines[r].Split(';');
                                if (idxRel < cols.Length)
                                {
                                    string relFile = cols[idxRel].Trim();
                                    if (!string.IsNullOrEmpty(relFile))
                                    {
                                        Dictionary<string, string> meta = new Dictionary<string, string>();
                                        meta["dataHora"] = GetCol(cols, colIdx, "Data_Hora");
                                        meta["maquina"] = GetCol(cols, colIdx, "Maquina");
                                        meta["tipoEstacao"] = GetCol(cols, colIdx, "Tipo_Estacao");
                                        meta["modo"] = GetCol(cols, colIdx, "Modo_Teste");
                                        meta["scoreGeral"] = GetCol(cols, colIdx, "Score_Geral");
                                        meta["notaCorp"] = GetCol(cols, colIdx, "Nota_Corporativo");
                                        meta["patrimonio"] = GetCol(cols, colIdx, "Patrimonio");
                                        meta["setor"] = GetCol(cols, colIdx, "Setor");
                                        meta["tecnico"] = GetCol(cols, colIdx, "Tecnico");
                                        meta["statusTermico"] = GetCol(cols, colIdx, "Status_Termico");
                                        meta["win7dStatus"] = GetCol(cols, colIdx, "Win7d_Status");
                                        csvByFile[relFile] = meta;
                                    }
                                }
                            }
                        }
                    }
                }
                catch { }
            }

            List<Dictionary<string, object>> items = new List<Dictionary<string, object>>();
            if (Directory.Exists(_resDir))
            {
                try
                {
                    DirectoryInfo di = new DirectoryInfo(_resDir);
                    FileInfo[] files = di.GetFiles("*.html", SearchOption.TopDirectoryOnly);
                    Array.Sort(files, delegate(FileInfo a, FileInfo b)
                    {
                        return b.LastWriteTimeUtc.CompareTo(a.LastWriteTimeUtc);
                    });

                    for (int i = 0; i < files.Length; i++)
                    {
                        FileInfo fi = files[i];
                        if (string.Equals(fi.Name, "DASHBOARD_FURYBENCH.html", StringComparison.OrdinalIgnoreCase)) continue;

                        Dictionary<string, object> item = new Dictionary<string, object>();
                        item["fileName"] = fi.Name;
                        item["sizeKb"] = (int)Math.Max(1, Math.Round(fi.Length / 1024.0));
                        item["modifiedLocal"] = fi.LastWriteTime.ToString("dd/MM/yyyy HH:mm:ss", CultureInfo.InvariantCulture);

                        Dictionary<string, string> meta;
                        if (csvByFile.TryGetValue(fi.Name, out meta))
                        {
                            item["maquina"] = meta["maquina"];
                            item["tipoEstacao"] = meta["tipoEstacao"];
                            item["modo"] = meta["modo"];
                            item["scoreGeral"] = meta["scoreGeral"];
                            item["patrimonio"] = meta["patrimonio"];
                            item["statusTermico"] = meta["statusTermico"];
                            item["win7dStatus"] = meta["win7dStatus"];
                            item["dataHora"] = meta["dataHora"];
                        }
                        else
                        {
                            item["maquina"] = Environment.MachineName;
                            item["tipoEstacao"] = "-";
                            item["modo"] = "Laudo";
                            item["scoreGeral"] = "-";
                            item["patrimonio"] = "";
                            item["statusTermico"] = "-";
                            item["win7dStatus"] = "-";
                            item["dataHora"] = item["modifiedLocal"];
                        }
                        items.Add(item);
                    }
                }
                catch { }
            }

            Dictionary<string, object> res = new Dictionary<string, object>();
            res["hasDashboard"] = hasDashboard;
            res["dashboardFile"] = "DASHBOARD_FURYBENCH.html";
            res["hasCsv"] = hasCsv;
            res["reportCount"] = items.Count;
            res["reports"] = items;
            return res;
        }

        public Dictionary<string, object> TestWebhook(string url)
        {
            Dictionary<string, object> res = new Dictionary<string, object>();
            if (string.IsNullOrEmpty(url) || string.IsNullOrEmpty(url.Trim()))
            {
                res["ok"] = false;
                res["statusCode"] = 0;
                res["message"] = "Informe uma URL de Webhook antes de executar o teste.";
                return res;
            }

            url = url.Trim();
            Uri parsed;
            if (!Uri.TryCreate(url, UriKind.Absolute, out parsed) ||
                (parsed.Scheme != Uri.UriSchemeHttp && parsed.Scheme != Uri.UriSchemeHttps))
            {
                res["ok"] = false;
                res["statusCode"] = 0;
                res["message"] = "URL invalida. Utilize o formato http:// ou https://.";
                return res;
            }

            try
            {
                ServicePointManager.SecurityProtocol = (SecurityProtocolType)3072;
                Dictionary<string, object> payload = new Dictionary<string, object>();
                string msg = string.Format("[FURYBENCH PRO] Validacao de integracao Webhook confirmada na estacao {0}.", Environment.MachineName);
                payload["content"] = msg;
                payload["text"] = msg;
                payload["evento"] = "teste_webhook";
                payload["maquina"] = Environment.MachineName;

                byte[] bytes = Encoding.UTF8.GetBytes(_json.Serialize(payload));
                HttpWebRequest req = (HttpWebRequest)WebRequest.Create(parsed);
                req.Method = "POST";
                req.Timeout = 10000;
                req.ReadWriteTimeout = 10000;
                req.ContentType = "application/json; charset=utf-8";
                req.ContentLength = bytes.Length;

                using (Stream st = req.GetRequestStream())
                {
                    st.Write(bytes, 0, bytes.Length);
                }
                using (HttpWebResponse resp = (HttpWebResponse)req.GetResponse())
                {
                    res["ok"] = ((int)resp.StatusCode >= 200 && (int)resp.StatusCode < 300);
                    res["statusCode"] = (int)resp.StatusCode;
                    res["message"] = string.Format("Integracao Webhook validada com exito (HTTP {0}).", (int)resp.StatusCode);
                    return res;
                }
            }
            catch (WebException wex)
            {
                int code = 0;
                HttpWebResponse errResp = wex.Response as HttpWebResponse;
                if (errResp != null) code = (int)errResp.StatusCode;
                res["ok"] = false;
                res["statusCode"] = code;
                res["message"] = string.Format("Falha na comunicacao com o Webhook: {0}", wex.Message);
                return res;
            }
            catch (Exception ex)
            {
                res["ok"] = false;
                res["statusCode"] = 0;
                res["message"] = string.Format("Falha na comunicacao com o Webhook: {0}", ex.Message);
                return res;
            }
        }

        private static bool FileIsValid(string path)
        {
            try
            {
                return File.Exists(path) && (new FileInfo(path).Length > 1024);
            }
            catch
            {
                return false;
            }
        }

        private static string GetCol(string[] cols, Dictionary<string, int> idxMap, string key)
        {
            int idx;
            if (idxMap.TryGetValue(key, out idx) && idx >= 0 && idx < cols.Length)
            {
                return cols[idx].Trim();
            }
            return "";
        }

        private static string PickString(Dictionary<string, object> map, string k1, string k2)
        {
            if (map == null) return "";
            object v;
            if (map.TryGetValue(k1, out v) && v != null) return v.ToString();
            if (map.TryGetValue(k2, out v) && v != null) return v.ToString();
            return "";
        }

        private static bool PickBool(Dictionary<string, object> map, string k1, string k2)
        {
            if (map == null) return false;
            object v = null;
            if (!map.TryGetValue(k1, out v)) map.TryGetValue(k2, out v);
            if (v is bool) return (bool)v;
            if (v != null)
            {
                bool b;
                if (bool.TryParse(v.ToString(), out b)) return b;
            }
            return false;
        }

        public static string GetBenchChecklistPath()
        {
            return Path.Combine(Path.GetTempPath(), "furybench_benchcheck.json");
        }

        public Dictionary<string, object> LoadBenchChecklist()
        {
            Dictionary<string, object> res = new Dictionary<string, object>();
            res["cam"] = "pending";
            res["mic"] = "pending";
            res["audio"] = "pending";
            res["screen"] = "pending";
            res["kbd"] = "pending";
            res["updatedAt"] = "";
            res["summary"] = "0/5 itens validados";

            string path = GetBenchChecklistPath();
            if (File.Exists(path))
            {
                try
                {
                    string raw = File.ReadAllText(path, Encoding.UTF8);
                    Dictionary<string, object> map = _json.Deserialize<Dictionary<string, object>>(raw);
                    if (map != null)
                    {
                        foreach (string k in new string[] { "cam", "mic", "audio", "screen", "kbd", "updatedAt", "summary" })
                        {
                            string val = PickString(map, k, k);
                            if (!string.IsNullOrEmpty(val)) res[k] = val;
                        }
                    }
                }
                catch { }
            }
            return res;
        }

        public Dictionary<string, object> SaveBenchChecklist(Dictionary<string, object> payload)
        {
            string[] keys = new string[] { "cam", "mic", "audio", "screen", "kbd" };
            int done = 0;
            int passed = 0;
            int failed = 0;
            Dictionary<string, object> disk = new Dictionary<string, object>();
            for (int i = 0; i < keys.Length; i++)
            {
                string val = PickString(payload, keys[i], keys[i]).ToLowerInvariant();
                if (val != "ok" && val != "fail") val = "pending";
                disk[keys[i]] = val;
                if (val != "pending") done++;
                if (val == "ok") passed++;
                if (val == "fail") failed++;
            }
            string nowStr = DateTime.Now.ToString("dd/MM/yyyy HH:mm:ss", CultureInfo.InvariantCulture);
            string summary = string.Format("{0}/5 validados ({1} aprovados, {2} reprovados)", done, passed, failed);
            disk["updatedAt"] = nowStr;
            disk["summary"] = summary;

            string path = GetBenchChecklistPath();
            File.WriteAllText(path, FormatPrettyJson(disk), new UTF8Encoding(true));

            Dictionary<string, object> res = new Dictionary<string, object>(disk);
            res["ok"] = true;
            res["savedPath"] = path;
            res["message"] = "Checklist de bancada salvo e vinculado ao proximo laudo.";
            return res;
        }

        private string FormatPrettyJson(Dictionary<string, object> dict)
        {
            StringBuilder sb = new StringBuilder();
            sb.AppendLine("{");
            int idx = 0;
            int total = dict.Count;
            foreach (KeyValuePair<string, object> kv in dict)
            {
                idx++;
                sb.Append("  \"");
                sb.Append(kv.Key);
                sb.Append("\": ");
                if (kv.Value is bool)
                {
                    sb.Append(((bool)kv.Value) ? "true" : "false");
                }
                else
                {
                    sb.Append(_json.Serialize(kv.Value != null ? kv.Value.ToString() : ""));
                }
                if (idx < total) sb.Append(",");
                sb.AppendLine();
            }
            sb.Append("}");
            return sb.ToString();
        }
    }
}
