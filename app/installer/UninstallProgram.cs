using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Reflection;
using System.Security.Principal;
using System.Text;
using System.Threading;
using System.Web.Script.Serialization;
using System.Windows.Forms;
using Microsoft.Win32;

[assembly: AssemblyTitle("Desinstalador FURYBENCH PRO")]
[assembly: AssemblyProduct("FURYBENCH PRO")]
[assembly: AssemblyVersion("1.0.0.0")]
[assembly: AssemblyFileVersion("1.0.0.0")]

namespace FuryBenchInstaller
{
    internal sealed class UninstallForm : Form
    {
        private readonly string _installDir;
        private readonly Dictionary<string, object> _meta;
        private readonly CheckBox _chkKeepReports;
        private readonly Label _lblStatus;
        private readonly ProgressBar _prog;
        private readonly Button _btnUninstall;
        private readonly Button _btnClose;

        private static readonly Color BgCanvas = Color.FromArgb(0x0B, 0x1F, 0x17);
        private static readonly Color BgCard = Color.FromArgb(0x12, 0x2B, 0x21);
        private static readonly Color BgInteractive = Color.FromArgb(0x18, 0x38, 0x2B);
        private static readonly Color BgRecessed = Color.FromArgb(0x07, 0x16, 0x10);
        private static readonly Color TextPrimary = Color.FromArgb(0xE9, 0xF7, 0xD9);
        private static readonly Color TextMuted = Color.FromArgb(0x89, 0xAE, 0x9A);
        private static readonly Color AccentGold = Color.FromArgb(0xE8, 0xC1, 0x5A);
        private static readonly Color BorderColor = Color.FromArgb(0x3E, 0x6B, 0x55);
        private static readonly Color BorderInteractive = Color.FromArgb(0x74, 0x99, 0x86);

        public UninstallForm(string installDir, Dictionary<string, object> meta)
        {
            _installDir = installDir;
            _meta = meta;

            Text = "FURYBENCH PRO — Desinstalacao";
            Size = new Size(540, 340);
            FormBorderStyle = FormBorderStyle.FixedDialog;
            MaximizeBox = false;
            MinimizeBox = true;
            StartPosition = FormStartPosition.CenterScreen;
            BackColor = BgCanvas;
            ForeColor = TextPrimary;
            Font = new Font("Segoe UI", 9.5f);

            try { Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath); } catch { }

            Panel header = new Panel();
            header.Dock = DockStyle.Top;
            header.Height = 64;
            header.BackColor = BgRecessed;
            header.Paint += delegate(object s, PaintEventArgs e)
            {
                using (Pen p = new Pen(BorderColor)) e.Graphics.DrawLine(p, 0, header.Height - 1, header.Width, header.Height - 1);
            };

            Label lblEyebrow = new Label();
            lblEyebrow.Text = "DESINSTALADOR OFICIAL // FURYBENCH PRO";
            lblEyebrow.Font = new Font("Consolas", 8.5f, FontStyle.Bold);
            lblEyebrow.ForeColor = AccentGold;
            lblEyebrow.Location = new Point(20, 12);
            lblEyebrow.AutoSize = true;

            Label lblTitle = new Label();
            lblTitle.Text = "Remover FURYBENCH PRO desta estacao";
            lblTitle.Font = new Font("Segoe UI", 13f, FontStyle.Bold);
            lblTitle.ForeColor = TextPrimary;
            lblTitle.Location = new Point(18, 30);
            lblTitle.AutoSize = true;

            header.Controls.Add(lblEyebrow);
            header.Controls.Add(lblTitle);
            Controls.Add(header);

            Panel body = new Panel();
            body.Location = new Point(20, 80);
            body.Size = new Size(484, 165);
            body.BackColor = BgCard;
            body.Paint += delegate(object s, PaintEventArgs e)
            {
                using (Pen p = new Pen(BorderColor)) e.Graphics.DrawRectangle(p, 0, 0, body.Width - 1, body.Height - 1);
            };

            Label lblInfo = new Label();
            lblInfo.Text = "Diretorio de instalacao:\r\n" + installDir;
            lblInfo.Location = new Point(16, 16);
            lblInfo.Size = new Size(452, 42);
            lblInfo.ForeColor = TextPrimary;

