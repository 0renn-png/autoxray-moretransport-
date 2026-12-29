<!DOCTYPE html>
<html lang="ru">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width,initial-scale=1.0">
<meta name="robots" content="noindex,nofollow">
<meta name="referrer" content="no-referrer">
<title>__TITLE__</title>
<link rel="icon" type="image/svg+xml" href="data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 24 24' fill='none' stroke='%233b82f6' stroke-width='2' stroke-linecap='round' stroke-linejoin='round'%3E%3Cpath d='M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z'/%3E%3Cpath d='m9 12 2 2 4-4'/%3E%3C/svg%3E">
<style>
:root{
  --bg:#0b1120;--bg2:#111827;--card:#151f33;--card-hover:#1a2740;
  --border:#26344d;--text:#e5edf7;--muted:#93a4bd;
  --accent:#3b82f6;--accent-hover:#2563eb;--accent-soft:rgba(59,130,246,.14);
  --ok:#10b981;--ok-soft:rgba(16,185,129,.15);
  --warn:#f59e0b;--warn-soft:rgba(245,158,11,.15);
  --purple:#8b5cf6;--purple-soft:rgba(139,92,246,.16);
  --cyan:#06b6d4;--cyan-soft:rgba(6,182,212,.15);
  --danger:#ef4444;
  --code-bg:#0a101d;
  --shadow:0 12px 32px rgba(0,0,0,.35);
  --radius:14px;
}
[data-theme="light"]{
  --bg:#f3f6fb;--bg2:#e9eff8;--card:#ffffff;--card-hover:#f8fafc;
  --border:#d5dfed;--text:#0f172a;--muted:#52647f;
  --accent:#2563eb;--accent-hover:#1d4ed8;--accent-soft:rgba(37,99,235,.10);
  --ok:#059669;--ok-soft:rgba(5,150,105,.12);
  --warn:#d97706;--warn-soft:rgba(217,119,6,.12);
  --purple:#7c3aed;--purple-soft:rgba(124,58,237,.11);
  --cyan:#0891b2;--cyan-soft:rgba(8,145,178,.11);
  --code-bg:#f1f5f9;
  --shadow:0 8px 24px rgba(15,23,42,.08);
}
*{box-sizing:border-box}
html,body{margin:0;padding:0;background:var(--bg);color:var(--text);font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,Inter,"Helvetica Neue",Arial,sans-serif;line-height:1.5;-webkit-font-smoothing:antialiased}
body{min-height:100vh;background-image:radial-gradient(circle at 15% 0%,var(--accent-soft),transparent 42%),radial-gradient(circle at 85% 15%,var(--purple-soft),transparent 38%)}
.container{max-width:960px;margin:0 auto;padding:24px 16px 48px}
header{display:flex;align-items:flex-start;justify-content:space-between;gap:16px;margin-bottom:24px;flex-wrap:wrap}
.brand{display:flex;align-items:center;gap:12px}
.brand-icon{width:44px;height:44px;border-radius:12px;background:linear-gradient(135deg,var(--accent),var(--purple));display:flex;align-items:center;justify-content:center;box-shadow:var(--shadow);flex-shrink:0}
.brand-icon svg{width:24px;height:24px;color:#fff}
h1{font-size:22px;margin:0;font-weight:700;letter-spacing:-.01em}
.subtitle{font-size:13px;color:var(--muted);margin:3px 0 0;display:flex;align-items:center;gap:8px;flex-wrap:wrap}
.pill{display:inline-flex;align-items:center;gap:5px;padding:2px 9px;border-radius:999px;font-size:12px;font-weight:600;background:var(--card);border:1px solid var(--border);color:var(--text)}
.dot{width:7px;height:7px;border-radius:50%;background:var(--ok);display:inline-block}
.theme-btn{background:var(--card);border:1px solid var(--border);color:var(--text);border-radius:10px;padding:8px 12px;cursor:pointer;font-size:13px;font-weight:600;display:inline-flex;align-items:center;gap:6px;transition:all .15s}
.theme-btn:hover{border-color:var(--accent);color:var(--accent)}
.section-head{display:flex;align-items:center;justify-content:space-between;gap:12px;margin:28px 0 12px;flex-wrap:wrap}
.section-title{font-size:15px;font-weight:700;text-transform:uppercase;letter-spacing:.04em;color:var(--muted);margin:0}
.sub-grid{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:14px}
@media(max-width:720px){.sub-grid{grid-template-columns:1fr}}
.card{background:var(--card);border:1px solid var(--border);border-radius:var(--radius);padding:16px;box-shadow:var(--shadow);transition:border-color .15s}
.card:hover{border-color:rgba(59,130,246,.45)}
.card-primary{border-color:rgba(59,130,246,.55);background:linear-gradient(180deg,var(--accent-soft),transparent 58%),var(--card)}
.card-head{display:flex;align-items:center;justify-content:space-between;gap:10px;margin-bottom:6px;flex-wrap:wrap}
.card-title{font-size:16px;font-weight:700;margin:0}
.card-desc{font-size:13px;color:var(--muted);margin:0 0 12px}
.badge{display:inline-flex;align-items:center;padding:3px 9px;border-radius:999px;font-size:11px;font-weight:700;letter-spacing:.02em;white-space:nowrap}
.badge-fast{background:var(--ok-soft);color:var(--ok)}
.badge-anti16k{background:var(--warn-soft);color:var(--warn)}
.badge-udp{background:var(--cyan-soft);color:var(--cyan)}
.badge-tcp{background:var(--accent-soft);color:var(--accent)}
.badge-fragment{background:var(--purple-soft);color:var(--purple)}
.badge-bridge{background:var(--purple-soft);color:var(--purple)}
.badge-pq{background:var(--purple-soft);color:var(--purple);border:1px solid rgba(139,92,246,.35)}
.badge-reality{background:var(--cyan-soft);color:var(--cyan);border:1px solid rgba(6,182,212,.35)}
.badge-primary{background:var(--accent);color:#fff}
.badge-neutral{background:var(--bg2);color:var(--muted);border:1px solid var(--border)}
.code-row{display:flex;align-items:stretch;gap:8px;flex-wrap:wrap}
.uri-box{flex:1;min-width:180px;background:var(--code-bg);border:1px solid var(--border);border-radius:9px;padding:9px 11px;font-family:ui-monospace,SFMono-Regular,Menlo,Monaco,Consolas,monospace;font-size:12px;color:var(--text);white-space:nowrap;overflow-x:auto;scrollbar-width:thin}
.btn{border:none;border-radius:9px;padding:9px 14px;font-size:13px;font-weight:600;cursor:pointer;background:var(--accent);color:#fff;text-decoration:none;display:inline-flex;align-items:center;justify-content:center;gap:6px;transition:all .15s;white-space:nowrap}
.btn:hover{background:var(--accent-hover)}
.btn:active{transform:translateY(1px)}
.btn-sm{padding:8px 12px;font-size:12px}
.btn-outline{background:transparent;color:var(--text);border:1px solid var(--border)}
.btn-outline:hover{background:var(--card-hover);border-color:var(--accent);color:var(--accent)}
.btn-ok{background:var(--ok);color:#fff}
.btn-ok:hover{background:var(--ok)}
.import-row{display:flex;flex-wrap:wrap;gap:8px;margin-top:12px}
.import-btn{flex:1;min-width:110px;background:var(--bg2);color:var(--text);border:1px solid var(--border);border-radius:9px;padding:8px 10px;font-size:12px;font-weight:600;text-decoration:none;text-align:center;transition:all .15s}
.import-btn:hover{border-color:var(--accent);color:var(--accent);background:var(--accent-soft)}
.proto-list{display:grid;gap:12px}
.proto-card{padding:14px 16px}
.proto-head{display:flex;align-items:center;justify-content:space-between;gap:8px;flex-wrap:wrap;margin-bottom:4px}
.proto-title{font-weight:700;font-size:15px}
.proto-desc{font-size:12.5px;color:var(--muted);margin:0 0 10px}
.tabs{display:flex;gap:6px;flex-wrap:wrap;margin-bottom:12px}
.tab-btn{background:var(--card);border:1px solid var(--border);color:var(--muted);border-radius:9px;padding:7px 14px;font-size:13px;font-weight:600;cursor:pointer;transition:all .15s}
.tab-btn.active{background:var(--accent);color:#fff;border-color:var(--accent)}
.tab-panel{display:none}
.tab-panel.active{display:block}
.tab-panel ol{margin:0;padding-left:20px;font-size:13.5px;color:var(--text)}
.tab-panel li{margin-bottom:6px}
.tab-panel a{color:var(--accent);text-decoration:none;font-weight:600}
.tab-panel a:hover{text-decoration:underline}
.hint-box{margin-top:10px;padding:10px 12px;border-radius:9px;background:var(--accent-soft);border:1px solid rgba(59,130,246,.25);font-size:12.5px;color:var(--text)}
footer{margin-top:34px;padding-top:16px;border-top:1px solid var(--border);display:flex;justify-content:space-between;align-items:center;gap:10px;flex-wrap:wrap;font-size:12px;color:var(--muted)}
footer a{color:var(--muted);text-decoration:none}
footer a:hover{color:var(--accent)}
.toast{position:fixed;left:50%;bottom:24px;transform:translateX(-50%) translateY(16px);background:var(--text);color:var(--bg);padding:10px 18px;border-radius:999px;font-size:13px;font-weight:600;box-shadow:var(--shadow);opacity:0;pointer-events:none;transition:all .2s ease;z-index:1100}
.toast.show{opacity:1;transform:translateX(-50%) translateY(0)}
.modal-overlay{display:none;position:fixed;inset:0;background:rgba(2,6,23,.78);backdrop-filter:blur(4px);z-index:1000;align-items:center;justify-content:center;padding:16px}
.modal-overlay.open{display:flex}
.modal{background:var(--card);border:1px solid var(--border);border-radius:16px;padding:20px;max-width:400px;width:100%;text-align:center;box-shadow:var(--shadow)}
.modal-title{font-size:15px;font-weight:700;margin:0 0 6px;word-break:break-word}
.modal-hint{font-size:12px;color:var(--muted);margin:0 0 12px;line-height:1.4}
.qr-wrap{background:#fff;border-radius:12px;padding:12px;display:inline-flex;align-items:center;justify-content:center;min-width:260px;min-height:260px;margin-bottom:10px}
.qr-wrap canvas{display:block;image-rendering:pixelated;max-width:100%;height:auto}
.qr-preview{background:var(--code-bg);border:1px solid var(--border);border-radius:8px;padding:7px 10px;font-family:ui-monospace,SFMono-Regular,Menlo,Monaco,Consolas,monospace;font-size:11px;color:var(--muted);word-break:break-all;max-height:54px;overflow:hidden;margin:0 0 12px;text-align:left}
.qr-err{color:#b91c1c;font-size:13px;font-weight:600;padding:12px;line-height:1.45}
.modal-actions{display:flex;gap:8px;justify-content:center}
@media(max-width:520px){
  .code-row .uri-box{min-width:100%;order:3}
  .code-row .btn{flex:1;order:2}
}
</style>
</head>
<body>
<div class="container">
  <header>
    <div class="brand">
      <div class="brand-icon" aria-hidden="true">
        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z"/><path d="m9 12 2 2 4-4"/></svg>
      </div>
      <div>
        <h1>__TITLE__</h1>
        <div class="subtitle">
          <span class="pill"><span class="dot"></span>__DOMAIN__</span>
          <span class="pill">Профиль: __USER_NAME__</span>
        </div>
      </div>
    </div>
    <button type="button" class="theme-btn" id="themeToggle" aria-label="Переключить тему">🌓 Тема</button>
  </header>

  <div class="section-head">
    <h2 class="section-title">Ссылки на подписку</h2>
  </div>

  <div class="sub-grid">
    <div class="card card-primary" data-title="Base64 URI-подписка (.txt)">
      <div class="card-head">
        <h3 class="card-title">Base64 URI-подписка</h3>
        <span class="badge badge-primary">Основная</span>
      </div>
      <p class="card-desc">Универсальный формат для большинства клиентов: v2RayTun, v2rayNG, Hiddify, Throne, v2rayN.</p>
      <div class="code-row">
        <code class="uri-box" id="subTxtUrl">__SUB_TXT_URL__</code>
        <button type="button" class="btn btn-sm" data-action="copy">Копировать</button>
        <button type="button" class="btn btn-sm btn-outline" data-action="qr">QR</button>
      </div>
      <div class="import-row">
        <a class="import-btn" id="impV2RayTun" href="#">v2RayTun</a>
        <a class="import-btn" id="impV2rayNG" href="#">v2rayNG</a>
        <a class="import-btn" id="impHiddify" href="#">Hiddify</a>
      </div>
    </div>

    <div class="card" data-title="JSON-подписка (.json)">
      <div class="card-head">
        <h3 class="card-title">JSON-подписка (с роутингом)</h3>
        <span class="badge badge-tcp">Happ / Xray</span>
      </div>
      <p class="card-desc">Готовые профили Xray с встроенной маршрутизацией, DoH и заголовками для Happ (включая Fragment).</p>
      <div class="code-row">
        <code class="uri-box" id="subJsonUrl">__SUB_JSON_URL__</code>
        <button type="button" class="btn btn-sm" data-action="copy">Копировать</button>
        <button type="button" class="btn btn-sm btn-outline" data-action="qr">QR</button>
      </div>
      <div class="import-row">
        <a class="import-btn" id="impHapp" href="#">⚡ Добавить в Happ</a>
      </div>
    </div>
  </div>

  <div class="section-head">
    <h2 class="section-title">Отдельные конфигурации</h2>
    <button type="button" class="btn btn-sm btn-outline" id="copyAllBtn">Копировать все</button>
  </div>

  <div class="proto-list" id="protoList">
__PROTOCOL_CARDS__
  </div>

  <div class="section-head">
    <h2 class="section-title">Инструкция по подключению</h2>
  </div>

  <div class="card">
    <div class="tabs" role="tablist">
      <button type="button" class="tab-btn active" data-tab="ios">iOS</button>
      <button type="button" class="tab-btn" data-tab="android">Android</button>
      <button type="button" class="tab-btn" data-tab="windows">Windows</button>
      <button type="button" class="tab-btn" data-tab="linux">Linux</button>
    </div>
    <div class="tab-panel active" id="tab-ios">
      <ol>
        <li>Установите <a href="https://apps.apple.com/app/happ-proxy-utility/id6504287215" target="_blank" rel="noopener noreferrer">Happ</a> или <strong>v2RayTun</strong> из App Store.</li>
        <li>Для <strong>Happ</strong> нажмите «Добавить в Happ» (JSON-подписка). Встроенный роутинг уже настроен.</li>
        <li>Для <strong>v2RayTun</strong> используйте «Base64 URI-подписка» или кнопку <strong>v2RayTun</strong> выше.</li>
      </ol>
      <div class="hint-box">Если в РФ пропадает загрузка страниц или YouTube — переключитесь на профиль <strong>XHTTP TLS (packet-up)</strong>.</div>
    </div>
    <div class="tab-panel" id="tab-android">
      <ol>
        <li>Установите <a href="https://www.happ.su/main/ru" target="_blank" rel="noopener noreferrer">Happ</a>, <strong>v2rayNG</strong> или <strong>Hiddify</strong>.</li>
        <li>Скопируйте ссылку на <strong>Base64 URI-подписку</strong> (для v2rayNG / Hiddify) либо <strong>JSON-подписку</strong> (для Happ).</li>
        <li>Вставьте ссылку в раздел подписок клиента и обновите список серверов.</li>
      </ol>
      <div class="hint-box">Локальные порты в JSON-конфиге: SOCKS5 <code>10808</code>, Mixed <code>2080</code>, HTTP <code>10809</code>.</div>
    </div>
    <div class="tab-panel" id="tab-windows">
      <ol>
        <li>Установите <a href="https://www.happ.su/main/ru" target="_blank" rel="noopener noreferrer">Happ</a>, <strong>v2rayN</strong> или <strong>Throne</strong>.</li>
        <li>Для Happ импортируйте JSON-подписку (собственную маршрутизацию в приложении оставьте выключенной).</li>
        <li>Для v2rayN / Throne импортируйте Base64 URI-подписку и включите системный прокси или TUN.</li>
      </ol>
      <div class="hint-box">Для максимальной скорости на домашнем ШПД попробуйте <strong>VLESS RAW TLS VISION</strong> или <strong>Hysteria2 (UDP/BBR)</strong>.</div>
    </div>
    <div class="tab-panel" id="tab-linux">
      <ol>
        <li>Установите <strong>Hiddify</strong>, <strong>Throne</strong> или нативный <strong>Xray-core</strong>.</li>
        <li>Импортируйте Base64 URI-подписку в GUI-клиент или сохраните JSON-подписку для Xray CLI.</li>
        <li>Настройте системный прокси на <code>127.0.0.1:10808</code> (SOCKS5) или <code>127.0.0.1:10809</code> (HTTP).</li>
      </ol>
      <div class="hint-box">Все скрипты генерации и QR-коды работают полностью локально, без внешних CDN.</div>
    </div>
  </div>

  <footer>
    <span>Обновлено: __UPDATED_AT__</span>
    <a href="https://github.com/xVRVx/autoXRAY" target="_blank" rel="noopener noreferrer">AutoXray v2</a>
  </footer>
</div>

<div class="modal-overlay" id="qrModal" role="dialog" aria-modal="true" aria-labelledby="qrTitle">
  <div class="modal">
    <h3 class="modal-title" id="qrTitle">QR-код</h3>
    <p class="modal-hint" id="qrHint"></p>
    <div class="qr-wrap" id="qrWrap"></div>
    <div class="qr-preview" id="qrPreview"></div>
    <div class="modal-actions">
      <button type="button" class="btn btn-sm btn-outline" id="qrCopyBtn">Копировать</button>
      <button type="button" class="btn btn-sm" id="qrCloseBtn">Закрыть</button>
    </div>
  </div>
</div>

<div class="toast" id="toast" role="status" aria-live="polite"></div>

<script type="application/json" id="all-links-data">__ALL_LINKS_JSON__</script>

<script>
(function(){
  "use strict";

  /* === Minimal Pure-JS QR Code Encoder (ISO/IEC 18004, Byte mode, ECC L, V1..V40) === */
  var QR=(function(){
    var EXP=new Array(512),LOG=new Array(256);
    var x=1;
    for(var i=0;i<255;i++){EXP[i]=x;EXP[i+255]=x;LOG[x]=i;x<<=1;if(x&256)x^=0x11d;}
    function gfMul(a,b){return (a&&b)?EXP[LOG[a]+LOG[b]]:0;}
    function rsGenPoly(deg){
      var p=[1];
      for(var i=0;i<deg;i++){
        var np=new Array(p.length+1).fill(0);
        for(var j=0;j<p.length;j++){np[j]^=p[j];np[j+1]^=gfMul(p[j],EXP[i]);}
        p=np;
      }
      return p;
    }
    function rsEncode(data,ecLen){
      var gen=rsGenPoly(ecLen);
      var msg=data.slice();
      for(var i=0;i<ecLen;i++)msg.push(0);
      for(var i=0;i<data.length;i++){
        var coef=msg[i];
        if(coef!==0){for(var j=1;j<gen.length;j++)msg[i+j]^=gfMul(gen[j],coef);}
      }
      return msg.slice(data.length);
    }
    function bchDigit(n){var d=0;while(n!==0){d++;n>>>=1;}return d;}
    function formatBits(mask){
      var data=(1<<3)|mask; /* ECC L = 01 */
      var d=data<<10,g=0x537;
      while(bchDigit(d)-bchDigit(g)>=0)d^=(g<<(bchDigit(d)-bchDigit(g)));
      return ((data<<10)|d)^0x5412;
    }
    function versionBits(v){
      var d=v<<12,g=0x1f25;
      while(bchDigit(d)-bchDigit(g)>=0)d^=(g<<(bchDigit(d)-bchDigit(g)));
      return (v<<12)|d;
    }
    /* [ecPerBlock, g1Blocks, g1Data, g2Blocks, g2Data] for V1..V40 Level L */
    var RS_L=[null,
      [7,1,19,0,0],[10,1,34,0,0],[15,1,55,0,0],[20,1,80,0,0],[26,1,108,0,0],
      [18,2,68,0,0],[20,2,78,0,0],[24,2,97,0,0],[30,2,116,0,0],[18,2,68,2,69],
      [20,4,81,0,0],[24,2,92,2,93],[26,4,107,0,0],[30,3,115,1,116],[22,5,87,1,88],
      [24,5,98,1,99],[28,1,107,5,108],[30,5,120,1,121],[28,3,113,4,114],[28,3,107,5,108],
      [28,4,116,4,117],[28,2,111,7,112],[30,4,121,5,122],[30,6,117,4,118],[26,8,106,4,107],
      [28,10,114,2,115],[30,8,122,4,123],[30,3,117,10,118],[30,7,116,7,117],[30,5,115,10,116],
      [30,13,115,3,116],[30,17,115,0,0],[30,17,115,1,116],[30,13,115,6,116],[30,12,121,7,122],
      [30,6,121,14,122],[30,17,122,4,123],[30,4,122,18,123],[30,20,117,4,118],[30,19,118,6,119]
    ];
    var ALIGN=[null,
      [],[6,18],[6,22],[6,26],[6,30],[6,34],
      [6,22,38],[6,24,42],[6,26,46],[6,28,50],[6,30,54],[6,32,58],[6,34,62],
      [6,26,46,66],[6,26,48,70],[6,26,50,74],[6,30,54,78],[6,30,56,82],[6,30,58,86],[6,34,62,90],
      [6,28,50,72,94],[6,26,50,74,98],[6,30,54,78,102],[6,28,54,80,106],[6,32,58,84,110],
      [6,30,58,86,114],[6,34,62,90,118],[6,26,50,74,98,122],[6,30,54,78,102,126],[6,26,52,78,104,130],
      [6,30,56,82,108,134],[6,34,60,86,112,138],[6,30,58,86,114,142],[6,34,62,90,118,146],[6,30,54,78,102,126,150],
      [6,24,50,76,102,128,154],[6,28,54,80,106,132,158],[6,32,58,84,110,136,162],[6,26,54,82,110,138,166],[6,30,58,86,114,142,170]
    ];
    function utf8Bytes(str){
      if(typeof TextEncoder!=="undefined")return Array.from(new TextEncoder().encode(str));
      var out=[];
      for(var i=0;i<str.length;i++){
        var c=str.charCodeAt(i);
        if(c<0x80)out.push(c);
        else if(c<0x800){out.push(0xc0|(c>>6),0x80|(c&0x3f));}
        else if(c>=0xd800&&c<=0xdbff&&i+1<str.length){
          var c2=str.charCodeAt(++i);
          var cp=0x10000+(((c&0x3ff)<<10)|(c2&0x3ff));
          out.push(0xf0|(cp>>18),0x80|((cp>>12)&0x3f),0x80|((cp>>6)&0x3f),0x80|(cp&0x3f));
        }else{
          out.push(0xe0|(c>>12),0x80|((c>>6)&0x3f),0x80|(c&0x3f));
        }
      }
      return out;
    }
    function pickVersion(len){
      for(var v=1;v<=40;v++){
        var t=RS_L[v],dc=t[1]*t[2]+t[3]*t[4];
        var cap=dc-(v<10?2:3);
        if(len<=cap)return v;
      }
      return -1;
    }
    function buildCodewords(bytes,v){
      var t=RS_L[v],ecLen=t[0],g1=t[1],d1=t[2],g2=t[3],d2=t[4];
      var totalData=g1*d1+g2*d2;
      var bits=[];
      function push(val,n){for(var i=n-1;i>=0;i--)bits.push((val>>>i)&1);}
      push(4,4); /* Byte mode */
      push(bytes.length,v<10?8:16);
      for(var i=0;i<bytes.length;i++)push(bytes[i],8);
      var maxBits=totalData*8;
      var term=Math.min(4,maxBits-bits.length);
      for(var i=0;i<term;i++)bits.push(0);
      while(bits.length%8!==0)bits.push(0);
      var cw=[];
      for(var i=0;i<bits.length;i+=8){
        var b=0;for(var j=0;j<8;j++)b=(b<<1)|bits[i+j];cw.push(b);
      }
      var pad=[0xec,0x11],pi=0;
      while(cw.length<totalData){cw.push(pad[pi&1]);pi++;}
      var dBlocks=[],eBlocks=[],off=0;
      for(var i=0;i<g1;i++){var bl=cw.slice(off,off+d1);off+=d1;dBlocks.push(bl);eBlocks.push(rsEncode(bl,ecLen));}
      for(var i=0;i<g2;i++){var bl=cw.slice(off,off+d2);off+=d2;dBlocks.push(bl);eBlocks.push(rsEncode(bl,ecLen));}
      var out=[];
      var maxD=Math.max(d1,d2);
      for(var i=0;i<maxD;i++)for(var b=0;b<dBlocks.length;b++)if(i<dBlocks[b].length)out.push(dBlocks[b][i]);
      for(var i=0;i<ecLen;i++)for(var b=0;b<eBlocks.length;b++)out.push(eBlocks[b][i]);
      return out;
    }
    function newMatrix(size){
      var m=new Array(size),r=new Array(size);
      for(var i=0;i<size;i++){m[i]=new Int8Array(size);r[i]=new Int8Array(size);}
      return {m:m,r:r,size:size};
    }
    function setMod(ctx,row,col,val,res){
      ctx.m[row][col]=val?1:0;
      if(res)ctx.r[row][col]=1;
    }
    function placeFinder(ctx,row,col){
      for(var dr=-1;dr<=7;dr++){
        for(var dc=-1;dc<=7;dc++){
          var rr=row+dr,cc=col+dc;
          if(rr<0||rr>=ctx.size||cc<0||cc>=ctx.size)continue;
          var inBox=dr>=0&&dr<=6&&dc>=0&&dc<=6;
          var dark=inBox&&(dr===0||dr===6||dc===0||dc===6||(dr>=2&&dr<=4&&dc>=2&&dc<=4));
          setMod(ctx,rr,cc,dark,true);
        }
      }
    }
    function placeAlign(ctx,v){
      var al=ALIGN[v];
      for(var i=0;i<al.length;i++){
        for(var j=0;j<al.length;j++){
          var rr=al[i],cc=al[j];
          if(ctx.r[rr][cc])continue;
          for(var dr=-2;dr<=2;dr++){
            for(var dc=-2;dc<=2;dc++){
              var d=Math.max(Math.abs(dr),Math.abs(dc));
              setMod(ctx,rr+dr,cc+dc,d===2||d===0,true);
            }
          }
        }
      }
    }
    function placeTiming(ctx){
      for(var i=8;i<ctx.size-8;i++){
        if(!ctx.r[6][i])setMod(ctx,6,i,(i%2)===0,true);
        if(!ctx.r[i][6])setMod(ctx,i,6,(i%2)===0,true);
      }
    }
    function placeFormat(ctx,mask){
      var bits=formatBits(mask),s=ctx.size;
      for(var i=0;i<15;i++){
        var b=(bits>>>i)&1;
        if(i<6)setMod(ctx,i,8,b,true);
        else if(i<8)setMod(ctx,i+1,8,b,true);
        else setMod(ctx,s-15+i,8,b,true);
        if(i<8)setMod(ctx,8,s-i-1,b,true);
        else if(i<9)setMod(ctx,8,15-i,b,true);
        else setMod(ctx,8,15-i-1,b,true);
      }
      setMod(ctx,s-8,8,1,true);
    }
    function placeVersion(ctx,v){
      if(v<7)return;
      var bits=versionBits(v),s=ctx.size;
      for(var i=0;i<18;i++){
        var b=(bits>>>i)&1;
        var a=Math.floor(i/3),c=(i%3)+s-11;
        setMod(ctx,a,c,b,true);
        setMod(ctx,c,a,b,true);
      }
    }
    function maskCond(mask,r,c){
      switch(mask){
        case 0:return (r+c)%2===0;
        case 1:return r%2===0;
        case 2:return c%3===0;
        case 3:return (r+c)%3===0;
        case 4:return (Math.floor(r/2)+Math.floor(c/3))%2===0;
        case 5:return ((r*c)%2+(r*c)%3)===0;
        case 6:return ((r*c)%2+(r*c)%3)%2===0;
        default:return ((r+c)%2+(r*c)%3)%2===0;
      }
    }
    function placeData(ctx,cw,mask){
      var s=ctx.size,inc=-1,row=s-1,byteIdx=0,bitIdx=7;
      for(var col=s-1;col>0;col-=2){
        if(col===6)col--;
        while(true){
          for(var c=0;c<2;c++){
            var cc=col-c;
            if(!ctx.r[row][cc]){
              var dark=false;
              if(byteIdx<cw.length){
                dark=((cw[byteIdx]>>>bitIdx)&1)===1;
                bitIdx--;if(bitIdx<0){byteIdx++;bitIdx=7;}
              }
              if(maskCond(mask,row,cc))dark=!dark;
              ctx.m[row][cc]=dark?1:0;
            }
          }
          row+=inc;
          if(row<0||row>=s){row-=inc;inc=-inc;break;}
        }
      }
    }
    function penalty(ctx){
      var s=ctx.size,m=ctx.m,p=0;
      for(var r=0;r<s;r++){
        var run=1;
        for(var c=1;c<s;c++){
          if(m[r][c]===m[r][c-1])run++;
          else{if(run>=5)p+=run-2;run=1;}
        }
        if(run>=5)p+=run-2;
      }
      for(var c=0;c<s;c++){
        var run=1;
        for(var r=1;r<s;r++){
          if(m[r][c]===m[r-1][c])run++;
          else{if(run>=5)p+=run-2;run=1;}
        }
        if(run>=5)p+=run-2;
      }
      for(var r=0;r<s-1;r++){
        for(var c=0;c<s-1;c++){
          var sum=m[r][c]+m[r][c+1]+m[r+1][c]+m[r+1][c+1];
          if(sum===0||sum===4)p+=3;
        }
      }
      var darkCount=0;
      for(var r=0;r<s;r++)for(var c=0;c<s;c++)if(m[r][c])darkCount++;
      var pct=Math.abs((darkCount*100/(s*s))-50);
      p+=Math.floor(pct/5)*10;
      return p;
    }
    function buildBase(v){
      var s=17+4*v;
      var ctx=newMatrix(s);
      placeFinder(ctx,0,0);
      placeFinder(ctx,s-7,0);
      placeFinder(ctx,0,s-7);
      placeAlign(ctx,v);
      placeTiming(ctx);
      placeFormat(ctx,0);
      placeVersion(ctx,v);
      return ctx;
    }
    function encode(text){
      var bytes=utf8Bytes(text);
      var v=pickVersion(bytes.length);
      if(v<0)return {error:"Слишком длинная ссылка для QR-кода (>2953 байт). Используйте кнопку «Копировать»."};
      var cw=buildCodewords(bytes,v);
      var bestCtx=null,bestScore=1e9;
      for(var mask=0;mask<8;mask++){
        var ctx=buildBase(v);
        placeFormat(ctx,mask);
        placeData(ctx,cw,mask);
        var sc=penalty(ctx);
        if(sc<bestScore){bestScore=sc;bestCtx=ctx;}
      }
      return bestCtx;
    }
    function render(canvas,text,targetPx){
      var res=encode(text);
      if(res.error)return res;
      var quiet=4,total=res.size+quiet*2;
      var scale=Math.max(2,Math.floor((targetPx||260)/total));
      var px=total*scale;
      canvas.width=px;canvas.height=px;
      var g=canvas.getContext("2d");
      g.fillStyle="#ffffff";
      g.fillRect(0,0,px,px);
      g.fillStyle="#000000";
      for(var r=0;r<res.size;r++){
        for(var c=0;c<res.size;c++){
          if(res.m[r][c])g.fillRect((c+quiet)*scale,(r+quiet)*scale,scale,scale);
        }
      }
      return {ok:true,size:px};
    }
    return {render:render};
  })();

  /* === Theme === */
  var root=document.documentElement;
  var savedTheme=null;
  try{savedTheme=localStorage.getItem("ax-theme");}catch(e){}
  if(savedTheme==="light"||savedTheme==="dark"){
    root.setAttribute("data-theme",savedTheme);
  }else if(window.matchMedia&&window.matchMedia("(prefers-color-scheme: light)").matches){
    root.setAttribute("data-theme","light");
  }
  document.getElementById("themeToggle").addEventListener("click",function(){
    var next=root.getAttribute("data-theme")==="light"?"dark":"light";
    root.setAttribute("data-theme",next);
    try{localStorage.setItem("ax-theme",next);}catch(e){}
  });

  /* === Quick import links === */
  var txtUrl=document.getElementById("subTxtUrl").textContent.trim();
  var jsonUrl=document.getElementById("subJsonUrl").textContent.trim();
  document.getElementById("impV2RayTun").href="v2raytun://import/"+txtUrl;
  document.getElementById("impV2rayNG").href="v2rayng://install-config?url="+encodeURIComponent(txtUrl);
  document.getElementById("impHiddify").href="hiddify://import/"+txtUrl;
  document.getElementById("impHapp").href="happ://add/"+jsonUrl;

  /* === Toast & Clipboard === */
  var toastEl=document.getElementById("toast"),toastTimer=null;
  function showToast(msg){
    toastEl.textContent=msg;
    toastEl.classList.add("show");
    clearTimeout(toastTimer);
    toastTimer=setTimeout(function(){toastEl.classList.remove("show");},1800);
  }
  function copyText(str,btn){
    function done(){
      showToast("Скопировано в буфер обмена");
      if(btn){
        var orig=btn.textContent;
        btn.textContent="✓ Готово";
        btn.classList.add("btn-ok");
        setTimeout(function(){btn.textContent=orig;btn.classList.remove("btn-ok");},1400);
      }
    }
    if(navigator.clipboard&&window.isSecureContext){
      navigator.clipboard.writeText(str).then(done).catch(fallback);
    }else{fallback();}
    function fallback(){
      var ta=document.createElement("textarea");
      ta.value=str;ta.style.position="fixed";ta.style.opacity="0";
      document.body.appendChild(ta);ta.select();
      try{document.execCommand("copy");done();}catch(e){showToast("Не удалось скопировать");}
      document.body.removeChild(ta);
    }
  }

  /* === QR Modal === */
  var modal=document.getElementById("qrModal");
  var qrTitle=document.getElementById("qrTitle");
  var qrHint=document.getElementById("qrHint");
  var qrWrap=document.getElementById("qrWrap");
  var qrPreview=document.getElementById("qrPreview");
  var qrCurrent="";
  function openQR(title,value){
    qrTitle.textContent=title||"QR-код";
    if(/\.json(\?|$)/i.test(value)){
      qrHint.textContent="JSON-подписка: сканируйте только в приложении Happ.";
    }else if(/\.txt(\?|$)/i.test(value)){
      qrHint.textContent="Универсальная подписка: сканируйте в разделе подписок VPN-клиента.";
    }else if(/^(vless|hy2):\/\//i.test(value)){
      qrHint.textContent="Отдельный профиль: сканируйте в v2RayTun / v2rayNG / Hiddify / Happ.";
    }else{
      qrHint.textContent="Отсканируйте камерой или сканером QR внутри приложения.";
    }
    qrPreview.textContent=value.length>140?value.slice(0,140)+"…":value;
    qrCurrent=value;
    qrWrap.innerHTML="";
    var canvas=document.createElement("canvas");
    var r=QR.render(canvas,value,300);
    if(r.error){
      var err=document.createElement("div");
      err.className="qr-err";
      err.textContent=r.error;
      qrWrap.appendChild(err);
    }else{
      qrWrap.appendChild(canvas);
    }
    modal.classList.add("open");
  }
  function closeQR(){modal.classList.remove("open");}
  document.getElementById("qrCloseBtn").addEventListener("click",closeQR);
  document.getElementById("qrCopyBtn").addEventListener("click",function(){copyText(qrCurrent,this);});
  modal.addEventListener("click",function(e){if(e.target===modal)closeQR();});
  document.addEventListener("keydown",function(e){if(e.key==="Escape")closeQR();});

  /* === Delegated Copy / QR buttons === */
  document.addEventListener("click",function(e){
    var btn=e.target.closest("[data-action]");
    if(!btn)return;
    var card=btn.closest(".card");
    if(!card)return;
    var code=card.querySelector(".uri-box");
    if(!code)return;
    var val=code.textContent.trim();
    if(btn.getAttribute("data-action")==="copy"){
      copyText(val,btn);
    }else if(btn.getAttribute("data-action")==="qr"){
      var title=card.getAttribute("data-title")||(card.querySelector(".proto-title,.card-title")||{}).textContent||"QR-код";
      openQR(title,val);
    }
  });

  /* === Copy All === */
  document.getElementById("copyAllBtn").addEventListener("click",function(){
    var raw=document.getElementById("all-links-data").textContent||"[]";
    var arr=[];
    try{arr=JSON.parse(raw);}catch(e){}
    if(!Array.isArray(arr)||!arr.length){showToast("Нет ссылок для копирования");return;}
    copyText(arr.join("\n"),this);
  });

  /* === OS Tabs === */
  var tabBtns=document.querySelectorAll(".tab-btn");
  tabBtns.forEach(function(b){
    b.addEventListener("click",function(){
      var id=b.getAttribute("data-tab");
      tabBtns.forEach(function(x){x.classList.toggle("active",x===b);});
      document.querySelectorAll(".tab-panel").forEach(function(p){
        p.classList.toggle("active",p.id==="tab-"+id);
      });
    });
  });
})();
</script>
</body>
</html>
