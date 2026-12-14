# FURYBENCH PRO v2.1 — Suíte Corporativa de Homologação, Auditoria Windows 7d, Sensores Térmicos °C & Dashboard Geral

![Versão](https://img.shields.io/badge/Vers%C3%A3o-PRO%20v2.1-0EA5E9?style=flat-square)
![Plataforma](https://img.shields.io/badge/Plataforma-Windows%2010%20%2F%2011%20(x64)-0078D4?style=flat-square&logo=windows&logoColor=white)
![Launcher](https://img.shields.io/badge/Interface-WPF%20Dark%20Mode%20(Notebook%20%7C%20Desktop)-1F2937?style=flat-square)
![Motores GPU & Térmico](https://img.shields.io/badge/GPU%20%2B%20Sensores-FurMark%202%20%2B%20LibreHardwareMonitor%200.9.6-EA580C?style=flat-square&logo=opengl&logoColor=white)
![Relatório](https://img.shields.io/badge/Laudo-HTML%20Dark%20Mode%20%2B%20Dashboard%20%2B%20CSV%20(70%20KPIs)-7C3AED?style=flat-square)

> Plataforma corporativa portátil e dark-mode de auditoria técnica, verificação de **saúde do Windows nos últimos 7 dias** (desligamentos inesperados, BSOD e erros de disco), **monitoramento de pico térmico (°C)** com **LibreHardwareMonitor v0.9.6 portátil**, higienização segura multi-usuário, simulação real multi-abas, **Geeks3D FurMark 2 portátil**, estresse adaptativo Full-System e **Dashboard Geral Offline** (`resultados\DASHBOARD_FURYBENCH.html`) para acompanhar todas as máquinas testadas.

---

## 1. Perfis de Estação e Modos de Execução (`FURYBENCH.bat`)

Ao abrir [`FURYBENCH.bat`](FURYBENCH.bat) (ou [`RODAR_BENCHMARK.bat`](RODAR_BENCHMARK.bat)), o **Launcher WPF Dark Mode** ([`scripts/launcher.ps1`](scripts/launcher.ps1)) identifica automaticamente o chassi (**Notebook** ou **Desktop**) e oferece duas abas dedicadas com acesso rápido ao **Dashboard Geral**, **FurMark 2 GUI**, **LibreHardwareMonitor** e **Elevar p/ Admin**:

| Aba / Estação | Modo **Uso Corporativo** *(Padrão ~6 min)* | Modo **Pesado / Extremo** *(Burn-in 12–15+ min)* |
| :--- | :--- | :--- |
| **Notebook** | • Perfil isolado Edge/Chrome com **18 abas HTML5/Canvas**<br>• Simulador concorrente: **24 abas SaaS + Excel + Reunião 1080p + Docs I/O**<br>• FurBench OpenGL `1280×720` + **FurMark 2 Oficial 720p** *(opcional)*<br>• Auditoria Windows 7d + Telemetria °C + Estresse Full-System<br>• Verifica throttling térmico e uso na tomada (AC) vs bateria | • Estresse contínuo pesado (**95% → 100%**, matrizes 64×64, RAM até **74%**)<br>• Raytrace 720p, Imagem 4K ×14, Cripto 512 MB, Disco 2 GB QD8/DB<br>• FurBench `1600×900` (42s) + **FurMark 2 Oficial Full HD 1080p (60s)**<br>• Grava **Pico Térmico °C** contínuo e o **Teto Sustentável Máximo (%)** |
| **Desktop / Workstation** | • Perfil isolado Edge/Chrome com **25 abas pesadas**<br>• Simulador concorrente: **32 abas SaaS + Excel 250k + Reunião 1080p + I/O**<br>• Régua Desktop corporativa mais exigente em GPU/Multi-Core<br>• FurBench `1280×720` + **FurMark 2 Oficial 720p** + Disco QD8<br>• Nota 0–100 por perfil departamental + Laudo Dark Mode | • Burn-in Workstation prolongado (~15 min padrão, configurável até 30 min)<br>• GPU estresse combinado `1024×600` + FurBench **Full HD `1920×1080` (42s)**<br>• **FurMark 2 Oficial Full HD 1080p (60s)** com leitura de clock/uso/temp<br>• Estressa fonte (PSU), VRM, refrigeração e GPU dedicada |

> **Isolamento garantido no teste Multi-Abas:** o perfil temporário de navegador utiliza um `--user-data-dir` exclusivo em `%TEMP%` e encerra apenas os processos desse token isolado, preservando integralmente suas abas pessoais e sessões abertas.

---

## 2. Auditoria Windows 7 Dias, Pico Térmico (°C) & Dashboard Geral Offline

### A) Auditoria de Estabilidade do Windows (Últimos 7 Dias)
Logo na coleta inicial, [`scripts/benchmark.ps1`](scripts/benchmark.ps1) audita o Visualizador de Eventos do Windows (`Get-WinEvent`) nos últimos 7 dias com filtros estritos para zero falsos positivos:
- **Desligamentos Inesperados / Queda de Energia:** `Microsoft-Windows-Kernel-Power` (`ID 41`) e `EventLog` (`ID 6008`).
- **Telas Azuis (BSOD / BugCheck):** `BugCheck` / `WER` (`ID 1001`) + contagem de arquivos `.dmp` recentes em `C:\Windows\Minidump`.
- **Desligamento Térmico (ACPI):** `Microsoft-Windows-Kernel-Power` (`IDs 86, 87, 125`).
- **Erros de Disco, Controladora & NTFS:** `disk`, `stornvme`, `storahci`, `iaStor*`, `SpacePort`, `volmgr` (`IDs 7, 11, 51, 129, 153`) e `Ntfs` (`ID 55`).
- **Reset de Driver de Vídeo (TDR):** `Display` (`ID 4101`).
- **Falhas e Travamentos de Apps:** `Application Error` (`ID 1000`) e `Application Hang` (`ID 1002`), listando os Top 5 executáveis afetados *(plus reinícios normais `User32 ID 1074` apenas como contexto)*.

### B) Telemetria Térmica Multi-Camada & Pico (°C)
Durante toda a bateria e a cada 3 segundos do estresse adaptativo Full-System, o FURYBENCH PRO v2.1 registra **Temperatura Inicial, Média e Pico Máximo (°C)** para CPU, GPU, SSD/NVMe e Placa-Mãe/ACPI usando:
1. **LibreHardwareMonitor v0.9.6 Portátil (`ferramentas\LibreHardwareMonitor\LibreHardwareMonitorLib.dll`)** *(atribuição MPL-2.0 — https://github.com/LibreHardwareMonitor/LibreHardwareMonitor)*;
2. **`nvidia-smi.exe`** *(para GPUs NVIDIA, funciona inclusive sem privilégio Admin)*;
3. **Geeks3D FurMark 2** (`max_gpu_temp` em `_scores.csv`);
4. **Fallbacks nativos do Windows** (`MSAcpi_ThermalZoneTemperature`, `ThermalZoneInformation`, `Get-StorageReliabilityCounter`).

> **Dica para Sensores de CPU/NVMe no Windows 11:** o Windows restringe leitura direta de registradores térmicos de CPU/NVMe em contas padrão. Clique em **"Elevar p/ Admin"** no Launcher (UAC) para desbloquear simultaneamente todos os sensores °C do LibreHardwareMonitor e a limpeza de todos os perfis em `C:\Users\*`.

### C) Dashboard Geral Offline da Frota (`resultados\DASHBOARD_FURYBENCH.html`)
A cada teste concluído, o arquivo `resultados\comparativo_maquinas.csv` (**70 colunas KPI** em UTF-8 BOM `;`) é atualizado e o **Dashboard Geral Offline** (`resultados\DASHBOARD_FURYBENCH.html`) é regerado automaticamente em Dark Mode:
- KPIs consolidados da frota: total de avaliações/máquinas, nota média, **maior pico térmico registrado (°C)**, **máquinas com alerta Windows 7d** e MB limpos;
- Gráficos visuais de ranking de **Pico Térmico (°C)** (verde `<75°C`, âmbar `75–86.9°C`, vermelho `>=87°C`) e **Notas `0–100`**;
- Busca em tempo real, filtros rápidos (`Alertas Windows 7d`, `Pico >= 80°C`, `Nota < 70`), ordenação por coluna e botão **Abrir ↗** direto para o relatório individual de cada máquina.

---

## 3. Ferramentas Portáteis Integradas (Pendrive Ready)

- **Geeks3D FurMark 2 (`ferramentas\FurMark\furmark.exe`):** stress/benchmark oficial OpenGL (`EULA.txt` preservado — https://www.geeks3d.com/furmark/), complementado pelo motor nativo **FurBench OpenGL** embutido no script.
- **LibreHardwareMonitor v0.9.6 (`ferramentas\LibreHardwareMonitor\`):** leitura portátil de sensores de hardware (`LICENSE` MPL-2.0 preservada — https://github.com/LibreHardwareMonitor/LibreHardwareMonitor).

Para baixar ou atualizar ambas com validação automática de **SHA-256** antes de copiar para o pendrive:
- [`BAIXAR_FERRAMENTAS_PORTATEIS.bat`](BAIXAR_FERRAMENTAS_PORTATEIS.bat) *(baixa FurMark 2.10.2 + LibreHardwareMonitor v0.9.6 em `ferramentas\`)*
- [`BAIXAR_FURMARK_PORTATIL.bat`](BAIXAR_FURMARK_PORTATIL.bat) *(mantido para baixar apenas o FurMark 2)*

---

## 4. Pipeline Automatizado em 8 Etapas

1. **Motores Nativos (.NET + DirectX WPF + OpenGL):** compilação em memória de `C# 5` via `Add-Type`.
2. **Higienização Segura Multi-Usuário e Energia:** varre todos os perfis acessíveis em `C:\Users\*` (Temp, CrashDumps, WER, Teams e caches de todos os perfis Chrome/Edge/Brave/Opera/Firefox + `C:\Windows\Temp` + `SoftwareDistribution\Download`) **sem tocar** em *Documentos*, *Downloads*, *Desktop*, *Cookies*, *Senhas*, *Histórico* ou *Lixeira*. Ativa *Alto Desempenho* (`powercfg`) + *Melhor Desempenho* Win32.
3. **Inventário de Hardware + Auditoria Windows 7d + Sensores Térmicos:** coleta CPU/RAM/Discos/GPU, audita os logs dos últimos 7 dias e inicializa o monitoramento em °C.
4. **Bateria de Subsistemas + Multi-Abas + GPU + FurMark 2:** CPU Single/Multi, Raytracing 3D, Filtro 4K Gaussian/Sobel, AES-256/SHA-256/GZip, ERP Sort+Regex, Simulador Concorrente + Navegador Multi-Abas Isolado, WPF DirectX 3D, FurBench OpenGL e FurMark 2 Oficial.
5. **Memória RAM & Armazenamento Sem Cache:** banda (`Write/Read/Copy GB/s`), Latência DRAM (`ns`) e Disco Win32 Direct (`FILE_FLAG_NO_BUFFERING`): Sequencial, 4K QD1, QD8 Multi-Thread, Misto 70/30 DB e rajada de arquivos pequenos.
6. **Cargas Corporativas Reais do Kit (~1,53 GB):** CSV 2M linhas, 775k logs JSONL, extração/compressão ZIP 15.000 arquivos e streaming SHA-256 em vídeo 4K e TIFF 96 MP.
7. **Estresse Combinado Full-System Adaptativo + Amostragem Térmica (3s):** CPU + GPU OpenGL + RAM + Disco em malha fechada monitorando temperatura °C, jitter e queda de vazão.
8. **Nota 0–100, Laudo Dark Mode (4 Gráficos SVG), CSV (70 Cols) & Dashboard Geral Offline.**

---

## 5. Massa de Dados Corporativa (~1,53 GB — 4 Verticais, FAT32 Ready)

Todos os arquivos possuem menos de **500 MB** para cópia integral em pendrives **FAT32**.

| Vertical | Pasta | Arquivos | Especificação |
| :--- | :--- | :--- | :--- |
| **01 — Planilhas & BI** | `01_planilhas_e_dados/` | `planilha_financeira_pesada.xlsx` (~25 MB) · `dados_vendas_2M_linhas.csv` (~201 MB) | 250k linhas + >1M fórmulas / 2M registros |
| **02 — Design, Imagem & Vídeo** | `02_design_imagem_e_video/` | `.tif` 96 MP (~275 MB) · `.svg` 100k vetores (~7,3 MB) · `.pdf` 50 págs (~57,5 MB) · `.mp4` 4K 60fps (~270 MB) | Adobe / Corel / DaVinci / Premiere / VLC |
| **03 — 3D, Arquitetura & CAD** | `03_3d_arquitetura_e_cad/` | `.stl` 1,5M triângulos (~72 MB) · `.obj` 440k faces (~15 MB) · `.dxf` R12 223k entidades (~17,4 MB) | AutoCAD / Revit / Blender / SketchUp |
| **04 — Dev, Bancos & Compactação** | `04_dev_banco_e_compactacao/` | `.sqlite` 2,56M reg (~278 MB) · [`consultas_teste.sql`](arquivos_pesados/04_dev_banco_e_compactacao/consultas_teste.sql) · `.zip` 15k arqs (~89 MB) · `.jsonl` 775k logs (~260 MB) | VS Code / DBeaver / DataGrip / Git |

---

## 6. Estrutura do Repositório

```text
FURYBENCH/
├── .gitignore
├── BAIXAR_FERRAMENTAS_PORTATEIS.bat
├── BAIXAR_FURMARK_PORTATIL.bat
├── COPIAR_PARA_LOCAL.bat
├── FURYBENCH.bat
├── GERAR_ARQUIVOS_PESADOS.bat
├── LEIA-ME.txt
├── README.md
├── RODAR_BENCHMARK.bat
├── arquivos_pesados/
│   └── 04_dev_banco_e_compactacao/
│       └── consultas_teste.sql
├── resultados/
│   └── .gitkeep
└── scripts/
    ├── benchmark.ps1
    ├── gerar_arquivos.py
    └── launcher.ps1
```

---

## 7. Implantação e Guia Operacional

1. **Baixe a Release Portátil (`v2.1.0`):** extraia `FURYBENCH_PRO_v2.1_Portatil_Completo_Tools.zip` (já vem com **FurMark 2** e **LibreHardwareMonitor** prontos) ou clone o repo e rode [`BAIXAR_FERRAMENTAS_PORTATEIS.bat`](BAIXAR_FERRAMENTAS_PORTATEIS.bat).
2. **Massa de Dados (~1,53 GB):** baixe **`arquivos_pesados_v1.zip`** na aba **Releases** e extraia na raiz do projeto (ou execute [`GERAR_ARQUIVOS_PESADOS.bat`](GERAR_ARQUIVOS_PESADOS.bat) com Python 3.10+).
3. **Executar via Launcher Dark Mode:** dê dois cliques em **[`FURYBENCH.bat`](FURYBENCH.bat)** (clique em **Elevar p/ Admin** para liberar sensores °C de CPU/NVMe e limpeza multi-usuário completa), escolha **Notebook** ou **Desktop / Workstation** e o modo **Corporativo** ou **Pesado / Extremo**.
4. **Acompanhar a Frota:** abra [`resultados\DASHBOARD_FURYBENCH.html`](resultados/.gitkeep) pelo botão **Dashboard Geral** do Launcher ou pelo link no topo de qualquer relatório.
5. **Teste Prático nos Softwares:** execute [`COPIAR_PARA_LOCAL.bat`](COPIAR_PARA_LOCAL.bat) para copiar a massa de dados para `C:\TesteMaquinas_Local` e siga o checklist de [`LEIA-ME.txt`](LEIA-ME.txt).

### Uso via Linha de Comando (`scripts/benchmark.ps1`)

```powershell
# Perfil Desktop Corporativo (~6 min, com multi-abas reais + FurMark 2 + Win 7d + Sensores C)
powershell -STA -ExecutionPolicy Bypass -File scripts\benchmark.ps1 -TipoEstacao Desktop -Modo Corporativo

# Perfil Desktop Pesado / Extremo (15 min burn-in)
powershell -STA -ExecutionPolicy Bypass -File scripts\benchmark.ps1 -TipoEstacao Desktop -Modo Pesado -DuracaoMinutos 15

# Perfil Notebook Pesado / Extremo (12 min burn-in)
powershell -STA -ExecutionPolicy Bypass -File scripts\benchmark.ps1 -TipoEstacao Notebook -Modo Pesado

# Triagem expressa (~1 min) preservando configs atuais
powershell -STA -ExecutionPolicy Bypass -File scripts\benchmark.ps1 -Quick -SemOtimizacao -NoBrowser
```

Parâmetros suportados: `-TipoEstacao Auto|Notebook|Desktop`, `-Modo Corporativo|Pesado`, `-DuracaoMinutos <int>`, `-Quick`, `-NoBrowser`, `-NoGui`, `-SemOtimizacao`, `-SemLimpeza`, `-SomenteUsuarioAtual`, `-SemAltoDesempenho`, `-SemNavegadorAbas`, `-SemFurMarkOficial`.