            _chkKeepReports = new CheckBox();
            _chkKeepReports.Text = "Manter relatorios salvos em resultados\\";
            _chkKeepReports.Checked = true;
            _chkKeepReports.AutoSize = true;
            _chkKeepReports.Location = new Point(16, 68);
            _chkKeepReports.ForeColor = TextPrimary;

            _lblStatus = new Label();
            _lblStatus.Text = "Clique em Desinstalar para remover os arquivos e atalhos.";
            _lblStatus.Location = new Point(16, 102);
            _lblStatus.Size = new Size(452, 22);
            _lblStatus.ForeColor = TextMuted;

            _prog = new ProgressBar();
            _prog.Location = new Point(16, 128);
            _prog.Size = new Size(452, 18);
            _prog.Style = ProgressBarStyle.Continuous;

            body.Controls.Add(lblInfo);
            body.Controls.Add(_chkKeepReports);
            body.Controls.Add(_lblStatus);
            body.Controls.Add(_prog);
            Controls.Add(body);

            _btnUninstall = new Button();
            _btnUninstall.Text = "Desinstalar";
            _btnUninstall.Size = new Size(125, 34);
            _btnUninstall.Location = new Point(242, 258);
            _btnUninstall.FlatStyle = FlatStyle.Flat;
            _btnUninstall.FlatAppearance.BorderSize = 1;
            _btnUninstall.FlatAppearance.BorderColor = AccentGold;
            _btnUninstall.BackColor = AccentGold;
            _btnUninstall.ForeColor = BgCanvas;
            _btnUninstall.Font = new Font("Segoe UI", 9.5f, FontStyle.Bold);
            _btnUninstall.Click += OnUninstallClick;

            _btnClose = new Button();
            _btnClose.Text = "Cancelar";
            _btnClose.Size = new Size(125, 34);
            _btnClose.Location = new Point(379, 258);
            _btnClose.FlatStyle = FlatStyle.Flat;
            _btnClose.FlatAppearance.BorderSize = 1;
            _btnClose.FlatAppearance.BorderColor = BorderInteractive;
            _btnClose.BackColor = BgInteractive;
            _btnClose.ForeColor = TextPrimary;
            _btnClose.Click += delegate(object s, EventArgs e) { Close(); };

            Controls.Add(_btnUninstall);
            Controls.Add(_btnClose);
        }

