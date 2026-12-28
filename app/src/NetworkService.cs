using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using Microsoft.Win32;

namespace FuryBenchApp
{
    public sealed class NetworkService
    {
        public Dictionary<string, object> GetNetworkSnapshot()
        {
            List<Dictionary<string, object>> activeAdapters = new List<Dictionary<string, object>>();
            List<Dictionary<string, object>> vpns = new List<Dictionary<string, object>>();
            Dictionary<string, object> primary = null;

            try
            {
                NetworkInterface[] all = NetworkInterface.GetAllNetworkInterfaces();
                for (int i = 0; i < all.Length; i++)
                {
                    NetworkInterface ni = all[i];
                    string name = ni.Name ?? "";
                    string desc = ni.Description ?? "";
                    string combined = name + " " + desc;

                    if (ni.NetworkInterfaceType == NetworkInterfaceType.Loopback ||
                        ni.NetworkInterfaceType == NetworkInterfaceType.Tunnel)
                    {
                        if (Regex.IsMatch(combined, @"Forti|AnyConnect|Cisco|GlobalProtect|PAN-GP|OpenVPN|WireGuard|NordLynx|Tailscale|ZeroTier|TAP-Windows|Wintun|Pulse Secure|Check Point|VPN", RegexOptions.IgnoreCase))
                        {
                            vpns.Add(MakeVpnItem(name, desc, ni.OperationalStatus == OperationalStatus.Up));
                        }
                        continue;
                    }

                    if (Regex.IsMatch(combined, @"Forti|AnyConnect|Cisco|GlobalProtect|PAN-GP|OpenVPN|WireGuard|NordLynx|Tailscale|ZeroTier|TAP-Windows|Wintun|Pulse Secure|Check Point|\bVPN\b", RegexOptions.IgnoreCase))
                    {
                        vpns.Add(MakeVpnItem(name, desc, ni.OperationalStatus == OperationalStatus.Up));
                    }

                    if (ni.OperationalStatus != OperationalStatus.Up) continue;
                    if (Regex.IsMatch(desc, @"VirtualBox|VMware|Hyper-V|vEthernet|Loopback|Bluetooth", RegexOptions.IgnoreCase)) continue;

                    IPInterfaceProperties props = ni.GetIPProperties();
                    string ipv4 = "";
                    for (int u = 0; u < props.UnicastAddresses.Count; u++)
                    {
                        UnicastIPAddressInformation ua = props.UnicastAddresses[u];
                        if (ua.Address.AddressFamily == AddressFamily.InterNetwork)
                        {
                            ipv4 = ua.Address.ToString();
                            break;
                        }
                    }

                    string gateway = "";
                    for (int g = 0; g < props.GatewayAddresses.Count; g++)
                    {
                        GatewayIPAddressInformation ga = props.GatewayAddresses[g];
                        if (ga.Address.AddressFamily == AddressFamily.InterNetwork)
                        {
                            gateway = ga.Address.ToString();
                            break;
                        }
                    }

                    List<string> dnsList = new List<string>();
                    for (int d = 0; d < props.DnsAddresses.Count; d++)
                    {
                        IPAddress da = props.DnsAddresses[d];
                        if (da.AddressFamily == AddressFamily.InterNetwork) dnsList.Add(da.ToString());
                    }

                    // Velocidade decimal SI (1000 Mbps = 1 Gbps)
                    double speedMbps = ni.Speed > 0 ? Math.Round(ni.Speed / 1000000.0, 0) : 0.0;
                    string mac = FormatMac(ni.GetPhysicalAddress());
                    string kind = ni.NetworkInterfaceType == NetworkInterfaceType.Wireless80211 ? "Wi-Fi" :
                                  (ni.NetworkInterfaceType == NetworkInterfaceType.Ethernet ? "Ethernet" : ni.NetworkInterfaceType.ToString());

                    Dictionary<string, object> item = new Dictionary<string, object>();
                    item["name"] = name;
                    item["description"] = desc;
                    item["type"] = kind;
                    item["speedMbps"] = speedMbps;
                    item["macAddress"] = mac;
                    item["ipv4"] = ipv4;
                    item["gateway"] = gateway;
                    item["dnsServers"] = string.Join(", ", dnsList.ToArray());
                    item["hasGateway"] = !string.IsNullOrEmpty(gateway);

                    activeAdapters.Add(item);
                    if (primary == null || (!string.IsNullOrEmpty(gateway) && !GetBool(primary, "hasGateway")))
                    {
                        primary = item;
                    }
                }
            }
            catch { }

            Dictionary<string, object> proxyObj = ReadProxySettings();
            Dictionary<string, object> wifiObj = ProbeWifiInterfaces();

            Dictionary<string, object> res = new Dictionary<string, object>();
            res["primary"] = primary;
            res["adapters"] = activeAdapters;
            res["vpns"] = vpns;
            res["proxy"] = proxyObj;
            res["wifi"] = wifiObj;
            return res;
        }

