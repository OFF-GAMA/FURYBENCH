(function () {
  "use strict";

  var TOKEN = window.__FURY_TOKEN__ || "";
  var currentSlide = 0;
  var TOTAL_SLIDES = 6;
  var selectedStation = "Desktop";
  var selectedMode = "Corporativo";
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

  var checklist = { cam: "pending", mic: "pending", audio: "pending", screen: "pending", kbd: "pending" };
  var kbdKeysSeen = {};
  var invLoaded = false;
  var netLoaded = false;
  var benchLoaded = false;

  var liveFooterData = {
    hostname: "ESTACAO",
    cpuPct: 0,
    cpuClockGhz: 0,
    ramUsedGb: 0,
    ramTotalGb: 0,
    ramInstalledGb: 0,
    diskMBs: 0,
    tempC: -1,
    serviceTag: "",
    netBadge: "CONSULTANDO"
  };
  var footerPhraseIdx = 0;
  var footerPaused = false;
  var footerAnimTimer = null;

  var SEARCH_INDEX = [
    { slide: 0, target: "cardCpu", tag: "01 MONITORAMENTO", title: "Processador (CPU) — Uso e Clock Real", desc: "Especificacao, nucleos/threads e frequencia instantanea.", keys: "cpu processador clock nucleos ghz" },
    { slide: 0, target: "cardRam", tag: "01 MONITORAMENTO", title: "Memoria RAM — Instalada vs Utilizavel", desc: "Memoria fisica instalada, uso real e topologia Dual/Single-Channel.", keys: "ram memoria gb dual single channel" },
    { slide: 0, target: "cardDisk", tag: "01 MONITORAMENTO", title: "Armazenamento SSD / NVMe SMART", desc: "Vida util restante, erros SMART e espaco livre em C:", keys: "disco ssd nvme smart desgaste saude" },
    { slide: 0, target: "secPhysicalTelemetry", tag: "01 TELEMETRIA", title: "Ventoinha (RPM), Consumo (Watts) e Throttling", desc: "Sensores fisicos e detector de trava eletrica 0,40 GHz.", keys: "rpm cooler fan watts tdp throttling 0.40" },
    { slide: 0, target: "scopeCard", tag: "01 OSCILOSCOPIO", title: "Osciloscopio de Telemetria em Tempo Real", desc: "Grafico continuo 1 Hz alinhado ao Gerenciador de Tarefas.", keys: "grafico osciloscopio tempo real" },
    { slide: 1, target: "secServiceTag", tag: "02 INVENTARIO", title: "Service Tag, Placa-Mae, BIOS e UUID", desc: "Identificacao patrimonial para GLPI e garantia.", keys: "service tag serial bios glpi placa-mae uuid" },
    { slide: 1, target: "secRamSlots", tag: "02 INVENTARIO", title: "Mapa Slot-a-Slot de RAM (Upgrade)", desc: "Slots ocupados, slots vazios, DDR4/DDR5, Part Number e maximo.", keys: "slot dimm ram upgrade ddr5 ddr4 part number" },
    { slide: 1, target: "secEdid", tag: "02 INVENTARIO", title: "Monitores Conectados (EDID e Serial)", desc: "Modelo exato, serial de fabrica, resolucao e Hz.", keys: "monitor edid tela serial resolucao hz" },
    { slide: 1, target: "secDrivers", tag: "02 INVENTARIO", title: "Drivers e Gerenciador de Dispositivos", desc: "Verificacao de falhas PnP e versoes de video/rede/disco.", keys: "driver erro pnp dispositivo video rede" },
    { slide: 2, target: "secNetCard", tag: "03 REDE & WI-FI", title: "MAC Address, IP, Gateway, DNS, VPN e Proxy", desc: "Dados completos da interface ativa e adaptadores VPN.", keys: "mac address ip gateway dns vpn proxy ethernet" },
    { slide: 2, target: "secWifiAudit", tag: "03 REDE & WI-FI", title: "Auditoria Wi-Fi (Banda 2,4 vs 5 GHz)", desc: "Padrao 802.11, canal, sinal e taxas de transmissao.", keys: "wifi wi-fi banda 5ghz 2.4ghz canal sinal" },
    { slide: 2, target: "secNetQuality", tag: "03 REDE & WI-FI", title: "Teste de Jitter, Perda de Pacotes e DNS", desc: "Medicao ICMP real para Gateway interno e DNS externo.", keys: "jitter perda pacote ping latencia lento dns" },
    { slide: 3, target: "secWebcam", tag: "04 BANCADA", title: "Inspecao de Webcam e Microfone", desc: "Teste ao vivo de video, captacao VU e validacao fisica.", keys: "webcam camera microfone vu bancada" },
    { slide: 3, target: "secAudio", tag: "04 BANCADA", title: "Audio Estereo (Esquerdo / Direito)", desc: "Sinal separado por canal via Web Audio API.", keys: "audio som estereo esquerdo direito" },
    { slide: 3, target: "secScreen", tag: "04 BANCADA", title: "Tela Cheia (Dead Pixel) e Teclado", desc: "Validacao de cores solidas e resposta de teclado.", keys: "tela dead pixel mancha teclado usb" },
    { slide: 4, target: "secProtocolo", tag: "05 ENSAIO", title: "Protocolos Raio-X, Corporativo e Burn-in", desc: "Execucao com console ao vivo e controle de parametros.", keys: "raio-x corporativo burn-in pesado console" },
    { slide: 5, target: "secKitUtils", tag: "06 KIT & LAUDOS", title: "Provisionamento, Laudos e Dashboard", desc: "Ferramentas portateis, massa pesada, laudos HTML e painel da frota.", keys: "furmark pawnio lhm kit laudo relatorio dashboard" }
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

  function copyTextFeedback(txt, btnEl) {
    if (!txt || txt === "-" || txt === "N/D") return;
    if (navigator.clipboard && navigator.clipboard.writeText) {
      navigator.clipboard.writeText(txt).catch(function () { });
    }
    if (btnEl) {
      var old = btnEl.textContent;
      btnEl.textContent = "Copiado";
      setTimeout(function () { btnEl.textContent = old; }, 1200);
    }
  }

  function showSlide(idx) {
    if (idx < 0) idx = 0;
    if (idx >= TOTAL_SLIDES) idx = TOTAL_SLIDES - 1;
    var prevSlide = currentSlide;
    var dirCls = idx < prevSlide ? "dir-prev" : "dir-next";
    currentSlide = idx;

    var panels = document.querySelectorAll(".slide-panel");
    for (var i = 0; i < panels.length; i++) {
      var p = panels[i];
      p.classList.remove("dir-next", "dir-prev");
      if (i === idx) {
        p.classList.add("active");
        void p.offsetWidth;
        p.classList.add(dirCls);
      } else {
        p.classList.remove("active");
      }
    }
    var tabs = document.querySelectorAll(".nav-tab");
    for (var j = 0; j < tabs.length; j++) {
      tabs[j].classList.toggle("active", j === idx);
    }

    $("footerSlideIndicator").textContent = "MODULO 0" + (idx + 1) + " / 0" + TOTAL_SLIDES;
    $("btnPrevSlide").disabled = (idx === 0);
    $("btnNextSlide").disabled = (idx === TOTAL_SLIDES - 1);

    if (idx === 0) drawScopeCanvas($("mainScopeCanvas"), false);
    if (idx === 1 && !invLoaded) loadInventory(false);
    if (idx === 2 && !netLoaded) loadNetwork();
    if (idx === 3 && !benchLoaded) loadBenchChecklist();
    if (idx === 4) drawScopeCanvas($("miniScopeCanvas"), true);
    if (idx === 5) loadReports();
  }

  function applyStatusPill(el, text, cls) {
    el.textContent = text || "-";
    el.className = "status-pill " + (cls || "status-info");
  }

  function colorToPillClass(hex) {
    var h = (hex || "").toUpperCase();
    if (h === "#B91C1C" || h === "#EF4444") return "status-err";
    if (h === "#B45309" || h === "#EAB308") return "status-warn";
    if (h === "#047857" || h === "#22C55E") return "status-ok";
    return "status-info";
  }

  function loadSystemSnapshot(force) {
    var url = force ? "/api/system?refresh=1" : "/api/system";
    return apiGet(url).then(function (sys) {
      $("hudHost").textContent = sys.hostname || "ESTACAO";
      $("hudAppMode").textContent = sys.appMode || "PORTATIL";
      liveFooterData.hostname = sys.hostname || "ESTACAO";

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
      $("cpuDetail").textContent = (cpu.cores || 0) + " nucleos / " + (cpu.threads || 0) + " threads · Base " + (cpu.maxMhz || 0) + " MHz · Clock real " + (cpu.clockGhz || 0).toFixed(2) + " GHz";
      applyStatusPill($("cpuStatus"), cpu.status, colorToPillClass(cpu.statusColor));
      $("cpuBar").style.width = Math.max(4, Math.min(100, cpu.loadPct || 0)) + "%";
      $("cpuFoot").textContent = "Uso: " + (cpu.loadPct || 0) + "% · Termica: " + (cpu.tempTxt || "Monitorada no ensaio");

      // RAM (alinhada 1:1 com Gerenciador de Tarefas)
      var ram = sys.ram || {};
      var instGb = ram.installedGb || ram.totalGb || 0;
      liveFooterData.ramInstalledGb = instGb;
      liveFooterData.ramTotalGb = ram.totalGb || instGb;
      liveFooterData.ramUsedGb = ram.usedGb || 0;
      updateFooterMarqueeSlots();
      $("ramHeadline").textContent = instGb + " GB " + (ram.ramType || "RAM") + " (" + (ram.freeGb || 0) + " GB livres)";
      $("ramDetail").textContent = (ram.topology || "-") + (ram.speedMhz > 0 ? " · " + ram.speedMhz + " MHz" : "");
      applyStatusPill($("ramStatus"), ram.status, colorToPillClass(ram.statusColor));
      $("ramBar").style.width = Math.max(4, Math.min(100, ram.usedPct || 0)) + "%";
      $("ramFoot").textContent = "Em uso: " + (ram.usedGb || 0) + " / " + (ram.totalGb || 0) + " GB utilizaveis (" + (ram.usedPct || 0) + "%)";

      // Disco
      var disk = sys.disk || {};
      $("diskHeadline").textContent = (disk.name || "Unidade C:") + " (" + (disk.bus || "N/D") + ")";
      var lifeTxt = disk.lifePct >= 0 ? ("Vida restante: " + disk.lifePct + "%") : "Desgaste SMART indisponivel";
      $("diskDetail").textContent = "SMART: " + (disk.smartHealth || "-") + " · " + lifeTxt + " · Erros: " + (disk.smartErrs || 0);
      applyStatusPill($("diskStatus"), disk.status, colorToPillClass(disk.statusColor));
      $("diskBar").style.width = Math.max(4, Math.min(100, disk.usedPct || 0)) + "%";
      $("diskFoot").textContent = "Unidade C: " + (disk.freeGb || 0) + " GB livres de " + (disk.totalGb || 0) + " GB (" + (disk.usedPct || 0) + "% usado)";

      // Bateria
      var bat = sys.battery || {};
      $("batHeadline").textContent = bat.headline || "ALIMENTACAO AC DIRETA";
      $("batDetail").textContent = bat.detail || "-";
      applyStatusPill($("batStatus"), bat.status, colorToPillClass(bat.statusColor));
      $("batBar").style.width = Math.max(0, Math.min(100, bat.barPct || 0)) + "%";
      $("batFoot").textContent = bat.hasBattery ? "Telemetria via powercfg / WMI Bateria" : "Estacao fixa sem bateria interna";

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

  function loadPhysicalSensors() {
    apiGet("/api/physical-sensors").then(function (p) {
      $("physNote").textContent = p.note || "";
      $("physClockVal").textContent = p.clockGhz > 0 ? (p.clockGhz.toFixed(2) + " GHz") : "N/D";

      if (p.powerThrottlingAlert) {
        applyStatusPill($("physThrottleBadge"), "ALERTA: POWER THROTTLING", "status-warn");
        $("physThrottleVal").textContent = "LIMITADO (< 0,75 GHz)";
        $("physThrottleVal").style.color = "#FB923C";
      } else {
        applyStatusPill($("physThrottleBadge"), "SEM POWER THROTTLING", "status-ok");
        $("physThrottleVal").textContent = "NORMAL";
        $("physThrottleVal").style.color = "#34D399";
      }

      if (p.fanRpm >= 0) {
        $("physFanVal").textContent = p.fanRpm + " RPM";
        $("physFanSub").textContent = p.source || "Sensor ativo";
      } else {
        $("physFanVal").textContent = p.isAdmin ? "Indisponivel" : "Requer Admin";
        $("physFanSub").textContent = p.isAdmin ? "Placa/controlador sem sensor RPM exposto" : "Use Elevar Admin + LibreHardwareMonitor";
      }

      if (p.cpuWatts >= 0 || p.gpuWatts >= 0) {
        var cW = p.cpuWatts >= 0 ? (p.cpuWatts.toFixed(1) + " W") : "N/D";
        var gW = p.gpuWatts >= 0 ? (p.gpuWatts.toFixed(1) + " W") : "N/D";
        $("physWattsVal").textContent = cW + " / " + gW;
        $("physWattsSub").textContent = "CPU / GPU (" + (p.source || "Sensor") + ")";
      } else {
        $("physWattsVal").textContent = p.isAdmin ? "Indisponivel" : "Requer Admin";
        $("physWattsSub").textContent = p.isAdmin ? "Registradores TDP nao expostos" : "Use Elevar Admin + LibreHardwareMonitor";
      }
    }).catch(function () { });
  }

  function loadInventory(force) {
    var url = force ? "/api/inventory?refresh=1" : "/api/inventory";
    apiGet(url).then(function (inv) {
      invLoaded = true;
      var pr = inv.product || {};
      $("invVendorModel").textContent = (pr.vendor || "") + " · " + (pr.model || "Estacao Windows");
      $("invServiceTag").textContent = pr.serviceTag || "N/D";
      liveFooterData.serviceTag = pr.serviceTag || "N/D";
      updateFooterMarqueeSlots();
      $("invBoard").textContent = (pr.boardName || "-") + (pr.boardSerial && pr.boardSerial !== "N/D" ? (" (" + pr.boardSerial + ")") : "");
      $("invBios").textContent = (pr.biosVersion || "N/D") + " · " + (pr.biosDate || "N/D");
      $("invUuid").textContent = pr.uuid || "N/D";

      if (pr.biosOutdated) {
        applyStatusPill($("invBiosBadge"), "BIOS COM " + pr.biosAgeYears + " ANOS (REVISAR)", "status-warn");
      } else {
        applyStatusPill($("invBiosBadge"), "BIOS ATUALIZADA (" + (pr.biosAgeYears || 0) + " ANOS)", "status-ok");
      }

      // Mapa de Slots de RAM
      var mem = inv.memory || {};
      var maxTxt = mem.maxCapacityGb > 0 ? ("MAX PLACA: " + mem.maxCapacityGb + " GB · " + (mem.freeSlots || 0) + " LIVRE(S)") : ((mem.occupiedSlots || 0) + " MODULO(S)");
      applyStatusPill($("invRamMaxBadge"), maxTxt, (mem.freeSlots > 0) ? "status-warn" : "status-ok");

      var list = $("invRamSlotsList");
      list.innerHTML = "";
      var slots = mem.slots || [];
      if (slots.length === 0) {
        list.innerHTML = '<div class="glass-recessed phys-tile">Informacoes SMBIOS de slots indisponiveis neste hardware.</div>';
      } else {
        for (var i = 0; i < slots.length; i++) {
          var sl = slots[i];
          var div = document.createElement("div");
          if (sl.occupied) {
            div.className = "glass-recessed slot-row";
            div.innerHTML =
              '<div>' +
                '<div class="header-actions">' +
                  '<strong class="mono" style="color:#E9F7D9;">' + escHtml(sl.locator) + '</strong>' +
                  '<span class="status-pill status-ok">OCUPADO</span>' +
                '</div>' +
                '<div class="sel-desc">' + sl.capacityGb + ' GB · ' + escHtml(sl.type) + ' · ' + sl.speedMhz + ' MHz · ' + escHtml(sl.manufacturer) + ' · P/N: ' + escHtml(sl.partNumber) + '</div>' +
              '</div>' +
              '<span class="mono muted">Serial: ' + escHtml(sl.serialNumber) + '</span>';
          } else {
            div.className = "slot-free";
            div.innerHTML =
              '<div>' +
                '<div class="header-actions">' +
                  '<strong class="mono" style="color:#E8C15A;">' + escHtml(sl.locator) + '</strong>' +
                  '<span class="status-pill status-warn">VAZIO · DISPONIVEL PARA UPGRADE</span>' +
                '</div>' +
                '<div class="sel-desc">Slot disponivel para expansao de memoria (' + escHtml(sl.type) + ')</div>' +
              '</div>' +
              '<span class="mono" style="color:#E8C15A;font-weight:700;">LIVRE</span>';
          }
          list.appendChild(div);
        }
      }

      // Monitores EDID
      var mons = inv.monitors || [];
      applyStatusPill($("invMonitorsBadge"), mons.length + " DISPLAY(S) EDID", mons.length > 0 ? "status-info" : "status-warn");
      var monBody = $("invMonitorsBody");
      monBody.innerHTML = "";
      if (mons.length === 0) {
        monBody.innerHTML = '<tr><td colspan="5">Nenhum monitor EDID local detectado (sessao remota ou headless).</td></tr>';
      } else {
        for (var m = 0; m < mons.length; m++) {
          var mn = mons[m];
          var tr = document.createElement("tr");
          tr.innerHTML =
            '<td><strong>' + escHtml(mn.manufacturer) + '</strong></td>' +
            '<td>' + escHtml(mn.model) + '</td>' +
            '<td class="mono">' + escHtml(mn.serialNumber) + '</td>' +
            '<td class="mono">' + escHtml(mn.resolution) + '</td>' +
            '<td class="mono">' + (mn.refreshHz > 0 ? (mn.refreshHz + ' Hz') : '-') + '</td>';
          monBody.appendChild(tr);
        }
      }

      // Drivers & PnP
      var drv = inv.drivers || {};
      var errs = drv.errors || [];
      var errBox = $("invPnpErrorsBox");
      if (errs.length > 0) {
        applyStatusPill($("invPnpBadge"), errs.length + " DISPOSITIVO(S) COM ERRO", "status-err");
        errBox.classList.remove("hidden");
        errBox.innerHTML = "<strong>Dispositivos com falha no Gerenciador (ConfigManagerErrorCode != 0):</strong> " +
          errs.map(function (e) { return escHtml(e.name) + " [Cod " + e.errorCode + "]"; }).join("; ");
      } else {
        applyStatusPill($("invPnpBadge"), "0 DISPOSITIVOS COM ERRO", "status-ok");
        errBox.classList.add("hidden");
      }

      var drvBody = $("invDriversBody");
      drvBody.innerHTML = "";
      var kds = drv.keyDrivers || [];
      if (kds.length === 0) {
        drvBody.innerHTML = '<tr><td colspan="4">Nenhum driver listado.</td></tr>';
      } else {
        for (var d = 0; d < kds.length; d++) {
          var kd = kds[d];
          var trd = document.createElement("tr");
          trd.innerHTML =
            '<td><strong>' + escHtml(kd.subsystem) + '</strong></td>' +
            '<td>' + escHtml(kd.deviceName) + '</td>' +
            '<td class="mono">' + escHtml(kd.version) + '</td>' +
            '<td class="mono">' + escHtml(kd.date) + '</td>';
          drvBody.appendChild(trd);
        }
      }
    }).catch(function () { });
  }

  function loadNetwork() {
    apiGet("/api/network").then(function (n) {
      netLoaded = true;
      var pri = n.primary;
      if (pri) {
        $("netAdapterName").textContent = (pri.type || "") + " · " + (pri.description || pri.name);
        $("netMacVal").textContent = pri.macAddress || "N/D";
        $("netIpGw").textContent = (pri.ipv4 || "N/D") + (pri.gateway ? (" · GW " + pri.gateway) : "");
        $("netDnsVal").textContent = pri.dnsServers || "N/D";
        var spd = Number(pri.speedMbps || 0);
        liveFooterData.netBadge = spd > 0 ? (spd + " Mbps") : "ATIVA";
        applyStatusPill($("netLinkBadge"), spd > 0 ? ("LINK " + spd + " MBPS") : "ATIVA", (spd > 0 && spd < 200) ? "status-warn" : "status-ok");
      } else {
        liveFooterData.netBadge = "DESCONECTADO";
        $("netAdapterName").textContent = "Nenhuma interface ativa detectada";
        $("netMacVal").textContent = "N/D";
        $("netIpGw").textContent = "Desconectado";
        $("netDnsVal").textContent = "N/D";
        applyStatusPill($("netLinkBadge"), "SEM CONEXAO", "status-err");
      }
      updateFooterMarqueeSlots();

      var vpns = n.vpns || [];
      if (vpns.length > 0) {
        $("netVpnVal").textContent = vpns.map(function (v) { return v.name + " (" + v.status + ")"; }).join(" | ");
      } else {
        $("netVpnVal").textContent = "Nenhuma VPN corporativa detectada";
      }

      var px = n.proxy || {};
      $("netProxyVal").textContent = px.summary || "Conexao Direta";

      // Wi-Fi
      var wf = n.wifi || {};
      if (!wf.hardwarePresent) {
        applyStatusPill($("wifiBadge"), "SOMENTE CABEADA (SEM WI-FI)", "status-info");
        $("wifiSsidStd").textContent = "Sem adaptador sem fio";
        $("wifiBandCh").textContent = "N/D";
        $("wifiSigVal").textContent = "N/D";
        $("wifiRatesVal").textContent = "N/D";
        $("wifiNoteBox").textContent = wf.note || "Nenhuma interface Wi-Fi instalada.";
      } else if (!wf.connected) {
        applyStatusPill($("wifiBadge"), "WI-FI DESCONECTADO", "status-warn");
        $("wifiSsidStd").textContent = "Desconectado";
        $("wifiBandCh").textContent = "N/D";
        $("wifiSigVal").textContent = "0%";
        $("wifiRatesVal").textContent = "N/D";
        $("wifiNoteBox").textContent = wf.note || "Adaptador sem fio desconectado.";
      } else {
        applyStatusPill($("wifiBadge"), wf.bandAlert ? "ALERTA: BANDA 2,4 GHZ" : ("5 GHZ · SINAL " + wf.signalPct + "%"), wf.bandAlert ? "status-warn" : "status-ok");
        $("wifiSsidStd").textContent = (wf.ssid || "-") + " · " + (wf.radioType || "");
        $("wifiBandCh").textContent = (wf.band || "-") + (wf.channel > 0 ? (" · Canal " + wf.channel) : "");
        $("wifiSigVal").textContent = wf.signalPct >= 0 ? (wf.signalPct + "%") : "N/D";
        $("wifiRatesVal").textContent = (wf.rxMbps || 0) + " / " + (wf.txMbps || 0) + " Mbps";
        $("wifiNoteBox").textContent = wf.note || "";
      }
    }).catch(function () { });
  }

  function runNetworkQualityTest() {
    var btn = $("btnRunNetQuality");
    btn.disabled = true;
    btn.textContent = "Medindo Jitter e Perda...";
    applyStatusPill($("netQualityBadge"), "MEDINDO PING & DNS...", "status-info");

    apiPost("/api/network/test", {}).then(function (r) {
      var gw = r.gateway || {};
      var ex = r.external || {};
      $("qGwLat").textContent = gw.avgMs >= 0 ? (gw.avgMs + " ms (min " + gw.minMs + " / max " + gw.maxMs + ")") : "Sem resposta";
      $("qGwInfo").textContent = "Host " + (r.gatewayIp || "N/D") + " · Jitter: " + (gw.jitterMs || 0) + " ms · Perda: " + (gw.lossPct != null ? gw.lossPct : 100) + "%";

      $("qExtLat").textContent = ex.avgMs >= 0 ? (ex.avgMs + " ms (min " + ex.minMs + " / max " + ex.maxMs + ")") : "Sem resposta";
      $("qExtInfo").textContent = "Host " + (r.externalIp || "1.1.1.1") + " · Jitter: " + (ex.jitterMs || 0) + " ms · Perda: " + (ex.lossPct != null ? ex.lossPct : 100) + "%";

      $("qDnsMs").textContent = r.dnsLookupMs >= 0 ? (r.dnsLookupMs + " ms") : "Falha DNS";
      $("qVerdict").textContent = r.verdict || "-";
      $("qTestedAt").textContent = r.testedAt ? ("Medido em " + r.testedAt) : "";

      var vCls = r.verdictStatus === "ok" ? "status-ok" : (r.verdictStatus === "warn" ? "status-warn" : "status-err");
      applyStatusPill($("netQualityBadge"), r.verdict || "CONCLUIDO", vCls);
    }).catch(function (e) {
      applyStatusPill($("netQualityBadge"), "ERRO NO TESTE", "status-err");
      $("qVerdict").textContent = e.message;
    }).finally(function () {
      btn.disabled = false;
      btn.textContent = "Executar Teste de Jitter e Perda";
    });
  }

  // BANCADA DE PERIFERICOS
  function loadBenchChecklist() {
    apiGet("/api/benchcheck").then(function (b) {
      benchLoaded = true;
      checklist.cam = b.cam || "pending";
      checklist.mic = b.mic || "pending";
      checklist.audio = b.audio || "pending";
      checklist.screen = b.screen || "pending";
      checklist.kbd = b.kbd || "pending";
      renderBenchSummary();
    }).catch(function () { });
  }

  function renderBenchSummary() {
    var statusIds = { cam: "st-cam", mic: "st-mic", audio: "st-audio", screen: "st-screen", kbd: "st-kbd" };
    var done = 0;
    for (var k in checklist) {
      if (checklist[k] !== "pending") done++;
      var el = $(statusIds[k]);
      if (!el) continue;
      if (checklist[k] === "ok") {
        applyStatusPill(el, k === "screen" ? "TELA: APROVADA" : "APROVADO", "status-ok");
      } else if (checklist[k] === "fail") {
        applyStatusPill(el, k === "screen" ? "TELA: REPROVADA" : "REPROVADO", "status-err");
      } else {
        applyStatusPill(el, k === "screen" ? "TELA: PENDENTE" : "PENDENTE", "status-info");
      }
    }
    $("benchProgressTxt").textContent = done + " / 5 VALIDADOS";
    $("benchProgressBar").style.width = ((done / 5) * 100) + "%";
  }

  function saveBenchChecklist() {
    var box = $("benchFeedback");
    apiPost("/api/benchcheck", checklist).then(function (r) {
      box.className = "feedback-box mono " + (r.ok ? "ok" : "err");
      box.textContent = (r.message || "Salvo.") + " (" + (r.summary || "") + ")";
      box.classList.remove("hidden");
    });
  }

  // TELEMETRIA & OSCILOSCOPIO 1 HZ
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

      if (t.cpuClockGhz > 0) {
        $("physClockVal").textContent = Number(t.cpuClockGhz).toFixed(2) + " GHz";
      }
      if (t.ramTotalGb > 0) {
        $("ramFoot").textContent = "Em uso: " + Number(t.ramUsedGb).toFixed(1) + " / " + Number(t.ramTotalGb).toFixed(1) + " GB utilizaveis (" + smp.ramPct.toFixed(0) + "%)";
        $("ramBar").style.width = Math.max(4, Math.min(100, smp.ramPct)) + "%";
      }
      $("cpuBar").style.width = Math.max(4, Math.min(100, smp.cpuPct)) + "%";
      $("cpuFoot").textContent = "Uso: " + smp.cpuPct.toFixed(0) + "% · Clock real: " + (t.cpuClockGhz > 0 ? Number(t.cpuClockGhz).toFixed(2) + " GHz" : "-");

      var tempMini = smp.tempC >= 15 ? (" · Temp " + smp.tempC.toFixed(1) + " C") : "";
      $("miniScopeStats").textContent = "CPU " + smp.cpuPct.toFixed(0) + "% · RAM " + smp.ramPct.toFixed(0) + "% · Disco " + smp.diskMBs.toFixed(1) + " MB/s" + tempMini;

      liveFooterData.cpuPct = smp.cpuPct;
      if (t.cpuClockGhz > 0) liveFooterData.cpuClockGhz = Number(t.cpuClockGhz);
      if (t.ramTotalGb > 0) {
        liveFooterData.ramUsedGb = Number(t.ramUsedGb || 0);
        liveFooterData.ramTotalGb = Number(t.ramTotalGb || 0);
      }
      liveFooterData.diskMBs = smp.diskMBs;
      liveFooterData.tempC = smp.tempC;
      updateFooterMarqueeSlots();

      if (currentSlide === 0) drawScopeCanvas($("mainScopeCanvas"), false);
      if (currentSlide === 4) drawScopeCanvas($("miniScopeCanvas"), true);
    }).catch(function () { });
  }

  function updateFooterMarqueeSlots() {
    var cpuStr = "CPU " + liveFooterData.cpuPct.toFixed(0) + "% · " + (liveFooterData.cpuClockGhz > 0 ? liveFooterData.cpuClockGhz.toFixed(2) + " GHz" : "-");
    var totRam = liveFooterData.ramTotalGb > 0 ? liveFooterData.ramTotalGb : liveFooterData.ramInstalledGb;
    var ramStr = "RAM " + liveFooterData.ramUsedGb.toFixed(1) + " / " + totRam.toFixed(1) + " GB";
    var dskStr = "DISCO " + liveFooterData.diskMBs.toFixed(1) + " MB/s";
    var tagStr = "TAG " + (liveFooterData.serviceTag || "GLPI");
    var netStr = "REDE " + liveFooterData.netBadge;

    var map = {
      cpu: cpuStr, cpu2: cpuStr,
      ram: ramStr, ram2: ramStr,
      disk: dskStr, disk2: dskStr,
      tag: tagStr, tag2: tagStr,
      net: netStr, net2: netStr
    };
    var track = $("footerMarqueeTrack");
    if (!track) return;
    var chips = track.querySelectorAll("[data-slot]");
    for (var i = 0; i < chips.length; i++) {
      var k = chips[i].getAttribute("data-slot");
      if (map[k] != null) chips[i].textContent = map[k];
    }
  }

  function getFooterPhrases() {
    var totRam = liveFooterData.ramTotalGb > 0 ? liveFooterData.ramTotalGb : liveFooterData.ramInstalledGb;
    var instRam = liveFooterData.ramInstalledGb > 0 ? liveFooterData.ramInstalledGb : totRam;
    var clkTxt = liveFooterData.cpuClockGhz > 0 ? (liveFooterData.cpuClockGhz.toFixed(2) + " GHz") : "nominal";
    var tempTxt = liveFooterData.tempC >= 15 ? (" · Termica " + liveFooterData.tempC.toFixed(1) + " C") : "";
    return [
      "ESTACAO " + liveFooterData.hostname + " · CPU " + liveFooterData.cpuPct.toFixed(0) + "% @ " + clkTxt,
      "MEMORIA FISICA " + instRam.toFixed(0) + " GB · EM USO " + liveFooterData.ramUsedGb.toFixed(1) + " / " + totRam.toFixed(1) + " GB",
      "DISCO C: " + liveFooterData.diskMBs.toFixed(1) + " MB/s" + tempTxt + " · TELEMETRIA 1 HZ",
      "INVENTARIO GLPI / EDID / REDE & BANCADA · FURYBENCH PRO",
      "PESQUISA GLOBAL CTRL+F · NAVEGACAO ALT+SETAS"
    ];
  }

  function cycleFooterPhrase() {
    var el = $("footerKineticText");
    if (!el || footerPaused) return;
    var phrases = getFooterPhrases();
    footerPhraseIdx = (footerPhraseIdx + 1) % phrases.length;
    el.classList.add("is-leaving");
    clearTimeout(footerAnimTimer);
    footerAnimTimer = setTimeout(function () {
      el.textContent = phrases[footerPhraseIdx];
      el.classList.remove("is-leaving");
      el.classList.add("is-entering");
      void el.offsetWidth;
      el.classList.remove("is-entering");
    }, 340);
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

    ctx.clearRect(0, 0, cw, ch);

    var padL = 40;
    var padR = 12;
    var padT = 10;
    var padB = 20;
    var gw = Math.max(10, cw - padL - padR);
    var gh = Math.max(10, ch - padT - padB);

    ctx.strokeStyle = "rgba(62, 107, 85, 0.28)";
    ctx.lineWidth = 1;
    ctx.font = "12px Consolas, monospace";
    ctx.fillStyle = "#89AE9A";
    for (var g = 0; g <= 4; g++) {
      var gy = padT + (gh * (g / 4));
      ctx.beginPath();
      ctx.moveTo(padL, Math.round(gy) + 0.5);
      ctx.lineTo(padL + gw, Math.round(gy) + 0.5);
      ctx.stroke();
      ctx.fillText((100 - g * 25) + "%", 2, gy + 4);
    }

    for (var v = 0; v <= 6; v++) {
      var gx = padL + (gw * (v / 6));
      ctx.beginPath();
      ctx.moveTo(Math.round(gx) + 0.5, padT);
      ctx.lineTo(Math.round(gx) + 0.5, padT + gh);
      ctx.stroke();
      if (!compact) {
        ctx.fillText("-" + (60 - v * 10) + "s", Math.max(padL, gx - 12), ch - 3);
      }
    }

    if (telemetryHistory.length < 2) return;

    var maxDiskRef = 20.0;
    for (var i = 0; i < telemetryHistory.length; i++) {
      if (telemetryHistory[i].diskMBs > maxDiskRef) maxDiskRef = telemetryHistory[i].diskMBs;
    }
    maxDiskRef = Math.ceil(maxDiskRef / 10.0) * 10.0;

    function plotSeries(color, getter, lineWidth, fillGrad) {
      ctx.strokeStyle = color;
      ctx.lineWidth = lineWidth;
      ctx.beginPath();
      var started = false;
      var firstX = 0;
      var lastX = 0;
      var lastY = 0;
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
        if (!started) { ctx.moveTo(x, y); firstX = x; started = true; }
        else ctx.lineTo(x, y);
        lastX = x;
        lastY = y;
      }
      ctx.stroke();
      if (fillGrad && started) {
        ctx.save();
        ctx.lineTo(lastX, padT + gh);
        ctx.lineTo(firstX, padT + gh);
        ctx.closePath();
        var grad = ctx.createLinearGradient(0, padT, 0, padT + gh);
        grad.addColorStop(0, "rgba(232, 193, 90, 0.24)");
        grad.addColorStop(1, "rgba(232, 193, 90, 0.0)");
        ctx.fillStyle = grad;
        ctx.fill();
        ctx.restore();
        ctx.beginPath();
        ctx.fillStyle = color;
        ctx.arc(lastX, lastY, 3.2, 0, Math.PI * 2);
        ctx.fill();
      }
    }

    plotSeries("#E9F7D9", function (s) { return (s.diskMBs / maxDiskRef) * 100.0; }, 1.6, false);
    plotSeries("#5EEAD4", function (s) { return s.ramPct; }, 1.9, false);
    plotSeries("#F97316", function (s) { return s.tempC >= 15 ? s.tempC : -1; }, 2.0, false);
    plotSeries("#E8C15A", function (s) { return s.cpuPct; }, 2.4, true);
  }

  // EXECUCAO & KIT / LAUDOS (MODULOS 05 & 06)
  function loadKitAndConfig() {
    apiGet("/api/kit").then(function (k) {
      $("kitFurState").textContent = k.furInstalled ? "INSTALADO" : "AUSENTE";
      $("kitFurState").style.color = k.furInstalled ? "#34D399" : "#FB923C";
      $("kitLhmState").textContent = k.lhmInstalled ? "INSTALADO" : "AUSENTE";
      $("kitLhmState").style.color = k.lhmInstalled ? "#34D399" : "#FB923C";
      $("kitHeavyState").textContent = (k.heavyCount || 0) + " / 12";
      $("kitHeavyState").style.color = k.coreHeavyOk ? "#34D399" : "#FB923C";
      $("kitHeavyGb").textContent = (k.heavyGb || 0) + " GB em arquivos_pesados\\";
      $("kitPawnState").textContent = k.pawnIoInstalled ? "ATIVO" : "NAO INSTALADO";
      $("kitPawnState").style.color = k.pawnIoInstalled ? "#34D399" : "#89AE9A";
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
    if (mode === "Pesado") $("chkPrepararTudo").checked = true;
    $("chkOutrosUsuarios").disabled = !$("chkLimpeza").checked || isRaioX;
  }

  function formatDuration(sec) {
    var m = Math.floor(sec / 60);
    var s = sec % 60;
    return (m < 10 ? "0" : "") + m + ":" + (s < 10 ? "0" : "") + s;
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
        jobPollingFast = true;
      } else {
        jobPollingFast = false;
        if (st.jobId > 0) {
          if (st.stoppedByUser) {
            $("jobStateBadge").textContent = "INTERROMPIDO";
            $("jobStateBadge").className = "hud-chip mono warn";
          } else if (st.exitCode === 0) {
            $("jobStateBadge").textContent = "CONCLUIDO";
            $("jobStateBadge").className = "hud-chip mono ok";
          } else {
            $("jobStateBadge").textContent = "FALHA (" + st.exitCode + ")";
            $("jobStateBadge").className = "hud-chip mono err";
          }
          if (lastJobRunning && !running) onJobCompleted(st);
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
      $("doneBannerTitle").textContent = "Laudo Tecnico Gerado: " + st.reportFile;
    } else {
      $("btnOpenGeneratedReport").classList.add("hidden");
      $("doneBannerTitle").textContent = st.exitCode === 0 ? "Operacao concluida" : ("Encerrado (" + st.exitCode + ")");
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
    for (var i = 0; i < allLogs.length; i++) appendLogElement(allLogs[i]);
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
      patrimonio: "",
      setor: "",
      tecnico: "",
      pastaCentral: "",
      webhookUrl: "",
      urlPesados: "",
      alertarSempre: false
    };

    apiPost("/api/job/start", payload).then(function (res) {
      if (!res.ok) { alert(res.error || "Nao foi possivel iniciar o ensaio."); return; }
      allLogs = [];
      lastLogId = 0;
      lastSeenJobId = res.jobId || 0;
      lastJobRunning = true;
      $("consoleOutput").innerHTML = "";
      $("jobDoneBanner").classList.add("hidden");
      showSlide(4);
      pollJobStatus();
    });
  }

  function startPrep(acao) {
    apiPost("/api/job/start", {
      jobType: "prep",
      acao: acao,
      pastaCentral: "",
      urlPesados: ""
    }).then(function (res) {
      if (!res.ok) { alert(res.error || "Nao foi possivel iniciar o provisionamento."); return; }
      allLogs = [];
      lastLogId = 0;
      lastSeenJobId = res.jobId || 0;
      lastJobRunning = true;
      $("consoleOutput").innerHTML = "";
      $("jobDoneBanner").classList.add("hidden");
      showSlide(4);
      pollJobStatus();
    });
  }

  function loadReports() {
    apiGet("/api/reports").then(function (r) {
      reportsState = r;
      $("btnSelectDashboard").disabled = !r.hasDashboard;
      $("dashStatusTag").textContent = r.hasDashboard ? "DISPONIVEL" : "AUSENTE";
      $("dashStatusTag").style.color = r.hasDashboard ? "#E8C15A" : "#89AE9A";
      renderReportsList();

      if (!activeReportFile) {
        if (r.reports && r.reports.length > 0) openReportInViewer(r.reports[0].fileName);
        else if (r.hasDashboard) openReportInViewer(r.dashboardFile);
        else showEmptyViewer();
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

      var hasScore = item.scoreGeral && item.scoreGeral !== "-" && Number(item.scoreGeral) >= 0;
      var rightTag = hasScore ? ("NOTA " + item.scoreGeral + "/100") : (item.sizeKb + " KB");

      btn.innerHTML =
        '<div class="rep-head"><span class="mono" style="color:#E8C15A;">' + escHtml((item.modo || "LAUDO").toUpperCase()) + '</span><span class="mono">' + escHtml(rightTag) + '</span></div>' +
        '<div class="sel-title" style="font-size:12.5px;">' + escHtml((item.maquina || item.fileName) + (item.patrimonio ? (" · " + item.patrimonio) : "")) + '</div>' +
        '<div class="rep-meta mono">' + escHtml((item.dataHora || item.modifiedLocal) + " · " + item.fileName) + '</div>';

      btn.addEventListener("click", function () { openReportInViewer(this.getAttribute("data-file")); });
      list.appendChild(btn);
    }

    $("btnSelectDashboard").classList.toggle("active", activeReportFile === "DASHBOARD_FURYBENCH.html");
  }

  function showEmptyViewer() {
    activeReportFile = "";
    $("viewerTitle").textContent = "Nenhum laudo selecionado";
    $("btnOpenReportExt").disabled = true;
    $("viewerEmpty").classList.remove("hidden");
    $("reportFrame").classList.add("hidden");
    $("reportFrame").removeAttribute("src");
  }

  function openReportInViewer(fileName) {
    if (!fileName) return;
    activeReportFile = fileName;
    $("viewerTitle").textContent = fileName;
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
    if (!q) { $("searchDropdown").classList.add("hidden"); return; }

    var matches = SEARCH_INDEX.filter(function (it) {
      return (it.title + " " + it.desc + " " + it.keys + " " + it.tag).toLowerCase().indexOf(q) >= 0;
    });

    var list = $("searchList");
    list.innerHTML = "";
    $("searchCount").textContent = matches.length > 0 ? (matches.length + " RESULTADO(S)") : "NENHUM MODULO ENCONTRADO";

    matches.forEach(function (item, idx) {
      var btn = document.createElement("button");
      btn.type = "button";
      btn.className = "search-item" + (idx === 0 ? " active" : "");
      btn.innerHTML =
        '<div class="search-item-head"><span class="mono" style="color:#E8C15A;">[' + escHtml(item.tag) + ']</span><span>' + escHtml(item.title) + '</span></div>' +
        '<div class="search-item-desc">' + escHtml(item.desc) + '</div>';
      btn.addEventListener("click", function () {
        $("searchDropdown").classList.add("hidden");
        showSlide(item.slide);
        var el = $(item.target);
        if (el) {
          el.classList.add("search-hit");
          try { el.scrollIntoView({ behavior: "smooth", block: "center" }); } catch (e) { }
          setTimeout(function () { el.classList.remove("search-hit"); }, 1800);
        }
      });
      list.appendChild(btn);
    });
    $("searchDropdown").classList.remove("hidden");
  }

  function escHtml(s) {
    return String(s == null ? "" : s)
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;");
  }

  function wireEvents() {
    var tabs = document.querySelectorAll(".nav-tab");
    for (var i = 0; i < tabs.length; i++) {
      tabs[i].addEventListener("click", function () { showSlide(Number(this.getAttribute("data-slide"))); });
    }
    $("btnPrevSlide").addEventListener("click", function () { showSlide(currentSlide - 1); });
    $("btnNextSlide").addEventListener("click", function () { showSlide(currentSlide + 1); });
    $("hudJobPill").addEventListener("click", function () { showSlide(4); });

    $("btnRefreshHealth").addEventListener("click", function () { loadSystemSnapshot(true); loadPhysicalSensors(); });
    $("btnRefreshPhysical").addEventListener("click", loadPhysicalSensors);
    $("btnQuickRaioX").addEventListener("click", function () { startBenchmark("Raio-X"); });
    $("btnGoEnsaio").addEventListener("click", function () { showSlide(4); });
    $("btnElevateAdmin").addEventListener("click", function () {
      apiPost("/api/action", { action: "elevate_admin" }).then(function (r) { if (!r.ok && r.error) alert(r.error); });
    });

    // Inventario & Rede
    $("btnRefreshInv").addEventListener("click", function () { loadInventory(true); });
    $("btnCopyTag").addEventListener("click", function () { copyTextFeedback($("invServiceTag").textContent, this); });
    $("btnCopyUuid").addEventListener("click", function () { copyTextFeedback($("invUuid").textContent, this); });
    $("btnRefreshNet").addEventListener("click", loadNetwork);
    $("btnCopyMac").addEventListener("click", function () { copyTextFeedback($("netMacVal").textContent, this); });
    $("btnRunNetQuality").addEventListener("click", runNetworkQualityTest);

    // Bancada Perifericos
    var chkBtns = document.querySelectorAll(".btn-check");
    for (var b = 0; b < chkBtns.length; b++) {
      chkBtns[b].addEventListener("click", function () {
        checklist[this.getAttribute("data-item")] = this.getAttribute("data-val");
        renderBenchSummary();
      });
    }
    $("btnSaveBenchCheck").addEventListener("click", saveBenchChecklist);

    var camStream = null;
    $("btnStartCam").addEventListener("click", function () {
      if (!navigator.mediaDevices || !navigator.mediaDevices.getUserMedia) {
        $("webcamMsg").textContent = "API de camera indisponivel neste navegador.";
        return;
      }
      navigator.mediaDevices.getUserMedia({ video: true }).then(function (stream) {
        camStream = stream;
        $("webcamVideo").srcObject = stream;
        $("webcamVideo").classList.remove("hidden");
        $("webcamPlaceholder").classList.add("hidden");
      }).catch(function () {
        $("webcamMsg").textContent = "Nenhuma webcam encontrada ou permissao negada no sistema.";
      });
    });
    $("btnStopCam").addEventListener("click", function () {
      if (camStream) { camStream.getTracks().forEach(function (tr) { tr.stop(); }); camStream = null; }
      $("webcamVideo").classList.add("hidden");
      $("webcamPlaceholder").classList.remove("hidden");
    });

    var micTimer = null;
    var micStream = null;
    function stopMic() {
      if (micTimer) { clearInterval(micTimer); micTimer = null; }
      if (micStream) { micStream.getTracks().forEach(function (tr) { tr.stop(); }); micStream = null; }
      $("micVuBar").style.width = "0%";
      $("micDbTxt").textContent = "Em espera";
    }
    $("btnTestMic").addEventListener("click", function () {
      stopMic();
      if (!navigator.mediaDevices || !navigator.mediaDevices.getUserMedia || !(window.AudioContext || window.webkitAudioContext)) {
        $("micHint").textContent = "Captacao de microfone indisponivel neste ambiente.";
        return;
      }
      navigator.mediaDevices.getUserMedia({ audio: true }).then(function (stream) {
        micStream = stream;
        var Ctx = window.AudioContext || window.webkitAudioContext;
        var ac = new Ctx();
        var src = ac.createMediaStreamSource(stream);
        var an = ac.createAnalyser();
        an.fftSize = 128;
        src.connect(an);
        var buf = new Uint8Array(an.frequencyBinCount);
        $("micHint").textContent = "Captacao real ativa. Fale normalmente para validar o nivel.";
        micTimer = setInterval(function () {
          an.getByteFrequencyData(buf);
          var sum = 0;
          for (var i = 0; i < buf.length; i++) sum += buf[i];
          var pct = Math.min(100, Math.round((sum / buf.length) * 1.4));
          $("micVuBar").style.width = pct + "%";
          $("micDbTxt").textContent = pct + "% sinal";
        }, 90);
      }).catch(function () {
        $("micHint").textContent = "Microfone ausente ou acesso negado pelo Windows.";
      });
    });
    $("btnStopMic").addEventListener("click", stopMic);

    var audioCtx = null;
    var toneBtns = document.querySelectorAll(".btn-tone");
    for (var tb = 0; tb < toneBtns.length; tb++) {
      toneBtns[tb].addEventListener("click", function () {
        var pan = Number(this.getAttribute("data-pan"));
        $("audioStatusTxt").textContent = pan < 0 ? "Reproduzindo Esquerdo (L)" : (pan > 0 ? "Reproduzindo Direito (R)" : "Reproduzindo Ambos os Canais");
        try {
          var Ctx = window.AudioContext || window.webkitAudioContext;
          if (!audioCtx && Ctx) audioCtx = new Ctx();
          if (audioCtx) {
            if (audioCtx.state === "suspended") audioCtx.resume();
            var osc = audioCtx.createOscillator();
            var gain = audioCtx.createGain();
            osc.type = "sine";
            osc.frequency.value = pan < 0 ? 440 : (pan > 0 ? 587.33 : 523.25);
            gain.gain.setValueAtTime(0.001, audioCtx.currentTime);
            gain.gain.exponentialRampToValueAtTime(0.12, audioCtx.currentTime + 0.05);
            gain.gain.exponentialRampToValueAtTime(0.001, audioCtx.currentTime + 0.55);
            if (audioCtx.createStereoPanner) {
              var pn = audioCtx.createStereoPanner();
              pn.pan.value = pan;
              osc.connect(gain); gain.connect(pn); pn.connect(audioCtx.destination);
            } else {
              osc.connect(gain); gain.connect(audioCtx.destination);
            }
            osc.start();
            osc.stop(audioCtx.currentTime + 0.58);
          }
        } catch (e) { }
        setTimeout(function () { $("audioStatusTxt").textContent = "Canal em repouso"; }, 650);
      });
    }

    var COLORS = ["#FFFFFF", "#000000", "#EF4444", "#22C55E", "#2563EB"];
    var cIdx = 0;
    var overlay = $("screenOverlay");
    var sws = document.querySelectorAll(".btn-swatch");
    for (var s = 0; s < sws.length; s++) {
      sws[s].addEventListener("click", function () {
        overlay.style.background = this.getAttribute("data-color");
        overlay.classList.remove("hidden");
      });
    }
    $("btnFullScreenTest").addEventListener("click", function () {
      cIdx = 0;
      overlay.style.background = COLORS[0];
      overlay.classList.remove("hidden");
    });
    overlay.addEventListener("click", function () {
      cIdx = (cIdx + 1) % COLORS.length;
      overlay.style.background = COLORS[cIdx];
    });

    // Ensaio & Execucao
    $("btnStationDesktop").addEventListener("click", function () { window.__stationManuallySet = true; selectStation("Desktop"); });
    $("btnStationNotebook").addEventListener("click", function () { window.__stationManuallySet = true; selectStation("Notebook"); });
    $("btnModeRaioX").addEventListener("click", function () { selectMode("Raio-X"); });
    $("btnModeCorp").addEventListener("click", function () { selectMode("Corporativo"); });
    $("btnModePesado").addEventListener("click", function () { selectMode("Pesado"); });
    $("chkLimpeza").addEventListener("change", function () { $("chkOutrosUsuarios").disabled = !this.checked || (selectedMode === "Raio-X"); });

    $("btnStartBenchmark").addEventListener("click", function () { startBenchmark(null); });
    $("btnStopJob").addEventListener("click", function () { apiPost("/api/job/stop", {}).then(pollJobStatus); });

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
      copyTextFeedback(txt, this);
    });

    $("btnOpenGeneratedReport").addEventListener("click", function () { showSlide(5); if (activeReportFile) openReportInViewer(activeReportFile); });
    $("btnOpenDashboardFromDone").addEventListener("click", function () { showSlide(5); openReportInViewer("DASHBOARD_FURYBENCH.html"); });

    // Kit & Laudos
    $("btnPrepararTudo").addEventListener("click", function () { startPrep("Tudo"); });
    $("btnPrepTools").addEventListener("click", function () { startPrep("Ferramentas"); });
    $("btnPrepHeavy").addEventListener("click", function () { startPrep("Pesados"); });
    $("btnCopiarLocal").addEventListener("click", function () { startPrep("CopiarLocal"); });
    $("btnInstallPawnIo").addEventListener("click", function () { startPrep("PawnIO"); });
    $("btnOpenFurMarkGui").addEventListener("click", function () { apiPost("/api/action", { action: "open_furmark" }).then(function (r) { if (!r.ok && r.error) alert(r.error); }); });
    $("btnOpenLhmGui").addEventListener("click", function () { apiPost("/api/action", { action: "open_lhm" }).then(function (r) { if (!r.ok && r.error) alert(r.error); }); });

    $("btnRefreshReports").addEventListener("click", loadReports);
    $("btnOpenResultsFolder").addEventListener("click", function () { apiPost("/api/action", { action: "open_results" }); });
    $("btnSelectDashboard").addEventListener("click", function () { openReportInViewer("DASHBOARD_FURYBENCH.html"); });
    $("reportFilterInput").addEventListener("input", renderReportsList);
    $("btnOpenReportExt").addEventListener("click", function () {
      if (activeReportFile) apiPost("/api/action", { action: "open_report_external", file: activeReportFile });
    });
    $("btnRunRaioXFromViewer").addEventListener("click", function () { startBenchmark("Raio-X"); });

    // Busca & Teclas
    $("globalSearchInput").addEventListener("input", updateSearchDropdown);
    $("btnClearSearch").addEventListener("click", function () {
      $("globalSearchInput").value = "";
      $("searchDropdown").classList.add("hidden");
      $("btnClearSearch").classList.add("hidden");
    });
    $("globalSearchInput").addEventListener("keydown", function (e) {
      if (e.key === "Escape") $("searchDropdown").classList.add("hidden");
      else if (e.key === "Enter") {
        var first = $("searchList").querySelector(".search-item");
        if (first) first.click();
      }
    });
    document.addEventListener("click", function (e) {
      if (!$("searchWrap").contains(e.target)) $("searchDropdown").classList.add("hidden");
    });

    document.addEventListener("keydown", function (e) {
      if (e.key === "Escape") overlay.classList.add("hidden");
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
      } else if (currentSlide === 3 && e.target.tagName !== "INPUT") {
        kbdKeysSeen[e.code || e.key] = true;
        var cnt = Object.keys(kbdKeysSeen).length;
        $("kbdTestReadout").textContent = "Ultima tecla: [" + e.key + "] · Teclas distintas testadas: " + cnt;
      }
    });

    window.addEventListener("resize", function () {
      if (currentSlide === 0) drawScopeCanvas($("mainScopeCanvas"), false);
      if (currentSlide === 4) drawScopeCanvas($("miniScopeCanvas"), true);
    });

    var kBtn = $("footerKineticBtn");
    if (kBtn) {
      kBtn.addEventListener("mouseenter", function () { footerPaused = true; });
      kBtn.addEventListener("mouseleave", function () { footerPaused = false; });
      kBtn.addEventListener("click", function () {
        var prevPaused = footerPaused;
        footerPaused = false;
        cycleFooterPhrase();
        footerPaused = prevPaused;
      });
    }
    var mTrack = $("footerMarqueeTrack");
    if (mTrack) {
      mTrack.addEventListener("click", function (e) {
        var btn = e.target && e.target.closest ? e.target.closest("[data-jump-slide]") : null;
        if (btn) showSlide(Number(btn.getAttribute("data-jump-slide")));
      });
    }
  }

  function initCursorGlow() {
    var glow = $("cursorGlow");
    if (!glow) return;
    if (window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches) return;
    var tx = -999, ty = -999, cx = -999, cy = -999;
    var rafId = 0, active = false;

    function tick() {
      var dx = tx - cx;
      var dy = ty - cy;
      if (Math.abs(dx) < 0.25 && Math.abs(dy) < 0.25) {
        cx = tx;
        cy = ty;
        glow.style.transform = "translate3d(" + cx.toFixed(1) + "px," + cy.toFixed(1) + "px,0)";
        rafId = 0;
        return;
      }
      cx += dx * 0.14;
      cy += dy * 0.14;
      glow.style.transform = "translate3d(" + cx.toFixed(1) + "px," + cy.toFixed(1) + "px,0)";
      rafId = window.requestAnimationFrame(tick);
    }

    document.addEventListener("pointermove", function (e) {
      tx = e.clientX;
      ty = e.clientY;
      if (!active) {
        active = true;
        cx = tx;
        cy = ty;
        glow.style.transform = "translate3d(" + cx.toFixed(1) + "px," + cy.toFixed(1) + "px,0)";
        glow.classList.add("is-active");
      }
      if (!rafId) rafId = window.requestAnimationFrame(tick);
    }, { passive: true });

    function hideGlow() {
      active = false;
      glow.classList.remove("is-active");
    }

    document.addEventListener("mouseleave", hideGlow);
    window.addEventListener("blur", hideGlow);
  }

  function init() {
    wireEvents();
    initCursorGlow();
    selectMode("Corporativo");
    loadSystemSnapshot(false);
    loadPhysicalSensors();
    loadInventory(false);
    loadNetwork();
    loadKitAndConfig();
    loadReports();
    pollTelemetry();
    pollJobStatus();
    apiPost("/api/ping", {}).catch(function () { });

    setInterval(pollTelemetry, 1000);
    setInterval(cycleFooterPhrase, 3600);
    setInterval(function () { apiPost("/api/ping", {}).catch(function () { }); }, 4000);
    setInterval(function () { if (jobPollingFast || currentSlide === 4) pollJobStatus(); }, 450);
  }

  document.addEventListener("DOMContentLoaded", init);
})();
