# FURYBENCH PRO v3.0 — Suíte Corporativa de Homologação, Raio-X Rápido, SMART/Bateria, WHEA, Compliance TI, PDF & Rede

![Versão](https://img.shields.io/badge/Vers%C3%A3o-PRO%20v3.0-0EA5E9?style=flat-square)
![Plataforma](https://img.shields.io/badge/Plataforma-Windows%2010%20%2F%2011%20(x64)-0078D4?style=flat-square&logo=windows&logoColor=white)
![Launcher](https://img.shields.io/badge/Interface-WPF%20Dark%20Mode%20(Notebook%20%7C%20Desktop%20%7C%20Raio--X)-1F2937?style=flat-square)
![Motores GPU & Térmico](https://img.shields.io/badge/GPU%20%2B%20Sensores-FurMark%202%20%2B%20LibreHardwareMonitor%200.9.6-EA580C?style=flat-square&logo=opengl&logoColor=white)
![Relatório](https://img.shields.io/badge/Laudo-Dark%20HTML%20%2B%20PDF%20%2B%20Dashboard%20%2B%20CSV%20(86%20KPIs)-7C3AED?style=flat-square)

> Plataforma corporativa portátil e dark-mode de auditoria técnica, **Modo Raio-X Rápido (~5–8s zero estresse)**, saúde **SMART de SSD/NVMe e Bateria (Notebooks)**, auditoria **Windows 7 dias + erros de hardware WHEA**, **Compliance de Segurança & Rede**, **monitoramento de pico térmico (°C)** com **LibreHardwareMonitor v0.9.6 portátil** (e instalação sob demanda do driver **PawnIO** no Launcher), higienização segura multi-usuário, simulação real multi-abas, **Geeks3D FurMark 2 portátil**, estresse adaptativo Full-System, **impressão em PDF**, **Pasta Central em Rede** e **alertas via Webhook (Discord / Teams / JSON)**.

---

## 1. Perfis de Estação e Modos de Execução (`FURYBENCH.bat` & `RAIOX_RAPIDO_5S.bat`)

Ao abrir [`FURYBENCH.bat`](FURYBENCH.bat) (ou [`RODAR_BENCHMARK.bat`](RODAR_BENCHMARK.bat)), o **Launcher WPF Dark Mode** ([`scripts/launcher.ps1`](scripts/launcher.ps1)) identifica automaticamente o chassi (**Notebook** ou **Desktop**) e disponibiliza campos opcionais de **Patrimônio**, **Setor** e **Técnico**, configuração de **Rede / Alertas**, botão **Driver CPU °C (PawnIO)** sob demanda, **RAIO-X 5s**, **Dashboard Geral**, **FurMark 2 GUI**, **LibreHardwareMonitor** e **Elevar p/ Admin**:

| Modo / Atalho | Comportamento | Indicado Para |
| :--- | :--- | :--- |
| **[`RAIOX_RAPIDO_5S.bat`](RAIOX_RAPIDO_5S.bat)**<br>*(ou botão **RAIO-X 5s**)* | • `-SomenteAuditoria`: **zero estresse**, sem limpeza e sem alterar plano de energia<br>• Inventário completo + Windows 7d/WHEA + SSD SMART + Bateria + Compliance TI + Rede/Ping + Startup em **~5–8s**<br>• Emite Laudo HTML Dark Mode (pronto para PDF), atualiza CSV (`86 KPIs`) e Dashboard | Triagem expressa em lote, suporte presencial, entrada/saída de ativos e inventário diário |
| **Uso Corporativo**<br>*(Notebook ou Desktop ~6 min)* | • Perfil isolado Edge/Chrome com **18 (Notebook)** ou **25 (Desktop)** abas reais<br>• Simulador concorrente: **24–32 abas SaaS + Excel + Reunião 1080p + I/O**<br>• FurBench OpenGL `1280×720` + **FurMark 2 Oficial 720p** *(opcional)*<br>• Telemetria °C contínua + Auditoria completa + Estresse adaptativo + Nota `0–100` | Homologação completa para trabalho diário administrativo, BI, vendas e desenvolvimento |
| **Pesado / Extremo**<br>*(Burn-in 12–15+ min)* | • Estresse contínuo pesado (**95% → 100%**, matrizes 64×64, RAM até **74%**)<br>• Raytrace, Imagem 4K, Cripto 512 MB, Disco QD8/DB, FurBench `900p`/`1080p` + **FurMark 2 Full HD 1080p (60s)**<br>• Grava **Pico Térmico °C** contínuo e **Teto Sustentável Máximo (%)** | Burn-in de placa/PSU/VRM/refrigeração, workstations CAD/vídeo e validação térmica extrema |

> **Isolamento garantido no teste Multi-Abas:** o perfil temporário de navegador utiliza um `--user-data-dir` exclusivo em `%TEMP%` e encerra apenas os processos desse token isolado, preservando integralmente suas abas pessoais e sessões abertas.

---

## 2. Novos Módulos v3.0: SMART/Bateria, WHEA 7d, Compliance TI, PDF & Rede Central

### A) Saúde de SSD/NVMe (SMART) & Bateria (Notebooks)
- **Armazenamento:** `Get-PhysicalDisk` / `Get-StorageReliabilityCounter` + sensores `Storage` (`Level` / `Data`) do LibreHardwareMonitor reportam **vida útil restante (%)**, **TB/GB gravados**, **erros de leitura/escrita SMART**, **horas ligado** e **temperatura (°C)** com alerta automático (`CRITICO` quando `< 20%` ou `Erros SMART > 0`; `ATENCAO` `< 45%`).
- **Bateria (Notebooks):** `powercfg /batteryreport /xml` (com fallback `root\wmi`) lê **capacidade de projeto vs. carga máxima atual (mWh)**, **ciclos** e percentual de saúde (`>= 80%` `SAUDAVEL`, `60–79.9%` `DESGASTE MODERADO`, `< 60%` `TROCA RECOMENDADA`).

### B) Auditoria Windows 7 Dias + Erros de Hardware WHEA
Logo na coleta inicial, [`scripts/benchmark.ps1`](scripts/benchmark.ps1) audita o Visualizador de Eventos do Windows (`Get-WinEvent`) nos últimos 7 dias com filtros estritos:
- **Erros Críticos de Hardware (WHEA):** `Microsoft-Windows-WHEA-Logger` (`IDs 17, 18, 19, 20, 47`) elevando imediatamente o status Windows 7d para **`CRITICO`**.
- **Desligamentos Inesperados / Queda de Energia:** `Microsoft-Windows-Kernel-Power` (`ID 41`) e `EventLog` (`ID 6008`).
- **Telas Azuis (BSOD / BugCheck):** `BugCheck` / `WER` (`ID 1001`) + contagem de arquivos `.dmp` recentes em `C:\Windows\Minidump`.
- **Desligamento Térmico (ACPI):** `Microsoft-Windows-Kernel-Power` (`IDs 86, 87, 125`).
- **Erros de Disco, Controladora & NTFS:** `disk`, `stornvme`, `storahci`, `iaStor*`, `SpacePort`, `volmgr` (`IDs 7, 11, 51, 129, 153`) e `Ntfs` (`ID 55`).
- **Reset de Driver de Vídeo (TDR):** `Display` (`ID 4101`).
- **Falhas e Travamentos de Apps:** `Application Error` (`ID 1000`) e `Application Hang` (`ID 1002`), listando os Top 5 executáveis afetados *(plus reinícios normais `User32 ID 1074` apenas como contexto)*.

### C) Compliance Corporativo, Rede, Periféricos, Inicialização & PawnIO
- **Memória RAM Single vs. Dual/Multi-Channel:** alerta automaticamente quando apenas 1 pente ocupa placa com 2+ slots.
- **Segurança & Licenciamento (sem exigir Admin):** **TPM 2.0**, **Secure Boot**, **BitLocker (`C:`)**, **Antivírus/EDR** (`root\SecurityCenter2`, ex.: Defender, CrowdStrike etc.) e **Ativação do Windows** (`SoftwareLicensingProduct`).
- **Rede & Latência ao Gateway:** identifica adaptadores ativos e alerta quando rede cabeada está negociando em **`100 Mbps`** em vez de `1 Gbps+`, somando 3 pings ao gateway padrão (latência média e perda `%`).
- **Periféricos & Startup:** inventaria câmeras, dispositivos de áudio e programas carregados na inicialização (`Win32_StartupCommand`).
- **Sensores CPU °C + Driver PawnIO sob demanda:** usa **LibreHardwareMonitor v0.9.6** (`LICENSE` MPL-2.0 — https://github.com/LibreHardwareMonitor/LibreHardwareMonitor), `nvidia-smi.exe`, Geeks3D FurMark 2 e fallbacks ACPI/SMART. No Launcher, o badge exibe `LHM + PAWNIO OK` ou `LHM OK (SEM PAWNIO)`, com botão **Driver CPU C (PawnIO)** para baixar e iniciar o instalador oficial assinado (`github.com/namazso/PawnIO.Setup`, ~3,3 MB) sob demanda com elevação UAC — **sem embutir executáveis de terceiros extras no ZIP**.

### D) Laudo PDF, Patrimônio, Dashboard Centralizado (86 KPIs) & Webhooks
- **Patrimônio, Setor e Técnico + Impressão PDF:** preenchimento no Launcher ou via CLI; relatório Dark Mode possui botão **`IMPRIMIR / PDF`** e folha de estilo `@media print` em fundo branco corporativo pronto para assinatura/arquivamento.
- **Dashboard Geral Offline (`resultados\DASHBOARD_FURYBENCH.html`):** lê **86 colunas KPI** de `comparativo_maquinas.csv`, diferencia execuções **Raio-X (`Score = -1`)** das médias gerais, exibe **Patrimônio / Setor / Técnico**, **SSD % / Status**, **Bateria %**, **WHEA 7d**, **Rede**, filtros (`Alertas Windows 7d`, `Alertas SSD / Bat / Rede`, `Somente Raio-X`, `Pico >= 80°C`, `Nota < 70`) e link direto para o HTML individual.
- **Consolidação em Rede & Alertas (`furybench_config.json` / botão `Rede / Alertas`):** copie ou configure via interface sem versionar segredos (`furybench_config.json` está no `.gitignore`; use [`furybench_config.exemplo.json`](furybench_config.exemplo.json) como referência):
  - `-PastaCentral`: copia o laudo HTML para a pasta de rede, anexa a linha ao `comparativo_maquinas.csv` central (com retry) e regenera o `DASHBOARD_FURYBENCH.html` da frota inteira.
  - `-WebhookUrl` + `-AlertarSempre`: envia POST JSON para **Discord**, **Microsoft Teams / Power Automate** ou endpoint JSON genérico sempre que houver alerta crítico/atenção (ou sempre com `-AlertarSempre`).

---

## 3. Ferramentas Portáteis Integradas (Pendrive Ready)

- **Geeks3D FurMark 2 (`ferramentas\FurMark\furmark.exe`):** stress/benchmark oficial OpenGL (`EULA.txt` preservado — https://www.geeks3d.com/furmark/), complementado pelo motor nativo **FurBench OpenGL** embutido no script.
- **LibreHardwareMonitor v0.9.6 (`ferramentas\LibreHardwareMonitor\`):** leitura portátil de sensores de hardware (`LICENSE` MPL-2.0 preservada — https://github.com/LibreHardwareMonitor/LibreHardwareMonitor).

Para baixar ou atualizar ambas com validação automática de **SHA-256** antes de copiar para o pendrive:
- [`BAIXAR_FERRAMENTAS_PORTATEIS.bat`](BAIXAR_FERRAMENTAS_PORTATEIS.bat) *(baixa FurMark 2.10.2 + LibreHardwareMonitor v0.9.6 em `ferramentas\`)*
- [`BAIXAR_FURMARK_PORTATIL.bat`](BAIXAR_FURMARK_PORTATIL.bat) *(mantido para baixar apenas o FurMark 2)*

---

## 4. Pipeline Automatizado em 8 Etapas (e Fluxo Raio-X em 3 Etapas)

1. **Motores Nativos (.NET + DirectX WPF + OpenGL):** compilação em memória de `C# 5` via `Add-Type` *(pulado no Modo Raio-X)*.
2. **Higienização Segura Multi-Usuário e Energia:** varre perfis acessíveis em `C:\Users\*` (Temp, CrashDumps, WER, Teams e caches Chrome/Edge/Brave/Opera/Firefox + `C:\Windows\Temp` + `SoftwareDistribution\Download`) **sem tocar** em *Documentos*, *Downloads*, *Desktop*, *Cookies*, *Senhas*, *Histórico* ou *Lixeira*. Ativa *Alto Desempenho* (`powercfg`) + *Melhor Desempenho* Win32 *(pulado no Modo Raio-X)*.
3. **Inventário, Windows 7d + WHEA, SSD/Bateria, Compliance TI & Sensores °C:** coleta hardware completo, auditoria 7 dias, saúde SMART/bateria, segurança/rede/startup e inicializa telemetria térmica.
4. **Bateria de Subsistemas + Multi-Abas + GPU + FurMark 2** *(benchmark completo)*.
5. **Memória RAM & Armazenamento Sem Cache** (`FILE_FLAG_NO_BUFFERING`) *(benchmark completo)*.
6. **Cargas Corporativas Reais do Kit (~1,53 GB)** *(benchmark completo)*.
7. **Estresse Combinado Full-System Adaptativo + Amostragem Térmica (3s)** *(benchmark completo)*.
8. **Nota 0–100, Laudo Dark Mode + PDF (`@media print`), CSV (`86 Cols`), Dashboard Offline, Pasta Central & Webhook.**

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
├── RAIOX_RAPIDO_5S.bat
├── README.md
├── RODAR_BENCHMARK.bat
├── furybench_config.exemplo.json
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

1. **Baixe a Release Portátil (`v3.0.0`):** extraia `FURYBENCH_PRO_v3.0_Portatil_Completo_Tools.zip` (já vem com **FurMark 2** e **LibreHardwareMonitor** prontos) ou clone o repo e rode [`BAIXAR_FERRAMENTAS_PORTATEIS.bat`](BAIXAR_FERRAMENTAS_PORTATEIS.bat).
2. **Massa de Dados (~1,53 GB):** baixe **`arquivos_pesados_v1.zip`** na aba **Releases** e extraia na raiz do projeto (ou execute [`GERAR_ARQUIVOS_PESADOS.bat`](GERAR_ARQUIVOS_PESADOS.bat) com Python 3.10+).
3. **Executar via Launcher Dark Mode:** dê dois cliques em **[`FURYBENCH.bat`](FURYBENCH.bat)** (clique em **Elevar p/ Admin** para liberar sensores °C completos + SMART wear sem restrição e limpeza multi-usuário; use **Driver CPU °C (PawnIO)** caso o badge indique ausência do PawnIO), preencha opcionalmente **Patrimônio / Setor / Técnico**, configure **Rede / Alertas** se usar pasta central/webhook e escolha **RAIO-X 5s** ou **Notebook / Desktop** (**Corporativo** ou **Pesado**).
4. **Raio-X Direto em 2 Cliques:** execute [`RAIOX_RAPIDO_5S.bat`](RAIOX_RAPIDO_5S.bat) em qualquer estação para auditoria imediata (~5–8s) sem alterar configurações da máquina.
5. **Acompanhar a Frota & Exportar PDF:** abra [`resultados\DASHBOARD_FURYBENCH.html`](resultados/.gitkeep) pelo botão **Dashboard Geral** (ou abra o da Pasta Central) e use **`IMPRIMIR / PDF`** em qualquer laudo individual.
6. **Teste Prático nos Softwares:** execute [`COPIAR_PARA_LOCAL.bat`](COPIAR_PARA_LOCAL.bat) para copiar a massa de dados para `C:\TesteMaquinas_Local` e siga o checklist de [`LEIA-ME.txt`](LEIA-ME.txt).

### Uso via Linha de Comando (`scripts/benchmark.ps1`)

```powershell
# Raio-X Rapido (~5-8s) com tag de patrimonio e consolidacao em pasta central + webhook
powershell -STA -ExecutionPolicy Bypass -File scripts\benchmark.ps1 -SomenteAuditoria -Patrimonio "PAT-0142" -Setor "Financeiro" -Tecnico "Thiago" -PastaCentral "\\SERVIDOR\FuryBench" -WebhookUrl "https://discord.com/api/webhooks/..."

# Perfil Desktop Corporativo (~6 min, com multi-abas reais + FurMark 2 + Win 7d/WHEA + Sensores C)
powershell -STA -ExecutionPolicy Bypass -File scripts\benchmark.ps1 -TipoEstacao Desktop -Modo Corporativo -Patrimonio "PAT-0142"

# Perfil Desktop Pesado / Extremo (15 min burn-in)
powershell -STA -ExecutionPolicy Bypass -File scripts\benchmark.ps1 -TipoEstacao Desktop -Modo Pesado -DuracaoMinutos 15

# Perfil Notebook Pesado / Extremo (12 min burn-in)
powershell -STA -ExecutionPolicy Bypass -File scripts\benchmark.ps1 -TipoEstacao Notebook -Modo Pesado

# Triagem expressa (~1 min) preservando configs atuais
powershell -STA -ExecutionPolicy Bypass -File scripts\benchmark.ps1 -Quick -SemOtimizacao -NoBrowser
```

Parâmetros suportados: `-TipoEstacao Auto|Notebook|Desktop`, `-Modo Corporativo|Pesado`, `-DuracaoMinutos <int>`, `-Quick`, `-SomenteAuditoria`, `-Patrimonio <string>`, `-Setor <string>`, `-Tecnico <string>`, `-PastaCentral <string>`, `-WebhookUrl <string>`, `-AlertarSempre`, `-NoBrowser`, `-NoGui`, `-SemOtimizacao`, `-SemLimpeza`, `-SomenteUsuarioAtual`, `-SemAltoDesempenho`, `-SemNavegadorAbas`, `-SemFurMarkOficial`.
