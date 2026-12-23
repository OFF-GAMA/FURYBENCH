# FURYBENCH PRO v5.0 — Aplicativo Desktop Corporativo de Diagnóstico e Homologação

![Versão](https://img.shields.io/badge/Vers%C3%A3o-PRO%20v5.0-FFFFFF?style=flat-square&labelColor=121316)
![Plataforma](https://img.shields.io/badge/Plataforma-Windows%2010%20%2F%2011%20(x64)-2D81FF?style=flat-square&logo=windows&logoColor=white)
![Aplicativo Desktop](https://img.shields.io/badge/Aplicativo-FURYBENCH.exe%20(%3C%20200%20KB)-FF4F17?style=flat-square)
![Distribuição](https://img.shields.io/badge/Distribui%C3%A7%C3%A3o-Instalador%20Setup.exe%20%2B%20ZIP%20Port%C3%A1til-22C55E?style=flat-square)
![Laudo Técnico](https://img.shields.io/badge/Laudo-Visualizador%20Integrado%20%2B%20PDF%20%2B%2086%20KPIs-06B6D4?style=flat-square)

> Aplicativo desktop híbrido nativo para Windows (**`FURYBENCH.exe`**) com arquitetura modular em **5 slides**, **osciloscópio de telemetria em tempo real (1 Hz)**, execução assíncrona em **console integrado sem janelas CMD**, visualizador embutido de laudos **HTML/PDF** e **Dashboard Consolidado da Frota (86 KPIs)** — distribuído tanto em **Instalador Tradicional Windows (`Setup.exe`)** quanto em **Pacote Portátil para Pendrive (`.zip`)**.

---

## 1. Formas de Distribuição e Instalação

| Artefato | Indicação de Uso | Características Principais |
| :--- | :--- | :--- |
| **`FURYBENCH_PRO_v5.0_Setup.exe`** | Instalação fixa em estações de TI, laboratório ou imagem corporativa | Assistente tradicional (**Avançar > Avançar > Instalar > Concluir**), escolha entre usuário atual ou todos os usuários, atalhos na Área de Trabalho / Menu Iniciar, registro em *Aplicativos Instalados* com `Uninstall.exe` e implantação silenciosa via `/S`. |
| **`FURYBENCH_PRO_v5.0_Portatil_Completo_Tools.zip`** | Operação direta via **pendrive corporativo** (zero instalação) | Extrai pronto para uso com `FURYBENCH.exe`, `FURYBENCH.bat`, motores PowerShell, **Geeks3D FurMark 2.10.2** e **LibreHardwareMonitor v0.9.6**. |

```text
FURYBENCH/
├── app/                <-- Código-fonte C# (.NET Framework), UI Technical HUD e script app/build.ps1
├── arquivos_pesados/   <-- Provisionada sob demanda ou automaticamente no protocolo Burn-in
├── ferramentas/        <-- Binários portáteis Geeks3D FurMark 2 e LibreHardwareMonitor v0.9.6
├── resultados/         <-- Laudos individuais HTML/PDF, comparativo CSV (86 KPIs) e Dashboard
├── scripts/            <-- Motor benchmark.ps1, preparar_kit.ps1 e furybench_config.exemplo.json
├── FURYBENCH.exe       <-- Aplicativo Desktop Híbrido (< 200 KB, servidor local + bandeja + App HUD)
├── FURYBENCH.bat       <-- Atalho / interface de compatibilidade CLI para scripts automatizados
├── LEIA-ME.txt         <-- Guia operacional conciso
└── README.md           <-- Documentação técnica completa
```

---

## 2. Aplicativo Desktop `FURYBENCH.exe` (5 Slides + Pesquisa `Ctrl+F`)

Ao iniciar `FURYBENCH.exe` (ou `FURYBENCH.bat` sem parâmetros), o servidor local é iniciado com autenticação por token de sessão (`127.0.0.1`), ícone na bandeja do sistema e interface dedicada **Technical HUD**:

| Slide | Módulo | Recursos e Telemetria Disponibilizados |
| :--- | :--- | :--- |
| **`01 / MONITORAMENTO`** | **Saúde & Osciloscópio Ao Vivo** | Cards instantâneos de **CPU**, **Memória RAM** (Dual vs. Single-Channel e MHz), **Disco / SSD SMART** (vida útil restante, erros e espaço `C:`) e **Bateria & Energia** (`mWh`, ciclos e plano ativo), aliados a um **Osciloscópio Canvas em tempo real (1 Hz, janela de 60s)** monitorando `CPU %`, `RAM %`, `Disco MB/s` e `Temperatura °C`. |
| **`02 / ENSAIO`** | **Perfil e Protocolos** | Detecção automática **Desktop vs. Notebook** e seleção dos protocolos **`01 Raio-X (~5–7s)`**, **`02 Corporativo (~6 min)`** e **`03 Burn-in (12–15 min)`** com parametrização de duração, `-Quick`, provisionamento automático, higienização multi-usuário, plano energético, multi-abas isoladas e FurMark 2. |
| **`03 / EXECUÇÃO`** | **Console & Progresso Ao Vivo** | Executa o motor sem abrir janela preta de terminal, exibindo barra de progresso por fase, cronômetro, mini-osciloscópio de carga durante o ensaio, console com filtros (`Todos` / `Avisos e Erros`), botão **Interromper Ensaio** e acesso imediato ao laudo ao concluir. |
| **`04 / KIT & REDE`** | **Provisionamento, Utilitários & Rede** | Status de prontidão de ferramentas e massa pesada (`X/12`), botões **Provisionar Kit Completo (1 Clique)**, **Copiar Massa para `C:\TesteMaquinas_Local`**, **FurMark 2 GUI**, **LibreHardwareMonitor**, **Instalar Driver PawnIO** e configuração persistente de **Patrimônio, Setor, Técnico, Diretório UNC e Webhook** (com fallback automático para `%AppData%\FURYBENCH PRO\furybench_config.json` em instalações restritas). |
| **`05 / LAUDOS`** | **Visualizador Integrado & PDF** | Navegação direta pelos relatórios individuais gerados em `resultados\` e pelo **Dashboard Consolidado da Frota**, com impressão/exportação em **PDF** diretamente de dentro do aplicativo. |

---

## 3. Instalação Silenciosa (TI) e Linha de Comando (`CLI`)

### Implantação Silenciosa do Instalador (`Setup.exe`)
```powershell
# Instalação silenciosa padrão para o usuário atual (%LocalAppData%\FURYBENCH PRO)
FURYBENCH_PRO_v5.0_Setup.exe /S

# Instalação corporativa para todos os usuários (%ProgramFiles%\FURYBENCH PRO)
FURYBENCH_PRO_v5.0_Setup.exe /S /ALLUSERS /DIR="C:\Program Files\FURYBENCH PRO" /NODESKTOP

# Desinstalação silenciosa completa via linha de comando
Uninstall.exe /S
```

### Execução Direta via CLI (`FURYBENCH.exe` / `FURYBENCH.bat`)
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

## 4. Compilação Reprodutível a partir do Código-Fonte

O projeto dispensa SDKs externos de `.NET`, `Rust` ou `Electron` na máquina de build — utiliza exclusivamente o compilador nativo **`csc.exe`** presente no Windows:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File app\build.ps1
```

O script regenera `app\furybench.ico`, compila `FURYBENCH.exe`, compila `Uninstall.exe`, gera o pacote portátil `release_assets\FURYBENCH_PRO_v5.0_Portatil_Completo_Tools.zip` e empacota o instalador `release_assets\FURYBENCH_PRO_v5.0_Setup.exe` (< 48 MiB).

---

## Créditos e Licenças de Terceiros Incluídas
- **Geeks3D FurMark 2** (`ferramentas\FurMark\EULA.txt`) — https://www.geeks3d.com/furmark/
- **LibreHardwareMonitor v0.9.6** (`ferramentas\LibreHardwareMonitor\LICENSE` — MPL-2.0) — https://github.com/LibreHardwareMonitor/LibreHardwareMonitor
