using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Globalization;
using System.IO;
using System.IO.Compression;
using System.Reflection;
using System.Security.Principal;
using System.Text;
using System.Threading;
using System.Web.Script.Serialization;
using System.Windows.Forms;
using Microsoft.Win32;

[assembly: AssemblyTitle("Instalador FURYBENCH PRO")]
[assembly: AssemblyDescription("Assistente de Instalacao do FURYBENCH PRO")]
[assembly: AssemblyCompany("FURYBENCH PRO")]
[assembly: AssemblyProduct("FURYBENCH PRO Setup")]
[assembly: AssemblyVersion("1.0.0.0")]
[assembly: AssemblyFileVersion("1.0.0.0")]

namespace FuryBenchSetup
{
    internal sealed class InstallOptions
    {
        public bool AllUsers;
        public string InstallDir;
        public bool CreateDesktop = true;
        public bool CreateStartMenu = true;
        public bool RegisterApps = true;
        public bool LaunchAfter = true;
        public bool Silent;
    }

    internal static class InstallEngine
    {
        public delegate void ProgressCallback(int pct, string message);

        private const string PayloadResourceName = "FuryBench.payload.zip";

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

        public static string GetDefaultDir(bool allUsers)
        {
            if (allUsers)
            {
                string pf = Environment.GetEnvironmentVariable("ProgramW6432");
                if (string.IsNullOrEmpty(pf)) pf = Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles);
                return Path.Combine(pf, "FURYBENCH PRO");
            }
            return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "FURYBENCH PRO");
        }

        public static long GetFreeSpaceMb(string targetPath)
        {
            try
            {
                string root = Path.GetPathRoot(Path.GetFullPath(targetPath));
                if (!string.IsNullOrEmpty(root))
                {
                    DriveInfo di = new DriveInfo(root);
                    if (di.IsReady) return di.AvailableFreeSpace / (1024 * 1024);
                }
            }
            catch { }
            return -1;
        }

        public static void Execute(InstallOptions opts, ProgressCallback cb)
        {
            string destRoot = Path.GetFullPath(opts.InstallDir).TrimEnd('\\', '/');
            if (!Directory.Exists(destRoot)) Directory.CreateDirectory(destRoot);

            if (cb != null) cb(5, "Verificando instancias em execucao...");
            KillRunningFuryBench(destRoot);

            long extractedBytes = 0;
            Assembly asm = Assembly.GetExecutingAssembly();
            using (Stream resStream = asm.GetManifestResourceStream(PayloadResourceName))
            {
                if (resStream == null)
                {
                    throw new FileNotFoundException("Pacote embutido nao encontrado no instalador: " + PayloadResourceName);
                }

                using (ZipArchive zip = new ZipArchive(resStream, ZipArchiveMode.Read))
                {
                    int total = zip.Entries.Count;
                    int idx = 0;
                    foreach (ZipArchiveEntry entry in zip.Entries)
                    {
                        idx++;
                        string rel = entry.FullName.Replace('/', Path.DirectorySeparatorChar).TrimStart(Path.DirectorySeparatorChar);
                        if (string.IsNullOrEmpty(rel)) continue;

                        string targetPath = Path.GetFullPath(Path.Combine(destRoot, rel));
                        if (!targetPath.StartsWith(destRoot + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase))
                        {
                            throw new InvalidOperationException("Entrada ZIP invalida: " + rel);
                        }

                        if (rel.EndsWith(Path.DirectorySeparatorChar.ToString()))
                        {
                            if (!Directory.Exists(targetPath)) Directory.CreateDirectory(targetPath);
                            continue;
                        }

                        string parentDir = Path.GetDirectoryName(targetPath);
                        if (!string.IsNullOrEmpty(parentDir) && !Directory.Exists(parentDir))
                        {
                            Directory.CreateDirectory(parentDir);
                        }

                        // Preserva relatorios existentes e configuracao de rede em reinstalacao/atualizacao
                        if (ShouldPreserveExisting(rel) && File.Exists(targetPath))
                        {
                            continue;
                        }

                        using (Stream es = entry.Open())
                        using (FileStream fs = new FileStream(targetPath, FileMode.Create, FileAccess.Write, FileShare.None))
                        {
                            es.CopyTo(fs);
                        }
                        extractedBytes += entry.Length;

                        if (cb != null && total > 0 && (idx % 3 == 0 || idx == total))
                        {
                            int pct = 10 + (int)Math.Round(((double)idx / total) * 70.0);
                            cb(pct, string.Format("Extraindo componentes ({0}/{1}): {2}", idx, total, Path.GetFileName(rel)));
                        }
                    }
                }
            }

            if (opts.AllUsers)
            {
                if (cb != null) cb(84, "Aplicando permissoes de escrita para resultados\\...");
                GrantUsersModify(Path.Combine(destRoot, "resultados"));
                GrantUsersModify(Path.Combine(destRoot, "arquivos_pesados"));
            }

            string exePath = Path.Combine(destRoot, "FURYBENCH.exe");
            string uninstallPath = Path.Combine(destRoot, "Uninstall.exe");

            if (cb != null) cb(89, "Criando atalhos solicitados...");
            string desktopLnk = "";
            string startDir = "";
            if (opts.CreateDesktop)
            {
                string deskBase = opts.AllUsers
                    ? Environment.GetFolderPath(Environment.SpecialFolder.CommonDesktopDirectory)
                    : Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory);
                desktopLnk = Path.Combine(deskBase, "FURYBENCH PRO.lnk");
                CreateShortcut(desktopLnk, exePath, destRoot, "FURYBENCH PRO — Suite Corporativa de Diagnostico");
            }
            if (opts.CreateStartMenu)
            {
                string progBase = opts.AllUsers
                    ? Environment.GetFolderPath(Environment.SpecialFolder.CommonPrograms)
                    : Environment.GetFolderPath(Environment.SpecialFolder.Programs);
                startDir = Path.Combine(progBase, "FURYBENCH PRO");
                if (!Directory.Exists(startDir)) Directory.CreateDirectory(startDir);
                CreateShortcut(Path.Combine(startDir, "FURYBENCH PRO.lnk"), exePath, destRoot, "Abrir FURYBENCH PRO");
                if (File.Exists(uninstallPath))
                {
                    CreateShortcut(Path.Combine(startDir, "Desinstalar FURYBENCH PRO.lnk"), uninstallPath, destRoot, "Remover FURYBENCH PRO");
                }
            }

            if (cb != null) cb(95, "Registrando aplicativo e metadados...");
            Dictionary<string, object> meta = new Dictionary<string, object>();
            meta["product"] = "FURYBENCH PRO";
            meta["scope"] = opts.AllUsers ? "Machine" : "User";
            meta["installDir"] = destRoot;
            meta["desktopShortcut"] = desktopLnk;
            meta["startMenuDir"] = startDir;
            meta["installedAtUtc"] = DateTime.UtcNow.ToString("o", CultureInfo.InvariantCulture);

            JavaScriptSerializer ser = new JavaScriptSerializer();
            File.WriteAllText(Path.Combine(destRoot, "install_meta.json"), ser.Serialize(meta), new UTF8Encoding(true));

            if (opts.RegisterApps)
            {
                RegisterUninstallEntry(opts.AllUsers, destRoot, exePath, uninstallPath, extractedBytes);
            }

            if (cb != null) cb(100, "Instalacao concluida com exito.");
        }

        private static bool ShouldPreserveExisting(string relPath)
        {
            string norm = relPath.Replace('/', '\\');
            if (string.Equals(norm, @"scripts\furybench_config.json", StringComparison.OrdinalIgnoreCase)) return true;
            if (string.Equals(norm, "furybench_config.json", StringComparison.OrdinalIgnoreCase)) return true;
            if (norm.StartsWith(@"resultados\", StringComparison.OrdinalIgnoreCase) &&
                (norm.EndsWith(".html", StringComparison.OrdinalIgnoreCase) || norm.EndsWith(".csv", StringComparison.OrdinalIgnoreCase)))
            {
                return true;
            }
            return false;
        }

        private static void KillRunningFuryBench(string destRoot)
        {
            try
            {
                string normDir = destRoot.TrimEnd('\\') + "\\";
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

        private static void GrantUsersModify(string dirPath)
        {
            try
            {
                if (!Directory.Exists(dirPath)) Directory.CreateDirectory(dirPath);
                ProcessStartInfo psi = new ProcessStartInfo("icacls.exe", string.Format("\"{0}\" /grant \"*S-1-5-32-545:(OI)(CI)M\" /T /Q", dirPath));
                psi.UseShellExecute = false;
                psi.CreateNoWindow = true;
                using (Process p = Process.Start(psi))
                {
                    p.WaitForExit(10000);
                }
            }
            catch { }
        }

        private static void CreateShortcut(string lnkPath, string targetExe, string workDir, string desc)
        {
            Type shellType = Type.GetTypeFromProgID("WScript.Shell");
            if (shellType == null) return;
            object shell = Activator.CreateInstance(shellType);
            object sc = shellType.InvokeMember("CreateShortcut", BindingFlags.InvokeMethod, null, shell, new object[] { lnkPath });
            Type scType = sc.GetType();
            scType.InvokeMember("TargetPath", BindingFlags.SetProperty, null, sc, new object[] { targetExe });
            scType.InvokeMember("WorkingDirectory", BindingFlags.SetProperty, null, sc, new object[] { workDir });
            scType.InvokeMember("Description", BindingFlags.SetProperty, null, sc, new object[] { desc });
            scType.InvokeMember("IconLocation", BindingFlags.SetProperty, null, sc, new object[] { targetExe + ",0" });
            scType.InvokeMember("Save", BindingFlags.InvokeMethod, null, sc, null);
        }

        private static void RegisterUninstallEntry(bool allUsers, string destRoot, string exePath, string uninstallPath, long extractedBytes)
        {
            RegistryKey root = allUsers ? Registry.LocalMachine : Registry.CurrentUser;
            using (RegistryKey key = root.CreateSubKey(@"Software\Microsoft\Windows\CurrentVersion\Uninstall\FURYBENCH_PRO"))
            {
                if (key == null) return;
                int sizeKb = (int)Math.Max(1024, Math.Round(extractedBytes / 1024.0));
                key.SetValue("DisplayName", "FURYBENCH PRO", RegistryValueKind.String);
                key.SetValue("Publisher", "FURYBENCH PRO", RegistryValueKind.String);
                key.SetValue("DisplayIcon", exePath + ",0", RegistryValueKind.String);
                key.SetValue("InstallLocation", destRoot, RegistryValueKind.String);
                key.SetValue("UninstallString", "\"" + uninstallPath + "\"", RegistryValueKind.String);
                key.SetValue("QuietUninstallString", "\"" + uninstallPath + "\" /S", RegistryValueKind.String);
                key.SetValue("EstimatedSize", sizeKb, RegistryValueKind.DWord);
                key.SetValue("NoModify", 1, RegistryValueKind.DWord);
                key.SetValue("NoRepair", 1, RegistryValueKind.DWord);
            }
        }
    }

    internal sealed class SetupWizardForm : Form
    {
        private readonly InstallOptions _opts;
        private int _step;
        private string _installError = "";

        private readonly Label[] _sideSteps = new Label[5];
        private readonly Panel[] _pages = new Panel[5];
        private readonly Button _btnBack;
        private readonly Button _btnNext;
        private readonly Button _btnCancel;

        private CheckBox _chkAcceptLicense;
        private RadioButton _rbUserScope;
        private RadioButton _rbMachineScope;
        private TextBox _txtInstallDir;
        private Label _lblSpaceInfo;
        private CheckBox _chkDesktop;
        private CheckBox _chkStartMenu;
        private CheckBox _chkRegisterApps;
        private ProgressBar _progBar;
        private Label _lblInstallPhase;
        private Label _lblFinishSummary;
        private CheckBox _chkLaunchNow;

        private static readonly Color BgCanvas = Color.FromArgb(0x0B, 0x1F, 0x17);
        private static readonly Color BgCard = Color.FromArgb(0x12, 0x2B, 0x21);
        private static readonly Color BgInteractive = Color.FromArgb(0x18, 0x38, 0x2B);
        private static readonly Color BgRecessed = Color.FromArgb(0x07, 0x16, 0x10);
        private static readonly Color TextPrimary = Color.FromArgb(0xE9, 0xF7, 0xD9);
        private static readonly Color TextMuted = Color.FromArgb(0x89, 0xAE, 0x9A);
        private static readonly Color BorderColor = Color.FromArgb(0x3E, 0x6B, 0x55);
        private static readonly Color BorderInteractive = Color.FromArgb(0x74, 0x99, 0x86);
        private static readonly Color AccentGold = Color.FromArgb(0xE8, 0xC1, 0x5A);

        public SetupWizardForm(InstallOptions initialOpts, int startStep)
        {
            _opts = initialOpts;
            _step = startStep;

            Text = "Instalador — FURYBENCH PRO";
            Size = new Size(760, 520);
            FormBorderStyle = FormBorderStyle.FixedDialog;
            MaximizeBox = false;
            MinimizeBox = true;
            StartPosition = FormStartPosition.CenterScreen;
            BackColor = BgCanvas;
            ForeColor = TextPrimary;
            Font = new Font("Segoe UI", 9.5f);

            try { Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath); } catch { }

            // Sidebar esquerda de etapas
            Panel sidebar = new Panel();
            sidebar.Dock = DockStyle.Left;
            sidebar.Width = 210;
            sidebar.BackColor = BgRecessed;
            sidebar.Paint += delegate(object s, PaintEventArgs e)
            {
                using (Pen p = new Pen(BorderColor)) e.Graphics.DrawLine(p, sidebar.Width - 1, 0, sidebar.Width - 1, sidebar.Height);
            };

            Label sbBrand = new Label();
            sbBrand.Text = "FURYBENCH PRO\r\nINSTALADOR";
            sbBrand.Font = new Font("Consolas", 11f, FontStyle.Bold);
            sbBrand.ForeColor = TextPrimary;
            sbBrand.Location = new Point(18, 20);
            sbBrand.Size = new Size(176, 44);
            sidebar.Controls.Add(sbBrand);

            Panel accentLine = new Panel();
            accentLine.BackColor = AccentGold;
            accentLine.Location = new Point(18, 68);
            accentLine.Size = new Size(48, 3);
            sidebar.Controls.Add(accentLine);

            string[] stepTitles = new string[]
            {
                "01  Boas-Vindas",
                "02  Licenca e Creditos",
                "03  Destino e Atalhos",
                "04  Instalacao",
                "05  Conclusao"
            };
            for (int i = 0; i < stepTitles.Length; i++)
            {
                Label lbl = new Label();
                lbl.Text = stepTitles[i];
                lbl.Font = new Font("Consolas", 9f, FontStyle.Bold);
                lbl.Location = new Point(14, 96 + (i * 36));
                lbl.Size = new Size(182, 28);
                lbl.TextAlign = ContentAlignment.MiddleLeft;
                lbl.Padding = new Padding(8, 0, 0, 0);
                sidebar.Controls.Add(lbl);
                _sideSteps[i] = lbl;
            }
            Controls.Add(sidebar);

            // Rodape com botoes classicos
            Panel footer = new Panel();
            footer.Dock = DockStyle.Bottom;
            footer.Height = 58;
            footer.BackColor = BgRecessed;
            footer.Paint += delegate(object s, PaintEventArgs e)
            {
                using (Pen p = new Pen(BorderColor)) e.Graphics.DrawLine(p, 0, 0, footer.Width, 0);
            };

            _btnBack = MakeFlatBtn("< Voltar", false, new Point(310, 12), new Size(105, 34));
            _btnNext = MakeFlatBtn("Avancar >", true, new Point(423, 12), new Size(125, 34));
            _btnCancel = MakeFlatBtn("Cancelar", false, new Point(560, 12), new Size(105, 34));

            // Posiciona relativo ao content area (550px)
            footer.Resize += delegate(object s, EventArgs e)
            {
                int r = footer.ClientSize.Width - 20;
                _btnCancel.Location = new Point(r - 105, 12);
                _btnNext.Location = new Point(r - 240, 12);
                _btnBack.Location = new Point(r - 355, 12);
            };

            _btnBack.Click += OnBackClick;
            _btnNext.Click += OnNextClick;
            _btnCancel.Click += delegate(object s, EventArgs e)
            {
                if (_step == 3 && _progBar.Value < 100 && string.IsNullOrEmpty(_installError)) return;
                Close();
            };

            footer.Controls.Add(_btnBack);
            footer.Controls.Add(_btnNext);
            footer.Controls.Add(_btnCancel);
            Controls.Add(footer);

            // Area de conteudo
            Panel content = new Panel();
            content.Dock = DockStyle.Fill;
            content.BackColor = BgCanvas;
            Controls.Add(content);
            content.BringToFront();

            BuildPages(content);
            ShowStep(_step);
        }

        private void BuildPages(Panel host)
        {
            for (int i = 0; i < 5; i++)
            {
                Panel p = new Panel();
                p.Dock = DockStyle.Fill;
                p.Padding = new Padding(26, 22, 26, 16);
                p.Visible = false;
                host.Controls.Add(p);
                _pages[i] = p;
            }

            // 01 Boas-Vindas
            AddPageHeader(_pages[0], "ETAPA 01 // BEM-VINDO AO FURYBENCH PRO", "Suite Corporativa de Diagnostico e Homologacao");
            TextBox welcomeBox = MakeReadonlyBox(
                "Este assistente guiara a instalacao do aplicativo FURYBENCH PRO em sua estacao Windows.\r\n\r\n" +
                "RECURSOS INTEGRADOS (6 MODULOS):\r\n" +
                "  • Monitoramento 1:1 com o Gerenciador de Tarefas + Osciloscopio em Tempo Real\r\n" +
                "  • Inventario Profundo (Service Tag, BIOS, Slots RAM, Monitores EDID e Drivers PnP)\r\n" +
                "  • Auditoria de Rede, Wi-Fi (2,4 vs 5 GHz), Jitter/Perda e Bancada de Perifericos\r\n" +
                "  • Protocolos Raio-X, Corporativo e Intensivo (Burn-in) sem janela preta de terminal\r\n" +
                "  • Ferramentas portateis: Geeks3D FurMark 2 e LibreHardwareMonitor v0.9.6\r\n" +
                "  • Visualizador integrado de laudos HTML (98 KPIs) e Dashboard da Frota\r\n\r\n" +
                "Clique em Avancar para revisar os termos de licenca.",
                new Point(26, 98), new Size(478, 290));
            _pages[0].Controls.Add(welcomeBox);

            // 02 Licenca
            AddPageHeader(_pages[1], "ETAPA 02 // TERMOS DE USO E LICENCAS INCLUIDAS", "Leia os termos abaixo antes de prosseguir");
            TextBox licBox = MakeReadonlyBox(
                "FURYBENCH PRO — SUITE CORPORATIVA DE HOMOLOGACAO DE HARDWARE\r\n" +
                "Copyright (c) FURYBENCH PRO. Uso autorizado para diagnostico, auditoria preventiva e homologacao tecnica de estacoes de trabalho.\r\n\r\n" +
                "COMPONENTES DE TERCEIROS EMBUTIDOS:\r\n" +
                "1. Geeks3D FurMark 2 (ferramentas\\FurMark\\EULA.txt)\r\n" +
                "   https://www.geeks3d.com/furmark/\r\n" +
                "   Distribuido conforme termos da licenca original do autor.\r\n\r\n" +
                "2. LibreHardwareMonitor v0.9.6 (ferramentas\\LibreHardwareMonitor\\LICENSE)\r\n" +
                "   https://github.com/LibreHardwareMonitor/LibreHardwareMonitor\r\n" +
                "   Licenciado sob Mozilla Public License 2.0 (MPL-2.0).\r\n\r\n" +
                "AVISO OPERACIONAL:\r\n" +
                "Os protocolos de carga sustentada submetem CPU, memoria, armazenamento e GPU a operacao intensa controlada para validar estabilidade termica e eletrica.",
                new Point(26, 98), new Size(478, 245));
            _pages[1].Controls.Add(licBox);

            _chkAcceptLicense = new CheckBox();
            _chkAcceptLicense.Text = "Aceito os termos de licenca para prosseguir com a instalacao";
            _chkAcceptLicense.Location = new Point(26, 358);
            _chkAcceptLicense.AutoSize = true;
            _chkAcceptLicense.ForeColor = TextPrimary;
            _chkAcceptLicense.CheckedChanged += delegate(object s, EventArgs e)
            {
                if (_step == 1) _btnNext.Enabled = _chkAcceptLicense.Checked;
            };
            _pages[1].Controls.Add(_chkAcceptLicense);

            // 03 Destino e Atalhos
            AddPageHeader(_pages[2], "ETAPA 03 // ESCOPO, DIRETORIO E ATALHOS", "Escolha onde instalar o aplicativo");

            _rbUserScope = new RadioButton();
            _rbUserScope.Text = "Somente usuario atual (recomendado — nao exige Administrador)";
            _rbUserScope.Location = new Point(26, 100);
            _rbUserScope.AutoSize = true;
            _rbUserScope.Checked = !_opts.AllUsers;

            _rbMachineScope = new RadioButton();
            _rbMachineScope.Text = "Todos os usuarios em Arquivos de Programas (requer Administrador)";
            _rbMachineScope.Location = new Point(26, 128);
            _rbMachineScope.AutoSize = true;
            _rbMachineScope.Checked = _opts.AllUsers;

            _rbUserScope.CheckedChanged += delegate(object s, EventArgs e)
            {
                if (_rbUserScope.Checked)
                {
                    _opts.AllUsers = false;
                    _txtInstallDir.Text = InstallEngine.GetDefaultDir(false);
                    RefreshDiskSpaceLabel();
                }
            };
            _rbMachineScope.CheckedChanged += delegate(object s, EventArgs e)
            {
                if (_rbMachineScope.Checked)
                {
                    _opts.AllUsers = true;
                    _txtInstallDir.Text = InstallEngine.GetDefaultDir(true);
                    RefreshDiskSpaceLabel();
                }
            };

            Label lblDir = new Label();
            lblDir.Text = "Pasta de destino:";
            lblDir.Location = new Point(26, 166);
            lblDir.AutoSize = true;
            lblDir.ForeColor = TextMuted;

            _txtInstallDir = new TextBox();
            _txtInstallDir.Text = _opts.InstallDir;
            _txtInstallDir.Location = new Point(26, 190);
            _txtInstallDir.Size = new Size(375, 26);
            _txtInstallDir.BackColor = BgRecessed;
            _txtInstallDir.ForeColor = TextPrimary;
            _txtInstallDir.BorderStyle = BorderStyle.FixedSingle;
            _txtInstallDir.TextChanged += delegate(object s, EventArgs e) { RefreshDiskSpaceLabel(); };

            Button btnBrowse = MakeFlatBtn("Procurar...", false, new Point(408, 188), new Size(96, 27));
            btnBrowse.Click += delegate(object s, EventArgs e)
            {
                using (FolderBrowserDialog fbd = new FolderBrowserDialog())
                {
                    fbd.SelectedPath = _txtInstallDir.Text;
                    if (fbd.ShowDialog(this) == DialogResult.OK)
                    {
                        _txtInstallDir.Text = Path.Combine(fbd.SelectedPath, "FURYBENCH PRO");
                    }
                }
            };

            _lblSpaceInfo = new Label();
            _lblSpaceInfo.Location = new Point(26, 224);
            _lblSpaceInfo.Size = new Size(478, 22);
            _lblSpaceInfo.Font = new Font("Consolas", 8.5f);
            _lblSpaceInfo.ForeColor = TextMuted;

            _chkDesktop = new CheckBox();
            _chkDesktop.Text = "Criar atalho na Area de Trabalho";
            _chkDesktop.Checked = _opts.CreateDesktop;
            _chkDesktop.Location = new Point(26, 262);
            _chkDesktop.AutoSize = true;

            _chkStartMenu = new CheckBox();
            _chkStartMenu.Text = "Criar pasta e atalhos no Menu Iniciar";
            _chkStartMenu.Checked = _opts.CreateStartMenu;
            _chkStartMenu.Location = new Point(26, 290);
            _chkStartMenu.AutoSize = true;

            _chkRegisterApps = new CheckBox();
            _chkRegisterApps.Text = "Registrar em Aplicativos Instalados do Windows (Uninstall.exe)";
            _chkRegisterApps.Checked = _opts.RegisterApps;
            _chkRegisterApps.Location = new Point(26, 318);
            _chkRegisterApps.AutoSize = true;

            _pages[2].Controls.Add(_rbUserScope);
            _pages[2].Controls.Add(_rbMachineScope);
            _pages[2].Controls.Add(lblDir);
            _pages[2].Controls.Add(_txtInstallDir);
            _pages[2].Controls.Add(btnBrowse);
            _pages[2].Controls.Add(_lblSpaceInfo);
            _pages[2].Controls.Add(_chkDesktop);
            _pages[2].Controls.Add(_chkStartMenu);
            _pages[2].Controls.Add(_chkRegisterApps);
            RefreshDiskSpaceLabel();

            // 04 Instalacao
            AddPageHeader(_pages[3], "ETAPA 04 // INSTALANDO COMPONENTES", "Aguarde enquanto os arquivos sao copiados");
            _lblInstallPhase = new Label();
            _lblInstallPhase.Text = "Preparando extracao do pacote...";
            _lblInstallPhase.Location = new Point(26, 120);
            _lblInstallPhase.Size = new Size(478, 30);
            _lblInstallPhase.Font = new Font("Consolas", 9f);
            _lblInstallPhase.ForeColor = TextPrimary;

            _progBar = new ProgressBar();
            _progBar.Location = new Point(26, 160);
            _progBar.Size = new Size(478, 24);
            _progBar.Style = ProgressBarStyle.Continuous;

            _pages[3].Controls.Add(_lblInstallPhase);
            _pages[3].Controls.Add(_progBar);

            // 05 Conclusao
            AddPageHeader(_pages[4], "ETAPA 05 // INSTALACAO CONCLUIDA", "FURYBENCH PRO pronto para utilizacao");
            _lblFinishSummary = new Label();
            _lblFinishSummary.Location = new Point(26, 105);
            _lblFinishSummary.Size = new Size(478, 120);
            _lblFinishSummary.ForeColor = TextPrimary;

            _chkLaunchNow = new CheckBox();
            _chkLaunchNow.Text = "Iniciar o FURYBENCH PRO agora";
            _chkLaunchNow.Checked = true;
            _chkLaunchNow.Location = new Point(26, 240);
            _chkLaunchNow.AutoSize = true;
            _chkLaunchNow.ForeColor = TextPrimary;

            _pages[4].Controls.Add(_lblFinishSummary);
            _pages[4].Controls.Add(_chkLaunchNow);
        }

        private void AddPageHeader(Panel p, string eyebrow, string title)
        {
            Label eb = new Label();
            eb.Text = eyebrow;
            eb.Font = new Font("Consolas", 8.5f, FontStyle.Bold);
            eb.ForeColor = AccentGold;
            eb.Location = new Point(26, 22);
            eb.AutoSize = true;

            Label tit = new Label();
            tit.Text = title;
            tit.Font = new Font("Segoe UI", 14f, FontStyle.Bold);
            tit.ForeColor = TextPrimary;
            tit.Location = new Point(24, 44);
            tit.Size = new Size(480, 32);

            p.Controls.Add(eb);
            p.Controls.Add(tit);
        }

        private TextBox MakeReadonlyBox(string text, Point loc, Size sz)
        {
            TextBox tb = new TextBox();
            tb.Multiline = true;
            tb.ReadOnly = true;
            tb.ScrollBars = ScrollBars.Vertical;
            tb.BackColor = BgCard;
            tb.ForeColor = TextPrimary;
            tb.BorderStyle = BorderStyle.FixedSingle;
            tb.Location = loc;
            tb.Size = sz;
            tb.Font = new Font("Segoe UI", 9.2f);
            tb.Text = text;
            return tb;
        }

        private Button MakeFlatBtn(string text, bool primary, Point loc, Size sz)
        {
            Button b = new Button();
            b.Text = text;
            b.Location = loc;
            b.Size = sz;
            b.FlatStyle = FlatStyle.Flat;
            b.FlatAppearance.BorderSize = 1;
            b.FlatAppearance.BorderColor = primary ? AccentGold : BorderInteractive;
            b.BackColor = primary ? AccentGold : BgInteractive;
            b.ForeColor = primary ? BgCanvas : TextPrimary;
            b.Font = new Font("Segoe UI", 9.2f, FontStyle.Bold);
            return b;
        }

        private void RefreshDiskSpaceLabel()
        {
            long freeMb = InstallEngine.GetFreeSpaceMb(_txtInstallDir.Text);
            string freeStr = freeMb >= 0 ? string.Format(CultureInfo.InvariantCulture, "{0:0.0} GB disponiveis", freeMb / 1024.0) : "Unidade pronta";
            _lblSpaceInfo.Text = string.Format("Espaco necessario: ~115 MB extraido  |  {0}", freeStr);
        }

        private void ShowStep(int idx)
        {
            _step = idx;
            for (int i = 0; i < 5; i++)
            {
                _pages[i].Visible = (i == idx);
                _sideSteps[i].BackColor = (i == idx) ? AccentGold : BgRecessed;
                _sideSteps[i].ForeColor = (i == idx) ? BgCanvas : (i < idx ? AccentGold : TextMuted);
            }

            _btnBack.Visible = (idx > 0 && idx < 3);
            _btnCancel.Enabled = (idx != 3);
            _btnCancel.Visible = (idx < 4);

            if (idx == 0)
            {
                _btnNext.Text = "Avancar >";
                _btnNext.Enabled = true;
            }
            else if (idx == 1)
            {
                _btnNext.Text = "Avancar >";
                _btnNext.Enabled = _chkAcceptLicense.Checked;
            }
            else if (idx == 2)
            {
                _btnNext.Text = "Instalar";
                _btnNext.Enabled = true;
            }
            else if (idx == 3)
            {
                _btnNext.Text = "Instalando...";
                _btnNext.Enabled = false;
                BeginInstallWorker();
            }
            else if (idx == 4)
            {
                _btnNext.Text = "Concluir";
                _btnNext.Enabled = true;
                _lblFinishSummary.Text = string.IsNullOrEmpty(_installError)
                    ? string.Format("O FURYBENCH PRO foi instalado em:\r\n{0}\r\n\r\nUse os atalhos criados ou execute FURYBENCH.exe para iniciar a Central.", _opts.InstallDir)
                    : string.Format("Instalacao encerrada com erro:\r\n{0}", _installError);
                _chkLaunchNow.Visible = string.IsNullOrEmpty(_installError);
            }
        }

        private void OnBackClick(object sender, EventArgs e)
        {
            if (_step > 0 && _step < 3) ShowStep(_step - 1);
        }

        private void OnNextClick(object sender, EventArgs e)
        {
            if (_step == 0)
            {
                ShowStep(1);
                return;
            }
            if (_step == 1)
            {
                if (!_chkAcceptLicense.Checked) return;
                ShowStep(2);
                return;
            }
            if (_step == 2)
            {
                string chosenDir = (_txtInstallDir.Text ?? "").Trim();
                if (string.IsNullOrEmpty(chosenDir))
                {
                    MessageBox.Show(this, "Informe uma pasta de destino valida.", "FURYBENCH PRO", MessageBoxButtons.OK, MessageBoxIcon.Warning);
                    return;
                }
                _opts.AllUsers = _rbMachineScope.Checked;
                _opts.InstallDir = chosenDir;
                _opts.CreateDesktop = _chkDesktop.Checked;
                _opts.CreateStartMenu = _chkStartMenu.Checked;
                _opts.RegisterApps = _chkRegisterApps.Checked;

                if (_opts.AllUsers && !InstallEngine.IsAdmin())
                {
                    try
                    {
                        string args = string.Format("/ALLUSERS /STEP=3 /DIR=\"{0}\" {1} {2} {3}",
                            _opts.InstallDir,
                            _opts.CreateDesktop ? "" : "/NODESKTOP",
                            _opts.CreateStartMenu ? "" : "/NOSTARTMENU",
                            _opts.RegisterApps ? "" : "/NOREG");
                        ProcessStartInfo psi = new ProcessStartInfo(Application.ExecutablePath, args);
                        psi.UseShellExecute = true;
                        psi.Verb = "runas";
                        Process.Start(psi);
                        Close();
                        return;
                    }
                    catch
                    {
                        MessageBox.Show(this, "Elevacao para Administrador cancelada. Selecione 'Somente usuario atual' para prosseguir sem Admin.", "FURYBENCH PRO", MessageBoxButtons.OK, MessageBoxIcon.Warning);
                        return;
                    }
                }
                ShowStep(3);
                return;
            }
            if (_step == 4)
            {
                if (string.IsNullOrEmpty(_installError) && _chkLaunchNow.Checked)
                {
                    string exe = Path.Combine(_opts.InstallDir, "FURYBENCH.exe");
                    if (File.Exists(exe))
                    {
                        try
                        {
                            ProcessStartInfo psi = new ProcessStartInfo(exe);
                            psi.WorkingDirectory = _opts.InstallDir;
                            psi.UseShellExecute = true;
                            Process.Start(psi);
                        }
                        catch { }
                    }
                }
                Close();
            }
        }

        private void BeginInstallWorker()
        {
            Thread t = new Thread(delegate()
            {
                try
                {
                    InstallEngine.Execute(_opts, delegate(int pct, string msg)
                    {
                        if (!IsDisposed)
                        {
                            BeginInvoke((MethodInvoker)delegate()
                            {
                                _progBar.Value = Math.Max(0, Math.Min(100, pct));
                                _lblInstallPhase.Text = msg;
                            });
                        }
                    });
                }
                catch (Exception ex)
                {
                    _installError = ex.Message;
                }
                if (!IsDisposed)
                {
                    BeginInvoke((MethodInvoker)delegate() { ShowStep(4); });
                }
            });
            t.IsBackground = true;
            t.Start();
        }
    }

    internal static class Program
    {
        [STAThread]
        private static int Main(string[] args)
        {
            InstallOptions opts = new InstallOptions();
            bool dirProvided = false;
            int startStep = 0;

            for (int i = 0; i < args.Length; i++)
            {
                string a = args[i];
                if (string.Equals(a, "/S", StringComparison.OrdinalIgnoreCase)) opts.Silent = true;
                else if (string.Equals(a, "/ALLUSERS", StringComparison.OrdinalIgnoreCase)) opts.AllUsers = true;
                else if (string.Equals(a, "/NODESKTOP", StringComparison.OrdinalIgnoreCase)) opts.CreateDesktop = false;
                else if (string.Equals(a, "/NOSTARTMENU", StringComparison.OrdinalIgnoreCase)) opts.CreateStartMenu = false;
                else if (string.Equals(a, "/NOREG", StringComparison.OrdinalIgnoreCase)) opts.RegisterApps = false;
                else if (string.Equals(a, "/NOAUTORUN", StringComparison.OrdinalIgnoreCase)) opts.LaunchAfter = false;
                else if (a.StartsWith("/DIR=", StringComparison.OrdinalIgnoreCase))
                {
                    opts.InstallDir = a.Substring(5).Trim('"');
                    dirProvided = true;
                }
                else if (a.StartsWith("/STEP=", StringComparison.OrdinalIgnoreCase))
                {
                    int st;
                    if (int.TryParse(a.Substring(6), out st) && st >= 0 && st <= 4) startStep = st;
                }
            }

            if (!dirProvided || string.IsNullOrEmpty(opts.InstallDir))
            {
                opts.InstallDir = InstallEngine.GetDefaultDir(opts.AllUsers);
            }

            if (opts.Silent)
            {
                if (opts.AllUsers && !InstallEngine.IsAdmin()) return 1;
                try
                {
                    InstallEngine.Execute(opts, null);
                    return 0;
                }
                catch
                {
                    return 1;
                }
            }

            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            Application.Run(new SetupWizardForm(opts, startStep));
            return 0;
        }
    }
}
