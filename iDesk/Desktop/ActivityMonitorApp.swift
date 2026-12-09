import UIKit

/// Built-in Activity Monitor (`idesk://monitor`): live memory, battery, thermal, storage, network, and open windows.
enum ActivityMonitorApp {
    static func state() -> [String: Any] {
        UIDevice.current.isBatteryMonitoringEnabled = true
        let usedBytes = MemoryStatus.used
        let availBytes = MemoryStatus.available
        let physicalBytes = ProcessInfo.processInfo.physicalMemory
        let memLevel: String = switch MemoryStatus.level {
        case .fine: "fine"
        case .low: "low"
        case .critical: "critical"
        }

        let batLevel = UIDevice.current.batteryLevel
        let batPct = batLevel >= 0 ? Int((batLevel * 100).rounded()) : -1
        let batState = SystemStatus.batteryStateLabel
        let thermal = SystemStatus.thermalStatus

        let home = URL(fileURLWithPath: NSHomeDirectory())
        let vals = try? home.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey])
        let diskFree = UInt64(max(0, vals?.volumeAvailableCapacityForImportantUsage ?? 0))
        let diskTotal = UInt64(max(0, vals?.volumeTotalCapacity ?? 0))

        let netLabel = NetworkStatus.shared.statusLabel

        let remote = RemoteDisplay.shared
        let model = DesktopModel.shared
        let windows = model.windows.map { w -> [String: Any] in
            let kindLabel: String = switch w.kind {
            case .browser: w.isWebApp ? String(localized: "Web App") : String(localized: "Browser")
            case .guest: String(localized: "iOS App")
            case .terminal: String(localized: "Terminal")
            case let .system(p): p.title
            }
            return [
                "id": w.id.uuidString,
                "title": w.title,
                "kind": kindLabel,
                "tabs": w.tabs.count,
                "focused": w.id == model.focusedID,
                "minimized": w.isMinimized,
                "frame": "\(Int(w.frame.width))x\(Int(w.frame.height))",
            ]
        }

        return [
            "memory": [
                "used": MemoryStatus.format(usedBytes),
                "usedMB": Int(usedBytes >> 20),
                "available": availBytes > 0 ? MemoryStatus.format(availBytes) : "--",
                "availableMB": Int(availBytes >> 20),
                "physical": MemoryStatus.format(physicalBytes),
                "level": memLevel,
            ],
            "battery": [
                "percent": batPct,
                "state": batState,
                "lowPower": ProcessInfo.processInfo.isLowPowerModeEnabled,
            ],
            "thermal": [
                "level": thermal.code,
                "label": thermal.label,
            ],
            "storage": [
                "free": ByteCountFormatter.string(fromByteCount: Int64(diskFree), countStyle: .file),
                "total": diskTotal > 0 ? ByteCountFormatter.string(fromByteCount: Int64(diskTotal), countStyle: .file) : "--",
                "freePct": diskTotal > 0 ? Int((Double(diskFree) / Double(diskTotal) * 100).rounded()) : 0,
            ],
            "network": [
                "status": netLabel,
                "remoteOn": remote.isOn,
                "remoteAddress": remote.address ?? "",
            ],
            "windows": windows,
            "strings": [
                "title": String(localized: "Activity Monitor"),
                "subtitle": String(localized: "Live system resources and open desktop windows"),
                "freeMem": String(localized: "Free Memory"),
                "refresh": String(localized: "Refresh"),
                "ramCard": String(localized: "Memory Footprint"),
                "ramSub": String(localized: "Available headroom: %@ - Device RAM: %@"),
                "memFine": String(localized: "Normal"),
                "memLow": String(localized: "Low"),
                "memCritical": String(localized: "Critical"),
                "batCard": String(localized: "Battery & Power"),
                "lowPower": String(localized: "Low Power Mode: On"),
                "thermCard": String(localized: "Thermal State"),
                "diskCard": String(localized: "Device Storage"),
                "diskSub": String(localized: "Free %@ of %@"),
                "netCard": String(localized: "Network & Laptop Mode"),
                "remoteOn": String(localized: "Stop Laptop Mode"),
                "remoteOff": String(localized: "Start Laptop Mode"),
                "winTitle": String(localized: "Open Windows (%d)"),
                "focus": String(localized: "Focus"),
                "quit": String(localized: "Quit"),
                "noWindows": String(localized: "No open windows"),
                "minimized": String(localized: "Minimized"),
                "focused": String(localized: "Active"),
                "tabs": String(localized: "%d tabs"),
            ],
        ]
    }

    static func handle(_ body: [String: Any]) {
        let action = body["action"] as? String ?? ""
        let model = DesktopModel.shared
        switch action {
        case "poll":
            DesktopPages.refresh(only: .monitor)
        case "refresh":
            DesktopPages.refresh()
        case "freeMemory":
            model.memoryIsLow()
            model.showToast(String(localized: "Cleared web caches and memory"))
            DesktopPages.refresh()
        case "toggleRemote":
            if RemoteDisplay.shared.isOn {
                RemoteDisplay.shared.stop()
            } else {
                RemoteDisplay.shared.start()
            }
            DesktopPages.refresh()
        case "focus":
            guard let idStr = body["id"] as? String,
                  let uuid = UUID(uuidString: idStr),
                  let w = model.windows.first(where: { $0.id == uuid }) else { return }
            model.focus(w)
            DesktopPages.refresh()
        case "close":
            guard let idStr = body["id"] as? String,
                  let uuid = UUID(uuidString: idStr),
                  let w = model.windows.first(where: { $0.id == uuid }) else { return }
            model.close(w)
            DesktopPages.refresh()
        default:
            break
        }
    }

    static let html = """
    <!doctype html>
    <html>
    <head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width,initial-scale=1">
    <title>Activity Monitor</title>
    <style>
      :root {
        --bg: #1e1e1e; --card: #252527; --line: rgba(255,255,255,0.10);
        --text: rgba(255,255,255,0.92); --muted: rgba(255,255,255,0.58); --accent: #0a84ff; --good: #30d158; --warn: #ff9f0a; --bad: #ff453a;
      }
      * { box-sizing: border-box; }
      html, body { margin: 0; background: var(--bg); color: var(--text);
        font: 13px/1.45 -apple-system, BlinkMacSystemFont, "SF Pro Text", sans-serif;
        user-select: none; -webkit-user-select: none; }
      .wrap { padding: 18px 20px 24px; max-width: 940px; margin: 0 auto; display: flex; flex-direction: column; gap: 16px; }
      .top { display: flex; justify-content: space-between; align-items: center; gap: 12px; flex-wrap: wrap; }
      h1 { margin: 0; font: 600 18px/1.25 inherit; }
      .sub { color: var(--muted); font-size: 12px; margin-top: 2px; }
      .btns { display: flex; gap: 8px; }
      .btn { border: 1px solid var(--line); background: rgba(255,255,255,0.07); color: var(--text);
        padding: 7px 12px; border-radius: 8px; font: 500 12.5px/1.2 inherit; cursor: pointer; }
      .btn:hover { background: rgba(255,255,255,0.13); }
      .btn.primary { background: var(--accent); border-color: transparent; color: #fff; }
      .btn.primary:hover { background: #0071e3; }
      .btn.danger:hover { background: rgba(255,69,58,0.22); border-color: rgba(255,69,58,0.45); color: #ffd4d1; }
      .cards { display: grid; grid-template-columns: repeat(auto-fit, minmax(220px, 1fr)); gap: 12px; }
      .card { background: var(--card); border: 1px solid var(--line); border-radius: 12px; padding: 14px; display: flex; flex-direction: column; gap: 8px; }
      .cLabel { font-size: 11.5px; color: var(--muted); font-weight: 500; text-transform: uppercase; letter-spacing: 0.04em; }
      .cVal { font: 600 22px/1.15 ui-monospace, SFMono-Regular, Menlo, monospace; display: flex; align-items: center; gap: 8px; }
      .cSub { font-size: 12px; color: var(--muted); }
      .pill { display: inline-block; font: 600 11px/1 inherit; padding: 4px 8px; border-radius: 999px; }
      .pill.fine { background: rgba(48,209,88,0.18); color: #6ee79a; }
      .pill.low { background: rgba(255,159,10,0.18); color: #ffd06b; }
      .pill.critical { background: rgba(255,69,58,0.20); color: #ffa49d; }
      .spark { width: 100%; height: 34px; display: block; }
      .barTrack { height: 7px; border-radius: 999px; background: rgba(255,255,255,0.08); overflow: hidden; }
      .barFill { height: 100%; background: var(--accent); border-radius: 999px; transition: width 0.25s; }
      .tableCard { background: var(--card); border: 1px solid var(--line); border-radius: 12px; overflow: hidden; }
      .tHead { padding: 12px 14px; border-bottom: 1px solid var(--line); font: 600 13.5px/1.2 inherit; }
      .rows { display: flex; flex-direction: column; }
      .wRow { padding: 10px 14px; border-bottom: 1px solid var(--line); display: flex; align-items: center; justify-content: space-between; gap: 10px; }
      .wRow:last-child { border-bottom: 0; }
      .wMain { min-width: 0; flex: 1; }
      .wTitle { font-weight: 500; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
      .wMeta { font-size: 11.5px; color: var(--muted); }
      .wAct { display: flex; gap: 6px; align-items: center; }
    </style>
    </head>
    <body>
    <div class="wrap">
      <div class="top">
        <div>
          <h1 id="title"></h1>
          <div class="sub" id="subtitle"></div>
        </div>
        <div class="btns">
          <button class="btn primary" id="btnFree"></button>
          <button class="btn" id="btnRefresh"></button>
        </div>
      </div>
      <div class="cards">
        <div class="card">
          <div class="cLabel" id="ramCard"></div>
          <div class="cVal"><span id="ramVal">0 MB</span><span class="pill fine" id="ramPill">OK</span></div>
          <svg class="spark" id="spark" viewBox="0 0 200 34" preserveAspectRatio="none"></svg>
          <div class="cSub" id="ramSub"></div>
        </div>
        <div class="card">
          <div class="cLabel" id="batCard"></div>
          <div class="cVal" id="batVal">--</div>
          <div class="barTrack"><div class="barFill" id="batBar" style="width:0%"></div></div>
          <div class="cSub" id="batSub"></div>
        </div>
        <div class="card">
          <div class="cLabel" id="thermCard"></div>
          <div class="cVal"><span id="thermVal">Normal</span><span class="pill fine" id="thermPill"></span></div>
          <div class="cLabel" id="diskCard" style="margin-top:6px"></div>
          <div class="cSub" id="diskSub"></div>
        </div>
        <div class="card">
          <div class="cLabel" id="netCard"></div>
          <div class="cVal" style="font-size:15px" id="netStatus"></div>
          <div class="cSub" id="remoteAddr"></div>
          <div><button class="btn" id="btnRemote" style="margin-top:4px"></button></div>
        </div>
      </div>
      <div class="tableCard">
        <div class="tHead" id="winHead"></div>
        <div class="rows" id="winRows"></div>
      </div>
    </div>
    <script>
      const send = (payload) => window.webkit?.messageHandlers?.ideskPage?.postMessage({ page: 'monitor', ...payload });
      let historyMB = [];

      function renderSpark() {
        const svg = document.getElementById('spark');
        if (historyMB.length < 2) { svg.innerHTML = ''; return; }
        const max = Math.max(...historyMB, 64);
        const min = Math.min(...historyMB, 0);
        const span = Math.max(16, max - min);
        const pts = historyMB.map((v, i) => {
          const x = (i / Math.max(1, historyMB.length - 1)) * 200;
          const y = 30 - ((v - min) / span) * 26;
          return `${x.toFixed(1)},${y.toFixed(1)}`;
        }).join(' ');
        svg.innerHTML = `<polyline fill="none" stroke="#0a84ff" stroke-width="2" points="${pts}" />`;
      }

      window.__ideskState = (S) => {
        if (!S || !S.memory) return;
        const st = S.strings || {};
        document.title = st.title || 'Activity Monitor';
        document.getElementById('title').textContent = st.title || 'Activity Monitor';
        document.getElementById('subtitle').textContent = st.subtitle || '';
        document.getElementById('btnFree').textContent = st.freeMem || 'Free Memory';
        document.getElementById('btnRefresh').textContent = st.refresh || 'Refresh';
        document.getElementById('ramCard').textContent = st.ramCard || 'Memory Footprint';
        document.getElementById('batCard').textContent = st.batCard || 'Battery & Power';
        document.getElementById('thermCard').textContent = st.thermCard || 'Thermal State';
        document.getElementById('diskCard').textContent = st.diskCard || 'Device Storage';
        document.getElementById('netCard').textContent = st.netCard || 'Network & Laptop Mode';

        const mem = S.memory;
        document.getElementById('ramVal').textContent = mem.used;
        const ramPill = document.getElementById('ramPill');
        ramPill.className = 'pill ' + mem.level;
        ramPill.textContent = mem.level === 'critical' ? (st.memCritical || 'Critical')
          : mem.level === 'low' ? (st.memLow || 'Low')
          : (st.memFine || 'Normal');
        document.getElementById('ramSub').textContent = (st.ramSub || '%@ / %@').replace('%@', mem.available).replace('%@', mem.physical);
        historyMB.push(mem.usedMB || 0);
        if (historyMB.length > 28) historyMB.shift();
        renderSpark();

        const bat = S.battery;
        document.getElementById('batVal').textContent = bat.percent >= 0 ? `${bat.percent}%` : '--';
        document.getElementById('batBar').style.width = `${Math.max(0, Math.min(100, bat.percent >= 0 ? bat.percent : 0))}%`;
        document.getElementById('batSub').textContent = bat.state + (bat.lowPower ? ' - ' + (st.lowPower || '') : '');

        document.getElementById('thermVal').textContent = S.thermal.label;
        const tPill = document.getElementById('thermPill');
        tPill.className = 'pill ' + S.thermal.level;
        tPill.textContent = S.thermal.label;
        document.getElementById('diskSub').textContent = (st.diskSub || '%@ / %@').replace('%@', S.storage.free).replace('%@', S.storage.total);

        document.getElementById('netStatus').textContent = S.network.status;
        document.getElementById('remoteAddr').textContent = S.network.remoteOn ? S.network.remoteAddress : '';
        document.getElementById('btnRemote').textContent = S.network.remoteOn ? (st.remoteOn || 'Stop Laptop Mode') : (st.remoteOff || 'Start Laptop Mode');

        const wins = S.windows || [];
        document.getElementById('winHead').textContent = (st.winTitle || 'Open Windows (%d)').replace('%d', String(wins.length));
        const rows = document.getElementById('winRows');
        rows.innerHTML = '';
        if (!wins.length) {
          const d = document.createElement('div');
          d.className = 'wRow';
          d.style.color = 'var(--muted)';
          d.textContent = st.noWindows || 'No open windows';
          rows.appendChild(d);
          return;
        }
        wins.forEach(w => {
          const row = document.createElement('div');
          row.className = 'wRow';
          const main = document.createElement('div');
          main.className = 'wMain';
          const wt = document.createElement('div');
          wt.className = 'wTitle';
          wt.textContent = w.title;
          const wm = document.createElement('div');
          wm.className = 'wMeta';
          const bits = [w.kind, w.frame];
          if (w.tabs > 1) bits.push((st.tabs || '%d tabs').replace('%d', String(w.tabs)));
          if (w.focused) bits.push(st.focused || 'Active');
          if (w.minimized) bits.push(st.minimized || 'Minimized');
          wm.textContent = bits.join(' - ');
          main.appendChild(wt);
          main.appendChild(wm);

          const act = document.createElement('div');
          act.className = 'wAct';
          const fBtn = document.createElement('button');
          fBtn.className = 'btn';
          fBtn.textContent = st.focus || 'Focus';
          fBtn.onclick = () => send({ action: 'focus', id: w.id });
          const qBtn = document.createElement('button');
          qBtn.className = 'btn danger';
          qBtn.textContent = st.quit || 'Quit';
          qBtn.onclick = () => send({ action: 'close', id: w.id });
          act.appendChild(fBtn);
          act.appendChild(qBtn);

          row.appendChild(main);
          row.appendChild(act);
          rows.appendChild(row);
        });
      };

      document.getElementById('btnFree').onclick = () => send({ action: 'freeMemory' });
      document.getElementById('btnRefresh').onclick = () => send({ action: 'refresh' });
      document.getElementById('btnRemote').onclick = () => send({ action: 'toggleRemote' });
      setInterval(() => { if (!document.hidden) send({ action: 'poll' }); }, 2000);
    </script>
    </body>
    </html>
    """
}
