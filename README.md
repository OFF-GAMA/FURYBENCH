# FURYBENCH PRO v4.0 — Suíte Corporativa de Diagnóstico, Telemetria de Hardware e Homologação

![Versão](https://img.shields.io/badge/Vers%C3%A3o-PRO%20v4.0-FFFFFF?style=flat-square&labelColor=121316)
![Plataforma](https://img.shields.io/badge/Plataforma-Windows%2010%20%2F%2011%20(x64)-2D81FF?style=flat-square&logo=windows&logoColor=white)
![Ponto de Entrada](https://img.shields.io/badge/Ponto%20de%20Entrada-%C3%9Anico%20(FURYBENCH.bat)-22C55E?style=flat-square)
![Motores GPU & Térmico](https://img.shields.io/badge/Motores-FurMark%202%20%2B%20LibreHardwareMonitor%200.9.6-F96E46?style=flat-square&logo=opengl&logoColor=white)
![Laudo Técnico](https://img.shields.io/badge/Laudo-Slides%20%2B%20Pesquisa%20%2B%20PDF%20%2B%20CSV%20(86%20KPIs)-9B7BFF?style=flat-square)

> Plataforma corporativa portátil para diagnóstico preventivo, inspeção de saúde de hardware (**CPU, Memória RAM, Armazenamento SMART e Bateria**), auditoria de logs **Windows 7 dias + WHEA**, conformidade técnica e homologação sob carga adaptativa. Desenvolvida com arquitetura visual modular em **slides e pesquisa em tempo real**, acessível por um ponto de entrada único ([`FURYBENCH.bat`](FURYBENCH.bat)).

---

## 1. Estrutura Simplificada do Pacote

O diretório principal mantém apenas o executável unificado, a documentação operacional e os subdiretórios técnicos organizados:

```text
FURYBENCH/
├── arquivos_pesados/   <-- Provisionada sob demanda ou automaticamente no protocolo Burn-in
├── ferramentas/        <-- Binários portáteis Geeks3D FurMark 2 e LibreHardwareMonitor v0.9.6
├── resultados/         <-- Laudos individuais HTML/PDF, comparativo CSV (86 KPIs) e Dashboard
├── scripts/            <-- Módulos internos, Hub WPF e modelo scripts/furybench_config.exemplo.json
├── FURYBENCH.bat       <-- Executável único de inicialização (Hub Gráfico ou parâmetros CLI)
├── LEIA-ME.txt         <-- Guia operacional conciso
└── README.md           <-- Documentação técnica completa
```

---

## 2. Hub Técnico em Slides com Pesquisa (`FURYBENCH.bat`)

Ao executar [`FURYBENCH.bat`](FURYBENCH.bat), o Hub ([`scripts/launcher.ps1`](scripts/launcher.ps1)) apresenta 4 slides sequenciais com barra de pesquisa em tempo real (`Ctrl+F`) e atalhos de navegação (`Alt+Seta` ou botões `< ANTERIOR` / `PROXIMO >`):

| Slide | Módulo | Recursos e Telemetria Disponibilizados |
| :--- | :--- | :--- |
| **`01 / SAÚDE`** | **Telemetria e Saúde de Hardware** | Inspeção instantânea de **CPU** (modelo, núcleos/threads, clock MHz, carga e temperatura ACPI), **Memória RAM** (capacidade, disponibilidade, topologia Dual vs. Single-Channel e MHz), **Disco / SSD SMART** (saúde Windows, vida útil restante `%`, erros SMART e ocupação `C:`) e **Bateria & Energia** (saúde `mWh`, desgaste `%`, ciclos e plano ativo). |
| **`02 / ENSAIO`** | **Perfil de Estação e Protocolos** | Seleção automática de topologia (**Notebook** ou **Desktop / Workstation**) e escolha entre três protocolos:<br>• **`01` Diagnóstico Rápido (Raio-X, ~5–7s):** auditoria zero carga térmica sem alterações de energia.<br>• **`02` Homologação Corporativa (~6 min):** navegador isolado multi-abas (`18`/`25`), multitarefa, subsistemas e FurMark 2 `720p`.<br>• **`03` Ensaio Intensivo / Burn-in (12–15 min):** provisiona ferramentas/massa pesada automaticamente caso ausente e aplica carga máxima sustentada com FurMark 2 `1080p`. |
| **`03 / PARÂMETROS`** | **Parametrização e Provisionamento** | Controle granular de higienização multi-usuário, plano de energia, navegador isolado, duração customizável e utilitários: **Provisionar Kit Completo (1 Clique)**, **Copiar Massa para `C:\TesteMaquinas_Local`**, **FurMark 2 GUI**, **LibreHardwareMonitor** e instalação sob demanda do **Driver PawnIO**. |
| **`04 / ATIVO & REDE`** | **Inventário, Rede e Laudos** | Campos de **Patrimônio**, **Setor** e **Responsável Técnico**, configuração persistente em `scripts/furybench_config.json` (**Diretório Central UNC**, **Webhook Discord/Teams/JSON**, URL alternativa de pacote e notificação) e acesso direto ao **Dashboard Consolidado** e **Repositório de Laudos**. |

---

## 3. Laudo HTML em Slides, Pesquisa Integrada e Impressão PDF

Cada execução gera um laudo individual autocontido em `resultados\` organizado em **5 slides navegáveis** com campo de pesquisa instantânea e suporte nativo à impressão corporativa (`IMPRIMIR / PDF` com folha de estilo `@media print` em fundo claro):

1. **`01 / VISÃO EXECUTIVA`:** alertas críticos, classificação de adequação (`0–100`) por perfil operacional, **Capacidades Homologadas**, **Limitações Técnicas e Restrições** e recomendações de engenharia.
2. **`02 / SAÚDE DE HARDWARE`:** cartões dedicados de **CPU**, **Memória RAM**, **Armazenamento SMART**, **Bateria/Alimentação** e curva térmica completa (`°C`) via LibreHardwareMonitor / `nvidia-smi` / FurMark 2 / ACPI.
3. **`03 / WINDOWS 7D & WHEA`:** auditoria dos últimos 7 dias para erros de hardware **WHEA** (`IDs 17, 18, 19, 20, 47`), desligamentos inesperados (`41`/`6008`), **BSOD** (`1001`/Minidump), desligamento térmico (`86/87/125`), erros de disco/NTFS (`7/11/51/55/129/153`), reset de driver de vídeo (`TDR 4101`) e travamentos de aplicativos (`1000/1002`).
4. **`04 / BENCHMARKS`:** métricas por subsistema (CPU Single/Multi, Raytracing, Imagem 4K, AES/SHA-256/GZip, ERP, DirectX, FurBench OpenGL, FurMark 2, RAM/latência, Disco sem cache `FILE_FLAG_NO_BUFFERING`, cargas reais do kit, controlador adaptativo em malha fechada e relatório de higienização por perfil em `C:\Users\*`).
5. **`05 / COMPLIANCE & BOOT`:** canal de RAM, **TPM 2.0**, **Secure Boot**, **BitLocker (`C:`)**, **Antivírus/EDR (`SecurityCenter2`)**, ativação do Windows, link Ethernet (`100 Mbps` vs `1 Gbps+`) com latência de ping ao gateway, periféricos de videoconferência e lista completa de programas na inicialização (`Startup`).

---

## 4. Provisionamento Automatizado (`scripts/preparar_kit.ps1`)

O módulo de provisionamento unificado valida espaço livre (`>= 2,5 GB`) e prepara o ambiente em etapa única:
- **Ferramentas Portáteis:** Geeks3D FurMark 2.10.2 e LibreHardwareMonitor v0.9.6 validados por **SHA-256** (já incluídos no ZIP portátil de Release).
- **Massa de Dados Pesada (`~1,3–1,5 GB`):** busca inicialmente espelho em **Diretório Central de Rede**, pacote local `arquivos_pesados_v1.zip` em `Downloads` ou URL configurada; na ausência de pacote externo, compila e executa um **gerador nativo `.NET / C#` offline** (gerando CSV `2M` linhas, JSONL `255 MB`, ZIP `15.000` arquivos, TIFF `96 MP`, XLSX `250k` linhas, PDF `50` páginas, SVG `100k`, STL `1,5M` triângulos, OBJ, DXF R12 e arquivo streaming `270 MB`, além de completar `.mp4` e `.sqlite` caso Python+OpenCV estejam presentes).

---

## 5. Execução via Linha de Comando (`FURYBENCH.bat` / `scripts/benchmark.ps1`)

```powershell
# Diagnóstico preventivo rápido (~5-7s) com registro patrimonial
FURYBENCH.bat -SomenteAuditoria -Patrimonio "PAT-0142" -Setor "Engenharia" -Tecnico "Responsavel"

# Homologação Corporativa Desktop (~6 min)
FURYBENCH.bat -TipoEstacao Desktop -Modo Corporativo -Patrimonio "PAT-0142"

# Ensaio de carga sustentada Desktop (15 min) com provisionamento automático
FURYBENCH.bat -TipoEstacao Desktop -Modo Pesado -DuracaoMinutos 15 -PrepararTudo

# Homologação Notebook com consolidação em diretório central de rede
FURYBENCH.bat -TipoEstacao Notebook -Modo Corporativo -PastaCentral "\\SERVIDOR\FuryBench"
```

---

## Créditos e Licenças de Terceiros Incluídas
- **Geeks3D FurMark 2** (`ferramentas\FurMark\EULA.txt`) — https://www.geeks3d.com/furmark/
- **LibreHardwareMonitor v0.9.6** (`ferramentas\LibreHardwareMonitor\LICENSE` — MPL-2.0) — https://github.com/LibreHardwareMonitor/LibreHardwareMonitor
