# FURYBENCH PRO v3.1 — Hub Corporativo Unificado, Raio-X, Compliance & Estresse Máximo

![Versão](https://img.shields.io/badge/Vers%C3%A3o-PRO%20v3.1-0EA5E9?style=flat-square)
![Plataforma](https://img.shields.io/badge/Plataforma-Windows%2010%20%2F%2011%20(x64)-0078D4?style=flat-square&logo=windows&logoColor=white)
![Hub Único](https://img.shields.io/badge/Ponto%20de%20Entrada-%C3%9Anico%20(FURYBENCH.bat)-16A34A?style=flat-square)
![Motores GPU & Térmico](https://img.shields.io/badge/GPU%20%2B%20Sensores-FurMark%202%20%2B%20LibreHardwareMonitor%200.9.6-EA580C?style=flat-square&logo=opengl&logoColor=white)
![Relatório](https://img.shields.io/badge/Laudo-Dark%20HTML%20%2B%20PDF%20%2B%20Dashboard%20%2B%20CSV%20(86%20KPIs)-7C3AED?style=flat-square)

> **Como usar em 10 segundos:** extraia a pasta, dê dois cliques em **[`FURYBENCH.bat`](FURYBENCH.bat)** (único executável na pasta!) e escolha tudo direto no **Hub Visual Dark Mode**. Sem bagunça de vários arquivos `.bat` soltos — ferramentas, driver de temperatura e a massa de **Arquivos Pesados (~1,3–1,5 GB)** preparam tudo **numa lapada só** quando você precisar!

---

## 1. Pasta Limpa, Uso Intuitivo (`FURYBENCH.bat`)

Ao abrir a pasta do projeto ou extrair o ZIP da Release no pendrive, você vê apenas o essencial:

```text
FURYBENCH/
├── arquivos_pesados/   <-- Criada automaticamente (1 clique ou ao usar Estresse Máximo)
├── ferramentas/        <-- FurMark 2 + LibreHardwareMonitor já inclusos no ZIP portátil
├── resultados/         <-- Laudos HTML/PDF, comparativo CSV (86 KPIs) e Dashboard Geral
├── scripts/            <-- Motores internos, Hub WPF e modelo furybench_config.exemplo.json
├── FURYBENCH.bat       <-- ÚNICO ARQUIVO PARA CLICAR! (Abre o Hub ou aceita flags CLI)
├── LEIA-ME.txt         <-- Guia rápido passo a passo
└── README.md           <-- Documentação completa
```

---

## 2. Tudo Direto no Hub (3 Passos Simples)

Ao abrir **[`FURYBENCH.bat`](FURYBENCH.bat)** *(dica: clique em **Admin** no Hub para liberar sensores completos de temperatura e limpeza multi-usuário)*:

| O que você quer fazer | Onde clicar no Hub | O que acontece |
| :--- | :--- | :--- |
| **Triagem instantânea (~7s, zero estresse)** | **`RAIO-X 5s`** | Inventário, SSD SMART, Bateria, Windows 7d + WHEA, Compliance TI (TPM/Secure Boot/BitLocker/AV), Rede/Ping e Startup sem estressar a máquina |
| **Homologar PC de escritório (~6 min)** | **Notebook / Desktop → `USO CORPORATIVO`** + **`INICIAR BENCHMARK`** | Abre Edge/Chrome isolado (18–25 abas), simula multitarefa + FurMark 2 720p, higieniza caches de todos os usuários e dá nota `0–100` por setor |
| **Moer máquina grande no talo (12–15 min)** | **Notebook / Desktop → `PESADO / ESTRESSE MAXIMO`** + **`INICIAR BENCHMARK`** | **Marca automaticamente `Preparar/baixar tudo antes`**: garante FurMark + LHM e gera/importa os Arquivos Pesados numa lapada só antes do burn-in máximo (CPU 100%, RAM 74%, GPU 1080p, FurMark 2 Full HD, SSD/Disco real) |
| **Deixar tudo pronto no pendrive antes** | **`Preparar Kit (1 Clique)`** | Baixa FurMark 2 + LHM (se faltar) e gera/importa os Arquivos Pesados offline em segundos nativamente via `.NET/C#` (zero dependência de Python/login!) |
| **Testar nos softwares reais da empresa** | **`Copiar p/ C:\Teste`** | Copia `arquivos_pesados\` para `C:\TesteMaquinas_Local` e abre a pasta para abrir manualmente Excel, Photoshop, AutoCAD, Blender, DBeaver, VS Code etc. |

---

## 3. Como Funciona a Preparação "Numa Lapada Só" (`scripts/preparar_kit.ps1`)

Não importa se o computador da empresa é recém-formatado, está sem Python ou não tem acesso ao GitHub privado:

1. **Ferramentas Portáteis (`ferramentas\`):** o ZIP portátil da Release já traz **Geeks3D FurMark 2.10.2** (`EULA.txt`) e **LibreHardwareMonitor v0.9.6** (`LICENSE` MPL-2.0). Se estiverem faltando (ex.: clone puro do Git), `preparar_kit.ps1` baixa ambos com verificação automática de **SHA-256**.
2. **Arquivos Pesados (`arquivos_pesados\`, 1,3–1,5 GB):**
   - **Espelho local / rede primeiro:** se existir `arquivos_pesados` na **Pasta Central da Rede** configurada ou `arquivos_pesados_v1.zip` em `Downloads`, importa de lá.
   - **Gerador Nativo Windows (.NET/C#) em ~8–15 segundos:** se não houver ZIP/espelho externo, gera nativamente e 100% offline **sem Python e sem internet** os arquivos reais pesados (`dados_vendas_2M_linhas.csv`, `dataset_logs_json_250MB.jsonl`, `projeto_dev_15000_arquivos.zip`, `imagem_ultra_alta_res_12000x8000.tif` 96 MP, `planilha_financeira_pesada.xlsx` 250k linhas, `catalogo_pesado_50_paginas_alta_res.pdf` 50 págs, `arte_vetorial_complexa_100k_objetos.svg`, `modelo_3d_alta_densidade_1_5M_triangulos.stl`, `cena_arquitetura_complexa.obj`, `planta_industrial_pesada_200k_entidades.dxf` + carga streaming 270 MB — e completa `.mp4`/`.sqlite` se Python+OpenCV já estiverem presentes!).
   - **Segurança de disco:** verifica se há pelo menos **2,5 GB livres** antes de gravar no pendrive ou disco local.
3. **Driver CPU `°C` (`PawnIO`):** badge próprio no topo do Hub e botão **Driver CPU C (PawnIO)** sob demanda (baixando o instalador oficial assinado de `github.com/namazso/PawnIO.Setup`, sem inflar o ZIP).

---

## 4. Recursos Corporativos Incluídos (v3.1)

- **Saúde SSD/NVMe (SMART) & Bateria (Notebooks):** vida útil restante (`%`), GB gravados, erros SMART e horas ligado (`Get-StorageReliabilityCounter` + sensores LHM); desgaste `mWh` e ciclos via `powercfg /batteryreport /xml`.
- **Auditoria Windows 7 Dias + Erros Críticos WHEA:** `Microsoft-Windows-WHEA-Logger` (`IDs 17, 18, 19, 20, 47`) somados a desligamentos inesperados (`41`/`6008`), BSOD (`1001`/Minidump), desligamento térmico (`86/87/125`), erros disco/NTFS, TDR de vídeo (`4101`) e app crashes (`1000/1002`).
- **Compliance TI & Rede:** alerta RAM Single-Channel vs Dual-Channel, TPM 2.0, Secure Boot, BitLocker (`C:`), Antivírus/EDR (`SecurityCenter2`), ativação Windows, Ethernet (`100 Mbps` alerta vs `1 Gbps+`) + ping gateway, câmera/áudio e lista Startup.
- **Patrimônio, Impressão PDF, Central na Rede & Webhooks:** tags opcionais de **Patrimônio / Setor / Técnico**, botão **`IMPRIMIR / PDF`** (`@media print` fundo branco), consolidação em **Pasta Central** + **`DASHBOARD_FURYBENCH.html`** (`86 KPIs`) + **Webhooks** (Discord / Teams / JSON), com configuração salva sem poluir a raiz em `scripts\furybench_config.json` (modelo em [`scripts/furybench_config.exemplo.json`](scripts/furybench_config.exemplo.json), ignorado pelo Git).

---

## 5. Uso Avançado via Terminal (`FURYBENCH.bat` ou `scripts\benchmark.ps1`)

Você pode passar parâmetros direto para o próprio **[`FURYBENCH.bat`](FURYBENCH.bat)**:

```powershell
# Raio-X rapido (~7s, sem estresse) com tag de patrimonio
FURYBENCH.bat -SomenteAuditoria -Patrimonio "PAT-0142" -Setor "TI" -Tecnico "Thiago"

# Desktop Pesado / Estresse Maximo preparando ferramentas + arquivos pesados numa lapada so
FURYBENCH.bat -TipoEstacao Desktop -Modo Pesado -PrepararTudo

# Notebook Corporativo (~6 min) consolidando em Pasta Central na Rede
FURYBENCH.bat -TipoEstacao Notebook -Modo Corporativo -PastaCentral "\\SERVIDOR\FuryBench"
```

---

## Créditos e Licenças de Terceiros Incluídas
- **Geeks3D FurMark 2** (`ferramentas\FurMark\EULA.txt`) — https://www.geeks3d.com/furmark/
- **LibreHardwareMonitor v0.9.6** (`ferramentas\LibreHardwareMonitor\LICENSE` — MPL-2.0) — https://github.com/LibreHardwareMonitor/LibreHardwareMonitor