        public Dictionary<string, object> RunQualityTest()
        {
            string gatewayIp = "";
            try
            {
                NetworkInterface[] all = NetworkInterface.GetAllNetworkInterfaces();
                for (int i = 0; i < all.Length && string.IsNullOrEmpty(gatewayIp); i++)
                {
                    if (all[i].OperationalStatus != OperationalStatus.Up) continue;
                    IPInterfaceProperties props = all[i].GetIPProperties();
                    for (int g = 0; g < props.GatewayAddresses.Count; g++)
                    {
                        if (props.GatewayAddresses[g].Address.AddressFamily == AddressFamily.InterNetwork)
                        {
                            gatewayIp = props.GatewayAddresses[g].Address.ToString();
                            break;
                        }
                    }
                }
            }
            catch { }

            Dictionary<string, object> gwStats = !string.IsNullOrEmpty(gatewayIp)
                ? PingSeries(gatewayIp, 6)
                : EmptyPingResult("Nenhum gateway ativo", 0);

            string extTarget = "1.1.1.1";
            Dictionary<string, object> extStats = PingSeries(extTarget, 6);
            if ((int)extStats["received"] == 0)
            {
                Dictionary<string, object> fallbackStats = PingSeries("8.8.8.8", 4);
                if ((int)fallbackStats["received"] > 0)
                {
                    extTarget = "8.8.8.8";
                    extStats = fallbackStats;
                }
            }

            double dnsMs = MeasureDnsResolutionMs();

            double gwLoss = Convert.ToDouble(gwStats["lossPct"], CultureInfo.InvariantCulture);
            double extLoss = Convert.ToDouble(extStats["lossPct"], CultureInfo.InvariantCulture);
            double gwJit = Convert.ToDouble(gwStats["jitterMs"], CultureInfo.InvariantCulture);
            double extJit = Convert.ToDouble(extStats["jitterMs"], CultureInfo.InvariantCulture);

            string verdict = "QUALIDADE OTIMA";
            string verdictStatus = "ok";
            if (gwLoss >= 20.0 || extLoss >= 20.0 || (int)extStats["received"] == 0)
            {
                verdict = "CRITICO: PERDA DE PACOTES OU SEM ACESSO EXTERNO";
                verdictStatus = "err";
            }
            else if (gwLoss > 0.0 || extLoss > 0.0 || gwJit >= 8.0 || extJit >= 15.0)
            {
                verdict = "ATENCAO: JITTER OU OSCILACAO DETECTADA";
                verdictStatus = "warn";
            }

            Dictionary<string, object> res = new Dictionary<string, object>();
            res["gatewayIp"] = string.IsNullOrEmpty(gatewayIp) ? "N/D" : gatewayIp;
            res["gateway"] = gwStats;
            res["externalIp"] = extTarget;
            res["external"] = extStats;
            res["dnsLookupMs"] = dnsMs;
            res["verdict"] = verdict;
            res["verdictStatus"] = verdictStatus;
            res["testedAt"] = DateTime.Now.ToString("dd/MM/yyyy HH:mm:ss", CultureInfo.InvariantCulture);
            return res;
        }

