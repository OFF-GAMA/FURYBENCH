(function () {
  "use strict";

  var TOKEN = window.__FURY_TOKEN__ || "";
  var currentSlide = 0;
  var selectedStation = "Desktop";
  var selectedMode = "Corporativo";
  var kitState = null;
  var reportsState = null;
  var activeReportFile = "";

  var telemetryHistory = [];
  var MAX_SAMPLES = 60;
  var peaks = { cpu: 0, ram: 0, diskMBs: 0, tempC: -1 };

  var jobPollingFast = false;
  var lastLogId = 0;
  var allLogs = [];
  var logFilterWarnOnly = false;
  var logAutoScroll = true;
  var lastSeenJobId = 0;
  var lastJobRunning = false;

  var SEARCH_INDEX = [
    { slide: 0, target: "cardCpu", tag: "01 SAUDE", title: "Processador (CPU) — Clock e Carga", desc: "Especificacao, nucleos/threads, frequencia e temperatura.", keys: "cpu processador clock nucleos temperatura acpi" },
    { slide: 0, target: "cardRam", tag: "01 SAUDE", title: "Memoria RAM e Canal (Single vs Dual)", desc: "Capacidade total, disponivel, velocidade MHz e topologia.", keys: "ram memoria single dual channel mhz" },
    { slide: 0, target: "cardDisk", tag: "01 SAUDE", title: "Armazenamento SSD / NVMe SMART", desc: "Vida util restante, erros SMART e espaco livre em C:", keys: "disco ssd nvme smart desgaste saude armazenamento" },
    { slide: 0, target: "cardBat", tag: "01 SAUDE", title: "Bateria, Desgaste mWh e Plano Energetico", desc: "Capacidade full vs design, ciclos e alimentacao AC/DC.", keys: "bateria energia desgaste ciclos ac notebook" },
    { slide: 0, target: "scopeCard", tag: "01 AO VIVO", title: "Osciloscopio de Telemetria em Tempo Real", desc: "Grafico continuo 1 Hz de CPU, RAM, Disco MB/s e Temperatura.", keys: "grafico osciloscopio tempo real live telemetria cpu ram disco" },
    { slide: 1, target: "secEstacao", tag: "02 ENSAIO", title: "Perfil Desktop vs Notebook", desc: "Selecao automatica de limites termicos e carga multi-abas.", keys: "desktop notebook estacao perfil topologia" },
    { slide: 1, target: "btnModeRaioX", tag: "02 ENSAIO", title: "Diagnostico Rapido (Raio-X ~5-7s)", desc: "Auditoria instantanea WHEA, SMART, Bateria e Compliance sem carga.", keys: "raio-x raiox auditoria rapida whea 7d" },
    { slide: 1, target: "btnModeCorp", tag: "02 ENSAIO", title: "Homologacao Corporativa (~6 min)", desc: "Multi-abas navegador isolado, Office/ERP e FurMark 2 720p.", keys: "corporativo homologacao navegador multi-abas" },
    { slide: 1, target: "btnModePesado", tag: "02 ENSAIO", title: "Ensaio Intensivo / Burn-in (12-15 min)", desc: "Carga maxima sustentada com provisionamento automatico do kit.", keys: "pesado burn-in estresse maximo furmark 1080p" },
    { slide: 1, target: "secParametros", tag: "02 PARAMETROS", title: "Duracao, Limpeza Multi-Usuario e Energia", desc: "Higienizacao C:\\Users, plano Alto Desempenho e Modo -Quick.", keys: "duracao quick limpeza multi-usuario cache alto desempenho" },
    { slide: 2, target: "consoleOutput", tag: "03 EXECUCAO", title: "Console Ao Vivo e Barra de Progresso", desc: "Logs em tempo real do motor de diagnostico com filtro e interrupcao.", keys: "console log progresso interromper parar execucao" },
    { slide: 3, target: "btnPrepararTudo", tag: "04 KIT", title: "Provisionar Kit Completo (1 Clique)", desc: "Baixa FurMark 2, LibreHardwareMonitor e gera massa pesada.", keys: "provisionar kit ferramentas massa pesada furmark" },
    { slide: 3, target: "btnCopiarLocal", tag: "04 KIT", title: "Copiar Massa para C:\\TesteMaquinas_Local", desc: "Transfere arquivos pesados para o disco interno sem gargalo USB.", keys: "copiar local testemaquinas excel autocad" },
    { slide: 3, target: "btnInstallPawnIo", tag: "04 KIT", title: "Instalar Driver Termico PawnIO", desc: "Habilita leitura direta de sensores de temperatura da CPU no Win 11.", keys: "pawnio driver temperatura cpu sensores" },
    { slide: 3, target: "cfgWebhookUrl", tag: "04 REDE", title: "Patrimonio, Diretorio UNC e Webhook", desc: "Persistencia em furybench_config.json e envio de alertas.", keys: "patrimonio setor tecnico pasta central unc webhook config" },
    { slide: 4, target: "btnSelectDashboard", tag: "05 LAUDOS", title: "Dashboard Consolidado da Frota", desc: "Painel comparativo offline com 86 indicadores KPI.", keys: "dashboard frota kpi csv comparativo" },
    { slide: 4, target: "reportFrame", tag: "05 LAUDOS", title: "Visualizador Integrado e Exportacao PDF", desc: "Inspecao de laudos HTML/PDF diretamente dentro do aplicativo.", keys: "laudo relatorio pdf imprimir html resultados" }
  ];

  function $(id) {
    return document.getElementById(id);
  }

  function apiGet(url) {
    return fetch(url, { cache: "no-store" }).then(function (r) {
      if (!r.ok) throw new Error("HTTP " + r.status);
      return r.json();
    });
  }

  function apiPost(url, bodyObj) {
    return fetch(url, {
      method: "POST",
      headers: {
        "Content-Type": "application/json; charset=utf-8",
        "X-Fury-Token": TOKEN
      },
      body: JSON.stringify(bodyObj || {})
    }).then(function (r) {
      return r.json().then(function (data) {
        if (!r.ok && !data.error) data.error = "HTTP " + r.status;
        return data;
      });
    });
  }

  function showSlide(idx) {
    if (idx < 0) idx = 0;
    if (idx > 4) idx = 4;
    currentSlide = idx;

    var panels = document.querySelectorAll(".slide-panel");
    for (var i = 0; i < panels.length; i++) {
      panels[i].classList.toggle("active", i === idx);
    }
    var tabs = document.querySelectorAll(".nav-tab");
    for (var j = 0; j < tabs.length; j++) {
      tabs[j].classList.toggle("active", j === idx);
    }

    $("footerSlideIndicator").textContent = "SLIDE 0" + (idx + 1) + " / 05";
    $("btnPrevSlide").disabled = (idx === 0);
    $("btnNextSlide").disabled = (idx === 4);

    if (idx === 0) drawScopeCanvas($("mainScopeCanvas"), false);
    if (idx === 2) drawScopeCanvas($("miniScopeCanvas"), true);
    if (idx === 4) loadReports();
  }

  function setStatusTag(el, text, color) {
    el.textContent = text || "-";
    el.style.color = color || "#9EA4B0";
    el.style.borderColor = color || "#24262C";
  }

  function loadSystemSnapshot(force) {
    var url = force ? "/api/system?refresh=1" : "/api/system";
    return apiGet(url).then(function (sys) {
      $("hudHost").textContent = sys.hostname || "ESTACAO";
      $("hudAppMode").textContent = sys.appMode || "PORTATIL";

      var admBadge = $("hudAdminBadge");
      if (sys.isAdmin) {
        admBadge.textContent = "ADMIN ATIVO";
        admBadge.className = "hud-chip mono ok";
        $("btnElevateAdmin").classList.add("hidden");
      } else {
        admBadge.textContent = "USUARIO PADRAO";
        admBadge.className = "hud-chip mono warn";
        $("btnElevateAdmin").classList.remove("hidden");
      }

      $("sysSubline").textContent = (sys.osCaption || "Windows") + " · GPU: " + (sys.gpuName || "Padrao") + " · Plano: " + (sys.powerPlan || "-");

      // CPU
      var cpu = sys.cpu || {};
      $("cpuName").textContent = cpu.name || "-";
      $("cpuDetail").textContent = (cpu.cores || 0) + " nucleos / " + (cpu.threads || 0) + " threads · Clock " + (cpu.curMhz || 0) + "/" + (cpu.maxMhz || 0) + " MHz · Uso " + (cpu.loadPct || 0) + "%";
      setStatusTag($("cpuStatus"), cpu.status, cpu.statusColor);
      $("cpuBar").style.width = Math.max(4, Math.min(100, cpu.loadPct || 0)) + "%";
      $("cpuBar").style.background = cpu.statusColor || "#3B82F6";
      $("cpuFoot").textContent = "Termica: " + (cpu.tempTxt || "Monitorada no ensaio");

      // RAM
      var ram = sys.ram || {};
      $("ramHeadline").textContent = (ram.totalGb || 0) + " GB TOTAL (" + (ram.freeGb || 0) + " GB livres)";
      $("ramDetail").textContent = (ram.topology || "-") + (ram.speedMhz > 0 ? " · " + ram.speedMhz + " MHz" : "");
      setStatusTag($("ramStatus"), ram.status, ram.statusColor);
      $("ramBar").style.width = Math.max(4, Math.min(100, ram.usedPct || 0)) + "%";
      $("ramBar").style.background = ram.statusColor || "#A855F7";
      $("ramFoot").textContent = "Ocupacao atual de memoria fisica: " + (ram.usedPct || 0) + "%";

      // Disk
      var disk = sys.disk || {};
      $("diskHeadline").textContent = (disk.name || "Unidade C:") + " (" + (disk.bus || "N/D") + ")";
      var lifeTxt = disk.lifePct >= 0 ? ("Vida restante: " + disk.lifePct + "%") : "Desgaste SMART indisponivel";
      $("diskDetail").textContent = "SMART: " + (disk.smartHealth || "-") + " · " + lifeTxt + " · Erros: " + (disk.smartErrs || 0);
      setStatusTag($("diskStatus"), disk.status, disk.statusColor);
      $("diskBar").style.width = Math.max(4, Math.min(100, disk.usedPct || 0)) + "%";
      $("diskBar").style.background = disk.statusColor || "#22C55E";
      $("diskFoot").textContent = "Unidade C: " + (disk.freeGb || 0) + " GB livres de " + (disk.totalGb || 0) + " GB (" + (disk.usedPct || 0) + "% usado)";

      // Battery
      var bat = sys.battery || {};
      $("batHeadline").textContent = bat.headline || "ALIMENTACAO AC DIRETA";
      $("batDetail").textContent = bat.detail || "-";
      setStatusTag($("batStatus"), bat.status, bat.statusColor);
      $("batBar").style.width = Math.max(0, Math.min(100, bat.barPct || 0)) + "%";
      $("batBar").style.background = bat.statusColor || "#F97316";
      $("batFoot").textContent = bat.hasBattery ? "Telemetria via powercfg / WMI Bateria" : "Estacao sem bateria interna detectada";

      // Auto station tag
      if (sys.detectedStation === "Notebook") {
        $("tagAutoNotebook").classList.remove("hidden");
        $("tagAutoDesktop").classList.add("hidden");
        if (!window.__stationManuallySet) selectStation("Notebook");
      } else {
        $("tagAutoDesktop").classList.remove("hidden");
        $("tagAutoNotebook").classList.add("hidden");
        if (!window.__stationManuallySet) selectStation("Desktop");
      }
    }).catch(function () {
      $("sysSubline").textContent = "Falha ao consultar snapshot de sistema.";
    });
  }

  function loadKitAndConfig() {
    apiGet("/api/kit").then(function (k) {
      kitState = k;
      $("kitFurState").textContent = k.furInstalled ? "INSTALADO (PRONTO)" : "AUSENTE";
      $("kitFurState").style.color = k.furInstalled ? "#22C55E" : "#EAB308";

      $("kitLhmState").textContent = k.lhmInstalled ? "INSTALADO (PRONTO)" : "AUSENTE";
      $("kitLhmState").style.color = k.lhmInstalled ? "#22C55E" : "#EAB308";

      $("kitHeavyState").textContent = (k.heavyCount || 0) + " / 12 ARQUIVOS";
      $("kitHeavyState").style.color = k.coreHeavyOk ? "#22C55E" : "#EAB308";
      $("kitHeavyGb").textContent = (k.heavyGb || 0) + " GB em arquivos_pesados\\";

      $("kitPawnState").textContent = k.pawnIoInstalled ? "ATIVO NO SISTEMA" : "NAO INSTALADO";
      $("kitPawnState").style.color = k.pawnIoInstalled ? "#22C55E" : "#9EA4B0";
    }).catch(function () { });

    apiGet("/api/config").then(function (c) {
      $("cfgTecnico").value = c.tecnicoPadrao || "";
      $("quickTecnico").value = c.tecnicoPadrao || "";
      $("cfgPastaCentral").value = c.pastaCentral || "";
      $("cfgWebhookUrl").value = c.webhookUrl || "";
      $("cfgUrlPesados").value = c.urlPesados || "";
      $("cfgAlertarSempre").checked = !!c.alertarSempre;
      if (c.effectivePath) {
        $("cfgPathNote").textContent = "Arquivo efetivo: " + c.effectivePath;
      }
    }).catch(function () { });
  }

  function selectStation(st) {
    selectedStation = st;
    $("btnStationDesktop").classList.toggle("active", st === "Desktop");
    $("btnStationNotebook").classList.toggle("active", st === "Notebook");
  }

  function selectMode(mode) {
    selectedMode = mode;
    $("btnModeRaioX").classList.toggle("active", mode === "Raio-X");
    $("btnModeCorp").classList.toggle("active", mode === "Corporativo");
    $("btnModePesado").classList.toggle("active", mode === "Pesado");

    var isRaioX = (mode === "Raio-X");
    $("selDuracao").disabled = isRaioX;
    $("benchChecksWrap").classList.toggle("disabled", isRaioX);
    $("chkAbasReais").disabled = (mode !== "Corporativo");

    if (mode === "Pesado") {
      $("chkPrepararTudo").checked = true;
    }
    updateLimpezaChildren();
  }

  function updateLimpezaChildren() {
    $("chkOutrosUsuarios").disabled = !$("chkLimpeza").checked || (selectedMode === "Raio-X");
  }

  function formatDuration(sec) {
    var m = Math.floor(sec / 60);
    var s = sec % 60;
    return (m < 10 ? "0" : "") + m + ":" + (s < 10 ? "0" : "") + s;
  }

  function pollTelemetry() {
    apiGet("/api/telemetry").then(function (t) {
      var smp = {
        cpuPct: Number(t.cpuPct || 0),
        ramPct: Number(t.ramPct || 0),
        diskMBs: Number(t.diskMBs || 0),
        tempC: Number(t.tempC != null ? t.tempC : -1)
      };
      telemetryHistory.push(smp);
      if (telemetryHistory.length > MAX_SAMPLES) telemetryHistory.shift();

      if (smp.cpuPct > peaks.cpu) peaks.cpu = smp.cpuPct;
      if (smp.ramPct > peaks.ram) peaks.ram = smp.ramPct;
      if (smp.diskMBs > peaks.diskMBs) peaks.diskMBs = smp.diskMBs;
      if (smp.tempC >= 15 && smp.tempC > peaks.tempC) peaks.tempC = smp.tempC;

      $("liveCpuVal").textContent = smp.cpuPct.toFixed(0) + "%";
      $("peakCpuVal").textContent = peaks.cpu.toFixed(0);
      $("liveRamVal").textContent = smp.ramPct.toFixed(0) + "%";
      $("peakRamVal").textContent = peaks.ram.toFixed(0);
      $("liveDiskVal").textContent = smp.diskMBs.toFixed(1) + " MB/s";
      $("peakDiskVal").textContent = peaks.diskMBs.toFixed(1) + " MB/s";
      $("liveTempVal").textContent = smp.tempC >= 15 ? (smp.tempC.toFixed(1) + " C") : "N/D";
      $("liveTempSrc").textContent = smp.tempC >= 15 ? ("(" + (t.tempSource || "Sensor") + ")") : "";

      var tempMini = smp.tempC >= 15 ? (" · Temp " + smp.tempC.toFixed(1) + " C") : "";
      $("miniScopeStats").textContent = "CPU " + smp.cpuPct.toFixed(0) + "% · RAM " + smp.ramPct.toFixed(0) + "% · Disco " + smp.diskMBs.toFixed(1) + " MB/s" + tempMini;

      if (currentSlide === 0) drawScopeCanvas($("mainScopeCanvas"), false);
      if (currentSlide === 2) drawScopeCanvas($("miniScopeCanvas"), true);
    }).catch(function () { });
  }

  function drawScopeCanvas(canvas, compact) {
    if (!canvas || !canvas.parentElement) return;
    var rect = canvas.parentElement.getBoundingClientRect();
    if (rect.width < 20 || rect.height < 20) return;

    var dpr = window.devicePixelRatio || 1;
    var w = Math.floor(rect.width * dpr);
    var h = Math.floor(rect.height * dpr);
    if (canvas.width !== w || canvas.height !== h) {
      canvas.width = w;
      canvas.height = h;
    }

    var ctx = canvas.getContext("2d");
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    var cw = rect.width;
    var ch = rect.height;

    ctx.fillStyle = "#060607";
    ctx.fillRect(0, 0, cw, ch);

    var padL = 38;
    var padR = 12;
    var padT = 12;
    var padB = 20;
    var gw = Math.max(10, cw - padL - padR);
    var gh = Math.max(10, ch - padT - padB);

    // Grid horizontal
    ctx.strokeStyle = "#191B20";
    ctx.lineWidth = 1;
    ctx.font = "10px Consolas, monospace";
    ctx.fillStyle = "#737B8A";
    for (var g = 0; g <= 4; g++) {
      var gy = padT + (gh * (g / 4));
      ctx.beginPath();
      ctx.moveTo(padL, Math.round(gy) + 0.5);
      ctx.lineTo(padL + gw, Math.round(gy) + 0.5);
      ctx.stroke();
      var valLbl = (100 - g * 25) + "%";
      ctx.fillText(valLbl, 4, gy + 3);
    }

    // Grid vertical (10s ticks)
    for (var v = 0; v <= 6; v++) {
      var gx = padL + (gw * (v / 6));
      ctx.beginPath();
      ctx.moveTo(Math.round(gx) + 0.5, padT);
      ctx.lineTo(Math.round(gx) + 0.5, padT + gh);
      ctx.stroke();
      if (!compact) {
        var secLbl = "-" + (60 - v * 10) + "s";
        ctx.fillText(secLbl, Math.max(padL, gx - 12), ch - 5);
      }
    }

    if (telemetryHistory.length < 2) return;

    var maxDiskRef = 20.0;
    for (var i = 0; i < telemetryHistory.length; i++) {
      if (telemetryHistory[i].diskMBs > maxDiskRef) maxDiskRef = telemetryHistory[i].diskMBs;
    }
    maxDiskRef = Math.ceil(maxDiskRef / 10.0) * 10.0;

    function plotSeries(color, getter, lineWidth) {
      ctx.strokeStyle = color;
      ctx.lineWidth = lineWidth;
      ctx.beginPath();
      var started = false;
      var offset = MAX_SAMPLES - telemetryHistory.length;
      for (var k = 0; k < telemetryHistory.length; k++) {
        var vNorm = getter(telemetryHistory[k]);
        if (vNorm == null || vNorm < 0) {
          started = false;
          continue;
        }
        vNorm = Math.max(0, Math.min(100, vNorm));
        var x = padL + (((offset + k) / (MAX_SAMPLES - 1)) * gw);
        var y = padT + ((1 - (vNorm / 100)) * gh);
        if (!started) {
          ctx.moveTo(x, y);
          started = true;
        } else {
          ctx.lineTo(x, y);
        }
      }
      ctx.stroke();
    }

    plotSeries("#22C55E", function (s) { return (s.diskMBs / maxDiskRef) * 100.0; }, 1.5);
    plotSeries("#A855F7", function (s) { return s.ramPct; }, 1.6);
    plotSeries("#FF4F17", function (s) { return s.tempC >= 15 ? s.tempC : -1; }, 1.8);
    plotSeries("#3B82F6", function (s) { return s.cpuPct; }, 2.1);
  }

  function pollJobStatus() {
    apiGet("/api/job/status?sinceId=" + lastLogId).then(function (st) {
      if (st.jobId && st.jobId !== lastSeenJobId) {
        lastSeenJobId = st.jobId;
        allLogs = [];
        lastLogId = 0;
        $("consoleOutput").innerHTML = "";
        $("jobDoneBanner").classList.add("hidden");
      }

      if (st.lines && st.lines.length > 0) {
        for (var i = 0; i < st.lines.length; i++) {
          allLogs.push(st.lines[i]);
          if (allLogs.length > 4000) allLogs.shift();
          appendLogElement(st.lines[i]);
        }
        lastLogId = st.lastId || lastLogId;
        if (logAutoScroll) {
          var box = $("consoleOutput");
          box.scrollTop = box.scrollHeight;
        }
      }

      if (st.jobId > 0) {
        $("jobTitleDisplay").textContent = st.jobTitle || "Operacao";
        $("jobPhaseDisplay").textContent = st.phase || "-";
        $("jobElapsedBadge").textContent = formatDuration(st.elapsedSec || 0);
        $("jobProgressPct").textContent = (st.progressPct || 0) + "%";
        $("jobProgressBar").style.width = (st.progressPct || 0) + "%";
      }

      var running = !!st.running;
      $("btnStopJob").disabled = !running;
      $("hudJobPill").classList.toggle("hidden", !running);

      if (running) {
        $("jobStateBadge").textContent = "EM EXECUCAO";
        $("jobStateBadge").className = "hud-chip mono warn";
        $("jobProgressBar").style.background = "#FF4F17";
        jobPollingFast = true;
      } else {
        jobPollingFast = false;
        if (st.jobId > 0) {
          if (st.stoppedByUser) {
            $("jobStateBadge").textContent = "INTERROMPIDO";
            $("jobStateBadge").className = "hud-chip mono warn";
            $("jobProgressBar").style.background = "#EAB308";
          } else if (st.exitCode === 0) {
            $("jobStateBadge").textContent = "CONCLUIDO";
            $("jobStateBadge").className = "hud-chip mono ok";
            $("jobProgressBar").style.background = "#22C55E";
          } else {
            $("jobStateBadge").textContent = "FALHA (" + st.exitCode + ")";
            $("jobStateBadge").className = "hud-chip mono";
            $("jobProgressBar").style.background = "#EF4444";
          }

          if (lastJobRunning && !running) {
            onJobCompleted(st);
          }
        }
      }
      lastJobRunning = running;
    }).catch(function () { });
  }

  function onJobCompleted(st) {
    loadKitAndConfig();
    loadReports();
    var banner = $("jobDoneBanner");
    banner.classList.remove("hidden");

    if (st.reportFile) {
      activeReportFile = st.reportFile;
      $("btnOpenGeneratedReport").classList.remove("hidden");
      $("btnPrintGeneratedReport").classList.remove("hidden");
      $("doneBannerTitle").textContent = "Laudo Tecnico Gerado: " + st.reportFile;
      $("doneBannerDesc").textContent = "O relatorio HTML/PDF e o painel comparativo estao prontos para inspecao integrada.";
    } else if (st.exitCode === 0) {
      $("btnOpenGeneratedReport").classList.add("hidden");
      $("btnPrintGeneratedReport").classList.add("hidden");
      $("doneBannerTitle").textContent = "Operacao concluida com exito";
      $("doneBannerDesc").textContent = st.jobTitle || "Tarefa finalizada.";
    } else {
      $("btnOpenGeneratedReport").classList.add("hidden");
      $("btnPrintGeneratedReport").classList.add("hidden");
      $("doneBannerTitle").textContent = st.stoppedByUser ? "Execucao interrompida pelo operador" : ("Execucao encerrada com codigo " + st.exitCode);
      $("doneBannerDesc").textContent = "Consulte o console abaixo para detalhes da execucao.";
    }

    $("btnOpenDashboardFromDone").classList.toggle("hidden", !st.dashboardReady);
  }

  function appendLogElement(line) {
    if (logFilterWarnOnly && line.level !== "warn" && line.level !== "err") return;
    var div = document.createElement("div");
    div.className = "log-line " + (line.level || "info");
    div.textContent = "[" + (line.ts || "--:--:--") + "] " + (line.text || "");
    $("consoleOutput").appendChild(div);
  }

  function rerenderAllLogs() {
    var box = $("consoleOutput");
    box.innerHTML = "";
    for (var i = 0; i < allLogs.length; i++) {
      appendLogElement(allLogs[i]);
    }
    if (logAutoScroll) box.scrollTop = box.scrollHeight;
  }

  function startBenchmark(overrideMode) {
    var modeToUse = overrideMode || selectedMode;
    var durVal = modeToUse === "Raio-X" ? 0 : Number($("selDuracao").value || 0);
    var payload = {
      jobType: "benchmark",
      tipoEstacao: selectedStation,
      modo: modeToUse,
      duracaoMinutos: durVal,
      quick: $("chkQuick").checked,
      prepararTudo: $("chkPrepararTudo").checked,
      limpeza: $("chkLimpeza").checked,
      outrosUsuarios: $("chkOutrosUsuarios").checked,
      altoDesempenho: $("chkEnergia").checked,
      navegadorAbas: $("chkAbasReais").checked,
      furMarkOficial: $("chkFurMarkOficial").checked,
      patrimonio: ($("cfgPatrimonio").value || $("quickPatrimonio").value || "").trim(),
      setor: ($("cfgSetor").value || $("quickSetor").value || "").trim(),
      tecnico: ($("cfgTecnico").value || $("quickTecnico").value || "").trim(),
      pastaCentral: ($("cfgPastaCentral").value || "").trim(),
      webhookUrl: ($("cfgWebhookUrl").value || "").trim(),
      urlPesados: ($("cfgUrlPesados").value || "").trim(),
      alertarSempre: $("cfgAlertarSempre").checked
    };

    apiPost("/api/job/start", payload).then(function (res) {
      if (!res.ok) {
        alert(res.error || "Nao foi possivel iniciar o ensaio.");
        return;
      }
      allLogs = [];
      lastLogId = 0;
      lastSeenJobId = res.jobId || 0;
      lastJobRunning = true;
      $("consoleOutput").innerHTML = "";
      $("jobDoneBanner").classList.add("hidden");
      showSlide(2);
      pollJobStatus();
    }).catch(function (err) {
      alert("Falha ao comunicar com o servidor local: " + err.message);
    });
  }

  function startPrep(acao) {
    var payload = {
      jobType: "prep",
      acao: acao,
      pastaCentral: ($("cfgPastaCentral").value || "").trim(),
      urlPesados: ($("cfgUrlPesados").value || "").trim()
    };
    apiPost("/api/job/start", payload).then(function (res) {
      if (!res.ok) {
        alert(res.error || "Nao foi possivel iniciar o provisionamento.");
        return;
      }
      allLogs = [];
      lastLogId = 0;
      lastSeenJobId = res.jobId || 0;
      lastJobRunning = true;
      $("consoleOutput").innerHTML = "";
      $("jobDoneBanner").classList.add("hidden");
      showSlide(2);
      pollJobStatus();
    }).catch(function (err) {
      alert("Falha ao iniciar provisionamento: " + err.message);
    });
  }

  function loadReports() {
    apiGet("/api/reports").then(function (r) {
      reportsState = r;
      var dashBtn = $("btnSelectDashboard");
      dashBtn.disabled = !r.hasDashboard;
      $("dashStatusTag").textContent = r.hasDashboard ? "DISPONIVEL" : "AUSENTE";
      $("dashStatusTag").style.color = r.hasDashboard ? "#22C55E" : "#737B8A";
      renderReportsList();

      if (!activeReportFile) {
        if (r.reports && r.reports.length > 0) {
          openReportInViewer(r.reports[0].fileName);
        } else if (r.hasDashboard) {
          openReportInViewer(r.dashboardFile);
        } else {
          showEmptyViewer();
        }
      }
    }).catch(function () { });
  }

  function renderReportsList() {
    var list = $("reportsList");
    list.innerHTML = "";
    if (!reportsState || !reportsState.reports) return;

    var q = ($("reportFilterInput").value || "").trim().toLowerCase();
    var arr = reportsState.reports;
    for (var i = 0; i < arr.length; i++) {
      var item = arr[i];
      var hay = ((item.fileName || "") + " " + (item.maquina || "") + " " + (item.patrimonio || "") + " " + (item.modo || "")).toLowerCase();
      if (q && hay.indexOf(q) < 0) continue;

      var btn = document.createElement("button");
      btn.type = "button";
      btn.className = "rep-item" + (activeReportFile === item.fileName ? " active" : "");
      btn.setAttribute("data-file", item.fileName);

      var head = document.createElement("div");
      head.className = "rep-head";
      var tag = document.createElement("span");
      tag.className = "mono";
      tag.style.color = "#06B6D4";
      tag.textContent = (item.modo || "LAUDO").toUpperCase();
      var sc = document.createElement("span");
      sc.className = "mono";
      var hasScore = item.scoreGeral && item.scoreGeral !== "-" && Number(item.scoreGeral) >= 0;
      sc.textContent = hasScore ? ("NOTA " + item.scoreGeral + "/100") : (item.sizeKb + " KB");
      head.appendChild(tag);
      head.appendChild(sc);

      var tit = document.createElement("div");
      tit.className = "rep-title";
      tit.textContent = (item.maquina || item.fileName) + (item.patrimonio ? (" · " + item.patrimonio) : "");

      var meta = document.createElement("div");
      meta.className = "rep-meta mono";
      meta.textContent = (item.dataHora || item.modifiedLocal) + " · " + item.fileName;

      btn.appendChild(head);
      btn.appendChild(tit);
      btn.appendChild(meta);

      btn.addEventListener("click", function () {
        openReportInViewer(this.getAttribute("data-file"));
      });
      list.appendChild(btn);
    }

    $("btnSelectDashboard").classList.toggle("active", activeReportFile === "DASHBOARD_FURYBENCH.html");
  }

  function showEmptyViewer() {
    activeReportFile = "";
    $("viewerTitle").textContent = "Nenhum laudo selecionado";
    $("btnPrintReport").disabled = true;
    $("btnOpenReportExt").disabled = true;
    $("viewerEmpty").classList.remove("hidden");
    $("reportFrame").classList.add("hidden");
    $("reportFrame").removeAttribute("src");
  }

  function openReportInViewer(fileName) {
    if (!fileName) return;
    activeReportFile = fileName;
    $("viewerTitle").textContent = fileName;
    $("btnPrintReport").disabled = false;
    $("btnOpenReportExt").disabled = false;
    $("viewerEmpty").classList.add("hidden");
    var frame = $("reportFrame");
    frame.classList.remove("hidden");
    frame.src = "/reports/" + encodeURIComponent(fileName);
    renderReportsList();
  }

  function updateSearchDropdown() {
    var input = $("globalSearchInput");
    var q = (input.value || "").trim().toLowerCase();
    $("btnClearSearch").classList.toggle("hidden", !input.value);

    if (!q) {
      $("searchDropdown").classList.add("hidden");
      return;
    }

    var matches = [];
    for (var i = 0; i < SEARCH_INDEX.length; i++) {
      var it = SEARCH_INDEX[i];
      var txt = (it.title + " " + it.desc + " " + it.keys + " " + it.tag).toLowerCase();
      if (txt.indexOf(q) >= 0) matches.push(it);
    }

    if (reportsState && reportsState.reports) {
      for (var r = 0; r < reportsState.reports.length; r++) {
        var rp = reportsState.reports[r];
        var rtxt = ((rp.fileName || "") + " " + (rp.maquina || "") + " " + (rp.patrimonio || "")).toLowerCase();
        if (rtxt.indexOf(q) >= 0) {
          matches.push({
            slide: 4,
            reportFile: rp.fileName,
            tag: "05 LAUDO",
            title: "Laudo: " + (rp.maquina || rp.fileName),
            desc: rp.fileName + " (" + (rp.dataHora || rp.modifiedLocal) + ")"
          });
        }
      }
    }

    var list = $("searchList");
    list.innerHTML = "";
    $("searchCount").textContent = matches.length > 0
      ? (matches.length + " RESULTADO(S) — CLIQUE OU PRESSIONE ENTER")
      : ("NENHUM MODULO ENCONTRADO PARA '" + q.toUpperCase() + "'");

    for (var m = 0; m < matches.length; m++) {
      (function (item, isFirst) {
        var btn = document.createElement("button");
        btn.type = "button";
        btn.className = "search-item" + (isFirst ? " active" : "");

        var h = document.createElement("div");
        h.className = "search-item-head";
        var t = document.createElement("span");
        t.className = "mono";
        t.style.color = "#3B82F6";
        t.textContent = "[" + item.tag + "]";
        var tit = document.createElement("span");
        tit.textContent = item.title;
        h.appendChild(t);
        h.appendChild(tit);

        var d = document.createElement("div");
        d.className = "search-item-desc";
        d.textContent = item.desc;

        btn.appendChild(h);
        btn.appendChild(d);
        btn.addEventListener("click", function () {
          activateSearchHit(item);
        });
        list.appendChild(btn);
      })(matches[m], m === 0);
    }

    $("searchDropdown").classList.remove("hidden");
  }

  function activateSearchHit(item) {
    $("searchDropdown").classList.add("hidden");
    showSlide(item.slide);
    if (item.reportFile) {
      openReportInViewer(item.reportFile);
    }
    if (item.target) {
      var el = $(item.target);
      if (el) {
        el.classList.add("search-hit");
        try { el.scrollIntoView({ behavior: "smooth", block: "center" }); } catch (e) { }
        try { el.focus(); } catch (e) { }
        setTimeout(function () { el.classList.remove("search-hit"); }, 1800);
      }
    }
  }

  function syncInputPair(a, b) {
    a.addEventListener("input", function () { b.value = a.value; });
    b.addEventListener("input", function () { a.value = b.value; });
  }

  function wireEvents() {
    var tabs = document.querySelectorAll(".nav-tab");
    for (var i = 0; i < tabs.length; i++) {
      tabs[i].addEventListener("click", function () {
        showSlide(Number(this.getAttribute("data-slide")));
      });
    }

    $("btnPrevSlide").addEventListener("click", function () { showSlide(currentSlide - 1); });
    $("btnNextSlide").addEventListener("click", function () { showSlide(currentSlide + 1); });
    $("hudJobPill").addEventListener("click", function () { showSlide(2); });

    $("btnRefreshHealth").addEventListener("click", function () { loadSystemSnapshot(true); });
    $("btnQuickRaioX").addEventListener("click", function () { startBenchmark("Raio-X"); });
    $("btnGoEnsaio").addEventListener("click", function () { showSlide(1); });

    $("btnElevateAdmin").addEventListener("click", function () {
      apiPost("/api/action", { action: "elevate_admin" }).then(function (r) {
        if (!r.ok && r.error) alert(r.error);
      });
    });

    $("btnStationDesktop").addEventListener("click", function () {
      window.__stationManuallySet = true;
      selectStation("Desktop");
    });
    $("btnStationNotebook").addEventListener("click", function () {
      window.__stationManuallySet = true;
      selectStation("Notebook");
    });

    $("btnModeRaioX").addEventListener("click", function () { selectMode("Raio-X"); });
    $("btnModeCorp").addEventListener("click", function () { selectMode("Corporativo"); });
    $("btnModePesado").addEventListener("click", function () { selectMode("Pesado"); });
    $("chkLimpeza").addEventListener("change", updateLimpezaChildren);

    $("btnStartBenchmark").addEventListener("click", function () { startBenchmark(null); });
    $("btnStopJob").addEventListener("click", function () {
      apiPost("/api/job/stop", {}).then(function () { pollJobStatus(); });
    });

    $("btnLogFilterAll").addEventListener("click", function () {
      logFilterWarnOnly = false;
      $("btnLogFilterAll").classList.add("active");
      $("btnLogFilterWarn").classList.remove("active");
      rerenderAllLogs();
    });
    $("btnLogFilterWarn").addEventListener("click", function () {
      logFilterWarnOnly = true;
      $("btnLogFilterWarn").classList.add("active");
      $("btnLogFilterAll").classList.remove("active");
      rerenderAllLogs();
    });
    $("btnLogAutoScroll").addEventListener("click", function () {
      logAutoScroll = !logAutoScroll;
      $("btnLogAutoScroll").classList.toggle("active", logAutoScroll);
    });
    $("btnCopyLog").addEventListener("click", function () {
      var txt = allLogs.map(function (l) { return "[" + l.ts + "] " + l.text; }).join("\n");
      if (navigator.clipboard && navigator.clipboard.writeText) {
        navigator.clipboard.writeText(txt).then(function () {
          $("btnCopyLog").textContent = "COPIADO";
          setTimeout(function () { $("btnCopyLog").textContent = "COPIAR LOG"; }, 1200);
        });
      }
    });

    $("btnOpenGeneratedReport").addEventListener("click", function () {
      showSlide(4);
      if (activeReportFile) openReportInViewer(activeReportFile);
    });
    $("btnPrintGeneratedReport").addEventListener("click", function () {
      showSlide(4);
      if (activeReportFile) openReportInViewer(activeReportFile);
      setTimeout(function () {
        var f = $("reportFrame");
        if (f && f.contentWindow) {
          f.contentWindow.focus();
          f.contentWindow.print();
        }
      }, 450);
    });
    $("btnOpenDashboardFromDone").addEventListener("click", function () {
      showSlide(4);
      openReportInViewer("DASHBOARD_FURYBENCH.html");
    });

    $("btnPrepararTudo").addEventListener("click", function () { startPrep("Tudo"); });
    $("btnPrepTools").addEventListener("click", function () { startPrep("Ferramentas"); });
    $("btnPrepHeavy").addEventListener("click", function () { startPrep("Pesados"); });
    $("btnCopiarLocal").addEventListener("click", function () { startPrep("CopiarLocal"); });
    $("btnInstallPawnIo").addEventListener("click", function () { startPrep("PawnIO"); });
    $("btnOpenFurMarkGui").addEventListener("click", function () {
      apiPost("/api/action", { action: "open_furmark" }).then(function (r) { if (!r.ok && r.error) alert(r.error); });
    });
    $("btnOpenLhmGui").addEventListener("click", function () {
      apiPost("/api/action", { action: "open_lhm" }).then(function (r) { if (!r.ok && r.error) alert(r.error); });
    });

    syncInputPair($("quickPatrimonio"), $("cfgPatrimonio"));
    syncInputPair($("quickSetor"), $("cfgSetor"));
    syncInputPair($("quickTecnico"), $("cfgTecnico"));

    $("btnTestWebhook").addEventListener("click", function () {
      var box = $("cfgFeedback");
      box.className = "feedback-box mono";
      box.textContent = "Executando teste de comunicacao Webhook...";
      box.classList.remove("hidden");
      apiPost("/api/webhook/test", { webhookUrl: $("cfgWebhookUrl").value.trim() }).then(function (r) {
        box.className = "feedback-box mono " + (r.ok ? "ok" : "err");
        box.textContent = r.message || "Teste concluido.";
      }).catch(function (e) {
        box.className = "feedback-box mono err";
        box.textContent = "Falha: " + e.message;
      });
    });

    $("btnSaveConfig").addEventListener("click", function () {
      var box = $("cfgFeedback");
      apiPost("/api/config", {
        TecnicoPadrao: $("cfgTecnico").value.trim(),
        PastaCentral: $("cfgPastaCentral").value.trim(),
        WebhookUrl: $("cfgWebhookUrl").value.trim(),
        UrlPesados: $("cfgUrlPesados").value.trim(),
        AlertarSempre: $("cfgAlertarSempre").checked
      }).then(function (r) {
        box.className = "feedback-box mono " + (r.ok ? "ok" : "err");
        box.textContent = r.message || "Configuracoes gravadas.";
        box.classList.remove("hidden");
        if (r.savedPath) $("cfgPathNote").textContent = "Arquivo efetivo: " + r.savedPath;
      });
    });

    // Reports viewer
    $("btnRefreshReports").addEventListener("click", loadReports);
    $("btnOpenResultsFolder").addEventListener("click", function () {
      apiPost("/api/action", { action: "open_results" });
    });
    $("btnSelectDashboard").addEventListener("click", function () {
      openReportInViewer("DASHBOARD_FURYBENCH.html");
    });
    $("reportFilterInput").addEventListener("input", renderReportsList);
    $("btnPrintReport").addEventListener("click", function () {
      var f = $("reportFrame");
      if (f && f.contentWindow) {
        f.contentWindow.focus();
        f.contentWindow.print();
      }
    });
    $("btnOpenReportExt").addEventListener("click", function () {
      if (activeReportFile) {
        apiPost("/api/action", { action: "open_report_external", file: activeReportFile });
      }
    });
    $("btnRunRaioXFromViewer").addEventListener("click", function () { startBenchmark("Raio-X"); });

    // Search
    $("globalSearchInput").addEventListener("input", updateSearchDropdown);
    $("btnClearSearch").addEventListener("click", function () {
      $("globalSearchInput").value = "";
      $("searchDropdown").classList.add("hidden");
      $("btnClearSearch").classList.add("hidden");
      $("globalSearchInput").focus();
    });
    $("globalSearchInput").addEventListener("keydown", function (e) {
      if (e.key === "Escape") {
        $("searchDropdown").classList.add("hidden");
      } else if (e.key === "Enter") {
        var first = $("searchList").querySelector(".search-item");
        if (first) first.click();
      }
    });

    document.addEventListener("click", function (e) {
      if (!$("searchWrap").contains(e.target)) {
        $("searchDropdown").classList.add("hidden");
      }
    });

    document.addEventListener("keydown", function (e) {
      if (e.ctrlKey && (e.key === "f" || e.key === "F")) {
        e.preventDefault();
        $("globalSearchInput").focus();
        $("globalSearchInput").select();
      } else if (e.altKey && e.key === "ArrowRight") {
        e.preventDefault();
        showSlide(currentSlide + 1);
      } else if (e.altKey && e.key === "ArrowLeft") {
        e.preventDefault();
        showSlide(currentSlide - 1);
      }
    });

    window.addEventListener("resize", function () {
      if (currentSlide === 0) drawScopeCanvas($("mainScopeCanvas"), false);
      if (currentSlide === 2) drawScopeCanvas($("miniScopeCanvas"), true);
    });
  }

  function init() {
    wireEvents();
    selectMode("Corporativo");
    loadSystemSnapshot(false);
    loadKitAndConfig();
    loadReports();
    pollTelemetry();
    pollJobStatus();
    apiPost("/api/ping", {}).catch(function () { });

    setInterval(pollTelemetry, 1000);
    setInterval(function () {
      apiPost("/api/ping", {}).catch(function () { });
    }, 4000);
    setInterval(function () {
      if (jobPollingFast || currentSlide === 2) pollJobStatus();
    }, 450);
  }

  document.addEventListener("DOMContentLoaded", init);
})();
