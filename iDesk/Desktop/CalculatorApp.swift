import Foundation

/// Built-in macOS 15-style Calculator (`idesk://calculator`): Basic, Scientific, and Unit Converter.
enum CalculatorApp {
    static func handle(action: String, value: String) {
        if action == "copy", !value.isEmpty {
            ClipboardHistory.shared.copy(value)
            DesktopModel.shared.showToast(String(localized: "Copied \(value)"))
        }
    }

    static func html() -> String {
        let strings: [String: String] = [
            "title": String(localized: "Calculator"),
            "basic": String(localized: "Basic"),
            "scientific": String(localized: "Scientific"),
            "convert": String(localized: "Convert"),
            "length": String(localized: "Length"),
            "weight": String(localized: "Weight"),
            "temp": String(localized: "Temperature"),
            "data": String(localized: "Data"),
            "speed": String(localized: "Speed"),
            "copyHint": String(localized: "Click result to copy"),
        ]
        let tData = (try? JSONSerialization.data(withJSONObject: strings)) ?? Data("{}".utf8)
        let t = String(decoding: tData, as: UTF8.self)
        return """
        <!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1">
        <title>\(strings["title"] ?? "Calculator")</title>
        <style>
        :root { color-scheme: dark; }
        * { box-sizing: border-box; user-select: none; -webkit-user-select: none; }
        html, body { margin: 0; height: 100%; background: #1c1c1e; color: #f5f5f7; font: 13px -apple-system, BlinkMacSystemFont, sans-serif; }
        .wrap { display: flex; flex-direction: column; height: 100vh; padding: 10px 12px 12px; gap: 8px; }
        .modes { display: flex; background: rgba(255,255,255,.07); border-radius: 8px; padding: 2px; gap: 2px; }
        .modes button { flex: 1; height: 24px; border: 0; border-radius: 6px; background: transparent; color: rgba(255,255,255,.72);
                        font: inherit; font-size: 12px; font-weight: 500; cursor: pointer; }
        .modes button.on { background: #55555a; color: #fff; }
        .disp { padding: 8px 6px 4px; text-align: right; cursor: pointer; border-radius: 8px; }
        .disp:hover { background: rgba(255,255,255,.04); }
        .expr { min-height: 18px; font-size: 13px; color: rgba(255,255,255,.5); overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
        .val { font-size: 38px; font-weight: 300; font-variant-numeric: tabular-nums; line-height: 1.15; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
        .body { flex: 1; display: flex; gap: 8px; min-height: 0; }
        .sci { display: none; grid-template-columns: repeat(3, 1fr); gap: 6px; width: 42%; }
        .sci.on { display: grid; }
        .pad { flex: 1; display: grid; grid-template-columns: repeat(4, 1fr); gap: 6px; }
        button.k { border: 0; border-radius: 10px; font: inherit; font-size: 17px; font-weight: 450; color: #fff; background: #36363a;
                   cursor: pointer; display: flex; align-items: center; justify-content: center; }
        button.k:hover { filter: brightness(1.15); }
        button.k:active { filter: brightness(0.92); }
        button.k.fn { background: #4c4c52; font-size: 15px; }
        button.k.op { background: #ff9f0a; color: #fff; font-size: 20px; font-weight: 500; }
        button.k.sci-k { background: #2c2c30; font-size: 13.5px; }
        button.k.zero { grid-column: span 2; justify-content: flex-start; padding-left: 22px; }
        .conv { flex: 1; display: none; flex-direction: column; gap: 10px; padding-top: 4px; }
        .conv.on { display: flex; }
        .crow { background: #28282b; border: 0.5px solid rgba(255,255,255,.08); border-radius: 10px; padding: 10px 12px; display: flex; align-items: center; gap: 10px; position: relative; }
        .crow input { background: #35353a; color: #f5f5f7; border: 0; border-radius: 6px; padding: 6px 8px; font: inherit; outline: none; flex: 1; text-align: right; font-size: 18px; font-variant-numeric: tabular-nums; min-width: 0; }
        .ccats { display: flex; flex-wrap: wrap; gap: 4px; width: 100%; }
        .ccats button { flex: 1 1 auto; height: 24px; border: 0; border-radius: 6px; background: #35353a; color: rgba(255,255,255,.78); font: inherit; font-size: 11.5px; cursor: pointer; padding: 0 8px; }
        .ccats button.on { background: #ff9f0a; color: #fff; font-weight: 600; }
        .upick { position: relative; flex: none; }
        .upick-btn { height: 30px; min-width: 72px; padding: 0 10px; border-radius: 7px; border: 0; background: #3a3a40; color: #fff; font: inherit; font-size: 13px; font-weight: 500; cursor: pointer; display: inline-flex; align-items: center; justify-content: space-between; gap: 6px; }
        .upick-menu { position: absolute; left: 0; top: calc(100% + 4px); min-width: 96px; background: #2d2d32; border: 0.5px solid rgba(255,255,255,.18); border-radius: 8px; padding: 4px; box-shadow: 0 8px 20px rgba(0,0,0,.55); z-index: 99; display: none; }
        .upick.open .upick-menu { display: block; }
        .upick-menu button { display: block; width: 100%; text-align: left; border: 0; background: transparent; color: #f5f5f7; padding: 5px 8px; border-radius: 5px; font: inherit; font-size: 12.5px; cursor: pointer; }
        .upick-menu button:hover { background: #ff9f0a; color: #fff; }
        .hint { font-size: 10.5px; color: rgba(255,255,255,.35); text-align: center; }
        </style></head><body>
        <div class="wrap">
          <div class="modes">
            <button id="mBasic" class="on" onclick="setMode('basic')"></button>
            <button id="mSci" onclick="setMode('sci')"></button>
            <button id="mConv" onclick="setMode('conv')"></button>
          </div>
          <div id="calcBox" style="flex:1;display:flex;flex-direction:column;gap:8px;min-height:0">
            <div class="disp" id="disp" onclick="copyOut()">
              <div class="expr" id="expr"></div>
              <div class="val" id="val">0</div>
            </div>
            <div class="body">
              <div class="sci" id="sciGrid"></div>
              <div class="pad" id="pad"></div>
            </div>
            <div class="hint" id="hint"></div>
          </div>
          <div class="conv" id="convBox">
            <div class="crow"><div class="ccats" id="cCats"></div></div>
            <div class="crow"><div class="upick" id="pFrom"></div><input id="cIn" type="number" value="1" oninput="calcConv()"></div>
            <div class="crow"><div class="upick" id="pTo"></div><input id="cOut" readonly></div>
          </div>
        </div>
        <script>
        const T = \(t);
        const BRIDGE = '\(DesktopPages.messageName)';
        const $ = id => document.getElementById(id);
        $('mBasic').textContent = T.basic; $('mSci').textContent = T.scientific; $('mConv').textContent = T.convert;
        $('hint').textContent = T.copyHint;
        let cur = '0', prev = null, op = null, fresh = true, exprText = '', isDeg = true, mode = 'basic';
        const basicKeys = [
          ['AC','fn'], ['±','fn'], ['%','fn'], ['÷','op'],
          ['7','n'], ['8','n'], ['9','n'], ['×','op'],
          ['4','n'], ['5','n'], ['6','n'], ['−','op'],
          ['1','n'], ['2','n'], ['3','n'], ['+','op'],
          ['0','n zero'], ['.','n'], ['=','op']
        ];
        const sciKeys = [
          ['eˣ','exp'], ['10ˣ','pow10'], ['Deg','deg'],
          ['sin','sin'], ['cos','cos'], ['tan','tan'],
          ['x²','sq'], ['√x','sqrt'], ['xʸ','pow'],
          ['ln','ln'], ['log','log'], ['1/x','inv'],
          ['π','pi'], ['e','e'], ['n!','fact']
        ];
        $('pad').innerHTML = basicKeys.map(([lbl, cls]) => `<button class="k ${cls}" onclick="press('${lbl}')">${lbl}</button>`).join('');
        $('sciGrid').innerHTML = sciKeys.map(([lbl, act]) => `<button class="k sci-k" id="sk-${act}" onclick="pressSci('${act}')">${lbl}</button>`).join('');
        function setMode(m) {
          mode = m;
          ['mBasic','mSci','mConv'].forEach((id, i) => $(id).classList.toggle('on', ['basic','sci','conv'][i] === m));
          $('calcBox').style.display = m === 'conv' ? 'none' : 'flex';
          $('convBox').classList.toggle('on', m === 'conv');
          $('sciGrid').classList.toggle('on', m === 'sci');
        }
        function fmtNum(n) {
          if (!isFinite(n)) return 'Error';
          const s = Number(n.toPrecision(12));
          return String(s);
        }
        function update() {
          $('val').textContent = cur;
          $('expr').textContent = exprText;
        }
        function compute(a, b, sym) {
          switch (sym) {
            case '+': return a + b;
            case '−': return a - b;
            case '×': return a * b;
            case '÷': return b === 0 ? NaN : a / b;
            case '^': return Math.pow(a, b);
            default: return b;
          }
        }
        function press(k) {
          if (k >= '0' && k <= '9') {
            if (fresh || cur === '0' || cur === 'Error') { cur = k; fresh = false; }
            else if (cur.length < 16) cur += k;
            update(); return;
          }
          if (k === '.') {
            if (fresh) { cur = '0.'; fresh = false; }
            else if (!cur.includes('.')) cur += '.';
            update(); return;
          }
          if (k === 'AC') { cur = '0'; prev = null; op = null; fresh = true; exprText = ''; update(); return; }
          if (k === '±') { if (cur !== '0' && cur !== 'Error') cur = cur.startsWith('-') ? cur.slice(1) : '-' + cur; update(); return; }
          if (k === '%') { cur = fmtNum(parseFloat(cur) / 100); update(); return; }
          if (k === '=') {
            if (op !== null && prev !== null) {
              const b = parseFloat(cur);
              exprText = `${fmtNum(prev)} ${op} ${fmtNum(b)} =`;
              cur = fmtNum(compute(prev, b, op));
              prev = null; op = null; fresh = true; update();
            }
            return;
          }
          const n = parseFloat(cur);
          if (op !== null && !fresh && prev !== null) {
            prev = compute(prev, n, op);
            cur = fmtNum(prev);
          } else { prev = n; }
          op = k; fresh = true; exprText = `${fmtNum(prev)} ${op}`;
          update();
        }
        function pressSci(act) {
          const x = parseFloat(cur), rad = isDeg ? x * Math.PI / 180 : x;
          if (act === 'deg') { isDeg = !isDeg; $('sk-deg').textContent = isDeg ? 'Deg' : 'Rad'; return; }
          if (act === 'pi') { cur = fmtNum(Math.PI); fresh = true; update(); return; }
          if (act === 'e') { cur = fmtNum(Math.E); fresh = true; update(); return; }
          if (act === 'pow') { prev = x; op = '^'; fresh = true; exprText = `${fmtNum(prev)} ^`; update(); return; }
          if (act === 'sin') cur = fmtNum(Math.sin(rad));
          else if (act === 'cos') cur = fmtNum(Math.cos(rad));
          else if (act === 'tan') cur = fmtNum(Math.tan(rad));
          else if (act === 'sq') cur = fmtNum(x * x);
          else if (act === 'sqrt') cur = fmtNum(Math.sqrt(x));
          else if (act === 'ln') cur = fmtNum(Math.log(x));
          else if (act === 'log') cur = fmtNum(Math.log10(x));
          else if (act === 'exp') cur = fmtNum(Math.exp(x));
          else if (act === 'pow10') cur = fmtNum(Math.pow(10, x));
          else if (act === 'inv') cur = fmtNum(1 / x);
          else if (act === 'fact') {
            if (x < 0 || x > 170 || !Number.isInteger(x)) cur = 'Error';
            else { let r = 1; for (let i = 2; i <= x; i++) r *= i; cur = fmtNum(r); }
          }
          fresh = true; update();
        }
        function copyOut() {
          window.webkit.messageHandlers[BRIDGE].postMessage({ action: 'copy', value: cur });
        }
        window.addEventListener('keydown', e => {
          if (mode === 'conv') return;
          if (e.key >= '0' && e.key <= '9') press(e.key);
          else if (e.key === '.') press('.');
          else if (e.key === '+') press('+');
          else if (e.key === '-') press('−');
          else if (e.key === '*') press('×');
          else if (e.key === '/') { e.preventDefault(); press('÷'); }
          else if (e.key === 'Enter' || e.key === '=') press('=');
          else if (e.key === 'Escape') press('AC');
          else if (e.key === 'Backspace' && !fresh) { cur = cur.length > 1 ? cur.slice(0, -1) : '0'; update(); }
        });
        const CATS = {
          length: { name: T.length, units: { m: 1, km: 1000, cm: 0.01, mm: 0.001, in: 0.0254, ft: 0.3048, mi: 1609.344 } },
          weight: { name: T.weight, units: { kg: 1, g: 0.001, lb: 0.45359237, oz: 0.0283495 } },
          data:   { name: T.data,   units: { MB: 1, KB: 1/1024, GB: 1024, TB: 1048576 } },
          speed:  { name: T.speed,  units: { 'km/h': 1, 'm/s': 3.6, 'mph': 1.60934 } },
          temp:   { name: T.temp,   units: { '°C': 1, '°F': 2, 'K': 3 } }
        };
        let curCat = 'length', curFrom = 'm', curTo = 'km';
        function renderConvPickers() {
          $('cCats').innerHTML = Object.entries(CATS).map(([k, v]) =>
            `<button class="${k === curCat ? 'on' : ''}" onclick="setCat('${k}')">${v.name}</button>`).join('');
          const u = Object.keys(CATS[curCat].units);
          const mk = (id, val, fn) => `<button class="upick-btn" onclick="event.stopPropagation(); toggleUnit('${id}')"><span>${val}</span><span>▾</span></button>`
            + `<div class="upick-menu">` + u.map(x => `<button onclick="event.stopPropagation(); ${fn}('${x}')">${x}</button>`).join('') + `</div>`;
          $('pFrom').innerHTML = mk('pFrom', curFrom, 'pickFrom');
          $('pTo').innerHTML = mk('pTo', curTo, 'pickTo');
        }
        function toggleUnit(id) {
          const el = $(id), was = el.classList.contains('open');
          document.querySelectorAll('.upick.open').forEach(x => x.classList.remove('open'));
          if (!was) el.classList.add('open');
        }
        function setCat(k) {
          curCat = k;
          const u = Object.keys(CATS[k].units);
          curFrom = u[0]; curTo = u[1] || u[0];
          renderConvPickers(); calcConv();
        }
        function pickFrom(x) { curFrom = x; renderConvPickers(); calcConv(); }
        function pickTo(x) { curTo = x; renderConvPickers(); calcConv(); }
        document.addEventListener('click', () => document.querySelectorAll('.upick.open').forEach(x => x.classList.remove('open')));
        function calcConv() {
          const v = parseFloat($('cIn').value || '0');
          if (!isFinite(v)) { $('cOut').value = ''; return; }
          if (curCat === 'temp') {
            let c = curFrom === '°C' ? v : curFrom === '°F' ? (v - 32) * 5 / 9 : v - 273.15;
            let res = curTo === '°C' ? c : curTo === '°F' ? c * 9 / 5 + 32 : c + 273.15;
            $('cOut').value = fmtNum(res);
          } else {
            const u = CATS[curCat].units;
            $('cOut').value = fmtNum(v * u[curFrom] / u[curTo]);
          }
        }
        setCat('length');
        </script></body></html>
        """
    }
}
