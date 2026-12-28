# FURYBENCH PRO — Aplicativo Desktop Corporativo de Diagnóstico e Homologação

![Aplicativo](https://img.shields.io/badge/Aplicativo-FURYBENCH%20PRO-E8C15A?style=flat-square&labelColor=0B1F17)
![Plataforma](https://img.shields.io/badge/Plataforma-Windows%2010%20%2F%2011%20(x64)-3E6B55?style=flat-square&logo=windows&logoColor=white)
![Tema Visual](https://img.shields.io/badge/Interface-Floresta%20%26%20Ouro%20Champagne-E8C15A?style=flat-square&labelColor=0B1F17)
![Distribuição](https://img.shields.io/badge/Distribui%C3%A7%C3%A3o-Instalador%20Setup.exe%20%2B%20ZIP%20Port%C3%A1til-3E6B55?style=flat-square&labelColor=0B1F17)
![Laudo Técnico](https://img.shields.io/badge/Laudo-Visualizador%20Integrado%20%2B%2098%20KPIs-E8C15A?style=flat-square&labelColor=0B1F17)

> Aplicativo desktop híbrido nativo para Windows (**`FURYBENCH.exe`**) em identidade visual **Floresta & Ouro Champagne (`#0B1F17 · #E9F7D9 · #E8C15A · #3E6B55`)**, **paridade 1:1 com o Gerenciador de Tarefas do Windows**, transições direcionais fluidas e **rodapé cinético interativo**, arquitetura modular em **6 slides** (`Monitoramento`, `Inventário & Upgrade`, `Rede & Wi-Fi`, `Bancada Periféricos`, `Ensaio & Execução`, `Kit & Laudos`), visualizador embutido de laudos **HTML** e **Dashboard Consolidado da Frota (98 KPIs)** — distribuído em **Instalador Tradicional Windows (`Setup.exe`)** e **Pacote Portátil para Pendrive (`.zip`)**.

---

## 1. Formas de Distribuição e Instalação

| Artefato | Indicação de Uso | Características Principais |
| :--- | :--- | :--- |
| **`FURYBENCH_PRO_Setup.exe`** | Instalação fixa em estações de TI, laboratório ou imagem corporativa | Assistente tradicional (**Avançar > Avançar > Instalar > Concluir**) em tema **Floresta & Ouro Champagne**, escolha entre usuário atual ou todos os usuários, atalhos na Área de Trabalho / Menu Iniciar, registro em *Aplicativos Instalados* com `Uninstall.exe` e implantação silenciosa via `/S`. |
| **`FURYBENCH_PRO_Portatil_Completo_Tools.zip`** | Operação direta via **pendrive corporativo** (zero instalação) | Extrai pronto para uso com `FURYBENCH.exe`, `FURYBENCH.bat`, motores PowerShell, **Geeks3D FurMark 2.10.2** e **LibreHardwareMonitor v0.9.6**. |

```text
FURYBENCH/
├── app/                <-- Código-fonte C# (.NET Framework), UI Floresta & Ouro Champagne e app/build.ps1
├── arquivos_pesados/   <-- Provisionada sob demanda ou automaticamente no protocolo Burn-in
├── ferramentas/        <-- Binários portáteis Geeks3D FurMark 2 e LibreHardwareMonitor v0.9.6
├── resultados/         <-- Laudos individuais HTML (6 slides), comparativo CSV (98 KPIs) e Dashboard
├── scripts/            <-- Motor benchmark.ps1, launcher.ps1, preparar_kit.ps1 e furybench_config.exemplo.json
├── FURYBENCH.exe       <-- Aplicativo Desktop Híbrido (< 200 KB, servidor local + bandeja + UI nativa)
├── FURYBENCH.bat       <-- Atalho / interface de compatibilidade CLI para scripts automatizados
├── LEIA-ME.txt         <-- Guia operacional conciso
└── README.md           <-- Documentação técnica completa
```

---

## 2. Aplicativo Desktop `FURYBENCH.exe` (6 Slides + Busca Global `Ctrl+F`)

Ao iniciar `FURYBENCH.exe` (ou `FURYBENCH.bat` sem parâmetros), o servidor local autenticado por token de sessão (`127.0.0.1`) é iniciado com ícone na bandeja do sistema e interface translúcida **Floresta & Ouro Champagne**:

| Slide | Módulo | Recursos e Telemetria Disponibilizados |
| :--- | :--- | :--- |
| **`01 / MONITORAMENTO`** | **Telemetria 1:1 & Osciloscópio** | Contadores reais equivalentes ao Gerenciador de Tarefas do Windows (`% Processor Utility`, Clock real em **GHz**, **RAM Instalada vs. Utilizável** e livre/em uso em GB), saúde **Disco / SSD SMART**, **Bateria & Energia**, **Telemetria Física Avançada** (Ventoinha RPM, Watts TDP CPU/GPU e verificação Power Throttling com privilégio Administrador) e **Osciloscópio Canvas em tempo real (1 Hz, 60s)**. |
| **`02 / INVENTÁRIO & UPGRADE`** | **GLPI, BIOS, Slots RAM & EDID** | Coleta sem abertura física do gabinete: **Service Tag**, fabricante/modelo, Placa-Mãe, versão/data da BIOS com alerta de idade, UUID, mapa slot-a-slot de **Memória RAM** (`DIMM1`/`DIMM2`, DDR4/DDR5, fabricante JEDEC, Part Number, Serial, slots livres e capacidade máxima), **Monitores conectados via EDID** e auditoria de drivers / erros no Gerenciador de Dispositivos (`ConfigManagerErrorCode`). |
| **`03 / REDE & WI-FI`** | **Enlaces, VPN, Wi-Fi & Jitter** | MAC address principal, IPv4, Gateway, DNS, velocidade real do link (`Mbps`), detecção de VPN corporativa e Proxy, auditoria Wi-Fi `netsh wlan` (**2,4 vs. 5 GHz** e intensidade de sinal) e **Teste Interativo de Qualidade** com medição real de Jitter ICMP, perda de pacotes e resolução DNS. |
| **`04 / BANCADA PERIFÉRICOS`** | **Checklist de Entrega / Bancada** | Testes presenciais sem dependências externas: **Webcam** ao vivo, **Microfone** com medidor VU, **Áudio Estéreo L/R** (`Web Audio API`), tela cheia de **Dead Pixels** (`ESC` encerra) e **Teclado**, com checklist persistente salvo em `%TEMP%\furybench_benchcheck.json` e exportado nos laudos. |
| **`05 / ENSAIO & EXECUÇÃO`** | **Protocolos & Console Ao Vivo** | Detecção **Desktop vs. Notebook**, seleção entre **`01 Raio-X (~5–7s)`**, **`02 Corporativo (~6 min)`** e **`03 Burn-in (12–15 min)`**, barras de progresso por fase, cronômetro e console em segundo plano sem janelas negras de CMD. |
| **`06 / KIT & LAUDOS`** | **Provisionamento & Laudos** | Status de prontidão (`X/12`), **Provisionar Kit Completo (1 Clique)**, cópia da massa para `C:\TesteMaquinas_Local`, **FurMark 2 GUI**, **LibreHardwareMonitor**, **Driver PawnIO** e visualizador embutido de laudos HTML individuais (6 slides) e Dashboard da Frota (**98 KPIs**). |

---

## 3. Instalação Silenciosa (TI) e Linha de Comando (`CLI`)

### Implantação Silenciosa do Instalador (`Setup.exe`)
```powershell
# Instalação silenciosa padrão para o usuário atual (%LocalAppData%\FURYBENCH PRO)
FURYBENCH_PRO_Setup.exe /S

# Instalação corporativa para todos os usuários (%ProgramFiles%\FURYBENCH PRO)
FURYBENCH_PRO_Setup.exe /S /ALLUSERS /DIR="C:\Program Files\FURYBENCH PRO" /NODESKTOP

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

O script regenera `app\furybench.ico` (paleta **Floresta & Ouro Champagne**), compila `FURYBENCH.exe`, compila `Uninstall.exe`, gera o pacote portátil `release_assets\FURYBENCH_PRO_Portatil_Completo_Tools.zip` e empacota o instalador `release_assets\FURYBENCH_PRO_Setup.exe` (< 48 MiB).

---

## Créditos e Licenças de Terceiros Incluídas
- **Geeks3D FurMark 2** (`ferramentas\FurMark\EULA.txt`) — https://www.geeks3d.com/furmark/
- **LibreHardwareMonitor v0.9.6** (`ferramentas\LibreHardwareMonitor\LICENSE` — MPL-2.0) — https://github.com/LibreHardwareMonitor/LibreHardwareMonitor