        private static Dictionary<string, object> PingSeries(string host, int count)
        {
            List<double> rtts = new List<double>();
            int sent = 0;
            int received = 0;

            using (Ping ping = new Ping())
            {
                for (int i = 0; i < count; i++)
                {
                    sent++;
                    try
                    {
                        PingReply rep = ping.Send(host, 1400);
                        if (rep != null && rep.Status == IPStatus.Success)
                        {
                            received++;
                            rtts.Add((double)rep.RoundtripTime);
                        }
                    }
                    catch { }
                    if (i + 1 < count) Thread.Sleep(90);
                }
            }

            double lossPct = sent > 0 ? Math.Round(((double)(sent - received) / sent) * 100.0, 1) : 100.0;
            double avgMs = -1.0;
            double minMs = -1.0;
            double maxMs = -1.0;
            double jitterMs = 0.0;

            if (rtts.Count > 0)
            {
                double sum = 0.0;
                minMs = rtts[0];
                maxMs = rtts[0];
                for (int i = 0; i < rtts.Count; i++)
                {
                    sum += rtts[i];
                    if (rtts[i] < minMs) minMs = rtts[i];
                    if (rtts[i] > maxMs) maxMs = rtts[i];
                }
                avgMs = Math.Round(sum / rtts.Count, 1);

                if (rtts.Count >= 2)
                {
                    double diffSum = 0.0;
                    for (int i = 1; i < rtts.Count; i++)
                    {
                        diffSum += Math.Abs(rtts[i] - rtts[i - 1]);
                    }
                    jitterMs = Math.Round(diffSum / (rtts.Count - 1), 1);
                }
            }

            Dictionary<string, object> res = new Dictionary<string, object>();
            res["host"] = host;
            res["sent"] = sent;
            res["received"] = received;
            res["lossPct"] = lossPct;
            res["avgMs"] = avgMs;
            res["minMs"] = minMs;
            res["maxMs"] = maxMs;
            res["jitterMs"] = jitterMs;
            return res;
        }

        private static Dictionary<string, object> EmptyPingResult(string host, int sent)
        {
            Dictionary<string, object> res = new Dictionary<string, object>();
            res["host"] = host;
            res["sent"] = sent;
            res["received"] = 0;
            res["lossPct"] = 100.0;
            res["avgMs"] = -1.0;
            res["minMs"] = -1.0;
            res["maxMs"] = -1.0;
            res["jitterMs"] = 0.0;
            return res;
        }

        private static double MeasureDnsResolutionMs()
        {
            string[] hosts = new string[] { "www.microsoft.com", "dns.google" };
            for (int i = 0; i < hosts.Length; i++)
            {
                try
                {
                    Stopwatch sw = Stopwatch.StartNew();
                    IPHostEntry entry = Dns.GetHostEntry(hosts[i]);
                    sw.Stop();
                    if (entry != null && entry.AddressList != null && entry.AddressList.Length > 0)
                    {
                        return Math.Round(sw.Elapsed.TotalMilliseconds, 1);
                    }
                }
                catch { }
            }
            return -1.0;
        }

