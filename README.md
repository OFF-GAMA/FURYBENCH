# FURYBENCH PRO v2.0 — Suíte Corporativa de Homologação, Multi-Abas, Estresse Extremo & FurMark 2

![Versão](https://img.shields.io/badge/Vers%C3%A3o-PRO%20v2.0-0EA5E9?style=flat-square)
![Plataforma](https://img.shields.io/badge/Plataforma-Windows%2010%20%2F%2011%20(x64)-0078D4?style=flat-square&logo=windows&logoColor=white)
![Launcher](https://img.shields.io/badge/Interface-WPF%20Dark%20Mode%20(Notebook%20%7C%20Desktop)-1F2937?style=flat-square)
![Motores GPU](https://img.shields.io/badge/GPU-FurMark%202%20Port%C3%A1til%20%2B%20FurBench%20OpenGL%20%2B%20DirectX-EA580C?style=flat-square&logo=opengl&logoColor=white)
![Relatório](https://img.shields.io/badge/Laudo-HTML%20Dark%20Mode%20(0--100)%20%2B%20CSV%20(56%20KPIs)-7C3AED?style=flat-square)

> Plataforma corporativa portátil e dark-mode de auditoria técnica, higienização segura, simulação real multi-abas, benchmark multi-subsistema, **Geeks3D FurMark 2 portátil** e estresse adaptativo Full-System. Projetada com perfis dedicados para **Notebook** e **Desktop / Workstation** nos modos **Corporativo** e **Pesado / Extremo**, pronta para execução direta em pendrive ou rede.

---

## 1. Perfis de Estação e Modos de Execução (`FURYBENCH.bat`)

Ao abrir [`FURYBENCH.bat`](FURYBENCH.bat) (ou [`RODAR_BENCHMARK.bat`](RODAR_BENCHMARK.bat)), o **Launcher WPF Dark Mode** ([`scripts/launcher.ps1`](scripts/launcher.ps1)) identifica automaticamente o chassi (**Notebook** ou **Desktop**) e oferece duas abas dedicadas com escolha independente de intensidade:

| Aba / Estação | Modo **Uso Corporativo** *(Padrão ~6 min)* | Modo **Pesado / Extremo** *(Burn-in 12–15+ min)* |
| :--- | :--- | :--- |
| **Notebook** | • Perfil isolado Edge/Chrome com **18 abas HTML5/Canvas**<br>• Simulador concorrente: **24 abas SaaS + Excel + Reunião 1080p + Docs I/O**<br>• FurBench OpenGL `1280×720` + **FurMark 2 Oficial 720p** *(opcional)*<br>• RAM/SSD NVMe + Estresse combinado Full-System<br>• Verifica throttling térmico e uso na tomada (AC) vs bateria | • Estresse contínuo pesado (**95% → 100%**, matrizes 64×64, RAM até **74%**)<br>• Raytrace 720p, Imagem 4K ×14, Cripto 512 MB, Disco 2 GB QD8/DB<br>• FurBench `1600×900` (42s) + **FurMark 2 Oficial Full HD 1080p (60s)**<br>• Identifica thermal throttling e o **Teto Sustentável Máximo (%)** |
| **Desktop / Workstation** | • Perfil isolado Edge/Chrome com **25 abas pesadas**<br>• Simulador concorrente: **32 abas SaaS + Excel 250k + Reunião 1080p + I/O**<br>• Régua Desktop corporativa mais exigente em GPU/Multi-Core<br>• FurBench `1280×720` + **FurMark 2 Oficial 720p** + Disco QD8<br>• Nota 0–100 por perfil departamental | • Burn-in Workstation prolongado (~15 min padrão, configurável até 30 min)<br>• GPU estresse combinado `1024×600` + FurBench **Full HD `1920×1080` (42s)**<br>• **FurMark 2 Oficial Full HD 1080p (60s)** com leitura de clock/uso/temp<br>• Estressa fonte (PSU), VRM, refrigeração e GPU dedicada |

> **Isolamento garantido no teste Multi-Abas:** o perfil temporário de navegador utiliza um `--user-data-dir` exclusivo em `%TEMP%` e encerra apenas os processos desse token isolado, preservando integralmente suas abas pessoais e sessões abertas.

---

## 2. O que o Laudo HTML Dark Mode Entrega (Visão Executiva)

O relatório abre automaticamente no navegador padrão com tema **100% Dark Mode (`#070A0F` / `#0F1520`)**, eliminando fadiga visual, e apresenta:

1. **Score Geral `0 a 100` (Gauge SVG) + Nota Corporativa `0 a 100` + Classificação (`Classe A+` a `Classe D`)**.
2. **Painel "Para Qual Uso Corporativo Esta Máquina Fica Boa?"** com nota individual `0–100` e selo (`EXCELENTE`, `ATENDE c/ RESSALVAS`, `NÃO INDICADO`) para 6 áreas:
   - *Administrativo, Pacote Office & Reuniões*
   - *Corporativo Pesado Multitarefa (25–35 Abas)*
   - *Financeiro, Controladoria & BI*
   - *Design, Fotografia & Vídeo 4K*
   - *Engenharia 3D, Arquitetura & CAD*
   - *Dev, TI, Containers & Bancos de Dados*
3. **Veredito em Linguagem Direta:**
   - **O QUE ESTA MÁQUINA VAI AGUENTAR:** lista objetiva baseada nos números medidos;
   - **O QUE NÃO VAI AGUENTAR / LIMITAÇÕES:** gargalos reais sem maquiagem (ex.: falta de GPU dedicada, RAM baixa, HDD lento ou *thermal throttling*);
   - **Recomendações Práticas de TI:** ações sugeridas (alocação departamental, upgrade de RAM/SSD/GPU, refrigeração).
4. **3 Gráficos SVG Dark Mode Offline** (Carga vs. Vazão, CPU/RAM/Jitter e FPS OpenGL FurBench), tabela completa de subsistemas, cargas reais do kit e auditoria da limpeza segura.
5. **Consolidação Multi-Máquinas (`resultados/comparativo_maquinas.csv`):** 56 colunas em UTF-8 BOM (`;`) prontas para o Excel corporativo.

---

## 3. FurMark 2 Portátil Integrado (Para Kit e Pendrive)

O FURYBENCH PRO v2.0 executa dois motores gráficos complementares:
- **FurBench OpenGL Embutido:** shader GLSL Fur-Torus nativo sem dependências externas, escala adaptativa `1..10`, VSync OFF e proteção anti-TDR.
- **Geeks3D FurMark 2 Oficial Portátil (`ferramentas\FurMark\furmark.exe`):** quando presente na pasta `ferramentas\FurMark\`, o benchmark detecta e dispara o **FurMark 2 oficial** em linha de comando (`--demo furmark-gl --benchmark --no-score-box --hpgfx 1`), coletando **Score oficial, FPS médio/mín/máx e temperatura/clock da GPU** diretamente no HTML Dark Mode e no CSV.

Para instalar o **FurMark 2.10.2 portátil oficial** com validação automática de **SHA-256** antes de copiar para o pendrive, dê dois cliques em:
- [`BAIXAR_FURMARK_PORTATIL.bat`](BAIXAR_FURMARK_PORTATIL.bat) *(baixa ~34 MB direto da distribuição oficial e extrai em `ferramentas\FurMark\`, já pronto para pendrive FAT32/NTFS)*.

---

## 4. Pipeline Automatizado em 8 Etapas

Ao iniciar um teste em [`scripts/benchmark.ps1`](scripts/benchmark.ps1):

1. **Motores Nativos (.NET + DirectX WPF + OpenGL):** compilação em memória de `C# 5` via `Add-Type`, sem necessidade de instaladores.
2. **Higienização Segura Multi-Usuário e Energia:** varre automaticamente **todos os perfis acessíveis em `C:\Users\*`** (não apenas o usuário conectado), removendo temporários, `CrashDumps`, relatórios WER, cache de **Microsoft Teams**, shader DirectX e caches de **todos os perfis** de Chrome/Edge/Brave/Opera/Firefox (`Default`, `Profile 1`, `Profile 2`...), além de `C:\Windows\Temp` e `SoftwareDistribution\Download` livre — **sem tocar** em *Documentos*, *Downloads*, *Desktop*, *Cookies*, *Senhas*, *Histórico* ou *Lixeira*. O Launcher exibe um botão **Elevar p/ Admin** (UAC) para desbloquear perfis restritos de outras contas, e a flag `-SomenteUsuarioAtual` limita ao perfil ativo quando desejado. Ativa *Alto Desempenho* (`powercfg`) + *Melhor Desempenho* Win32 no Windows 11 *Modern Standby* + CPU 100% na tomada.
3. **Inventário de Hardware:** chassi (Notebook/Desktop), bateria AC/DC, CPU, RAM (DDR/MHz/slots), discos físicos NVMe/SSD/HDD e GPU/VRAM (WMI + Registro 64-bit + OpenGL `GL_RENDERER`).
4. **Bateria de Subsistemas + Multi-Abas + GPU + FurMark 2:** CPU Single/Multi, Raytracing 3D, Filtro 4K Gaussian/Sobel, AES-256/SHA-256/GZip, ERP Sort+Regex, Simulador Corporativo Concorrente + Navegador Multi-Abas Isolado, WPF DirectX 3D, FurBench OpenGL e FurMark 2 Oficial.
5. **Memória RAM & Armazenamento Sem Cache:** banda (`Write/Read/Copy GB/s`), Latência DRAM (`ns`, pointer-chasing 64 MB Sattolo) e Disco Win32 Direct (`FILE_FLAG_NO_BUFFERING | FILE_FLAG_WRITE_THROUGH`): Sequencial 1–2 GB, Random 4K QD1, QD8 Multi-Thread, Misto 70/30 Banco de Dados e rajada de 2.500–4.000 arquivos pequenos.
6. **Cargas Corporativas Reais do Kit (~1,53 GB):** CSV 2M linhas, 775k logs JSONL, extração/compressão ZIP 15.000 arquivos e streaming SHA-256 em vídeo 4K e TIFF 96 MP.
7. **Estresse Combinado Full-System Adaptativo:** CPU + GPU OpenGL Fur-Torus + RAM + Disco em malha fechada até concluir a duração configurada, reduzindo carga e liberando RAM automaticamente se detectar saturação, jitter ou *throttling*.
8. **Nota 0–100, Laudo HTML Dark Mode & CSV Consolidado.**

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

1. **Massa de Dados (~1,53 GB):** baixe **`arquivos_pesados_v1.zip`** na aba **Releases** e extraia na raiz do projeto (ou execute [`GERAR_ARQUIVOS_PESADOS.bat`](GERAR_ARQUIVOS_PESADOS.bat) com Python 3.10+).
2. **FurMark 2 Portátil (Opcional, Recomendado):** dê dois cliques em [`BAIXAR_FURMARK_PORTATIL.bat`](BAIXAR_FURMARK_PORTATIL.bat) para incluir o **FurMark 2.10.2 oficial** no pendrive dentro de `ferramentas\FurMark\`.
3. **Executar via Interface Gráfica (Notebook / Desktop):** dê dois cliques em **[`FURYBENCH.bat`](FURYBENCH.bat)** (ou [`RODAR_BENCHMARK.bat`](RODAR_BENCHMARK.bat)) e escolha a aba **Notebook** ou **Desktop / Workstation** e o modo **Corporativo** ou **Pesado / Extremo**.
4. **Teste Prático nos Softwares:** execute [`COPIAR_PARA_LOCAL.bat`](COPIAR_PARA_LOCAL.bat) para copiar a massa de dados para `C:\TesteMaquinas_Local` e siga o checklist de [`LEIA-ME.txt`](LEIA-ME.txt).

### Uso via Linha de Comando (`scripts/benchmark.ps1`)

```powershell
# Perfil Desktop Corporativo (~6 min, com multi-abas reais + FurMark 2)
powershell -STA -ExecutionPolicy Bypass -File scripts\benchmark.ps1 -TipoEstacao Desktop -Modo Corporativo

# Perfil Desktop Pesado / Extremo (15 min burn-in)
powershell -STA -ExecutionPolicy Bypass -File scripts\benchmark.ps1 -TipoEstacao Desktop -Modo Pesado -DuracaoMinutos 15

# Perfil Notebook Pesado / Extremo (12 min burn-in)
powershell -STA -ExecutionPolicy Bypass -File scripts\benchmark.ps1 -TipoEstacao Notebook -Modo Pesado

# Triagem expressa (~1 min) preservando configs atuais
powershell -STA -ExecutionPolicy Bypass -File scripts\benchmark.ps1 -Quick -SemOtimizacao -NoBrowser
```

Parâmetros suportados: `-TipoEstacao Auto|Notebook|Desktop`, `-Modo Corporativo|Pesado`, `-DuracaoMinutos <int>`, `-Quick`, `-NoBrowser`, `-NoGui`, `-SemOtimizacao`, `-SemLimpeza`, `-SomenteUsuarioAtual`, `-SemAltoDesempenho`, `-SemNavegadorAbas`, `-SemFurMarkOficial`.
