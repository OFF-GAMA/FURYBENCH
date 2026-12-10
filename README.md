# FURYBENCH — Suíte Corporativa de Homologação, Diagnóstico e Estresse Adaptativo de Hardware

![Plataforma](https://img.shields.io/badge/Plataforma-Windows%2010%20%2F%2011%20(x64)-0078D4?style=flat-square&logo=windows&logoColor=white)
![Runtime](https://img.shields.io/badge/Runtime-PowerShell%205.1%20%2B%20.NET%204.x%20(Zero%20Depend%C3%AAncias)-1F2937?style=flat-square&logo=powershell&logoColor=white)
![Motores GPU](https://img.shields.io/badge/Motores%20GPU-OpenGL%20FurBench%20%2B%20DirectX%20WPF%203D-059669?style=flat-square&logo=opengl&logoColor=white)
![Portabilidade](https://img.shields.io/badge/Portabilidade-100%25%20Port%C3%A1til%20(FAT32%20Ready)-D97706?style=flat-square)
![Entregáveis](https://img.shields.io/badge/Entreg%C3%A1veis-Relat%C3%B3rio%20HTML%20Offline%20%2B%20CSV%20(47%20KPIs)-7C3AED?style=flat-square)

> Plataforma corporativa portátil de auditoria técnica, higienização segura, benchmark multi-subsistema e estresse adaptativo Full-System, desenvolvida para que equipes de TI, Infraestrutura e Compras padronizem a homologação de desktops e notebooks antes da aquisição ou alocação em produção.

---

## 1. Visão Geral Executiva

- **Homologação padronizada baseada em evidências (~5 min):** elimina avaliações subjetivas com métricas reproduzíveis de processamento, memória, armazenamento sem cache e estabilidade gráfica/térmica em um único ciclo automatizado.
- **Simulação fiel dos 4 perfis operacionais da empresa:** valida diretamente cargas representativas de **Planilhas & BI**, **Design, Imagem & Vídeo 4K**, **3D, Arquitetura & CAD** e **Engenharia de Software, Bancos & Compactação**.
- **Estresse adaptativo em malha fechada (Teto Sustentável Máximo %):** pressiona CPU, GPU OpenGL, RAM e Disco em conjunto e reduz automaticamente a carga caso detecte engasgos, saturação de memória, latência crítica de I/O ou *throttling* térmico, revelando a capacidade real contínua do equipamento.
- **Zero instalação e operação 100% offline:** executa diretamente de um pendrive (compatível com FAT32) ou compartilhamento de rede sem exigir instalação de agentes, privilégios administrativos obrigatórios ou conexão externa.

---

## 2. Arquitetura do Pipeline Automatizado (8 Etapas)

Ao executar [`RODAR_BENCHMARK.bat`](RODAR_BENCHMARK.bat), o motor [`scripts/benchmark.ps1`](scripts/benchmark.ps1) orquestra as seguintes etapas sequenciais:

| Etapa | Módulo | Descrição Técnica |
| :---: | :--- | :--- |
| **1** | **Inicialização dos Motores Nativos** | Compila em memória blocos `C# 5` via `Add-Type` sobre `.NET 4.x`, habilitando Win32 unbuffered I/O (`VirtualAlloc` + flags diretas), motor gráfico WPF DirectX 3D e contexto OpenGL GLSL sem instaladores externos. |
| **2** | **Higienização Segura e Perfil de Energia** | Remove apenas resíduos descartáveis e aplica o perfil *Alto Desempenho* via `powercfg` (evitando planos duplicados); em notebooks Windows 11 *Modern Standby*, aplica o overlay *Melhor Desempenho* via Win32 (`PowerSetActiveOverlayScheme`) e trava CPU máxima em 100% na tomada. |
| **3** | **Inventário Técnico de Hardware** | Coleta fabricante/modelo de CPU (núcleos, threads e clock), RAM (capacidade total/livre, tipo DDR e frequência MHz), discos físicos (`NVMe`/`SSD`/`HDD`), espaço livre em `C:`, plano de energia ativo e GPU/VRAM via WMI, Registro 64-bit e *fallback* por `GL_RENDERER` OpenGL. |
| **4** | **Bateria de Benchmarks por Subsistema** | Executa testes isolados de **CPU Single/Multi-Core** (Crivo de Eratóstenes, FP64, SHA-256 e Matrizes), **Raytracing 3D em CPU** (`MRays/s`), **Imagem 4K** (`Gaussian Blur 5×5` + `Sobel`, `MP/s`), **Criptografia/Compressão paralela** (`AES-256`, `SHA-256` e `GZip`, `MB/s`), **ETL/ERP** (ordenação de 2,5M chaves + Regex), **GPU 3D DirectX Adaptativo** (WPF `Viewport3D` escalando de 16 mil até 520 mil triângulos) e **FurBench OpenGL** (shader GLSL `#version 120`, VSync OFF via `wglSwapIntervalEXT(0)`, escala adaptativa 1..10 e proteção anti-TDR, medindo Score, FPS médio/mín/máx/1% Low e estabilidade térmica; detecta ainda o FurMark oficial se presente em `ferramentas\FurMark\`). |
| **5** | **Memória RAM e Armazenamento Interno** | Mede largura de banda de RAM (`Write`, `Read`, `Copy` em `GB/s`) e **Latência Aleatória DRAM** em `ns` (*pointer-chasing* de 64 MB com algoritmo de Sattolo). No disco interno (`%TEMP%`), executa I/O sem cache Win32 (`FILE_FLAG_NO_BUFFERING \| FILE_FLAG_WRITE_THROUGH`): Sequencial 1 GB, Random 4K **QD1**, **Multi-Thread QD8**, **Misto 70/30 Banco de Dados** e rajada de **2.500 arquivos pequenos**. |
| **6** | **Cargas Corporativas Reais** | Processa arquivos reais do kit local: parse e agregação do CSV de 2M linhas, varredura de 775 mil logs JSONL, extração/compressão do ZIP com 15.000 arquivos e *streaming* + verificação SHA-256 do vídeo 4K e da imagem TIFF de 96 MP. |
| **7** | **Estresse Combinado Full-System Adaptativo** | Ocupa o tempo restante até completar ~5 minutos pressionando **CPU + GPU OpenGL (Fur-Torus) + RAM + Disco simultaneamente**. Um controlador em malha fechada + *watchdog* monitoram *jitter* do Windows, pressão de RAM (`> 84–88%`), latência de disco (`> 1200 ms`), FPS da GPU e quedas térmicas (*throttling*), reduzindo carga e liberando RAM automaticamente em caso de gargalo e tentando reescalar até estabilizar no **Teto Sustentável Máximo (%)**. |
| **8** | **Emissão de Laudo HTML e Consolidação CSV** | Gera e abre no navegador padrão um painel HTML 100% offline com **3 gráficos SVG vetoriais**, registro de decisões adaptativas e parecer por área (`APROVADA`, `COM RESSALVAS` ou `REPROVADA`), além de acrescentar uma nova linha padronizada em `resultados/comparativo_maquinas.csv` (47 colunas, UTF-8 com BOM, delimitador `;`). |

---

## 3. Governança, Segurança e Conformidade de TI

### Escopo de Limpeza Segura (somente arquivos descartáveis)
- Temporários de usuário (`%TEMP%`) e temporários globais de sistema (`C:\Windows\Temp`, quando executado como Administrador);
- Arquivos de diagnóstico encerrados (`CrashDumps` e relatórios do *Windows Error Reporting* — WER);
- Cache de disco transitório dos navegadores Microsoft Edge e Google Chrome;
- Pacotes obsoletos livres em `SoftwareDistribution\Download`.

### Garantias de Preservação & Segurança
- **Preservação absoluta de dados corporativos:** nunca acessa, altera ou remove arquivos de *Documentos*, *Downloads*, *Área de Trabalho (Desktop)*, *Cookies*, *Senhas*, *Histórico*, *Favoritos* ou *Lixeira*.
- **Proteção contra symlinks e arquivos em uso:** ignora automaticamente pontos de reparse (`ReparsePoint`) e arquivos bloqueados por processos ativos sem interromper a auditoria.
- **Execução 100% local e offline:** nenhuma métrica de inventário, arquivo ou relatório é enviada pela rede ou armazenada externamente.
- **Proteção de estabilidade do equipamento:** utiliza proteção anti-TDR no motor OpenGL e liberação preventiva de memória RAM no controlador adaptativo para evitar travamentos do driver de vídeo ou exaustão do sistema durante o estresse.

---

## 4. Massa de Dados Corporativa (~1,53 GB — 4 Verticais, FAT32 Ready)

Todos os arquivos individuais possuem tamanho inferior a **500 MB** para garantir cópia integral em pendrives formatados em **FAT32**.

| Vertical | Diretório | Arquivo | Tamanho Aprox. | Especificação Técnica | Aplicações Alvo |
| :--- | :--- | :--- | :---: | :--- | :--- |
| **Planilhas & BI** | `arquivos_pesados/01_planilhas_e_dados/` | `planilha_financeira_pesada.xlsx` | ~25 MB | 4 abas, 250 mil linhas e >1 milhão de fórmulas (`IF`, `VLOOKUP`, `SUMIFS`) | Microsoft Excel, LibreOffice Calc |
| **Planilhas & BI** | `arquivos_pesados/01_planilhas_e_dados/` | `dados_vendas_2M_linhas.csv` | ~201 MB | 2.000.000 de registros em 13 colunas estruturadas | Power BI, Excel Power Query |
| **Design, Imagem & Vídeo** | `arquivos_pesados/02_design_imagem_e_video/` | `imagem_ultra_alta_res_12000x8000.tif` | ~275 MB | Imagem RGB 96 Megapixels (`12000×8000`) | Adobe Photoshop, GIMP |
| **Design, Imagem & Vídeo** | `arquivos_pesados/02_design_imagem_e_video/` | `arte_vetorial_complexa_100k_objetos.svg` | ~7,3 MB | 100.000+ elementos vetoriais organizados em 5 camadas | Illustrator, CorelDRAW, Browser |
| **Design, Imagem & Vídeo** | `arquivos_pesados/02_design_imagem_e_video/` | `catalogo_pesado_50_paginas_alta_res.pdf` | ~57,5 MB | Catálogo técnico com 50 páginas em alta resolução | Adobe Acrobat, Edge, Chrome |
| **Design, Imagem & Vídeo** | `arquivos_pesados/02_design_imagem_e_video/` | `video_4k_60fps_alto_bitrate.mp4` | ~270 MB | Vídeo 4K UHD `3840×2160` @ `60 fps` (15 segundos) | Premiere, DaVinci Resolve, CapCut, VLC |
| **3D, Arquitetura & CAD** | `arquivos_pesados/03_3d_arquitetura_e_cad/` | `modelo_3d_alta_densidade_1_5M_triangulos.stl` | ~72 MB | Malha STL binária de alta densidade (1,5M triângulos) | Blender, SketchUp, Rhino, 3D Viewer |
| **3D, Arquitetura & CAD** | `arquivos_pesados/03_3d_arquitetura_e_cad/` | `cena_arquitetura_complexa.obj` | ~15 MB | Cena multiobjeto (24 objetos, ~440 mil faces) | Blender, SketchUp, Rhino, 3ds Max |
| **3D, Arquitetura & CAD** | `arquivos_pesados/03_3d_arquitetura_e_cad/` | `planta_industrial_pesada_200k_entidades.dxf` | ~17,4 MB | Planta técnica DXF R12 com 223 mil entidades em 8 layers | AutoCAD, BricsCAD, LibreCAD, Revit |
| **Dev, Bancos & Compactação** | `arquivos_pesados/04_dev_banco_e_compactacao/` | `banco_erp_empresa.sqlite` | ~278 MB | Base relacional indexada com 2,56 milhões de registros | DBeaver, DB Browser for SQLite, DataGrip |
| **Dev, Bancos & Compactação** | `arquivos_pesados/04_dev_banco_e_compactacao/` | `consultas_teste.sql` | ~2,2 KB | 4 queries pesadas (`JOIN` 4 tabelas, Top 50, `LIKE` full scan, agregação mensal) | DBeaver, DataGrip, CLI `sqlite3` |
| **Dev, Bancos & Compactação** | `arquivos_pesados/04_dev_banco_e_compactacao/` | `projeto_dev_15000_arquivos.zip` | ~89 MB | Repositório compactado com 15.000+ arquivos pequenos e blobs | VS Code, 7-Zip, WinRAR, Git |
| **Dev, Bancos & Compactação** | `arquivos_pesados/04_dev_banco_e_compactacao/` | `dataset_logs_json_250MB.jsonl` | ~260 MB | 775 mil eventos estruturados em formato NDJSON | VS Code, Notepad++, Python, ELK |

---

## 5. Estrutura do Repositório

```text
FURYBENCH/
├── .gitignore
├── COPIAR_PARA_LOCAL.bat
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
    └── gerar_arquivos.py
```

> Os binários de massa de dados (`*.xlsx`, `*.csv`, `*.tif`, `*.svg`, `*.pdf`, `*.mp4`, `*.stl`, `*.obj`, `*.dxf`, `*.sqlite`, `*.zip`, `*.jsonl`) são deliberadamente mantidos fora do controle de versão Git devido ao limite de 100 MB por arquivo do GitHub.

---

## 6. Implantação e Guia Operacional (Quick Start)

### Passo 1 — Obter a Massa de Dados (~1,53 GB)
- **Opção A (Recomendada — Sem dependência de Python):** acesse a aba **Releases** deste repositório, baixe o pacote `arquivos_pesados_v1.zip` (~922,4 MB) e extraia seu conteúdo na **raiz** do projeto para compor a pasta `arquivos_pesados\`.
- **Opção B (Geração local via Python 3.10+):** execute [`GERAR_ARQUIVOS_PESADOS.bat`](GERAR_ARQUIVOS_PESADOS.bat) para criar integralmente os 12 arquivos pesados na pasta `arquivos_pesados\`.

### Passo 2 — Executar o Benchmark e Estresse Automatizado (~5 min)
1. Copie a pasta completa do kit para um pendrive ou compartilhamento de rede.
2. Na estação alvo, execute [`RODAR_BENCHMARK.bat`](RODAR_BENCHMARK.bat) com dois cliques *(opcional: clique com o botão direito → **Executar como administrador** para estender a limpeza segura também a `C:\Windows\Temp`)*.
3. Ao término da bateria (~5 minutos), o laudo HTML completo será aberto automaticamente no navegador padrão.

### Passo 3 — Validação Prática nos Softwares Corporativos
1. Execute [`COPIAR_PARA_LOCAL.bat`](COPIAR_PARA_LOCAL.bat) para replicar `arquivos_pesados\` em `C:\TesteMaquinas_Local` via `robocopy`, eliminando gargalos de USB ou rede durante os testes nos aplicativos.
2. Siga os cenários cronometrados e valores de referência descritos em [`LEIA-ME.txt`](LEIA-ME.txt).

### Parâmetros Avançados via PowerShell

| Parâmetro | Tipo | Descrição Operacional |
| :--- | :---: | :--- |
| `-DuracaoMinutos <int>` | Inteiro | Define o alvo de duração total do ciclo até o término do estresse adaptativo (padrão: `5`). |
| `-Quick` | Switch | Executa bateria reduzida de validação rápida (~1 minuto) para triagem inicial. |
| `-NoBrowser` | Switch | Gera os relatórios HTML e CSV normalmente sem abrir o navegador ao final. |
| `-NoGui` | Switch | Suprime a janela 3D WPF durante a fase DirectX, mantendo logs e saída em console. |
| `-SemOtimizacao` | Switch | Desativa simultaneamente a limpeza segura e a troca automática de plano de energia. |
| `-SemLimpeza` | Switch | Mantém a otimização de energia e ignora apenas a etapa de higienização de arquivos. |
| `-SemAltoDesempenho` | Switch | Executa a higienização e o benchmark preservando o plano de energia atual da máquina. |

```powershell
# Homologação estendida com 10 minutos de estresse total
powershell -STA -ExecutionPolicy Bypass -File scripts\benchmark.ps1 -DuracaoMinutos 10

# Triagem rápida (~1 min) em modo silencioso para coleta automatizada
powershell -STA -ExecutionPolicy Bypass -File scripts\benchmark.ps1 -Quick -NoBrowser

# Execução preservando configurações atuais de arquivos temporários e energia
powershell -STA -ExecutionPolicy Bypass -File scripts\benchmark.ps1 -SemOtimizacao -NoGui -NoBrowser
```

---

## 7. Entregáveis e Indicadores de Decisão (KPIs)

Cada estação avaliada produz automaticamente evidências auditáveis dentro da pasta `resultados\`:

1. **Laudo Individual em HTML (`resultados\relatorio_<MAQUINA>_<DATA>.html`):**
   - **Score Geral**, **Teto Sustentável Máximo (%)** sob carga combinada, **Score FurBench OpenGL**, **FPS médio / mín / máx / 1% Low** e **Estabilidade Térmica**;
   - **3 gráficos SVG vetoriais offline** (linha do tempo FurBench OpenGL, Carga vs. Vazão adaptativa e telemetria contínua de CPU/RAM/Jitter);
   - **Histórico completo de decisões adaptativas** do controlador em malha fechada;
   - **Matriz de Parecer por Vertical de Negócio** (`APROVADA`, `COM RESSALVAS` ou `REPROVADA`) para *Planilhas/BI*, *Design/Vídeo 4K*, *3D/CAD* e *Dev/Bancos*.
2. **Planilha Consolidada Multi-Máquinas (`resultados\comparativo_maquinas.csv`):**
   - Arquivo CSV com **47 colunas padronizadas** (codificação UTF-8 com BOM e delimitador `;` para abertura direta no Excel corporativo), acrescentando uma linha por execução para ranqueamento comparativo de lotes de hardware.

---

## 8. Requisitos Técnicos

- **Sistema Operacional:** Windows 10 ou Windows 11 (x64).
- **Para rodar o benchmark (`RODAR_BENCHMARK.bat`):** zero dependências — utiliza apenas componentes nativos do Windows (**PowerShell 5.1**, **.NET Framework 4.x**, **WPF/DirectX** e **OpenGL** integrado ao driver de vídeo).
- **Permissões:** funciona com conta de usuário padrão; privilégios administrativos são opcionais e recomendados apenas quando se deseja incluir `C:\Windows\Temp` na limpeza inicial.
- **Para gerar a massa de dados localmente (`GERAR_ARQUIVOS_PESADOS.bat`):** apenas se não for utilizado o pacote pronto de **Releases** — requer Python 3.10+ e bibliotecas `numpy`, `pandas`, `xlsxwriter`, `pillow`, `opencv-python` e `pypdf`.