        private static Dictionary<string, object> ProbeWifiInterfaces()
        {
            Dictionary<string, object> w = new Dictionary<string, object>();
            w["hardwarePresent"] = false;
            w["connected"] = false;
            w["ssid"] = "-";
            w["bssid"] = "-";
            w["radioType"] = "-";
            w["band"] = "N/D";
            w["bandAlert"] = false;
            w["channel"] = 0;
            w["signalPct"] = -1;
            w["rxMbps"] = 0;
            w["txMbps"] = 0;
            w["note"] = "Nenhuma interface Wi-Fi detectada neste computador (somente conexao cabeada).";

            try
            {
                ProcessStartInfo psi = new ProcessStartInfo("netsh.exe", "wlan show interfaces");
                psi.UseShellExecute = false;
                psi.CreateNoWindow = true;
                psi.RedirectStandardOutput = true;
                psi.RedirectStandardError = true;
                psi.StandardOutputEncoding = Encoding.UTF8;
                string raw = "";
                using (Process p = Process.Start(psi))
                {
                    raw = p.StandardOutput.ReadToEnd();
                    p.WaitForExit(2500);
                }

                if (string.IsNullOrEmpty(raw)) return w;
                string lower = raw.ToLowerInvariant();
                if (lower.Contains("no wireless interface") || lower.Contains("nenhuma interface sem fio"))
                {
                    return w;
                }

                w["hardwarePresent"] = true;
                string stateVal = ExtractNetshVal(raw, new string[] { "State", "Estado" });
                bool isConn = stateVal.IndexOf("connected", StringComparison.OrdinalIgnoreCase) >= 0 ||
                              stateVal.IndexOf("conectado", StringComparison.OrdinalIgnoreCase) >= 0;

                if (!isConn || stateVal.IndexOf("disconnected", StringComparison.OrdinalIgnoreCase) >= 0 ||
                    stateVal.IndexOf("desconectado", StringComparison.OrdinalIgnoreCase) >= 0)
                {
                    w["connected"] = false;
                    w["note"] = "Adaptador Wi-Fi presente, porem desconectado no momento.";
                    return w;
                }

                w["connected"] = true;
                w["ssid"] = ExtractNetshVal(raw, new string[] { "SSID" });
                w["bssid"] = ExtractNetshVal(raw, new string[] { "AP BSSID", "BSSID" });

                string radioRaw = ExtractNetshVal(raw, new string[] { "Radio type", "Tipo de rádio", "Tipo de radio" });
                w["radioType"] = MapWifiStandard(radioRaw);

                string chStr = ExtractNetshVal(raw, new string[] { "Channel", "Canal" });
                int ch = 0;
                int.TryParse(Regex.Replace(chStr, @"[^\d]", ""), out ch);
                w["channel"] = ch;

                string band = "N/D";
                bool bandAlert = false;
                if (ch >= 1 && ch <= 14)
                {
                    band = "2,4 GHz";
                    bandAlert = true;
                }
                else if (ch >= 32)
                {
                    band = "5 GHz / 6 GHz";
                }
                w["band"] = band;
                w["bandAlert"] = bandAlert;

                string sigStr = ExtractNetshVal(raw, new string[] { "Signal", "Sinal" });
                int sigPct = -1;
                Match ms = Regex.Match(sigStr, @"(\d+)");
                if (ms.Success) int.TryParse(ms.Groups[1].Value, out sigPct);
                w["signalPct"] = sigPct;

                w["rxMbps"] = ParseFirstInt(ExtractNetshVal(raw, new string[] { "Receive rate (Mbps)", "Taxa de recepção (Mbps)", "Taxa de recepcao (Mbps)" }));
                w["txMbps"] = ParseFirstInt(ExtractNetshVal(raw, new string[] { "Transmit rate (Mbps)", "Taxa de transmissão (Mbps)", "Taxa de transmissao (Mbps)" }));

                w["note"] = bandAlert
                    ? "Atencao: estacao conectada na banda 2,4 GHz (maior suscetibilidade a interferencias). Priorize rede 5 GHz."
                    : string.Format("Conexao Wi-Fi operando em {0} (Canal {1}) com sinal de {2}%.", band, ch, sigPct >= 0 ? sigPct.ToString(CultureInfo.InvariantCulture) : "N/D");
            }
            catch (Exception ex)
            {
                w["note"] = "Nao foi possivel consultar interface Wi-Fi: " + ex.Message;
            }
            return w;
        }