        private void OnUninstallClick(object sender, EventArgs e)
        {
            _btnUninstall.Enabled = false;
            _btnClose.Enabled = false;
            _chkKeepReports.Enabled = false;
            bool keepReports = _chkKeepReports.Checked;

            Thread worker = new Thread(delegate()
            {
                try
                {
                    UninstallEngine.Execute(_installDir, _meta, keepReports, delegate(int pct, string msg)
                    {
                        if (!IsDisposed)
                        {
                            BeginInvoke((MethodInvoker)delegate()
                            {
                                _prog.Value = Math.Max(0, Math.Min(100, pct));
                                _lblStatus.Text = msg;
                            });
                        }
                    });

                    if (!IsDisposed)
                    {
                        BeginInvoke((MethodInvoker)delegate()
                        {
                            _prog.Value = 100;
                            _lblStatus.Text = "Desinstalacao concluida com exito.";
                            MessageBox.Show(this, "FURYBENCH PRO foi removido do sistema.", "FURYBENCH PRO", MessageBoxButtons.OK, MessageBoxIcon.Information);
                            UninstallEngine.ScheduleSelfCleanup(_installDir, keepReports);
                            Close();
                        });
                    }
                }
                catch (Exception ex)
                {
                    if (!IsDisposed)
                    {
                        BeginInvoke((MethodInvoker)delegate()
                        {
                            MessageBox.Show(this, "Falha durante a desinstalacao:\r\n" + ex.Message, "FURYBENCH PRO", MessageBoxButtons.OK, MessageBoxIcon.Error);
                            _btnUninstall.Enabled = true;
                            _btnClose.Enabled = true;
                            _btnClose.Text = "Fechar";
                        });
                    }
                }
            });
            worker.IsBackground = true;
            worker.Start();
        }
    }

    internal static class UninstallEngine
    {
        public delegate void ProgressCallback(int pct, string message);

        public static bool IsAdmin()
        {
            try
            {
                WindowsIdentity id = WindowsIdentity.GetCurrent();
                WindowsPrincipal pr = new WindowsPrincipal(id);
                return pr.IsInRole(WindowsBuiltInRole.Administrator);
            }
            catch { return false; }
        }

        public static Dictionary<string, object> LoadMeta(string installDir)
        {
            string metaPath = Path.Combine(installDir, "install_meta.json");
            if (File.Exists(metaPath))
            {
                try
                {
                    JavaScriptSerializer ser = new JavaScriptSerializer();
                    string raw = File.ReadAllText(metaPath, Encoding.UTF8);
                    Dictionary<string, object> d = ser.Deserialize<Dictionary<string, object>>(raw);
                    if (d != null) return d;
                }
                catch { }
            }
            return new Dictionary<string, object>();
        }

        public static bool RequiresAdmin(string installDir, Dictionary<string, object> meta)
        {
            object scopeObj;
            if (meta != null && meta.TryGetValue("scope", out scopeObj) && scopeObj != null)
            {
                if (string.Equals(scopeObj.ToString(), "Machine", StringComparison.OrdinalIgnoreCase)) return true;
            }
            string pf = Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles);
            string pf86 = Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86);
            if (!string.IsNullOrEmpty(pf) && installDir.StartsWith(pf, StringComparison.OrdinalIgnoreCase)) return true;
            if (!string.IsNullOrEmpty(pf86) && installDir.StartsWith(pf86, StringComparison.OrdinalIgnoreCase)) return true;
            return false;
        }

        public static void Execute(string installDir, Dictionary<string, object> meta, bool keepReports, ProgressCallback cb)
        {
            if (cb != null) cb(15, "Encerrando instancias em execucao...");
            KillRunningFuryBench(installDir);

            if (cb != null) cb(35, "Removendo atalhos e Menu Iniciar...");
            RemoveShortcuts(meta);

            if (cb != null) cb(55, "Removendo registro em Aplicativos Instalados...");
            RemoveRegistryEntry(meta);

            if (cb != null) cb(75, "Excluindo arquivos do aplicativo...");
            DeleteAppContents(installDir, keepReports);

            if (cb != null) cb(95, "Finalizando limpeza...");
        }

        private static void KillRunningFuryBench(string installDir)
        {
            try
            {
                string normDir = Path.GetFullPath(installDir).TrimEnd('\\') + "\\";
                Process[] procs = Process.GetProcessesByName("FURYBENCH");
                for (int i = 0; i < procs.Length; i++)
                {
                    try
                    {
                        string exePath = procs[i].MainModule != null ? procs[i].MainModule.FileName : "";
                        if (!string.IsNullOrEmpty(exePath) && exePath.StartsWith(normDir, StringComparison.OrdinalIgnoreCase))
                        {
                            procs[i].Kill();
                            procs[i].WaitForExit(3000);
                        }
                    }
                    catch { }
                    finally { procs[i].Dispose(); }
                }
            }
            catch { }
        }

        private static void RemoveShortcuts(Dictionary<string, object> meta)
        {
            string desktopLnk = GetMetaStr(meta, "desktopShortcut");
            if (!string.IsNullOrEmpty(desktopLnk) && File.Exists(desktopLnk))
            {
                try { File.Delete(desktopLnk); } catch { }
            }
            string userDesktop = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory), "FURYBENCH PRO.lnk");
            string pubDesktop = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.CommonDesktopDirectory), "FURYBENCH PRO.lnk");
            try { if (File.Exists(userDesktop)) File.Delete(userDesktop); } catch { }
            try { if (File.Exists(pubDesktop)) File.Delete(pubDesktop); } catch { }

            string startDir = GetMetaStr(meta, "startMenuDir");
            if (!string.IsNullOrEmpty(startDir) && Directory.Exists(startDir))
            {
                try { Directory.Delete(startDir, true); } catch { }
            }
            string userStart = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Programs), "FURYBENCH PRO");
            string pubStart = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.CommonPrograms), "FURYBENCH PRO");
            try { if (Directory.Exists(userStart)) Directory.Delete(userStart, true); } catch { }
            try { if (Directory.Exists(pubStart)) Directory.Delete(pubStart, true); } catch { }
        }

        private static void RemoveRegistryEntry(Dictionary<string, object> meta)
        {
            string subKey = @"Software\Microsoft\Windows\CurrentVersion\Uninstall";
            string appKey = "FURYBENCH_PRO";

            try
            {
                using (RegistryKey rk = Registry.CurrentUser.OpenSubKey(subKey, true))
                {
                    if (rk != null) rk.DeleteSubKeyTree(appKey, false);
                }
            }
            catch { }

            try
            {
                using (RegistryKey rk = Registry.LocalMachine.OpenSubKey(subKey, true))
                {
                    if (rk != null) rk.DeleteSubKeyTree(appKey, false);
                }
            }
            catch { }
        }

        private static void DeleteAppContents(string installDir, bool keepReports)
        {
            if (!Directory.Exists(installDir)) return;
            string selfExe = Path.GetFullPath(Application.ExecutablePath);
            string resDir = Path.GetFullPath(Path.Combine(installDir, "resultados"));

            string[] dirs = Directory.GetDirectories(installDir, "*", SearchOption.TopDirectoryOnly);
            for (int i = 0; i < dirs.Length; i++)
            {
                string fullDir = Path.GetFullPath(dirs[i]);
                if (keepReports && string.Equals(fullDir, resDir, StringComparison.OrdinalIgnoreCase))
                {
                    continue;
                }
                try { Directory.Delete(fullDir, true); } catch { }
            }

            string[] files = Directory.GetFiles(installDir, "*", SearchOption.TopDirectoryOnly);
            for (int i = 0; i < files.Length; i++)
            {
                string fullFile = Path.GetFullPath(files[i]);
                if (string.Equals(fullFile, selfExe, StringComparison.OrdinalIgnoreCase)) continue;
                try { File.Delete(fullFile); } catch { }
            }
        }

        public static void ScheduleSelfCleanup(string installDir, bool keepReports)
        {
            string selfExe = Path.GetFullPath(Application.ExecutablePath);
            string rmCmd = keepReports
                ? string.Format("rmdir \"{0}\" 2>nul", installDir)
                : string.Format("rmdir /s /q \"{0}\" 2>nul", installDir);

            string cmdArgs = string.Format(
                "/c ping -n 2 127.0.0.1 >nul & del /f /q \"{0}\" >nul 2>&1 & {1}",
                selfExe, rmCmd);

            ProcessStartInfo psi = new ProcessStartInfo("cmd.exe", cmdArgs);
            psi.WorkingDirectory = Path.GetTempPath();
            psi.UseShellExecute = false;
            psi.CreateNoWindow = true;
            Process.Start(psi);
        }

        private static string GetMetaStr(Dictionary<string, object> meta, string key)
        {
            if (meta == null) return "";
            object v;
            if (meta.TryGetValue(key, out v) && v != null) return v.ToString();
            return "";
        }
    }

    internal static class Program
    {
        [STAThread]
        private static int Main(string[] args)
        {
            bool silent = false;
            for (int i = 0; i < args.Length; i++)
            {
                if (string.Equals(args[i], "/S", StringComparison.OrdinalIgnoreCase) ||
                    string.Equals(args[i], "-S", StringComparison.OrdinalIgnoreCase))
                {
                    silent = true;
                }
            }

            string installDir = AppDomain.CurrentDomain.BaseDirectory.TrimEnd('\\', '/');
            Dictionary<string, object> meta = UninstallEngine.LoadMeta(installDir);

            if (UninstallEngine.RequiresAdmin(installDir, meta) && !UninstallEngine.IsAdmin())
            {
                try
                {
                    ProcessStartInfo psi = new ProcessStartInfo(Application.ExecutablePath, silent ? "/S" : "");
                    psi.UseShellExecute = true;
                    psi.Verb = "runas";
                    Process p = Process.Start(psi);
                    if (silent && p != null)
                    {
                        p.WaitForExit();
                        return p.ExitCode;
                    }
                    return 0;
                }
                catch
                {
                    if (!silent)
                    {
                        MessageBox.Show("Privilegios de Administrador sao necessarios para remover esta instalacao.", "FURYBENCH PRO", MessageBoxButtons.OK, MessageBoxIcon.Warning);
                    }
                    return 1;
                }
            }

            if (silent)
            {
                try
                {
                    UninstallEngine.Execute(installDir, meta, false, null);
                    UninstallEngine.ScheduleSelfCleanup(installDir, false);
                    return 0;
                }
                catch
                {
                    return 1;
                }
            }

            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            Application.Run(new UninstallForm(installDir, meta));
            return 0;
        }
    }
}