        private static string ExtractNetshVal(string raw, string[] keys)
        {
            string[] lines = raw.Split(new char[] { '\r', '\n' }, StringSplitOptions.RemoveEmptyEntries);
            for (int i = 0; i < lines.Length; i++)
            {
                int colon = lines[i].IndexOf(':');
                if (colon <= 0) continue;
                string left = lines[i].Substring(0, colon).Trim();
                for (int k = 0; k < keys.Length; k++)
                {
                    if (string.Equals(left, keys[k], StringComparison.OrdinalIgnoreCase))
                    {
                        return lines[i].Substring(colon + 1).Trim();
                    }
                }
            }
            return "";
        }

        private static string MapWifiStandard(string raw)
        {
            if (string.IsNullOrEmpty(raw)) return "N/D";
            if (raw.IndexOf("802.11be", StringComparison.OrdinalIgnoreCase) >= 0) return "Wi-Fi 7 (802.11be)";
            if (raw.IndexOf("802.11ax", StringComparison.OrdinalIgnoreCase) >= 0) return "Wi-Fi 6 / 6E (802.11ax)";
            if (raw.IndexOf("802.11ac", StringComparison.OrdinalIgnoreCase) >= 0) return "Wi-Fi 5 (802.11ac)";
            if (raw.IndexOf("802.11n", StringComparison.OrdinalIgnoreCase) >= 0) return "Wi-Fi 4 (802.11n)";
            return raw;
        }

        private static Dictionary<string, object> ReadProxySettings()
        {
            Dictionary<string, object> p = new Dictionary<string, object>();
            p["enabled"] = false;
            p["server"] = "";
            p["pacUrl"] = "";
            p["summary"] = "Conexao Direta (Sem Proxy)";

            try
            {
                using (RegistryKey k = Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\Internet Settings"))
                {
                    if (k != null)
                    {
                        object en = k.GetValue("ProxyEnable");
                        bool isOn = (en != null && Convert.ToInt32(en, CultureInfo.InvariantCulture) != 0);
                        string srv = k.GetValue("ProxyServer") != null ? k.GetValue("ProxyServer").ToString() : "";
                        string pac = k.GetValue("AutoConfigURL") != null ? k.GetValue("AutoConfigURL").ToString() : "";
                        p["enabled"] = isOn;
                        p["server"] = srv;
                        p["pacUrl"] = pac;
                        if (isOn && !string.IsNullOrEmpty(srv))
                        {
                            p["summary"] = "Proxy Manual: " + srv;
                        }
                        else if (!string.IsNullOrEmpty(pac))
                        {
                            p["summary"] = "Script PAC: " + pac;
                        }
                    }
                }
            }
            catch { }
            return p;
        }

        private static Dictionary<string, object> MakeVpnItem(string name, string desc, bool connected)
        {
            Dictionary<string, object> d = new Dictionary<string, object>();
            d["name"] = name;
            d["description"] = desc;
            d["connected"] = connected;
            d["status"] = connected ? "Conectada" : "Instalada (Desconectada)";
            return d;
        }

        private static string FormatMac(PhysicalAddress addr)
        {
            if (addr == null) return "N/D";
            byte[] b = addr.GetAddressBytes();
            if (b == null || b.Length == 0) return "N/D";
            StringBuilder sb = new StringBuilder();
            for (int i = 0; i < b.Length; i++)
            {
                if (i > 0) sb.Append(':');
                sb.Append(b[i].ToString("X2", CultureInfo.InvariantCulture));
            }
            return sb.ToString();
        }

        private static int ParseFirstInt(string s)
        {
            if (string.IsNullOrEmpty(s)) return 0;
            Match m = Regex.Match(s, @"(\d+)");
            int v = 0;
            if (m.Success) int.TryParse(m.Groups[1].Value, out v);
            return v;
        }

        private static bool GetBool(Dictionary<string, object> d, string k)
        {
            object v;
            return d != null && d.TryGetValue(k, out v) && v is bool && (bool)v;
        }
    }
}
