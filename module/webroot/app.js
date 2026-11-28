/* ============================================================
 * 一键隐藏 Pro v2.1 fix 全量版 · WebUI
 * 纯原生 JS（ES2019），零依赖、零外链。
 *
 * 代码结构：
 *   1. 常量与通用工具
 *   2. Shell 桥接层（KernelSU window.ksu / 演示模式 mock）
 *   3. Shell 输出解析器（[section] + key=value + 列表 + ERR）
 *   4. 演示模式 mock 后端（?demo=1 或探测不到 window.ksu）
 *   5. 全局 store 与数据刷新
 *   6. 视觉组件（toast / modal / 确认框 / 剪贴板）
 *   7. 页面渲染（总览 / 组件 / 隐藏 / 工具 / 关于）
 *   8. 写操作与动作分发
 *   9. 初始化
 * ============================================================ */
(function () {
  'use strict';

  /* =========================================================
   * 1. 常量与通用工具
   * ========================================================= */

  var APP_NAME = '一键隐藏 Pro';
  var APP_VERSION = 'v2.1 fix 全量版';
  var MOD_ID = 'oneclick_hide';
  var MOD_DIR = '/data/adb/modules/' + MOD_ID;
  var LX = MOD_DIR + '/bin/lx.sh';
  var STATE = '/data/adb/oneclickhide';
  var DOWNLOAD_DIR = '/sdcard/Download/一键隐藏';
  var DETECT_TOTAL = 6;
  var JOB_POLL_MS = 700;

  /** 5 个页面（底部导航顺序即此顺序） */
  var PAGES = [
    { id: 'overview', label: '总览', icon: 'i-home' },
    { id: 'components', label: '组件', icon: 'i-cube' },
    { id: 'hide', label: '隐藏', icon: 'i-eye-off' },
    { id: 'tools', label: '工具', icon: 'i-settings' },
    { id: 'about', label: '关于', icon: 'i-info' }
  ];

  /** 4 个核心组件（顺序 = 安装顺序） */
  var CORES = [
    { id: 'zygisksu', name: 'Zygisk Next', icon: 'i-cube', tag: 'Zygisk 框架', size: '约 6.3 MB', manager: '', managerLabel: '', desc: 'Zygisk 框架，其余组件的前置依赖' },
    { id: 'hma_oss_zygisk', name: 'HMA-OSS', icon: 'i-eye-off', tag: '应用列表隐藏', size: '约 3.1 MB', manager: 'org.frknkrc44.hma_oss', managerLabel: '打开 HMA 管理器', desc: 'Zygisk 系统服务，应用列表隐藏（不需要 LSPosed）' },
    { id: 'zygisk_lsposed', name: 'LSPosed', icon: 'i-layers', tag: 'Xposed 框架', size: '约 6.2 MB', manager: 'org.lsposed.manager', managerLabel: '打开 LSPosed', desc: 'Xposed 框架，可选基础设施' },
    { id: 'oh_my_keymint', name: 'OhMyKeymint', icon: 'i-key', tag: 'KeyMint / keybox', size: '约 7.0 MB', manager: '', managerLabel: '', desc: 'KeyMint / TEE 伪造 + props 加固' }
  ];

  var CORE_MAP = {};
  CORES.forEach(function (c) { CORE_MAP[c.id] = c; });

  /** HMA 预设 chips */
  var PRESET_DEFS = [
    { id: 'root_apps', name: 'root_apps', desc: '隐藏 Root 管理器与常见 root 工具' },
    { id: 'detector_apps', name: 'detector_apps', desc: '对检测软件隐藏应用列表（常用组合）' },
    { id: 'xposed', name: 'xposed', desc: '隐藏 Xposed / LSPosed 相关应用' },
    { id: 'sus_apps', name: 'sus_apps', desc: '隐藏模组 / 可疑应用痕迹' }
  ];

  /** KernelSU feature 开关文案 */
  var FEATURE_DEFS = [
    { id: 'selinux_hide', label: 'SELinux 痕迹隐藏', desc: '隐藏 KernelSU 在 SELinux 策略中的痕迹，部分检测会读取' },
    { id: 'sulog', label: 'SU 日志隐藏', desc: '隐藏 KernelSU 的 su 授权日志痕迹' },
    { id: 'adb_root', label: 'ADB Root 隐藏', desc: '隐藏 adb root 相关状态（部分环境不支持）' }
  ];

  var THEME_KEY = 'lx_theme';

  var store = {
    env: null,
    cores: {},
    hide: null,
    detect: null,
    apps: [],
    targets: [],
    keybox: null,
    logs: [],
    logMeta: {},
    selfcheck: null,
    config: {},
    configRaw: '',
    errors: [],
    loaded: false,
    lastRefresh: 0
  };

  var ui = {
    page: 'overview',
    ready: false,
    expandedCore: null,
    targetMode: 'detector',
    customTargets: [],
    presets: ['root_apps', 'detector_apps', 'xposed', 'sus_apps'],
    extras: [],
    hideInstallSource: true,
    devOptions: true,
    bwMode: 'both',
    bwScope: 'auto',
    bwIncludeAll: false,
    bwHideInstall: true,
    bwStats: null,
    logFilter: 'all',
    logAuto: false,
    job: null,
    fromConfig: false,
    theme: 'dark'
  };

  var demo = { on: false, simDelay: false, reason: '' };
  var bridge = { ready: false, real: false };

  var logTimer = null;
  var pollingTimer = null;
  var toastSeq = 0;
  var cbSeq = 0;
  var modalSeq = 0;
  var modalResolve = null;

  /* ---------- DOM 小工具 ---------- */
  function $(sel, root) { return (root || document).querySelector(sel); }
  function $$(sel, root) { return Array.prototype.slice.call((root || document).querySelectorAll(sel)); }

  var ESC_MAP = { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' };
  /** 所有外部数据插入 DOM 前必须过这里（或使用 textContent） */
  function esc(v) { return String(v == null ? '' : v).replace(/[&<>"']/g, function (c) { return ESC_MAP[c]; }); }
  function dash(v) { return (v === undefined || v === null || v === '') ? '—' : String(v); }
  function el(tag, cls, text) {
    var n = document.createElement(tag);
    if (cls) n.className = cls;
    if (text != null) n.textContent = String(text);
    return n;
  }
  function icon(name, cls) {
    return '<svg class="icon' + (cls ? ' ' + cls : '') + '" aria-hidden="true"><use href="#' + name + '"></use></svg>';
  }
  function pad2(n) { return n < 10 ? '0' + n : String(n); }

  function fmtEpoch(sec) {
    var n = parseInt(sec, 10);
    if (!n) return '—';
    var d = new Date(n * 1000);
    return d.getFullYear() + '-' + pad2(d.getMonth() + 1) + '-' + pad2(d.getDate()) + ' ' + pad2(d.getHours()) + ':' + pad2(d.getMinutes());
  }
  function fmtClock(d) {
    d = d || new Date();
    return pad2(d.getHours()) + ':' + pad2(d.getMinutes()) + ':' + pad2(d.getSeconds());
  }
  function fmtWhen(v) {
    if (v === undefined || v === null || v === '') return '—';
    var s = String(v);
    if (/^\d{9,11}$/.test(s)) return fmtEpoch(s);
    return s.replace('T', ' ').replace(/\.\d+$/, '').replace(/Z$/, '');
  }
  function shortSha(v, n) {
    if (!v) return '—';
    var s = String(v);
    return s.length > (n || 12) ? s.slice(0, n || 12) + '…' : s;
  }
  function fmtKB(kb) {
    var n = parseInt(kb, 10);
    if (!n && n !== 0) return dash(kb);
    return n + ' KB';
  }
  function clamp(n, min, max) { return Math.min(max, Math.max(min, n)); }
  function toInt(v, def) { var n = parseInt(v, 10); return isNaN(n) ? def : n; }
  function isOn(v) { return v === '1' || v === 'true' || v === 'on' || v === true; }

  /** shell 单引号转义，所有拼进命令行的参数都必须过这里 */
  function q(v) { return "'" + String(v).replace(/'/g, "'\\''") + "'"; }

  function scoreClass(score) {
    var n = toInt(score, 0);
    if (n >= 85) return 'is-ok';
    if (n >= 60) return 'is-warn';
    return 'is-bad';
  }
  function scoreLabel(score) {
    var n = toInt(score, 0);
    if (n >= 85) return '状态良好';
    if (n >= 60) return '需要处理';
    return '风险较高';
  }
  function pill(cls, text, live) {
    return '<span class="pill ' + cls + (live ? ' pill-live' : '') + '"><span class="dot"></span>' + esc(text) + '</span>';
  }
  function coreById(id) {
    for (var i = 0; i < CORES.length; i++) if (CORES[i].id === id) return CORES[i];
    return null;
  }
  function coreName(id) { var c = coreById(id); return c ? c.name : String(id || '—'); }
  function pkgLabel(pkg) {
    var rows = (store.detect && store.detect.installed) || [];
    for (var i = 0; i < rows.length; i++) if (rows[i].pkg === pkg) return rows[i].label || pkg;
    if (pkg === 'org.frknkrc44.hma_oss') return 'HMA-OSS';
    if (pkg === 'org.lsposed.manager') return 'LSPosed';
    return pkg;
  }

  /* ---------- 文本 / base64 ---------- */
  function b64encode(str) {
    var s = String(str);
    try {
      if (typeof TextEncoder !== 'undefined' && typeof btoa === 'function') {
        var bytes = new TextEncoder().encode(s);
        var bin = '';
        for (var i = 0; i < bytes.length; i++) bin += String.fromCharCode(bytes[i]);
        return btoa(bin);
      }
    } catch (e) { /* 退化到下面的老办法 */ }
    return btoa(unescape(encodeURIComponent(s)));
  }
  function b64decode(b64) {
    var s = String(b64 || '').replace(/\s+/g, '');
    if (!s) return '';
    try {
      if (typeof TextDecoder !== 'undefined') {
        var bin = atob(s);
        var bytes = new Uint8Array(bin.length);
        for (var i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
        return new TextDecoder().decode(bytes);
      }
    } catch (e) { /* 退化 */ }
    return decodeURIComponent(escape(atob(s)));
  }
  function byteLen(str) {
    try { return new TextEncoder().encode(String(str)).length; } catch (e) { return String(str).length; }
  }

  /* ---------- 剪贴板（WebView 降级方案） ---------- */
  function copyText(text, okMsg) {
    var done = function (ok) { toast(ok ? (okMsg || '已复制到剪贴板') : '复制失败，请长按文字手动选择', ok ? 'ok' : 'bad'); };
    if (navigator.clipboard && navigator.clipboard.writeText) {
      navigator.clipboard.writeText(String(text)).then(function () { done(true); }, function () { legacyCopy(text, done); });
      return;
    }
    legacyCopy(text, done);
  }
  function legacyCopy(text, done) {
    var ta = document.createElement('textarea');
    ta.value = String(text);
    ta.setAttribute('readonly', '');
    ta.style.position = 'fixed';
    ta.style.top = '-2000px';
    ta.style.left = '0';
    document.body.appendChild(ta);
    ta.select();
    ta.setSelectionRange(0, ta.value.length);
    var ok = false;
    try { ok = document.execCommand('copy'); } catch (e) { ok = false; }
    document.body.removeChild(ta);
    done(ok);
  }

  function sleep(ms) { return new Promise(function (r) { setTimeout(r, ms); }); }

  /* =========================================================
   * 2. Shell 桥接层
   * ========================================================= */

  function getKsu() {
    if (typeof window.ksu === 'undefined' || !window.ksu) return null;
    if (typeof window.ksu.exec !== 'function') return null;
    return window.ksu;
  }

  /**
   * 执行一条 shell 命令。
   * window.ksu.exec(cmd, options, callback)，callback(errno, stdout, stderr)。
   * 失败也 resolve（errno 非 0），交由调用方判断是否需要展示错误。
   */
  function exec(cmd, timeoutMs) {
    if (demo.on) return mockExec(cmd, timeoutMs);
    var k = getKsu();
    if (!k) return Promise.reject(new Error('not-in-webui：当前环境没有 window.ksu'));
    return new Promise(function (resolve, reject) {
      var cb = '__lx_cb_' + (++cbSeq);
      var settled = false;
      var timer = setTimeout(function () {
        if (settled) return;
        settled = true;
        try { delete window[cb]; } catch (e) { /* ignore */ }
        reject(new Error('命令超时（' + Math.round((timeoutMs || 12000) / 1000) + 's）：' + cmd));
      }, timeoutMs || 12000);
      window[cb] = function (errno, stdout, stderr) {
        if (settled) return;
        settled = true;
        clearTimeout(timer);
        try { delete window[cb]; } catch (e) { /* ignore */ }
        resolve({ errno: Number(errno) || 0, stdout: stdout || '', stderr: stderr || '' });
      };
      var ret = null;
      try {
        ret = k.exec(cmd, '{}', cb);
      } catch (e1) {
        try { ret = k.exec(cmd, cb); }
        catch (e2) {
          settled = true; clearTimeout(timer);
          try { delete window[cb]; } catch (e3) { /* ignore */ }
          reject(e2); return;
        }
      }
      if (ret && typeof ret.then === 'function') {
        ret.then(function (r) {
          r = r || {};
          window[cb](r.errno != null ? r.errno : (r.code != null ? r.code : 0), r.stdout || '', r.stderr || '');
        }, function (err) {
          if (settled) return;
          settled = true; clearTimeout(timer);
          try { delete window[cb]; } catch (e) { /* ignore */ }
          reject(err || new Error('exec rejected'));
        });
      }
    });
  }

  function lx(sub, timeoutMs) { return exec('sh ' + LX + ' ' + sub, timeoutMs || 12000); }

  /** 调用 lx.sh 且失败时抛错（错误信息取 ERR|code|msg） */
  function lxOk(sub, timeoutMs) {
    return lx(sub, timeoutMs).then(function (res) {
      if (res.errno !== 0) throw new Error(errText(res));
      return parseOutput(res.stdout);
    });
  }

  function lxParse(sub) { return lxOk(sub); }

  function errText(res) {
    var out = String((res && res.stdout) || '').split(/\r?\n/).filter(function (l) { return l.trim() !== ''; });
    for (var i = out.length - 1; i >= 0; i--) {
      var m = /^ERR\|([^|]*)\|(.*)$/.exec(out[i].trim());
      if (m) return '错误码 ' + (m[1] || '?') + '：' + (m[2] || '未知错误');
    }
    var stderr = String((res && res.stderr) || '').trim();
    if (stderr) return stderr.split(/\r?\n/).slice(-6).join('\n');
    if (out.length) return out.slice(-6).join('\n');
    return '命令执行失败（exit ' + (res && res.errno) + '）';
  }

  function outputTail(res, n) {
    var lines = String((res && res.stdout) || '').split(/\r?\n/);
    var stderr = String((res && res.stderr) || '').split(/\r?\n/);
    return lines.concat(stderr).filter(function (l) { return l !== ''; }).slice(-(n || 20));
  }

  /* =========================================================
   * 3. 输出解析器
   * ========================================================= */

  var SECTION_RE = /^\[([A-Za-z0-9_.\-]+)\]\s*$/;

  /**
   * 解析结构化输出：
   *   [section] / key=value（按第一个 = 切分）/ - 列表行 / LOG| 行
   * 同名 section 重复出现时进入 multi，例如 [item] 重复。
   */
  function parseOutput(out) {
    var res = { sections: {}, multi: {}, logs: [], raw: out || '' };
    var cur = null;
    String(out || '').split(/\r?\n/).forEach(function (line) {
      if (line === '') return;
      var m = SECTION_RE.exec(line);
      if (m) {
        var sec = { kv: {}, list: [] };
        var name = m[1];
        if (res.sections[name]) (res.multi[name] = res.multi[name] || []).push(sec);
        else res.sections[name] = sec;
        cur = sec;
        return;
      }
      var lm = /^LOG\|(.*)$/.exec(line);
      if (lm) { res.logs.push(lm[1]); return; }
      if (!cur) return;
      if (line.charAt(0) === '-' && line.charAt(1) === ' ') { cur.list.push(line.slice(2)); return; }
      var eq = line.indexOf('=');
      if (eq > 0) { cur.kv[line.slice(0, eq)] = line.slice(eq + 1); return; }
      cur.list.push(line);
    });
    return res;
  }
  function kvOf(res, name) { var s = res && res.sections && res.sections[name]; return (s && s.kv) || {}; }
  function listOf(res, name) {
    var out = [];
    if (!res || !res.sections) return out;
    var first = res.sections[name];
    if (first) out = out.concat(first.list);
    var more = res.multi && res.multi[name];
    if (more) more.forEach(function (s) { out = out.concat(s.list); });
    return out;
  }
  function allSections(res, name) {
    var out = [];
    if (!res || !res.sections) return out;
    if (res.sections[name]) out.push(res.sections[name]);
    (res.multi && res.multi[name] || []).forEach(function (s) { out.push(s); });
    return out;
  }
  function parseIni(text) {
    var obj = {};
    String(text || '').split(/\r?\n/).forEach(function (line) {
      var t = line.trim();
      if (!t || t.charAt(0) === '#' || t.charAt(0) === ';' || t.charAt(0) === '[') return;
      var eq = t.indexOf('=');
      if (eq <= 0) return;
      obj[t.slice(0, eq).trim()] = t.slice(eq + 1).trim();
    });
    return obj;
  }
  function splitCsv(v) {
    return String(v || '').split(',').map(function (s) { return s.trim(); }).filter(Boolean);
  }
  function uniq(list) {
    var out = [], seen = {};
    (list || []).forEach(function (v) {
      var k = String(v);
      if (!k || seen[k]) return;
      seen[k] = 1;
      out.push(k);
    });
    return out;
  }
  function parseRow(line) { return String(line || '').split('|'); }

  /* ---------- 各只读命令 -> store 映射 ---------- */
  function parseEnv(out) {
    var kv = kvOf(parseOutput(out), 'env');
    return {
      root: kv.root || 'unknown',
      rootVer: kv.rootVer || '',
      android: kv.android || '',
      sdk: kv.sdk || '',
      arch: kv.arch || '',
      device: kv.device || '',
      model: kv.model || '',
      moduleVersion: kv.moduleVersion || APP_VERSION,
      stateDir: kv.stateDir || STATE,
      boot: kv.boot || '0',
      pendingReboot: kv.pendingReboot || '0',
      autoApply: kv.autoApply || '0',
      webui: kv.webui || '1'
    };
  }
  function parseCores(out) {
    var res = parseOutput(out);
    var map = {};
    CORES.forEach(function (c) {
      var kv = kvOf(res, 'core.' + c.id);
      map[c.id] = {
        installed: kv.installed || '0',
        active: kv.active || '0',
        enabled: kv.enabled || '0',
        version: kv.version || '',
        versionCode: kv.versionCode || '',
        bundledVersion: kv.bundledVersion || '',
        bundledCode: kv.bundledCode || '',
        updateAvailable: kv.updateAvailable || '0',
        needsReboot: kv.needsReboot || '0',
        path: kv.path || '',
        notes: kv.notes || ''
      };
    });
    return map;
  }
  function parseHide(out) {
    var res = parseOutput(out);
    var hma = kvOf(res, 'hma'), zn = kvOf(res, 'zn'), omk = kvOf(res, 'omk'),
      ksu = kvOf(res, 'ksu'), wl = kvOf(res, 'wireless');
    return {
      hma: {
        workMode: hma.workMode || '',
        dataDir: hma.dataDir || '',
        configExists: hma.configExists || '0',
        configVersion: hma.configVersion || '',
        targets: hma.targets || '',
        lastBackup: hma.lastBackup || '',
        service: hma.service || ''
      },
      zn: {
        installed: zn.installed || '0',
        policy: zn.policy || '',
        enforce: zn.enforce || '',
        memory: zn.memory || '',
        linker: zn.linker || '',
        klog: zn.klog || '',
        statusRaw: zn.statusRaw || ''
      },
      omk: {
        installed: omk.installed || '0',
        daemon: omk.daemon || '',
        injector: omk.injector || '',
        keyboxPath: omk.keyboxPath || '',
        keyboxSha: omk.keyboxSha || '',
        keyboxAlg: omk.keyboxAlg || '',
        keyboxDeviceId: omk.keyboxDeviceId || '',
        keyboxEntries: omk.keyboxEntries || '',
        keyboxRestartPending: omk.keyboxRestartPending || '0'
      },
      ksu: {
        featuresSupported: ksu.featuresSupported || '0',
        features: ksu.features || '',
        selinuxHide: ksu.selinuxHide || '0',
        sulog: ksu.sulog || '0',
        adbRoot: ksu.adbRoot || '0',
        kernelUmount: ksu.kernelUmount || '0'
      },
      wireless: {
        adbWifi: wl.adbWifi || '0',
        adbEnabled: wl.adbEnabled || '',
        usbDebug: wl.usbDebug || ''
      }
    };
  }
  function parseDetect(out) {
    var res = parseOutput(out);
    function rows(name) {
      return listOf(res, name).map(function (line) {
        var p = parseRow(line);
        return { pkg: p[0] || '', label: p[1] || p[0] || '', cat: p[2] || '其他' };
      }).filter(function (r) { return r.pkg; });
    }
    var summary = kvOf(res, 'summary');
    return {
      installed: rows('installed'),
      missing: rows('missing'),
      total: toInt(summary.total, 0),
      installedCount: toInt(summary.installed, 0)
    };
  }
  function parseApps(out) {
    return String(out || '').split(/\r?\n/).map(function (l) { return l.trim(); })
      .filter(function (l) { return /^[A-Za-z0-9_.]+$/.test(l); });
  }
  function parseTargets(out) {
    var res = parseOutput(out);
    return listOf(res, 'hmaTargets').map(function (l) { return l.trim(); }).filter(Boolean);
  }
  function parseKeybox(out) {
    var res = parseOutput(out);
    return { current: kvOf(res, 'keybox'), builtin: kvOf(res, 'builtin') };
  }
  function parseLog(out) {
    var res = parseOutput(out);
    return { meta: kvOf(res, 'log'), lines: listOf(res, 'log') };
  }
  function parseSelfcheck(out) {
    var res = parseOutput(out);
    var items = allSections(res, 'item').map(function (s) {
      return { id: s.kv.id || '', name: s.kv.name || s.kv.id || '', status: s.kv.status || 'warn', detail: s.kv.detail || '' };
    });
    var sum = kvOf(res, 'summary');
    return { items: items, pass: toInt(sum.pass, 0), warn: toInt(sum.warn, 0), fail: toInt(sum.fail, 0), score: toInt(sum.score, 0) };
  }
  function parseBackups(out) {
    var res = parseOutput(out);
    return listOf(res, 'backups').map(function (line) {
      var p = parseRow(line);
      return { id: p[0] || '', mtime: p[1] || '', sizeKB: p[2] || '' };
    }).filter(function (b) { return b.id; });
  }
  function parseFiles(out) {
    var res = parseOutput(out);
    return listOf(res, 'files').map(function (line) {
      var p = parseRow(line);
      return { name: p[0] || '', size: p[1] || '', mtime: p[2] || '' };
    }).filter(function (f) { return f.name; });
  }

  /* ---------- 评分 / 结论辅助 ---------- */
  function overallScore() {
    if (store.selfcheck && store.selfcheck.score) return store.selfcheck.score;
    var pass = 0, total = 0;
    function add(ok) { total += 1; if (ok) pass += 1; }
    var env = store.env;
    add(!!env && env.root !== 'unknown');
    CORES.forEach(function (c) { add(store.cores[c.id] && isOn(store.cores[c.id].installed)); });
    add(!!store.hide && isOn(store.hide.hma.configExists));
    add(!!store.hide && isOn(store.hide.omk.installed));
    return total ? Math.round(pass / total * 100) : 0;
  }
  function hideConclusion() {
    var score = overallScore();
    var warnCount = store.selfcheck ? store.selfcheck.warn : 0;
    var failCount = store.selfcheck ? store.selfcheck.fail : 0;
    if (failCount > 0) return '检测到 ' + failCount + ' 项异常，建议逐项处理后重新自检。';
    if (warnCount > 0) return '整体覆盖良好，还有 ' + warnCount + ' 项可优化（见自检详情）。';
    return '隐藏覆盖完整，保持当前配置即可。';
  }
  function pendingReboot() {
    if (store.env && isOn(store.env.pendingReboot)) return true;
    var cores = store.cores || {};
    for (var i = 0; i < CORES.length; i++) {
      if (cores[CORES[i].id] && isOn(cores[CORES[i].id].needsReboot)) return true;
    }
    return false;
  }
  function coreStatus(core, data) {
    if (!data || !isOn(data.installed)) return { cls: 'pill-bad', text: '未安装', key: 'missing' };
    if (!isOn(data.enabled)) return { cls: 'pill-warn', text: '已禁用', key: 'disabled' };
    if (isOn(data.needsReboot)) return { cls: 'pill-warn', text: '待重启', key: 'reboot' };
    if (isOn(data.updateAvailable)) return { cls: 'pill-warn', text: '可升级', key: 'update' };
    if (isOn(data.active)) return { cls: 'pill-ok', text: '运行中', key: 'active' };
    return { cls: 'pill-idle', text: '已安装', key: 'installed' };
  }

  /* =========================================================
   * 4. 演示模式 mock 后端
   *  - ?demo=1 或探测不到 window.ksu 时启用
   *  - 只影响 UI 预览，绝不在真实环境执行
   * ========================================================= */

  var MOCK = {
    pendingReboot: '1',
    autoApply: '1',
    profile: 'recommended',
    presets: 'root_apps,detector_apps,xposed,sus_apps',
    settingsPresets: 'dev_options',
    extras: '',
    hideInstallSource: '1',
    zn: { memory: 'anonymous', linker: '0', enforce: '', klog: '0', policy: 'anonymous', statusRaw: 'Zygisk Next 1.5.3-880 (22a1bf5)\nzygisk=ON  denylist=enforce  memory=anonymous  linker=OFF  klog=OFF\nmodule: /data/adb/modules/zygisksu' },
    wireless: { adbWifi: '0', adbEnabled: '1', usbDebug: '1' },
    ksu: { featuresSupported: '1', features: 'su_compat,selinux_hide,sulog', selinuxHide: '0', sulog: '0', adbRoot: '0', kernelUmount: '0' },
    cores: {
      zygisksu: { installed: '1', active: '1', enabled: '1', version: '1.5.3', code: '880', bundled: '1.5.3', bcode: '880', update: '0', reboot: '0', notes: '' },
      hma_oss_zygisk: { installed: '1', active: '1', enabled: '1', version: '3.1', code: '5398', bundled: '3.1', bcode: '5398', update: '0', reboot: '0', notes: 'HMA-OSS 5398de45 · UID 3.1' },
      zygisk_lsposed: { installed: '1', active: '1', enabled: '1', version: '2.2.1', code: '7912', bundled: '2.2.2', bcode: '7913', update: '1', reboot: '0', notes: '官方仓库构建 7912 → 内置 7913' },
      oh_my_keymint: { installed: '1', active: '1', enabled: '1', version: '1.3.6', code: '269', bundled: '1.3.6', bcode: '269', update: '0', reboot: '0', notes: 'R1 · bdb8898' }
    },
    keybox: {
      path: '/data/misc/keystore/omk/keybox.xml',
      exists: '1',
      size: '5744',
      sha256: '9f2c4e81a7d3b6c05e18a4f72d9c6b3e8a1f5d2c7b9e4a6d0f3c8b1e5a7d2c9f',
      deviceId: 'A1B2C3D4E5F60718',
      algos: 'ecdsa',
      entries: '3',
      certs: '1',
      mtime: '2026-11-28T19:42:10'
    },
    builtinKeybox: {
      path: '/data/adb/modules/oneclick_hide/data/keybox-default.xml',
      size: '5744',
      sha256: '9f2c4e81a7d3b6c05e18a4f72d9c6b3e8a1f5d2c7b9e4a6d0f3c8b1e5a7d2c9f',
      deviceId: 'A1B2C3D4E5F60718',
      algos: 'ecdsa',
      entries: '3'
    },
    detectInstalled: [
      ['icu.nullptr.applistdetector', 'Applist Detector', '应用列表'],
      ['com.zhenxi.hunter', 'Hunter', '综合检测'],
      ['luna.safe.luna', 'Luna', '环境检测'],
      ['icu.nullptr.nativetest', 'Native Test++', 'Native']
    ],
    detectMissing: [
      ['com.envdetector', '小骨检测', '环境检测'],
      ['com.chunqiunativecheck', '春秋 Native Check', 'Native']
    ],
    apps: [
      'com.tencent.mm', 'com.tencent.mobileqq', 'com.eg.android.AlipayGphone', 'com.taobao.taobao',
      'com.jingdong.app.mall', 'com.xingin.xhs', 'com.ss.android.ugc.aweme', 'com.sina.weibo',
      'tv.danmaku.bili', 'com.netease.cloudmusic', 'com.spotify.music', 'com.github.android',
      'org.frknkrc44.hma_oss', 'org.lsposed.manager', 'icu.nullptr.applistdetector',
      'com.zhenxi.hunter', 'luna.safe.luna', 'icu.nullptr.nativetest', 'com.termux',
      'com.envdetector', 'com.chunqiunativecheck', 'me.weishu.kernelsu'
    ],
    targets: [
      'icu.nullptr.applistdetector', 'com.zhenxi.hunter', 'luna.safe.luna', 'icu.nullptr.nativetest'
    ],
    configTargets: '',
    logs: [],
    hmaAppliedTargets: 4,
    hmaConfig: {
      configVersion: 95,
      detailLog: false,
      errorOnlyLog: true,
      maxLogSize: 128,
      forceMountData: false,
      skipSystemAppDataIsolation: false,
      templates: {},
      settingsTemplates: {},
      disabledHooks: [],
      ignoredPackagesForPresets: ['android', 'com.android.systemui'],
      defaultConfig: { useWhitelist: false, excludeSystemApps: true, applyPresets: [], extraAppList: [] },
      scope: {
        'icu.nullptr.applistdetector': { useWhitelist: false, excludeSystemApps: true, applyPresets: ['root_apps', 'detector_apps', 'xposed'], applySettingsPresets: [], extraAppList: ['org.frknkrc44.hma_oss'] },
        'com.zhenxi.hunter': { useWhitelist: false, excludeSystemApps: true, applyPresets: ['root_apps', 'detector_apps'], applySettingsPresets: [], extraAppList: [] },
        'luna.safe.luna': { useWhitelist: false, excludeSystemApps: true, applyPresets: ['root_apps', 'detector_apps'], applySettingsPresets: [], extraAppList: [] },
        'icu.nullptr.nativetest': { useWhitelist: false, excludeSystemApps: true, applyPresets: ['root_apps', 'detector_apps'], applySettingsPresets: [], extraAppList: [] }
      }
    },
    job: null,
    jobSeq: 0
  };

  /* mock 日志（按时间顺序） */
  (function seedMockLogs() {
    var base = [
      ['19:41:02', 'INFO', 'hg 检测到 HMA 运行目录: /data/misc/hide_my_applist_ab12cd34ef56gh78'],
      ['19:41:05', 'INFO', 'hma apply: 备份旧配置 -> backups/20261128-194105_hma/'],
      ['19:41:06', 'INFO', 'hma apply: 写入 4 个检测软件目标的 scope，workMode=1 reloaded=1'],
      ['19:42:10', 'INFO', 'omk keybox: 校验通过 (ecdsa, 3 entries)，已备份旧 keybox'],
      ['19:42:11', 'INFO', 'omk keybox: touch /data/adb/omk/restart.all，等待 keymint 重启'],
      ['19:42:38', 'WARN', 'omk: 注入器尚未接管（预计 1-2 分钟），稍后可重新查看'],
      ['19:43:01', 'INFO', 'omk: keymint 服务已重启，injector=running'],
      ['19:50:12', 'INFO', 'zn set memory anonymous -> OK（下次重启后生效）'],
      ['19:52:44', 'INFO', 'selfcheck: pass=5 warn=3 fail=0 score=86'],
      ['20:01:15', 'INFO', 'boot 自动应用完成: HMA workMode=1 targets=4']
    ];
    MOCK.logs = base.map(function (r) { return '[' + '2026-11-28 ' + r[0] + '] [' + r[1] + '] ' + r[2]; });
  })();

  function mockAddLog(level, msg) {
    var d = new Date();
    MOCK.logs.push('[' + '2026-11-28 ' + pad2(d.getHours()) + ':' + pad2(d.getMinutes()) + ':' + pad2(d.getSeconds()) + '] [' + level + '] ' + msg);
    if (MOCK.logs.length > 120) MOCK.logs = MOCK.logs.slice(-100);
  }

  function mockOk(out) { return { errno: 0, stdout: out || '', stderr: '' }; }
  function mockFail(code, msg) { return { errno: 1, stdout: 'ERR|' + code + '|' + msg + '\n', stderr: '' }; }

  function mockConfigText() {
    return [
      'autoApply=' + MOCK.autoApply,
      'profile=' + MOCK.profile,
      'targets=' + (MOCK.configTargets || ''),
      'presets=' + MOCK.presets,
      'settingsPresets=' + MOCK.settingsPresets,
      'extras=' + MOCK.extras,
      'znMemory=' + MOCK.zn.memory,
      'znLinker=' + MOCK.zn.linker,
      'znEnforce=' + MOCK.zn.enforce,
      'ksuSelinuxHide=' + MOCK.ksu.selinuxHide,
      'ksuSulog=' + MOCK.ksu.sulog,
      'omkKeyboxBuiltin=1',
      'hideInstallSource=' + MOCK.hideInstallSource
    ].join('\n') + '\n';
  }

  function mockEnvOut() {
    return [
      '[env]',
      'root=kernelsu',
      'rootVer=KernelSU 1.0.7 (12000)',
      'android=15',
      'sdk=35',
      'arch=arm64',
      'device=OnePlus 13',
      'model=PJZ110',
      'moduleVersion=' + APP_VERSION,
      'stateDir=/data/adb/oneclickhide',
      'boot=1',
      'pendingReboot=' + MOCK.pendingReboot,
      'autoApply=' + MOCK.autoApply,
      'webui=1'
    ].join('\n');
  }

  function mockCoresOut() {
    var out = [];
    CORES.forEach(function (c) {
      var d = MOCK.cores[c.id];
      out.push('[core.' + c.id + ']');
      out.push('installed=' + d.installed);
      out.push('active=' + d.active);
      out.push('enabled=' + d.enabled);
      out.push('version=' + d.version);
      out.push('versionCode=' + d.code);
      out.push('bundledVersion=' + d.bundled);
      out.push('bundledCode=' + d.bcode);
      out.push('updateAvailable=' + d.update);
      out.push('needsReboot=' + d.reboot);
      out.push('path=' + (c.id === 'hma_oss_zygisk' ? '/data/adb/modules/hma_oss_zygisk' : '/data/adb/modules/' + c.id));
      out.push('notes=' + (d.notes || ''));
    });
    return out.join('\n');
  }

  function mockHideOut() {
    var zn = MOCK.zn, kb = MOCK.keybox, ksu = MOCK.ksu, wl = MOCK.wireless;
    return [
      '[hma]',
      'workMode=1',
      'dataDir=/data/misc/hide_my_applist_ab12cd34ef56gh78',
      'configExists=1',
      'configVersion=95',
      'targets=' + MOCK.hmaAppliedTargets,
      'lastBackup=2026-11-28T19:41:05',
      'service=ok',
      '[zn]',
      'installed=' + MOCK.cores.zygisksu.installed,
      'policy=' + zn.policy,
      'enforce=' + zn.enforce,
      'memory=' + zn.memory,
      'linker=' + zn.linker,
      'klog=' + zn.klog,
      'statusRaw=' + (zn.statusRaw || ''),
      '[omk]',
      'installed=' + MOCK.cores.oh_my_keymint.installed,
      'daemon=running',
      'injector=running',
      'keyboxPath=' + kb.path,
      'keyboxSha=' + kb.sha256,
      'keyboxAlg=' + kb.algos,
      'keyboxDeviceId=' + kb.deviceId,
      'keyboxEntries=' + kb.entries,
      'keyboxRestartPending=0',
      '[ksu]',
      'featuresSupported=' + ksu.featuresSupported,
      'features=' + ksu.features,
      'selinuxHide=' + ksu.selinuxHide,
      'sulog=' + ksu.sulog,
      'adbRoot=' + ksu.adbRoot,
      'kernelUmount=' + ksu.kernelUmount,
      '[wireless]',
      'adbWifi=' + wl.adbWifi,
      'adbEnabled=' + wl.adbEnabled,
      'usbDebug=' + wl.usbDebug
    ].join('\n');
  }

  function mockDetectOut() {
    var out = ['[installed]'];
    MOCK.detectInstalled.forEach(function (r) { out.push('- ' + r.join('|')); });
    out.push('[missing]');
    MOCK.detectMissing.forEach(function (r) { out.push('- ' + r.join('|')); });
    out.push('[summary]');
    out.push('installed=' + MOCK.detectInstalled.length);
    out.push('total=' + (MOCK.detectInstalled.length + MOCK.detectMissing.length));
    return out.join('\n');
  }

  function mockKeyboxOut() {
    var k = MOCK.keybox, b = MOCK.builtinKeybox;
    return [
      '[keybox]',
      'path=' + k.path,
      'exists=' + k.exists,
      'size=' + k.size,
      'sha256=' + k.sha256,
      'deviceId=' + k.deviceId,
      'algos=' + k.algos,
      'entries=' + k.entries,
      'certs=' + k.certs,
      'mtime=' + k.mtime,
      '[builtin]',
      'path=' + b.path,
      'size=' + b.size,
      'sha256=' + b.sha256,
      'deviceId=' + b.deviceId,
      'algos=' + b.algos,
      'entries=' + b.entries
    ].join('\n');
  }

  function mockLogOut(n) {
    var lines = MOCK.logs.slice(-(n || 60));
    var out = ['[log]', 'path=/data/adb/oneclickhide/log/run.log', 'size=' + (40000 + MOCK.logs.length * 97)];
    lines.forEach(function (l) { out.push('- ' + l); });
    return out.join('\n');
  }

  function mockSelfcheckOut() {
    var items = [
      ['env', 'Root 环境', 'pass', 'KernelSU 1.0.7 · Android 15 · arm64'],
      ['zygisk', 'Zygisk Next', 'pass', 'Zygisk 已启用，内存方式 anonymous'],
      ['hma', 'HMA-OSS 应用列表隐藏', 'pass', 'workMode=1 · 12 个目标 · 热重载正常'],
      ['lsposed', 'LSPosed', 'pass', '已启用 · 2.2.1（可升级 2.2.2）'],
      ['omk', 'OhMyKeymint', 'pass', 'daemon/injector 运行中 · keybox 已接管'],
      ['detector', '检测软件覆盖', 'warn', '已装 4/6 检测软件，2 个未纳入目标'],
      ['keybox', 'Keybox 完整性', 'warn', 'DEVICEID 与内置证书一致；部分检测会比对证书链'],
      ['selinux', 'SELinux 痕迹', 'warn', '建议开启 KernelSU selinux_hide（需重启）']
    ];
    var out = [];
    items.forEach(function (it) {
      out.push('[item]');
      out.push('id=' + it[0]);
      out.push('name=' + it[1]);
      out.push('status=' + it[2]);
      out.push('detail=' + it[3]);
    });
    out.push('[summary]');
    out.push('pass=5');
    out.push('warn=3');
    out.push('fail=0');
    out.push('score=86');
    return out.join('\n');
  }

  function mockConfigGetOut() { return mockConfigText(); }

  function mockFilesOut(args) {
    var dir = args[1] || '';
    var ext = (args[2] || '').toLowerCase();
    var rows = [];
    if (dir.indexOf('一键隐藏') >= 0) {
      rows = [
        ['config-20261128-1930.json', '2480', '1795831002'],
        ['log-20261128-1947.txt', '48213', '1795831980'],
        ['config-20261128-2012.json', '2604', '1795833320']
      ];
    } else {
      rows = [
        ['keybox.xml', '5744', '1795829500'],
        ['keybox (1).xml', '5744', '1795829640'],
        ['dsh_keybox_backup.xml', '5744', '1795830400']
      ];
    }
    var out = ['[files]'];
    rows.forEach(function (r) {
      if (ext && r[0].toLowerCase().lastIndexOf('.' + ext) !== r[0].length - ext.length - 1) return;
      out.push('- ' + r.join('|'));
    });
    return out.join('\n');
  }

  function mockBackupsOut() {
    return [
      '[backups]',
      '- 20261128-201210_manual|1795833130|148',
      '- 20261128-194105_hma|1795832465|96',
      '- 20261128-194211_keybox|1795832531|72',
      '[meta]',
      'count=3'
    ].join('\n');
  }

  function mockReadPath(path) {
    var extra = {
      '/data/adb/oneclickhide/state.ini': [
        'pendingReboot=' + MOCK.pendingReboot,
        'installedCores=zygisksu,hma_oss_zygisk,zygisk_lsposed,oh_my_keymint',
        'lastApplyHma=2026-11-28T19:41:06',
        'lastInstall=2026-11-28T19:10:44',
        'lastBackup=2026-11-28T19:41:05'
      ].join('\n') + '\n',
      '/data/adb/omk/state.ini': 'injector=running\nmode=zygisk\nrestartPending=0\n',
      '/data/misc/keystore/omk/injector.toml': [
        '[injector]',
        'enabled = true',
        'mode = "zygisk"',
        'restart_delay_ms = 1500',
        'keybox_path = "/data/misc/keystore/omk/keybox.xml"',
        '',
        '[logging]',
        'level = "info"',
        'max_size_kb = 512'
      ].join('\n') + '\n',
      '/data/misc/keystore/omk/omk.toml': [
        '[keymint]',
        'mode = "fake"',
        'prop_mode = "hide"',
        '',
        '[props]',
        'ro.boot.verifiedbootstate = "green"',
        'ro.boot.flash.locked = "1"'
      ].join('\n') + '\n',
      '/sdcard/Download/keybox.xml': '<?xml version="1.0" encoding="UTF-8"?>\n<AndroidAttestation>\n  <Keybox>\n    <PrivateKey>MOCK·演示用占位</PrivateKey>\n    <Certificate>MOCK CERT</Certificate>\n  </Keybox>\n</AndroidAttestation>\n'
    };
    if (extra[path] !== undefined) return extra[path];
    return '';
  }

  function mockFilesListing(path) {
    if (path.indexOf('Download') >= 0 && path.indexOf('一键隐藏') < 0) return ['keybox.xml', 'keybox (1).xml', 'dsh_keybox_backup.xml'];
    if (path.indexOf('一键隐藏') >= 0) return ['config-20261128-1930.json', 'log-20261128-1947.txt', 'config-20261128-2012.json'];
    if (path.indexOf('backups') >= 0) return ['20261128-201210_manual', '20261128-194105_hma', '20261128-194211_keybox'];
    return [];
  }

  /* ---------- mock 后台任务（安装流程） ---------- */
  function mockJobId() {
    var d = new Date();
    MOCK.jobSeq = (MOCK.jobSeq || 0) + 1;
    return '2026' + pad2(d.getMonth() + 1) + pad2(d.getDate()) + '-' + pad2(d.getHours()) + pad2(d.getMinutes()) + pad2(d.getSeconds()) + '-m' + MOCK.jobSeq;
  }

  function mockBuildInstallScript(ids) {
    var script = [];
    script.push('[' + '2026-11-28 20:55:00' + '] [INFO] install: 目标 ' + ids.length + ' 个组件（按 ZN → HMA → LSPosed → OMK 顺序）');
    ids.forEach(function (id, i) {
      var c = coreById(id) || { name: id };
      var d = MOCK.cores[id];
      var idx = CORES.map(function (x) { return x.id; }).indexOf(id);
      script.push('STEP|' + (idx + 1) + '|running|' + c.name);
      if (d && d.installed === '1' && d.update !== '1') {
        script.push('[INFO] ' + id + ': 已安装 v' + d.version + '，与内置版本一致，跳过');
        script.push('STEP|' + (idx + 1) + '|skip|' + c.name);
      } else {
        script.push('[INFO] ' + id + ': 开始安装 zips/' + id + '.zip');
        script.push('[INFO] ' + id + ': ksud module install 完成（模拟）');
        script.push('STEP|' + (idx + 1) + '|done|' + c.name);
      }
    });
    script.push('STEP|0|done|完成');
    script.push('[INFO] 安装完成：1 更新 · 3 跳过 · 0 失败 · pendingReboot=1');
    script.push('[INFO] 所有更改将在重启后生效');
    return script;
  }

  function mockAdvanceJob() {
    var job = MOCK.job;
    if (!job || job.state !== 'running') return;
    job.pos = Math.min(job.pos + 2, job.script.length);
    job.lines = job.script.slice(0, job.pos);
    if (job.pos >= job.script.length) {
      job.state = 'done';
      job.code = '0';
      if (job.timer) { clearInterval(job.timer); job.timer = null; }
      mockInstallEffects();
    }
  }

  function mockInstallEffects() {
    var lsp = MOCK.cores.zygisk_lsposed;
    if (lsp.update === '1') {
      lsp.version = lsp.bundled;
      lsp.code = lsp.bcode;
      lsp.update = '0';
      mockAddLog('INFO', 'install: zygisk_lsposed 已升级到 ' + lsp.version + '，等待重启生效');
    }
    MOCK.pendingReboot = '1';
    mockAddLog('INFO', 'install: 安装任务结束，pendingReboot=1');
  }

  function mockStartJob(action, args) {
    if (MOCK.job && MOCK.job.timer) { clearInterval(MOCK.job.timer); MOCK.job.timer = null; }
    var ids = [];
    if (action === 'all') ids = CORES.map(function (c) { return c.id; });
    else if (CORE_MAP[action]) ids = [action];
    else ids = CORES.map(function (c) { return c.id; });
    var job = {
      id: mockJobId(),
      state: 'running',
      code: '0',
      cmd: 'install ' + [action].concat(args || []).join(' '),
      script: mockBuildInstallScript(ids),
      lines: [],
      pos: 0,
      timer: null
    };
    MOCK.job = job;
    job.timer = setInterval(mockAdvanceJob, 520);
    return job;
  }

  function mockExec(cmd, timeoutMs) {
    var delay = demo.simDelay ? 260 + Math.random() * 420 : 15 + Math.random() * 45;
    return new Promise(function (resolve) {
      setTimeout(function () {
        try { resolve(mockRun(cmd)); }
        catch (e) { resolve(mockFail(90, 'mock 解析失败: ' + (e && e.message))); }
      }, delay);
    });
  }

  function mockTokens(cmd) {
    var rest = String(cmd || '').trim();
    var prefix = 'sh ' + LX;
    if (rest.indexOf(prefix) === 0) rest = rest.slice(prefix.length).trim();
    var re = /"([^"]*)"|'([^']*)'|(\S+)/g, out = [], m;
    while ((m = re.exec(rest))) out.push(m[1] !== undefined ? m[1] : (m[2] !== undefined ? m[2] : m[3]));
    return out;
  }

  function mockRun(cmd) {
    var t = mockTokens(cmd);
    var head = t[0] || '';
    var sub = t[1] || '';

    if (head === 'env') return mockOk(mockEnvOut());
    if (head === 'cores') return mockOk(mockCoresOut());
    if (head === 'hide') return mockOk(mockHideOut());
    if (head === 'detect') return mockOk(mockDetectOut());
    if (head === 'apps') return mockOk(MOCK.apps.join('\n'));
    if (head === 'targets') return mockOk('[hmaTargets]\n' + MOCK.targets.map(function (p) { return '- ' + p; }).join('\n'));
    if (head === 'keybox') return mockOk(mockKeyboxOut());
    if (head === 'backups') return mockOk(mockBackupsOut());
    if (head === 'files') return mockOk(mockFilesOut(t));
    if (head === 'log') return mockOk(mockLogOut(toInt(sub, 60)));
    if (head === 'selfcheck') return mockOk(mockSelfcheckOut());
    if (head === 'config-get') return mockOk(mockConfigGetOut());
    if (head === 'init') { mockAddLog('INFO', 'init: 状态目录与默认配置已就绪（幂等）'); return mockOk('LOG|init ok\n'); }

    if (head === 'b64-read') {
      var p = sub;
      var content = mockReadPath(p);
      if (p.indexOf('/data/adb/oneclickhide/hma_last.json') >= 0) content = JSON.stringify(MOCK.hmaConfig, null, 2);
      return mockOk(b64encode(content));
    }
    if (head === 'b64-write') {
      var wp = t[1], wb = t[2] || '';
      if (wp.indexOf('hma_last.json') >= 0) {
        try { MOCK.hmaConfig = JSON.parse(b64decode(wb)); } catch (e) { return mockFail(20, 'hma_last.json 解析失败'); }
      }
      if (wp.indexOf('targets.txt') >= 0) {
        try {
          var txt = b64decode(wb);
          MOCK.targets = txt.split(/\r?\n/).map(function (x) { return x.trim(); }).filter(Boolean);
        } catch (e) { /* ignore */ }
      }
      if (wp.indexOf('keybox') >= 0) { /* 演示模式仅记录 */ }
      mockAddLog('INFO', 'b64-write: ' + wp + '（' + b64decode(wb).length + ' 字节）');
      return mockOk('LOG|写入 ' + wp + '\n');
    }
    if (head === 'hma') {
      if (sub === 'dump') return mockOk(b64encode(JSON.stringify(MOCK.hmaConfig, null, 2)));
      if (sub === 'apply') {
        var n = 0;
        try { n = Object.keys(MOCK.hmaConfig.scope || {}).length; } catch (e) { n = 0; }
        MOCK.hmaAppliedTargets = n;
        mockAddLog('INFO', 'hma apply: 已写入 ' + n + ' 个目标 scope，热重载完成');
        return mockOk([
          '[hmaApply]',
          'mode=1',
          'reloaded=1',
          'dataDir=/data/misc/hide_my_applist_ab12cd34ef56gh78',
          'targets=' + n
        ].join('\n') + '\nLOG|hma apply ok\n');
      }
      return mockFail(11, '未知 hma 子命令: ' + sub);
    }
    if (head === 'zn') {
      if (sub === 'set') {
        var key = t[2], val = t[3];
        if (key === 'memory') MOCK.zn.memory = val;
        else if (key === 'linker') MOCK.zn.linker = val;
        else if (key === 'klog') MOCK.zn.klog = val;
        else if (key === 'enforce') MOCK.zn.enforce = val;
        else if (key === 'denylist') MOCK.zn.policy = val;
        else return mockFail(12, '非法 zn 参数: ' + key);
        mockAddLog('INFO', 'zn set ' + key + ' ' + val + ' -> OK');
        return mockOk('LOG|zn set ok\n');
      }
      return mockFail(13, 'zn 用法错误');
    }
    if (head === 'omk') {
      if (sub === 'keybox') {
        var p2 = t[2];
        if (!p2) return mockFail(14, '缺少 keybox 参数');
        MOCK.keybox.mtime = '2026-11-28T20:55:12';
        mockAddLog('INFO', 'omk keybox: 校验通过并写入（备份旧文件），触发 keymint 重启');
        return mockOk('[omkKeybox]\npath=' + MOCK.keybox.path + '\nsha256=' + MOCK.keybox.sha256 + '\ndeviceId=' + MOCK.keybox.deviceId + '\nrestart=1\nLOG|keybox 已更新\n');
      }
      if (sub === 'restart') {
        mockAddLog('INFO', 'omk restart: touch restart.all，keymint/injector 数秒后重启');
        return mockOk('LOG|omk restart 已触发\n');
      }
      if (sub === 'injector-get') {
        var toml = mockReadPath('/data/misc/keystore/omk/injector.toml');
        return mockOk('[injector]\npath=/data/misc/keystore/omk/injector.toml\ndata=' + b64encode(toml) + '\n');
      }
      if (sub === 'config-get') {
        var cfg = mockReadPath('/data/misc/keystore/omk/omk.toml');
        return mockOk('[config]\npath=/data/misc/keystore/omk/omk.toml\ndata=' + b64encode(cfg) + '\n');
      }
      return mockFail(15, '未知 omk 子命令: ' + sub);
    }
    if (head === 'ksu') {
      if (sub === 'feature') {
        var fid = t[2], fval = t[3];
        if (fid === 'selinux_hide') MOCK.ksu.selinuxHide = fval;
        else if (fid === 'sulog') MOCK.ksu.sulog = fval;
        else if (fid === 'adb_root') MOCK.ksu.adbRoot = fval;
        mockAddLog('INFO', 'ksu feature ' + fid + ' ' + fval + ' -> OK（重启后生效）');
        return mockOk('LOG|ksu feature ok\n');
      }
      return mockFail(16, '未知 ksu 子命令');
    }
    if (head === 'wireless') {
      var wv = t[1];
      MOCK.wireless.adbWifi = wv === '0' ? '0' : '1';
      mockAddLog('INFO', 'wireless: adb_wifi_enabled=' + MOCK.wireless.adbWifi);
      return mockOk('LOG|wireless ok\n');
    }
    if (head === 'autoapply') { MOCK.autoApply = t[1] === 'on' ? '1' : '0'; return mockOk('LOG|autoapply updated\n'); }
    if (head === 'profile') { MOCK.profile = t[1] || 'recommended'; return mockOk('LOG|profile updated\n'); }
    if (head === 'targets-set') {
      var list = String(t[1] || '').split(',').filter(Boolean);
      MOCK.configTargets = list.join(',');
      return mockOk('LOG|targets-set ' + list.length + '\n');
    }
    if (head === 'presets-set') { MOCK.presets = t[1] || ''; return mockOk('LOG|presets-set ok\n'); }
    if (head === 'extras-set') { MOCK.extras = t[1] || ''; return mockOk('LOG|extras-set ok\n'); }
    if (head === 'keybox-builtin' || (head === 'omk' && sub === 'keybox-builtin')) return mockOk('LOG|keybox builtin ok\n');
    if (head === 'open') {
      var target = sub || t[1] || '';
      mockAddLog('INFO', 'open: ' + target + ' -> am start 成功');
      return mockOk('LOG|open ' + target + '\n');
    }
    if (head === 'backup') {
      mockAddLog('INFO', 'backup: 打包 config/state/hma_last/HMA 配置/OMK/keybox/logs 完成');
      return mockOk('[backup]\nid=20261128-205512_manual\nLOG|备份完成\n');
    }
    if (head === 'restore') {
      mockAddLog('WARN', 'restore: 从备份恢复（恢复前已自动再备份一次）');
      return mockOk('LOG|restore ' + (sub || '') + ' ok\n');
    }
    if (head === 'export') {
      return mockOk('[export]\npath=/sdcard/Download/一键隐藏/config-20261128-205512.json\nLOG|导出完成\n');
    }
    if (head === 'import') {
      mockAddLog('INFO', 'import: 已校验并导入配置包');
      return mockOk('LOG|import ok\n');
    }
    if (head === 'logclear') {
      MOCK.logs = [MOCK.logs[MOCK.logs.length - 1] || '[' + '2026-11-28 20:55:00' + '] [INFO] 日志已清空'];
      return mockOk('LOG|日志已清空（旧日志已备份）\n');
    }
    if (head === 'logexport') {
      return mockOk('[export]\npath=/sdcard/Download/一键隐藏/log-20261128-205512.txt\nLOG|日志已导出\n');
    }
    if (head === 'reboot') {
      mockAddLog('INFO', 'reboot: 收到 UI 重启请求（演示模式不会真的重启）');
      return mockOk('LOG|reboot\n');
    }
    if (head === 'jobs-clear') {
      if (MOCK.job && MOCK.job.timer) { clearInterval(MOCK.job.timer); MOCK.job.timer = null; }
      MOCK.job = null;
      return mockOk('LOG|任务记录已清空\n');
    }
    if (head === 'job') {
      var op = t[1] || '';
      if (op === 'start') {
        var act = t[2] || 'all', jargs = t.slice(3);
        var jj = mockStartJob(act, jargs);
        return mockOk('[job]\nid=' + jj.id + '\nstate=started\n');
      }
      if (op === 'status') {
        var id = t[2];
        if (!MOCK.job || MOCK.job.id !== id) return mockFail(40, '任务不存在: ' + id);
        var jb = MOCK.job;
        return mockOk('[jobStatus]\nid=' + jb.id + '\nstate=' + jb.state + '\ncode=' + jb.code + '\nlines=' + jb.lines.length + '\ncmd=' + jb.cmd + '\n');
      }
      if (op === 'log') {
        var lid = t[2], off = toInt(t[3], 0);
        if (!MOCK.job || MOCK.job.id !== lid) return mockFail(40, '任务不存在: ' + lid);
        var lines = MOCK.job.lines.slice(off);
        var out2 = ['[jobLog]', 'next=' + MOCK.job.lines.length];
        lines.forEach(function (l) { out2.push('- ' + l); });
        return mockOk(out2.join('\n'));
      }
      return mockFail(41, '未知 job 子命令: ' + op);
    }

    /* 兼容旧写法：job-status / job-log */
    if (head === 'job-status' || head === 'job-log') {
      var mapped = head === 'job-status' ? 'status' : 'log';
      var fake = 'job ' + mapped + ' ' + t.slice(1).join(' ');
      return mockRun('sh ' + LX + ' ' + fake);
    }
    return mockFail(99, '演示模式未覆盖命令: ' + (head || '(空)'));
  }

  /* =========================================================
   * 5. 视觉反馈：toast / modal / 确认框 / loading
   * ========================================================= */

  var lastErrorText = '';

  function toast(msg, type) {
    var host = $('#toastHost');
    if (!host) return;
    while (host.children.length >= 3) host.removeChild(host.firstChild);
    var t = el('div', 'toast toast-' + (type || 'info'));
    var ico = type === 'ok' ? 'i-check' : (type === 'bad' ? 'i-warn' : 'i-info');
    var wrap = el('span');
    wrap.innerHTML = icon(ico);
    t.appendChild(wrap.firstChild);
    t.appendChild(el('span', '', msg));
    host.appendChild(t);
    setTimeout(function () {
      if (!t.parentNode) return;
      t.classList.add('is-out');
      setTimeout(function () { if (t.parentNode) t.parentNode.removeChild(t); }, 200);
    }, 2600);
  }

  function setLoading(btn, on) {
    if (!btn) return;
    btn.classList.toggle('is-loading', !!on);
    if (on) { btn.disabled = true; btn.setAttribute('aria-busy', 'true'); }
    else { btn.disabled = false; btn.removeAttribute('aria-busy'); }
  }

  function openModal(opts) {
    var host = $('#modalHost');
    if (!host) return null;
    var buttons = (opts.buttons || []).map(function (b) {
      return '<button type="button" class="btn ' + (b.variant || 'btn-ghost') + '" data-act="' + esc(b.act || 'modal-close') + '"' +
        (b.arg != null ? ' data-arg="' + esc(b.arg) + '"' : '') + '>' +
        (b.icon ? icon(b.icon) : '') + '<span>' + esc(b.label || '') + '</span></button>';
    }).join('');
    var cardCls = 'modal-card ' + (opts.sheet ? '' : 'center');
    host.hidden = false;
    host.innerHTML = '<div class="modal-overlay" data-act="modal-close-bg"></div>' +
      '<div class="' + cardCls + '" role="dialog" aria-modal="true" aria-label="' + esc(opts.title || '对话框') + '">' +
      '<div class="modal-head">' +
      '<div class="modal-title">' + (opts.icon ? icon(opts.icon, opts.iconBad ? 'bad' : '') : '') + '<span>' + esc(opts.title || '') + '</span></div>' +
      '<button type="button" class="icon-btn modal-close" data-act="modal-close" aria-label="关闭">' + icon('i-x') + '</button>' +
      '</div>' +
      '<div class="modal-body">' + (opts.body || '') + '</div>' +
      (buttons ? '<div class="modal-foot">' + buttons + '</div>' : '') +
      '</div>';
    if (opts.onMount) setTimeout(function () { try { opts.onMount(host); } catch (e) { /* ignore */ } }, 0);
    return host;
  }

  function closeModal(result) {
    var host = $('#modalHost');
    if (host) { host.hidden = true; host.innerHTML = ''; }
    var resolve = modalResolve;
    modalResolve = null;
    if (resolve) resolve(!!result);
  }

  /** 返回 Promise<boolean> 的确认框；危险操作必须走这里 */
  function confirmDialog(opts) {
    return new Promise(function (resolve) {
      modalSeq += 1;
      modalResolve = resolve;
      openModal({
        title: opts.title || '确认操作',
        icon: 'i-warn',
        iconBad: true,
        body: '<p class="modal-text">' + (opts.body || '') + '</p>' +
          (opts.risk ? '<div class="risk-note">' + icon('i-warn') + '<span>' + opts.risk + '</span></div>' : ''),
        buttons: [
          { label: opts.cancelLabel || '取消', act: 'modal-cancel', variant: 'btn-ghost' },
          { label: opts.confirmLabel || '确认', act: 'modal-ok', variant: opts.danger === false ? 'btn-primary' : 'btn-danger', icon: opts.danger === false ? 'i-check' : 'i-warn' }
        ]
      });
    });
  }

  function showErrorModal(title, err, cmd, extra) {
    var msg = (err && err.message) ? err.message : String(err || '未知错误');
    var tail = extra || (err && err.tail) || '';
    lastErrorText = [title || '操作失败', msg, cmd || '', tail].filter(Boolean).join('\n');
    openModal({
      title: title || '操作失败',
      icon: 'i-warn',
      iconBad: true,
      body: '<p class="modal-text">' + esc(msg) + '</p>' +
        (cmd ? '<div class="modal-cmd"><code>' + esc(cmd) + '</code></div>' : '') +
        (tail ? '<pre class="modal-pre">' + esc(tail) + '</pre>' : ''),
      buttons: [
        { label: '复制错误信息', act: 'copy-error', variant: 'btn-ghost', icon: 'i-copy' },
        { label: '关闭', act: 'modal-close', variant: 'btn-primary', icon: 'i-check' }
      ]
    });
  }

  function openSheet(opts) {
    return openModal({
      title: opts.title,
      icon: opts.icon || 'i-list',
      sheet: true,
      body: opts.body || '',
      buttons: opts.buttons || [],
      onMount: opts.onMount
    });
  }

  /* =========================================================
   * 6. 全局 store 刷新 / 页面路由 / 横幅 / 顶栏
   * ========================================================= */

  var PAGE_RENDER = {};

  var REFRESH_SPECS = [
    { key: 'env', cmd: 'env', label: '运行环境', parse: parseEnv },
    { key: 'cores', cmd: 'cores', label: '组件状态', parse: parseCores },
    { key: 'hide', cmd: 'hide', label: '隐藏状态', parse: parseHide },
    { key: 'detect', cmd: 'detect', label: '检测软件', parse: parseDetect },
    { key: 'apps', cmd: 'apps', label: '应用列表', parse: parseApps },
    { key: 'keybox', cmd: 'keybox', label: 'Keybox', parse: parseKeybox },
    { key: 'targets', cmd: 'targets', label: 'HMA 目标', parse: parseTargets },
    { key: 'log', cmd: 'log 60', label: '日志', parse: parseLog },
    { key: 'selfcheck', cmd: 'selfcheck', label: '自检', parse: parseSelfcheck },
    { key: 'config', cmd: 'config-get', label: '配置', parse: function (out) { return { raw: out, ini: parseIni(out) }; } }
  ];

  var refreshInFlight = null;

  function refreshAll(opts) {
    opts = opts || {};
    if (refreshInFlight) return refreshInFlight;
    var btn = $('#refreshBtn');
    if (btn && !opts.silent) btn.classList.add('is-loading');
    var tasks = REFRESH_SPECS.map(function (spec) {
      return lx(spec.cmd).then(function (res) {
        if (res.errno !== 0) return { key: spec.key, label: spec.label, error: errText(res) };
        try { return { key: spec.key, label: spec.label, value: spec.parse(res.stdout) }; }
        catch (e) { return { key: spec.key, label: spec.label, error: '数据解析失败：' + e.message }; }
      }, function (e) {
        return { key: spec.key, label: spec.label, error: (e && e.message) || '命令无法执行' };
      });
    });
    refreshInFlight = Promise.all(tasks).then(function (results) {
      var errors = [];
      results.forEach(function (r) {
        if (r.error) { errors.push(r); return; }
        if (r.key === 'env') store.env = r.value;
        else if (r.key === 'cores') store.cores = r.value;
        else if (r.key === 'hide') store.hide = r.value;
        else if (r.key === 'detect') store.detect = r.value;
        else if (r.key === 'apps') store.apps = r.value;
        else if (r.key === 'keybox') store.keybox = r.value;
        else if (r.key === 'targets') store.targets = r.value;
        else if (r.key === 'log') { store.logs = r.value.lines; store.logMeta = r.value.meta; }
        else if (r.key === 'selfcheck') store.selfcheck = r.value;
        else if (r.key === 'config') { store.configRaw = r.value.raw; store.config = r.value.ini; }
      });
      store.errors = errors;
      store.loaded = true;
      store.lastRefresh = Date.now();
      ui.ready = true;
      if (!ui.hmaDirty) syncUiFromConfig();
      updateHeader();
      updateBanners();
      renderPage();
      return store;
    }).catch(function (e) {
      store.errors = [{ key: 'refresh', label: '刷新', error: (e && e.message) || '未知错误' }];
      store.loaded = true;
      ui.ready = true;
      updateBanners();
      renderPage();
      return store;
    }).then(function (s) {
      refreshInFlight = null;
      if (btn) btn.classList.remove('is-loading');
      document.dispatchEvent(new CustomEvent('lx-refreshed'));
      return s;
    });
    return refreshInFlight;
  }

  function syncUiFromConfig() {
    var cfg = store.config || {};
    if (!Object.keys(cfg).length) return;
    var presets = splitCsv(cfg.presets);
    ui.presets = presets.length ? presets : ['root_apps', 'detector_apps', 'xposed', 'sus_apps'];
    ui.extras = splitCsv(cfg.extras);
    var targets = splitCsv(cfg.targets);
    if (targets.length) { ui.targetMode = 'custom'; ui.customTargets = targets; }
    else { ui.targetMode = 'detector'; ui.customTargets = []; }
    ui.hideInstallSource = cfg.hideInstallSource !== '0';
    ui.devOptions = splitCsv(cfg.settingsPresets).indexOf('dev_options') >= 0;
    ui.fromConfig = true;
  }

  function fetchLogs(limit) {
    return lx('log ' + (limit || 80)).then(function (res) {
      if (res.errno !== 0) throw new Error(errText(res));
      var p = parseLog(res.stdout);
      store.logs = p.lines;
      store.logMeta = p.meta;
      paintLogList();
      return p;
    });
  }

  function paintLogList() {
    var box = $('#logListBox');
    if (!box) return;
    box.innerHTML = renderLogLines();
    box.scrollTop = box.scrollHeight;
  }

  function logLevel(line) {
    if (/\[ERROR\]/i.test(line) || /\[FATAL\]/i.test(line)) return 'error';
    if (/\[WARN\]/i.test(line) || /\[WARNING\]/i.test(line)) return 'warn';
    if (/\[INFO\]/i.test(line) || /\[DEBUG\]/i.test(line)) return 'info';
    return 'raw';
  }

  function renderLogLines() {
    var logs = store.logs || [];
    if (!logs.length) {
      return '<div class="empty"><div class="empty-ico">' + icon('i-terminal') + '</div><div class="empty-text">暂无日志。执行一次操作或点「刷新」后这里会出现 run.log 的尾部内容。</div></div>';
    }
    var filter = ui.logFilter;
    var rows = logs.filter(function (l) {
      if (filter === 'all') return true;
      return logLevel(l) === filter;
    });
    if (!rows.length) {
      return '<div class="empty"><div class="empty-ico">' + icon('i-search') + '</div><div class="empty-text">当前过滤条件下没有日志。</div></div>';
    }
    return rows.slice(-160).map(function (line) {
      return '<div class="log-line lvl-' + logLevel(line) + '">' + esc(line) + '</div>';
    }).join('');
  }

  /* ---------- 页面路由 ---------- */
  function validPage(id) {
    for (var i = 0; i < PAGES.length; i++) if (PAGES[i].id === id) return true;
    return false;
  }

  function navTo(page) {
    if (!validPage(page)) return;
    ui.page = page;
    var main = $('#main');
    if (main) main.scrollTop = 0;
    renderPage();
    stopLogTimer();
    startLogTimer();
    try {
      if (window.history && window.history.replaceState) window.history.replaceState(null, '', '#' + page);
    } catch (e) { /* file:// 下忽略 */ }
  }

  function updateNav() {
    $$('#nav .nav-item').forEach(function (btn) {
      var on = btn.getAttribute('data-nav') === ui.page;
      btn.classList.toggle('is-active', on);
      if (on) btn.setAttribute('aria-current', 'page');
      else btn.removeAttribute('aria-current');
    });
  }

  function renderPage() {
    var host = $('#pageHost');
    if (!host) return;
    var fn = PAGE_RENDER[ui.page] || PAGE_RENDER.overview;
    var html;
    try { html = fn ? fn() : ''; } catch (e) {
      html = '<div class="card"><div class="empty"><div class="empty-ico">' + icon('i-warn') + '</div><div class="empty-text">页面渲染失败：' + esc(e.message) + '</div></div></div>';
    }
    host.innerHTML = '<div class="page" data-page="' + esc(ui.page) + '">' + html + '</div>';
    afterRender(host);
    updateNav();
    updateBanners();
  }

  function afterRender(root) {
    $$('[data-ring]', root || document).forEach(paintRing);
    if (ui.job) {
      ui.job.rendered = (ui.job.lines || []).length;
      var lg = $('#jobLog');
      if (lg) lg.scrollTop = lg.scrollHeight;
    }
  }

  function paintRing(node) {
    var score = clamp(toInt(node.getAttribute('data-score'), 0), 0, 100);
    var cls = scoreClass(score);
    node.classList.remove('is-ok', 'is-warn', 'is-bad');
    node.classList.add(cls);
    var bar = node.querySelector('.ring-bar');
    if (!bar) return;
    var C = 326.73;
    bar.style.strokeDashoffset = String(C);
    var target = C * (1 - score / 100);
    requestAnimationFrame(function () {
      requestAnimationFrame(function () { bar.style.strokeDashoffset = String(target); });
    });
  }

  function ringHtml(score, opts) {
    opts = opts || {};
    var s = clamp(toInt(score, 0), 0, 100);
    return '<div class="ring ' + scoreClass(s) + (opts.mini ? ' mini-ring' : '') + '" data-ring="1" data-score="' + s + '" role="img" aria-label="' + esc((opts.label || '隐藏评分') + ' ' + s + ' 分') + '">' +
      '<svg class="ring-svg" viewBox="0 0 120 120" aria-hidden="true">' +
      '<circle class="ring-track" cx="60" cy="60" r="52"></circle>' +
      '<circle class="ring-bar" cx="60" cy="60" r="52"></circle>' +
      '</svg>' +
      '<div class="ring-center"><span class="ring-num">' + s + '</span><span class="ring-label">' + esc(opts.label || '隐藏评分') + '</span></div>' +
      '</div>';
  }

  /* ---------- 顶栏 ---------- */
  function updateHeader() {
    var env = store.env || {};
    var chip = $('#deviceChip');
    if (chip) {
      var txt = (env.android ? 'Android ' + env.android : '环境未知') + ' · ' + (env.arch || '—');
      chip.textContent = txt;
      chip.title = [env.device, env.model, env.root].filter(Boolean).join(' / ');
    }
    applyTheme();
  }

  function applyTheme() {
    document.documentElement.setAttribute('data-theme', ui.theme);
    var btn = $('#themeBtn');
    if (btn) btn.innerHTML = icon(ui.theme === 'dark' ? 'i-moon' : 'i-sun');
    var meta = document.querySelector('meta[name="theme-color"]');
    if (meta) meta.setAttribute('content', ui.theme === 'dark' ? '#060913' : '#eef1f8');
  }

  function initTheme() {
    var saved = '';
    try { saved = localStorage.getItem(THEME_KEY) || ''; } catch (e) { saved = ''; }
    ui.theme = (saved === 'light' || saved === 'dark') ? saved : 'dark';
    applyTheme();
  }

  function toggleTheme() {
    ui.theme = ui.theme === 'dark' ? 'light' : 'dark';
    try { localStorage.setItem(THEME_KEY, ui.theme); } catch (e) { /* ignore */ }
    applyTheme();
    toast('已切换' + (ui.theme === 'dark' ? '暗色' : '浅色') + '主题', 'info');
  }

  /* ---------- 横幅 ---------- */
  function rebootReasons() {
    var reasons = [];
    if (store.hide && isOn(store.hide.omk.keyboxRestartPending)) reasons.push('keybox 变更等待 keymint 重启');
    CORES.forEach(function (c) {
      var d = store.cores[c.id];
      if (d && isOn(d.needsReboot)) reasons.push(c.name + ' 待重启');
    });
    if (!reasons.length && pendingReboot()) reasons.push('安装 / 配置变更已写入，等待重启后生效');
    return reasons;
  }

  function updateBanners() {
    var host = $('#banners');
    if (!host) return;
    var html = '';
    if (demo.on) {
      html += '<div class="banner banner-info banner-demo">' +
        '<div class="banner-ico">' + icon('i-spark') + '</div>' +
        '<div class="banner-body"><div class="banner-title">演示模式 · 仅界面预览</div>' +
        '<div class="banner-sub">' + esc(demo.reason || '未检测到 window.ksu') + '，写操作不会真正执行。</div></div>' +
        '<div class="banner-actions"><button class="btn btn-sm ' + (demo.simDelay ? 'btn-primary' : 'btn-ghost') + '" type="button" data-act="demo-delay">' + (demo.simDelay ? '延迟已开' : '模拟延迟') + '</button></div>' +
        '</div>';
    }
    if (pendingReboot()) {
      html += '<div class="banner banner-warn">' +
        '<div class="banner-ico">' + icon('i-power') + '</div>' +
        '<div class="banner-body"><div class="banner-title">有更改等待重启后生效</div>' +
        '<div class="banner-sub">' + esc(rebootReasons().join(' · ') || '重启后生效') + '</div></div>' +
        '<div class="banner-actions"><button class="btn btn-sm btn-danger" type="button" data-act="reboot">重启</button></div>' +
        '</div>';
    }
    if (store.env && store.env.root === 'unknown') {
      html += '<div class="banner banner-bad">' +
        '<div class="banner-ico">' + icon('i-warn') + '</div>' +
        '<div class="banner-body"><div class="banner-title">未识别到 Root 实现</div>' +
        '<div class="banner-sub">部分功能需要 KernelSU / Magisk / APatch 环境。若在管理器内打开仍如此，请检查模块是否已启用。</div></div>' +
        '</div>';
    }
    if (store.errors && store.errors.length) {
      html += '<div class="banner banner-bad">' +
        '<div class="banner-ico">' + icon('i-warn') + '</div>' +
        '<div class="banner-body"><div class="banner-title">部分数据获取失败（' + store.errors.length + ' 项）</div>' +
        '<div class="banner-sub">' + esc(store.errors.map(function (e) { return e.label || e.key; }).join(' · ')) + ' · 已降级显示可用部分</div></div>' +
        '<div class="banner-actions"><button class="btn btn-sm btn-ghost" type="button" data-act="show-errors">详情</button></div>' +
        '</div>';
    }
    host.innerHTML = html;
  }

  /* ---------- 骨架屏 ---------- */
  function skeletonPage() {
    return '<div class="skeleton">' +
      '<div class="card sk-hero"><div class="sk sk-circle sk-ring"></div><div class="grow">' +
      '<div class="sk sk-line sk-title"></div>' +
      '<div class="sk sk-line sk-w72 mt-7"></div>' +
      '<div class="sk sk-line sk-w46 mt-7"></div>' +
      '</div></div>' +
      '<div class="quick-grid mt-10">' +
      '<div class="sk sk-block"></div><div class="sk sk-block"></div><div class="sk sk-block"></div><div class="sk sk-block"></div>' +
      '</div>' +
      '<div class="mt-14">' +
      '<div class="sk sk-core mb-8"><div class="sk sk-ico"></div><div class="grow"><div class="sk sk-line sk-w40"></div><div class="sk sk-line sk-w28 mt-6"></div></div></div>' +
      '<div class="sk sk-core mb-8"><div class="sk sk-ico"></div><div class="grow"><div class="sk sk-line sk-w35"></div><div class="sk sk-line sk-w24 mt-6"></div></div></div>' +
      '<div class="sk sk-core mb-8"><div class="sk sk-ico"></div><div class="grow"><div class="sk sk-line sk-w38"></div><div class="sk sk-line sk-w26 mt-6"></div></div></div>' +
      '<div class="sk sk-core"><div class="sk sk-ico"></div><div class="grow"><div class="sk sk-line sk-w32"></div><div class="sk sk-line sk-w22 mt-6"></div></div></div>' +
      '</div>' +
      '<div class="card mt-10"><div class="sk sk-line sk-w30"></div><div class="sk sk-line sk-w88 mt-9"></div><div class="sk sk-line sk-w76 mt-7"></div></div>' +
      '</div>';
  }

  /* ---------- 日志自动刷新 ---------- */
  function stopLogTimer() {
    if (logTimer) { clearInterval(logTimer); logTimer = null; }
  }
  function startLogTimer() {
    stopLogTimer();
    if (!bridge.ready) return;
    if (ui.page !== 'tools' || !ui.logAuto) return;
    logTimer = setInterval(function () {
      fetchLogs(120).catch(function () { /* 自动刷新失败静默 */ });
    }, 5000);
  }

  /* =========================================================
   * 7. 页面：总览
   * ========================================================= */

  function rootLabel(root) {
    if (root === 'kernelsu') return 'KernelSU';
    if (root === 'magisk') return 'Magisk';
    if (root === 'apatch') return 'APatch';
    return 'Root 未知';
  }

  function overviewNote(score) {
    var env = store.env || {};
    var parts = [];
    if (pendingReboot()) parts.push('有更改等待重启后生效');
    else parts.push('隐藏链路运行正常');
    var det = store.detect;
    if (det && det.total) parts.push('检测软件已装 ' + det.installedCount + '/' + det.total);
    parts.push((env.device || env.model || '当前设备') + ' · ' + dash(env.android) + ' / ' + dash(env.arch));
    return parts.join(' · ');
  }

  function quickBtn(act, ico, label, desc, danger) {
    return '<button class="quick-btn' + (danger ? ' quick-danger' : '') + '" type="button" data-act="' + esc(act) + '">' +
      '<span class="quick-ico">' + icon(ico) + '</span>' +
      '<span class="quick-label">' + esc(label) + '</span>' +
      '<span class="quick-desc">' + esc(desc) + '</span></button>';
  }

  PAGE_RENDER.overview = function () {
    var env = store.env || {};
    var score = overallScore();
    var h = '';

    /* Hero：评分环 */
    h += '<div class="card hero">' + ringHtml(score, { label: '隐藏评分' }) +
      '<div class="hero-main">' +
      '<div class="hero-kicker">HIDE SCORE · SELF CHECK</div>' +
      '<div class="hero-title">' + esc(scoreLabel(score)) + '</div>' +
      '<div class="hero-note">' + esc(overviewNote(score)) + '</div>' +
      '<div class="hero-tags">' +
      '<span class="tag">' + esc(rootLabel(env.root)) + '</span>' +
      '<span class="tag">' + esc(dash(env.android ? 'Android ' + env.android : '')) + '</span>' +
      '<span class="tag">' + esc(dash(env.arch)) + '</span>' +
      '<span class="tag">' + esc(dash(env.moduleVersion)) + '</span>' +
      '</div></div></div>';

    /* 快捷操作 */
    h += '<div class="section-title"><h2>快捷操作</h2><span class="muted">常用动作一键直达</span></div>' +
      '<div class="quick-grid stagger">' +
      quickBtn('install-all', 'i-download', '一键补装', '安装 / 升级 4 个组件', '') +
      quickBtn('quick-apply', 'i-eye-off', '一键应用隐藏', '按当前配置写入 HMA', '') +
      quickBtn('run-selfcheck', 'i-activity', '运行自检', '检查隐藏链路完整性', '') +
      quickBtn('reboot', 'i-power', '重启设备', 'Zygisk / keymint 生效', 'danger') +
      '</div>';

    /* 组件状态 */
    h += '<div class="section-title"><h2>组件状态</h2><button class="link-btn" type="button" data-act="go-components">全部组件 ›</button></div>';
    CORES.forEach(function (c) {
      var d = store.cores[c.id];
      var st = coreStatus(c, d);
      var ver = d && isOn(d.installed) ? ('v' + dash(d.version)) : '未安装';
      h += '<button class="core-row" type="button" data-act="go-core" data-arg="' + esc(c.id) + '">' +
        '<span class="core-ico">' + icon(c.icon) + '</span>' +
        '<span class="core-main"><span class="core-name">' + esc(c.name) + '</span>' +
        '<span class="core-meta">' + esc(ver) + (d && isOn(d.updateAvailable) ? ' · 可升级到 v' + esc(d.bundledVersion) : '') + '</span></span>' +
        pill(st.cls, st.text, st.key === 'active') +
        '<span class="chev">' + icon('i-chevron') + '</span></button>';
    });

    /* 检测软件 */
    var det = store.detect || { installed: [], missing: [], total: 0, installedCount: 0 };
    var total = det.total || DETECT_TOTAL;
    h += '<div class="section-title"><h2>检测软件</h2><span class="muted">共 ' + total + ' 款内置识别库</span></div>' +
      '<div class="card"><div class="card-head"><div><div class="card-title">' + icon('i-bug') + '已装检测软件 ' + det.installedCount + ' / ' + total + '</div>' +
      '<div class="card-sub">已装的可点「打开」验证隐藏效果</div></div>' +
      '<button class="btn btn-sm btn-ghost" type="button" data-act="run-selfcheck">' + icon('i-activity') + '<span>去自检</span></button></div>';
    if (det.installed.length) {
      h += '<div class="det-list">';
      det.installed.slice(0, 3).forEach(function (r) {
        h += '<div class="det-item"><span class="det-ico">' + esc((r.label || r.pkg).slice(0, 1).toUpperCase()) + '</span>' +
          '<span class="det-main"><span class="det-name">' + esc(dash(r.label)) + '</span><span class="det-cat">' + esc(dash(r.cat)) + ' · ' + esc(r.pkg) + '</span></span>' +
          '<button class="btn btn-sm btn-ghost" type="button" data-act="open-app" data-arg="' + esc(r.pkg) + '">' + icon('i-external') + '<span>打开</span></button></div>';
      });
      h += '</div>';
      if (det.missing.length) {
        h += '<div class="info-note">' + icon('i-info') + '<span>未安装：' + esc(det.missing.map(function (m) { return m.label || m.pkg; }).join('、')) + '（不影响隐藏，仅少一个验证入口）</span></div>';
      }
    } else {
      h += '<div class="empty"><div class="empty-ico">' + icon('i-search') + '</div><div class="empty-text">未检测到已安装的检测软件。可以从内置列表安装几个用于验证隐藏效果。</div></div>';
    }
    h += '</div>';

    /* 最近日志 */
    var recent = (store.logs || []).slice(-3);
    h += '<div class="section-title"><h2>最近日志</h2><button class="link-btn" type="button" data-act="go-tools-log">查看全部 ›</button></div>' +
      '<div class="card"><div class="log-list">' + (recent.length
        ? recent.map(function (l) { return '<div class="log-line lvl-' + logLevel(l) + '">' + esc(l) + '</div>'; }).join('')
        : '<div class="empty"><div class="empty-text">暂无日志</div></div>') + '</div></div>';

    return h;
  };

  /* =========================================================
   * 8. 页面：组件 + 后台安装任务
   * ========================================================= */

  function verCell(k, v, code) {
    return '<div class="ver-cell"><div class="ver-k">' + esc(k) + '</div><div class="ver-v">' +
      esc(dash(v)) + (code ? ' <span class="muted">(' + esc(code) + ')</span>' : '') + '</div></div>';
  }

  function coreExtraHtml(c, d) {
    var h = '';
    if (c.id === 'hma_oss_zygisk') {
      var hide = store.hide;
      var mode = hide ? hide.hma.workMode : '';
      var targets = hide ? hide.hma.targets : '';
      h += '<div class="info-note">' + icon('i-eye-off') + '<span>HMA-OSS 工作模式 workMode=' + esc(dash(mode)) + ' · 目标应用 ' + esc(dash(targets)) + ' 个 · 配置 ' + (hide && isOn(hide.hma.configExists) ? '已就绪' : '未生成') + '</span></div>';
    }
    if (c.id === 'zygisk_lsposed') {
      h += '<div class="info-note">' + icon('i-layers') + '<span>Xposed 模块数需在 LSPosed 管理器中查看（lspctl 不可用时无法在此统计）。首次使用 LSPosed 需联网申请授权，属正常现象。</span></div>';
    }
    if (c.id === 'oh_my_keymint') {
      h += '<div class="info-note">' + icon('i-info') + '<span>OhMyKeymint 的 WebUI 不能在当前页面跳转，请在内核管理器模块列表里打开它的模块页面（module 目录 webroot）。</span></div>';
    }
    if (c.id === 'zygisksu') {
      h += '<div class="info-note">' + icon('i-cube') + '<span>Zygisk Next 是 HMA-OSS / LSPosed 的前置，必须最先安装；内存方式与 denylist 策略可在「隐藏」页调整。</span></div>';
    }
    return h;
  }

  function coreCardHtml(c) {
    var d = store.cores[c.id] || {};
    var st = coreStatus(c, d);
    var expanded = ui.expandedCore === c.id;
    var installed = isOn(d.installed);
    var verText = installed ? 'v' + dash(d.version) : '未安装';
    var head = '<button class="core-card-head" type="button" data-act="core-expand" data-arg="' + esc(c.id) + '" aria-expanded="' + (expanded ? 'true' : 'false') + '">' +
      '<span class="core-ico">' + icon(c.icon) + '</span>' +
      '<span class="core-main"><span class="core-name">' + esc(c.name) + ' <span class="muted small">' + esc(c.tag) + '</span></span>' +
      '<span class="core-meta">' + esc(verText) + (isOn(d.updateAvailable) ? ' → v' + esc(d.bundledVersion) : '') + '</span></span>' +
      pill(st.cls, st.text, st.key === 'active') +
      '<span class="chev">' + icon(expanded ? 'i-chevron-down' : 'i-chevron') + '</span></button>';

    if (!expanded) return '<div class="card core-card">' + head + '</div>';

    var btns = '';
    if (!installed) {
      btns += '<button class="btn btn-sm btn-primary" type="button" data-act="install-core" data-arg="' + esc(c.id) + '">' + icon('i-download') + '<span>安装</span></button>';
    } else if (isOn(d.updateAvailable)) {
      btns += '<button class="btn btn-sm btn-primary" type="button" data-act="install-core" data-arg="' + esc(c.id) + '">' + icon('i-upload') + '<span>升级到 v' + esc(d.bundledVersion) + '</span></button>';
    } else {
      btns += '<button class="btn btn-sm btn-ghost" type="button" data-act="install-core" data-arg="' + esc(c.id) + '">' + icon('i-refresh') + '<span>重新安装</span></button>';
    }
    if (c.manager) {
      btns += '<button class="btn btn-sm" type="button" data-act="open-target" data-arg="' + (c.id === 'hma_oss_zygisk' ? 'hma' : 'lsposed') + '">' + icon('i-external') + '<span>' + esc(c.managerLabel) + '</span></button>';
    }
    btns += '<button class="btn btn-sm btn-ghost" type="button" data-act="go-tools-log">' + icon('i-terminal') + '<span>查看日志</span></button>';

    var body = '<div class="core-card-body">' +
      '<div class="core-grid">' +
      verCell('内置版本', d.bundledVersion, d.bundledCode) +
      verCell('已装版本', d.version, d.versionCode) +
      verCell('状态', st.text, '') +
      '</div>' +
      (d.path ? '<code class="path-code">' + esc(d.path) + '</code>' : '') +
      (d.notes ? '<div class="notes">' + esc(d.notes) + '</div>' : '') +
      coreExtraHtml(c, d) +
      '<div class="btn-row">' + btns + '</div>' +
      '</div>';
    return '<div class="card core-card">' + head + body + '</div>';
  }

  function buildJobSteps(action) {
    if (action === 'all') {
      return CORES.map(function (c) { return { label: c.name, status: 'pending', coreId: c.id }; });
    }
    var gi = -1;
    for (var i = 0; i < CORES.length; i++) if (CORES[i].id === action) gi = i;
    return [{ label: coreName(action), status: 'pending', coreId: action, globalIndex: gi }];
  }

  function stepStatusText(status) {
    if (status === 'running') return '进行中';
    if (status === 'done') return '完成';
    if (status === 'failed') return '失败';
    if (status === 'skip') return '跳过';
    return '等待';
  }

  /** 从 job 日志里解析 STEP| 行（Lead 新契约），没有则用兜底启发式 */
  function deriveJobSteps(job) {
    var steps = job.steps || [];
    var seen = false;
    function localIndex(globalIdx) {
      if (steps.length === CORES.length) return globalIdx;
      for (var i = 0; i < steps.length; i++) {
        if (steps[i].globalIndex === globalIdx) return i;
      }
      return globalIdx >= 0 && globalIdx < steps.length ? globalIdx : -1;
    }
    (job.lines || []).forEach(function (raw) {
      var line = String(raw == null ? '' : raw);
      var plain = line.replace(/^LOG\|/, '');
      var m = /^STEP\|(\d+)\|(running|done|failed|skip)\|(.*)$/.exec(plain.trim());
      if (!m) return;
      seen = true;
      var idx = toInt(m[1], 0) - 1;
      if (m[1] === '0') { job.finalStep = m[2]; return; }
      var li = localIndex(idx);
      if (li >= 0 && steps[li]) steps[li].status = m[2];
    });
    if (!seen && steps.length) {
      steps.forEach(function (s) { if (s.status !== 'done' && s.status !== 'failed') s.status = 'pending'; });
      (job.lines || []).forEach(function (raw) {
        var line = String(raw == null ? '' : raw);
        steps.forEach(function (s) {
          if (!s.coreId) return;
          if (line.indexOf(s.coreId) < 0 && line.indexOf('[' + s.coreId + ']') < 0) return;
          if (/完成|成功|跳过|done|skip/i.test(line)) s.status = 'done';
          else if (/失败|错误|ERR\|/i.test(line)) s.status = 'failed';
          else if (s.status === 'pending') s.status = 'running';
        });
      });
      var any = steps.some(function (s) { return s.status === 'running'; });
      if (!any && job.state === 'running') {
        for (var i = 0; i < steps.length; i++) {
          if (steps[i].status === 'pending') { steps[i].status = 'running'; break; }
        }
      }
    }
    return steps;
  }

  function jobStatusPill(job) {
    var map = {
      running: ['pill-ok', '运行中', true],
      done: ['pill-ok', '已完成', false],
      failed: ['pill-bad', '失败', false]
    };
    var m = map[job.state] || ['pill-idle', '等待', false];
    return '<span class="pill ' + m[0] + (m[2] ? ' pill-live' : '') + '" id="jobStatusPill">' + (m[2] ? '<span class="dot"></span>' : '') + m[1] + '</span>';
  }

  function jobFootHtml(job) {
    if (job.state === 'running') {
      return '<button class="btn btn-sm btn-ghost" type="button" data-act="job-copy">' + icon('i-copy') + '<span>复制日志</span></button>' +
        '<button class="btn btn-sm btn-ghost" type="button" data-act="job-close">' + icon('i-x') + '<span>收起</span></button>';
    }
    if (job.state === 'failed') {
      return '<button class="btn btn-sm btn-danger" type="button" data-act="job-retry">' + icon('i-refresh') + '<span>重试</span></button>' +
        '<button class="btn btn-sm btn-ghost" type="button" data-act="job-copy">' + icon('i-copy') + '<span>复制日志</span></button>' +
        '<button class="btn btn-sm btn-ghost" type="button" data-act="job-close"><span>收起</span></button>';
    }
    return '<button class="btn btn-sm btn-ghost" type="button" data-act="job-copy">' + icon('i-copy') + '<span>复制日志</span></button>' +
      '<button class="btn btn-sm btn-danger" type="button" data-act="job-reboot">' + icon('i-power') + '<span>重启生效</span></button>' +
      '<button class="btn btn-sm btn-ghost" type="button" data-act="job-close"><span>收起</span></button>';
  }

  function jobResultHtml(job) {
    if (job.state === 'failed') {
      return '<div class="job-result bad">' + icon('i-warn') + ' 任务失败' + (job.code && job.code !== '0' ? '（code=' + esc(job.code) + '）' : '') + '，可点「重试」或复制日志反馈。</div>';
    }
    if (job.state === 'done') {
      var changed = (job.steps || []).some(function (s) { return s.status === 'done'; });
      var text = changed ? '安装完成，需重启后生效。' : '所有组件均为最新版本，无需安装。';
      return '<div class="job-result">' + icon('i-check') + ' ' + esc(text) + ' 重启前隐藏不会完全生效。</div>';
    }
    return '';
  }

  function jobPanelHtml() {
    var job = ui.job;
    if (!job) return '';
    job.steps = deriveJobSteps(job);
    var stepHtml = job.steps.map(function (s, i) {
      var mark = s.status === 'done' ? icon('i-check') : (s.status === 'failed' ? icon('i-x') : '');
      return '<div class="job-step is-' + esc(s.status) + '" data-step="' + i + '">' +
        '<span class="job-step-dot">' + mark + '</span>' +
        '<span class="job-step-label">' + esc(s.label) + '</span>' +
        '<span class="job-step-note">' + esc(stepStatusText(s.status)) + '</span></div>';
    }).join('');
    var logHtml = (job.lines || []).map(function (l) {
      return '<div class="log-line lvl-' + logLevel(l) + '">' + esc(l) + '</div>';
    }).join('');
    return '<div class="job-panel card" id="jobPanel">' +
      '<div class="job-head"><div class="job-title">' + icon('i-activity') + '安装任务' +
      '<span class="muted small">' + esc(job.action || '') + '</span></div>' + jobStatusPill(job) + '</div>' +
      (job.demo ? '<div class="info-note">' + icon('i-spark') + '<span>演示模式：这是模拟任务，不会真正安装任何内容。</span></div>' : '') +
      '<div class="job-steps">' + stepHtml + '</div>' +
      '<div class="job-log" id="jobLog">' + logHtml + '</div>' +
      '<div id="jobResult">' + jobResultHtml(job) + '</div>' +
      '<div class="job-foot" id="jobFoot">' + jobFootHtml(job) + '</div>' +
      '</div>';
  }

  function syncJobPanel() {
    var job = ui.job;
    var slot = $('#jobSlot');
    if (!job || !slot) return;
    if (!$('#jobPanel')) {
      slot.innerHTML = jobPanelHtml();
      job.rendered = (job.lines || []).length;
      var lg0 = $('#jobLog');
      if (lg0) lg0.scrollTop = lg0.scrollHeight;
      return;
    }
    var steps = deriveJobSteps(job);
    job.steps = steps;
    $$('#jobPanel .job-step').forEach(function (node, i) {
      var s = steps[i];
      if (!s) return;
      node.className = 'job-step is-' + s.status;
      var dot = node.querySelector('.job-step-dot');
      if (dot) dot.innerHTML = s.status === 'done' ? icon('i-check') : (s.status === 'failed' ? icon('i-x') : '');
      var note = node.querySelector('.job-step-note');
      if (note) note.textContent = stepStatusText(s.status);
    });
    var logEl = $('#jobLog');
    if (logEl) {
      var rendered = job.rendered || 0;
      for (var i = rendered; i < (job.lines || []).length; i++) {
        logEl.appendChild(el('div', 'log-line lvl-' + logLevel(job.lines[i]), job.lines[i]));
      }
      job.rendered = (job.lines || []).length;
      logEl.scrollTop = logEl.scrollHeight;
    }
    var pillEl = $('#jobStatusPill');
    if (pillEl) pillEl.outerHTML = jobStatusPill(job);
    var resEl = $('#jobResult');
    if (resEl) resEl.innerHTML = jobResultHtml(job);
    var footEl = $('#jobFoot');
    if (footEl) footEl.innerHTML = jobFootHtml(job);
  }

  PAGE_RENDER.components = function () {
    var env = store.env || {};
    var installedCount = CORES.filter(function (c) { return store.cores[c.id] && isOn(store.cores[c.id].installed); }).length;
    var h = '';

    h += '<div class="card">' +
      '<div class="card-head"><div><div class="card-title">' + icon('i-cpu') + '运行环境与安装顺序</div>' +
      '<div class="card-sub">' + esc(rootLabel(env.root)) + ' · ' + esc(dash(env.rootVer)) + '</div></div>' +
      (env.pendingReboot === '1' ? pill('pill-warn', '待重启') : '') +
      '</div>' +
      '<div class="summary-line">' +
      '<span>系统 <b>' + esc(dash(env.android ? 'Android ' + env.android : '')) + '</b></span>' +
      '<span>架构 <b>' + esc(dash(env.arch)) + '</b></span>' +
      '<span>已安装 <b>' + installedCount + '/4</b></span>' +
      '<span>内置体积 <b>约 23 MB</b></span>' +
      '</div>' +
      '<div class="info-note">' + icon('i-info') + '<span>安装顺序固定为 Zygisk Next → HMA-OSS → LSPosed → OhMyKeymint；单组件失败不会中断后续，结束后统一汇总。</span></div>' +
      '</div>';

    CORES.forEach(function (c) { h += coreCardHtml(c); });

    h += '<div class="card">' +
      '<div class="card-head"><div><div class="card-title">' + icon('i-download') + '一键补装缺失组件</div>' +
      '<div class="card-sub">后台执行，实时日志；已安装且版本一致的组件自动跳过。</div></div></div>' +
      '<button class="btn btn-primary btn-block" type="button" data-act="install-all">' + icon('i-download') + '<span>一键补装 / 升级全部组件</span></button>' +
      '<div id="jobSlot">' + (ui.job ? jobPanelHtml() : '') + '</div>' +
      '</div>';

    return h;
  };

  /* ---------- 后台任务控制 ---------- */

  function jobStyleCmd(kind, job, style) {
    var id = q(job.id);
    var off = q(String(job.offset || '0'));
    if (style === 'hyphen') return kind === 'status' ? 'job-status ' + id : 'job-log ' + id + ' ' + off;
    return kind === 'status' ? 'job status ' + id : 'job log ' + id + ' ' + off;
  }

  async function jobRead(job) {
    var style = ui.jobStyle || 'space';
    var st = await lx(jobStyleCmd('status', job, style));
    if (st.errno !== 0 && !ui.jobStyle) {
      var alt = style === 'space' ? 'hyphen' : 'space';
      var st2 = await lx(jobStyleCmd('status', job, alt));
      if (st2.errno === 0) { style = alt; ui.jobStyle = alt; st = st2; }
    }
    if (st.errno !== 0) throw new Error(errText(st));
    var sp = parseOutput(st.stdout);
    var kv = kvOf(sp, 'jobStatus');
    var lg = await lx(jobStyleCmd('log', job, style));
    if (lg.errno !== 0) throw new Error(errText(lg));
    var lp = parseOutput(lg.stdout);
    var lk = kvOf(lp, 'jobLog');
    return { kv: kv, list: listOf(lp, 'jobLog'), next: lk.next, cmd: kv.cmd || '' };
  }

  function finishJob() {
    var job = ui.job;
    if (!job) return;
    job.running = false;
    syncJobPanel();
    if (job.state === 'done') {
      toast('安装任务完成', 'ok');
      setTimeout(function () { refreshAll({ silent: true }); }, 400);
    } else if (job.state === 'failed') {
      toast('安装任务失败，可复制日志反馈', 'bad');
    }
  }

  async function pollJob() {
    var job = ui.job;
    if (!job || !job.running) return;
    if (pollingTimer) { clearTimeout(pollingTimer); pollingTimer = null; }
    try {
      var r = await jobRead(job);
      job.state = r.kv.state || job.state;
      job.code = r.kv.code || job.code;
      if (r.next !== undefined && r.next !== '') job.offset = String(r.next);
      job.lines = job.lines.concat(r.list);
      syncJobPanel();
      if (job.state !== 'running') { finishJob(); return; }
      job.pollErrors = 0;
    } catch (e) {
      job.pollErrors = (job.pollErrors || 0) + 1;
      if (job.pollErrors >= 8) {
        job.running = false;
        job.state = 'failed';
        job.lines.push('[UI] 轮询任务状态失败：' + e.message);
        job.steps = deriveJobSteps(job);
        finishJob();
        return;
      }
    }
    pollingTimer = setTimeout(pollJob, JOB_POLL_MS);
  }

  async function startInstallJob(action) {
    if (ui.job && ui.job.running) { toast('已有安装任务在执行，请等待完成', 'bad'); return; }
    var btn = $('[data-act="install-all"]');
    if (btn) setLoading(btn, true);
    var steps = buildJobSteps(action);
    var cmd = 'job start install ' + action;
    try {
      var res = await lx(cmd, 30000);
      if (res.errno !== 0) {
        showErrorModal('启动安装任务失败', new Error(errText(res)), cmd, outputTail(res, 20).join('\n'));
        return;
      }
      var p = parseOutput(res.stdout);
      var id = kvOf(p, 'job').id || '';
      if (!id) {
        showErrorModal('启动安装任务失败', new Error('后端没有返回任务 ID'), cmd, res.stdout);
        return;
      }
      ui.job = {
        id: id,
        action: 'install ' + (action === 'all' ? 'all' : coreName(action)),
        actionArg: action,
        steps: steps,
        lines: [],
        state: 'running',
        code: '0',
        running: true,
        demo: demo.on,
        rendered: 0,
        offset: '0',
        startedAt: Date.now(),
        pollErrors: 0
      };
      syncJobPanel();
      toast(demo.on ? '演示模式：模拟安装任务' : '安装任务已启动', 'info');
      pollJob();
    } catch (e) {
      showErrorModal('启动安装任务失败', e, cmd);
    } finally {
      if (btn) setLoading(btn, false);
    }
  }

  /* =========================================================
   * 9. 页面：隐藏
   * ========================================================= */

  function hideData() {
    return store.hide || {
      hma: {}, zn: {}, omk: {}, ksu: {}, wireless: {}
    };
  }

  function switchHtml(act, checked, disabled, arg) {
    return '<label class="switch"><input type="checkbox" data-change="' + esc(act) + '"' +
      (arg != null ? ' data-arg="' + esc(arg) + '"' : '') +
      (checked ? ' checked' : '') + (disabled ? ' disabled' : '') + '>' +
      '<span class="switch-track"><span class="switch-thumb"></span></span></label>';
  }

  function toggleRow(title, desc, checked, act, opts) {
    opts = opts || {};
    return '<div class="toggle-row">' +
      '<div class="toggle-main"><div class="toggle-title">' + esc(title) + '</div>' +
      (desc ? '<div class="toggle-desc' + (opts.risk ? ' risk' : '') + '">' + esc(desc) + '</div>' : '') +
      '</div>' + switchHtml(act, checked, opts.disabled, opts.arg) + '</div>';
  }

  function segHtml(act, options, value) {
    return '<div class="seg">' + options.map(function (o) {
      return '<button type="button" class="seg-btn' + (o.value === value ? ' is-active' : '') +
        '" data-act="' + esc(act) + '" data-arg="' + esc(o.value) + '">' + esc(o.label) + '</button>';
    }).join('') + '</div>';
  }

  function hideTargetList() {
    if (ui.targetMode === 'all') return uniq(store.apps || []);
    if (ui.targetMode === 'custom') return uniq(ui.customTargets || []);
    return uniq(((store.detect && store.detect.installed) || []).map(function (r) { return r.pkg; }));
  }

  /* ---------- HMA 黑白名单（模板生成） ---------- */
  function bwDetectorPkgs() {
    return uniq(((store.detect && store.detect.installed) || []).map(function (r) { return r.pkg; }));
  }

  function bwTargets(base) {
    var existing = Object.keys((base && base.scope) || {});
    var det = bwDetectorPkgs();
    if (ui.bwScope === 'detector') return det;
    if (ui.bwScope === 'existing') return uniq(existing);
    return uniq(existing.concat(det).concat(ui.customTargets || []));
  }

  function hmaBwCardHtml() {
    var st = ui.bwStats;
    return '<div class="card">' +
      '<div class="card-head"><div><div class="card-title">' + icon('i-eye-off') + 'HMA 黑白名单（模板）</div>' +
      '<div class="card-sub">读取现有 HMA 目标，自动生成「黑名单 / 白名单」两个模板：检测软件走白名单，银行/普通应用走黑名单。</div></div>' +
      (st ? pill('pill-ok', '已生成 ' + st.targets + ' 个目标') : pill('pill-idle', '未生成')) +
      '</div>' +
      '<div class="field"><div class="field-label">名单策略</div>' +
      segHtml('bw-mode', [
        { value: 'both', label: '智能（推荐）' },
        { value: 'black', label: '全部黑名单' },
        { value: 'white', label: '全部白名单' }
      ], ui.bwMode) +
      '<div class="field-help">智能 = 检测软件用白名单（只看见白名单应用），其它目标用黑名单（隐藏黑名单应用）；全部白名单更激进，可能影响目标应用正常拉起其它 App。</div></div>' +
      '<div class="field"><div class="field-label">目标范围</div>' +
      segHtml('bw-scope', [
        { value: 'auto', label: '现有 + 检测' },
        { value: 'existing', label: '仅现有目标' },
        { value: 'detector', label: '仅检测软件' }
      ], ui.bwScope) +
      '<div class="field-help">现有目标来自 HMA 当前 config.json（内置模板含 668 个银行/金融应用）；检测软件来自已安装列表。</div></div>' +
      '<div class="toggle-list">' +
      toggleRow('全部第三方应用加入黑名单', '把 pm list packages -3 的所有应用加入黑名单；更彻底，但可能影响应用间分享、拉起和支付跳转。', ui.bwIncludeAll, 'bw-include-all') +
      toggleRow('隐藏安装来源', '对目标应用同时隐藏安装来源与系统安装来源。', ui.bwHideInstall, 'bw-hide-install') +
      '</div>' +
      '<div class="summary-line">' +
      '<span>目标 <b>' + (st ? st.targets : '—') + '</b></span>' +
      '<span>黑名单 <b>' + (st ? st.black : '—') + '</b></span>' +
      '<span>白名单 <b>' + (st ? st.white : '—') + '</b></span>' +
      '<span>白名单目标 <b>' + (st ? st.whiteTargets : '—') + '</b></span>' +
      '</div>' +
      '<div class="btn-row">' +
      '<button class="btn btn-sm btn-ghost" type="button" data-act="hma-bw-preview">' + icon('i-search') + '<span>仅预览</span></button>' +
      '<button class="btn btn-primary btn-block" type="button" data-act="hma-bw-apply">' + icon('i-eye-off') + '<span>生成并应用</span></button>' +
      '</div>' +
      '<div class="field-help">应用前会自动安装/检查 HMA-OSS 管理端并授予「使用情况访问」；写入前自动备份旧配置，随后重启 HMA 管理端加载新配置。</div>' +
      '</div>';
  }

  async function loadHmaBase() {
    var res = await lx('hma dump', 30000);
    if (res.errno !== 0) throw new Error('读取 HMA 现有配置失败：' + errText(res));
    var b64 = String(res.stdout || '').trim();
    if (!b64) {
      var t = await lx('hma template', 30000);
      if (t.errno === 0) b64 = String(t.stdout || '').trim();
    }
    if (!b64) return {};
    try { return JSON.parse(b64decode(b64)); }
    catch (e) { throw new Error('HMA 配置解析失败：' + e.message); }
  }

  function buildHmaBw(base) {
    if (!HMABW || typeof HMABW.build !== 'function') throw new Error('黑白名单生成器未加载（hma-bw.js）');
    var apps = uniq((store.apps || []).concat(ui.customTargets || []));
    var targets = bwTargets(base);
    if (!targets.length) throw new Error('没有可用的目标应用：请安装检测软件，或把目标范围改成「现有 + 检测」');
    var out = HMABW.build(base, {
      mode: ui.bwMode,
      targets: targets,
      apps: apps,
      includeAll: !!ui.bwIncludeAll,
      hideInstallSource: !!ui.bwHideInstall,
      blackExtras: ui.extras,
      whiteExtras: []
    });
    ui.bwStats = out.stats;
    return out;
  }

  async function previewHmaBw(btn) {
    if (demo.on) { toast('演示模式，未执行：生成 HMA 黑白名单预览', 'info'); return; }
    if (btn) setLoading(btn, true);
    try {
      var out = buildHmaBw(await loadHmaBase());
      renderPage();
      var st = out.stats;
      var bl = out.config.templates['黑名单'].appList.slice(0, 40).join('\n');
      var wl = out.config.templates['白名单'].appList.slice(0, 40).join('\n');
      openModal({
        title: 'HMA 黑白名单预览',
        icon: 'i-eye-off',
        body: '<div class="summary-line"><span>目标 <b>' + st.targets + '</b></span>' +
          '<span>黑名单 <b>' + st.black + '</b></span><span>白名单 <b>' + st.white + '</b></span>' +
          '<span>白名单目标 <b>' + st.whiteTargets + '</b></span></div>' +
          '<div class="field-help">黑名单前 40 个：</div><pre class="raw-pre">' + esc(bl) + '</pre>' +
          '<div class="field-help">白名单前 40 个：</div><pre class="raw-pre">' + esc(wl) + '</pre>' +
          '<div class="info-note">' + icon('i-info') + '<span>这里只预览，不会写入。点「生成并应用」后才会备份并写入 HMA。</span></div>',
        buttons: [{ label: '关闭', act: 'modal-close', variant: 'btn-ghost', icon: 'i-check' }]
      });
    } catch (e) {
      showErrorModal('生成预览失败', e, 'hma dump → HMABW.build');
    } finally {
      if (btn) setLoading(btn, false);
    }
  }

  async function ensureHmaGrant() {
    var stRes = await lx('hma status', 25000);
    var st = stRes.errno === 0 ? kvOf(parseOutput(stRes.stdout), 'hmaStatus') : {};
    if (st.manager !== '1') {
      toast('正在安装 HMA-OSS 管理端…', 'info');
      var ir = await lx('hma install', 240000);
      if (ir.errno !== 0) throw new Error('安装 HMA-OSS 失败：' + errText(ir));
    }
    var gr = await lx('hma grant', 40000);
    if (gr.errno !== 0) throw new Error('授予 HMA-OSS 使用情况访问失败：' + errText(gr));
  }

  async function downloadBundle(mode, btn) {
    if (demo.on) { toast('演示模式，未执行：下载内置资源', 'info'); return; }
    var r = await writeOp({ sub: 'download ' + mode, label: '下载内置资源', timeout: 600000, btn: btn });
    if (!r.ok) return;
    var d = kvOf(r.parsed, 'download');
    var n = toInt(d.count, 0);
    var bad = toInt(d.failed, 0);
    if (d.path) {
      toast('已复制 ' + n + ' 个文件到 ' + d.path + (bad ? '，失败 ' + bad + ' 个' : ''), bad ? 'bad' : 'ok');
    }
  }

  async function doHmaInstall(btn) {
    if (demo.on) { toast('演示模式，未执行：安装 HMA-OSS', 'info'); return; }
    var ok = await confirmDialog({
      title: '安装 / 更新 HMA-OSS 管理端？',
      body: '将用模块内置的 HMA-OSS APK 执行 <code>pm install -r -d -g</code>，并自动授予使用情况访问权限。应用数据会保留。',
      risk: '安装过程约 10-30 秒，请保持 WebUI 在前台。',
      confirmLabel: '开始安装',
      danger: false
    });
    if (!ok) return;
    if (btn) setLoading(btn, true);
    try {
      toast('正在安装 HMA-OSS…', 'info');
      var ir = await lx('hma install', 240000);
      if (ir.errno !== 0) throw new Error('安装失败：' + errText(ir));
      var gr = await lx('hma grant', 40000);
      if (gr.errno !== 0) throw new Error('授权失败：' + errText(gr));
      toast('HMA-OSS 已安装，使用情况访问已授予', 'ok');
      refreshAll({ silent: true });
    } catch (e) {
      showErrorModal('安装 HMA-OSS 失败', e, 'hma install → hma grant');
    } finally {
      if (btn) setLoading(btn, false);
    }
  }

  async function doZnRecommended(btn) {
    if (demo.on) { toast('演示模式，未执行：应用 ZN 推荐设置', 'info'); return; }
    var ok = await confirmDialog({
      title: '应用 Zygisk Next 推荐组合？',
      body: '将执行：<br>• 排除列表策略 <b>仅还原挂载（just_umount）</b><br>• 内存方式 <b>匿名内存（anonymous）</b><br>• <b>使用 Zygisk Next 内置 linker</b><br>设置会写入 config.ini，开机会自动重放。',
      risk: '部分设置需要重启才能完全生效；修改 linker 可能影响个别模块兼容性。',
      confirmLabel: '应用推荐组合',
      danger: false
    });
    if (!ok) return;
    var r = await writeOp({ sub: 'zn recommended', label: '应用 ZN 推荐组合', success: 'ZN 推荐组合已应用（部分需重启）', btn: btn });
    if (r.ok) refreshAll({ silent: true });
  }

  async function doWirelessOff(btn) {
    if (demo.on) { toast('演示模式，未执行：关闭无线调试', 'info'); return; }
    var ok = await confirmDialog({
      title: '立即关闭无线调试？',
      body: '将执行 <code>settings put global adb_wifi_enabled 0</code> 并把 <code>service.adb.tcp.port</code> 重置为 -1。<br>当前无线 ADB 连接会立即断开（包括 DSH / 电脑调试）。',
      risk: '断开后需要重新用 USB 或无线配对连接才能继续操作，请确认你不需要继续调试。',
      confirmLabel: '确认关闭',
      danger: true
    });
    if (!ok) return;
    var r = await writeOp({ sub: 'wireless 0', label: '关闭无线调试', success: '无线调试已关闭', btn: btn });
    if (r.ok) refreshAll({ silent: true });
  }

  async function applyHmaBw(btn) {
    if (demo.on) { toast('演示模式，未执行：生成 HMA 黑白名单', 'info'); return; }
    var out;
    try {
      out = buildHmaBw(await loadHmaBase());
    } catch (e) {
      showErrorModal('生成黑白名单失败', e, 'hma dump → HMABW.build');
      return;
    }
    var st = out.stats;
    var ok = await confirmDialog({
      title: '应用 HMA 黑白名单？',
      body: '目标 <b>' + st.targets + '</b> 个（白名单目标 <b>' + st.whiteTargets + '</b>，黑名单目标 <b>' + st.blackTargets + '</b>）。<br>' +
        '黑名单 <b>' + st.black + '</b> 个应用；白名单 <b>' + st.white + '</b> 个应用。<br>' +
        '将写入 HMA 当前配置并重启 HMA 管理端，旧配置会自动备份。',
      risk: '会覆盖 HMA 当前 config.json 的模板与目标策略（备份保留在模块 state/backups）。请确认目标范围正确。',
      confirmLabel: '确认生成并应用',
      danger: false
    });
    if (!ok) return;
    if (btn) setLoading(btn, true);
    try {
      await ensureHmaGrant();
      var json = JSON.stringify(out.config, null, 2);
      if (byteLen(json) > 1048576) throw new Error('生成的 HMA 配置超过 1 MB，请减少目标或名单');
      var w = await lx('b64-write ' + q(STATE + '/hma_last.json') + ' ' + b64encode(json), 60000);
      if (w.errno !== 0) throw new Error('写入 hma_last.json 失败：' + errText(w));
      var targets = Object.keys(out.config.scope || {});
      try {
        await lx('b64-write ' + q(STATE + '/targets.txt') + ' ' + b64encode(targets.join('\n') + '\n'), 30000);
      } catch (e2) { /* 目标列表只用于统计，失败不阻断 */ }
      toast('正在写入 HMA 配置并热重载…', 'info');
      var a = await lx('hma apply', 90000);
      if (a.errno !== 0) throw new Error('hma apply 失败：' + errText(a));
      var akv = kvOf(parseOutput(a.stdout), 'hmaApply');
      ui.bwStats = st;
      toast('已应用：黑名单 ' + st.black + ' / 白名单 ' + st.white + ' / 目标 ' + st.targets + '（workMode ' + dash(akv.mode) + '）', 'ok');
      refreshAll({ silent: true });
    } catch (e) {
      showErrorModal('应用 HMA 黑白名单失败', e, 'hma status → hma grant → b64-write → hma apply');
    } finally {
      if (btn) setLoading(btn, false);
    }
  }

  function presetChipsHtml() {
    return '<div class="chips">' + PRESET_DEFS.map(function (p) {
      var on = ui.presets.indexOf(p.id) >= 0;
      return '<button type="button" class="chip-btn' + (on ? ' is-active' : '') + '" data-act="preset-toggle" data-arg="' + p.id + '" title="' + esc(p.desc) + '">' + esc(p.name) + '</button>';
    }).join('') + '</div>';
  }

  PAGE_RENDER.hide = function () {
    var hide = hideData();
    var hma = hide.hma || {}, zn = hide.zn || {}, omk = hide.omk || {}, ksu = hide.ksu || {}, wl = hide.wireless || {};
    var score = overallScore();
    var hmaInstalled = store.cores.hma_oss_zygisk && isOn(store.cores.hma_oss_zygisk.installed);
    var omkInstalled = store.cores.oh_my_keymint && isOn(store.cores.oh_my_keymint.installed);
    var targets = hideTargetList();
    var h = '';

    /* 顶部结论 */
    h += '<div class="card"><div class="hide-head">' + ringHtml(score, { mini: true, label: '隐藏评分' }) +
      '<div class="hide-conclusion"><b>' + esc(scoreLabel(score)) + '</b>' +
      '<p>' + esc(hideConclusion()) + '</p>' +
      '<div class="hero-tags">' +
      '<span class="tag">HMA workMode ' + esc(dash(hma.workMode)) + '</span>' +
      '<span class="tag">目标 ' + esc(dash(hma.targets)) + '</span>' +
      '<span class="tag">' + (isOn(omk.installed) ? 'keymint 已接管' : 'keymint 未安装') + '</span>' +
      '</div></div></div></div>';

    /* 卡片 A：HMA 应用列表隐藏 */
    h += '<div class="card">' +
      '<div class="card-head"><div><div class="card-title">' + icon('i-eye-off') + '应用列表隐藏（HMA-OSS）</div>' +
      '<div class="card-sub">对检测软件隐藏已安装应用列表；写入后由 HMA 热重载，通常数秒内即时生效。</div></div>' +
      (isOn(hma.configExists) ? pill('pill-ok', 'workMode ' + dash(hma.workMode), true) : pill('pill-warn', '配置未生成')) +
      '</div>';

    if (!hmaInstalled) {
      h += '<div class="risk-note">' + icon('i-warn') + '<span>HMA-OSS 尚未安装，无法应用隐藏配置。</span></div>' +
        '<div class="btn-row"><button class="btn btn-sm btn-primary" type="button" data-act="go-components">' + icon('i-download') + '<span>去组件页安装</span></button></div>';
    } else {
      h += '<div class="field"><div class="field-label">隐藏范围</div>' +
        segHtml('target-mode', [
          { value: 'detector', label: '检测软件自动' },
          { value: 'all', label: '全部第三方' },
          { value: 'custom', label: '自定义' }
        ], ui.targetMode) +
        '<div class="field-help">检测软件自动 = 已安装的检测软件；全部第三方 = pm list packages -3；自定义 = 手动多选。</div></div>';

      if (ui.targetMode === 'custom') {
        h += '<div class="field"><div class="field-label">已选目标（' + ui.customTargets.length + '）</div>' +
          '<div class="chips">' + (ui.customTargets.length
            ? ui.customTargets.slice(0, 8).map(function (p) { return '<span class="chip-btn is-active">' + esc(pkgLabel(p)) + '</span>'; }).join('')
            : '<span class="muted small">还没有选择应用</span>') +
          (ui.customTargets.length > 8 ? '<span class="chip-btn">+' + (ui.customTargets.length - 8) + '</span>' : '') +
          '</div>' +
          '<div class="btn-row"><button class="btn btn-sm btn-ghost" type="button" data-act="pick-targets">' + icon('i-list') + '<span>选择应用</span></button></div>' +
          '</div>';
      }

      h += '<div class="field"><div class="field-label">隐藏预设（可多选，默认全选）</div>' + presetChipsHtml() +
        '<div class="field-help">root_apps · detector_apps · xposed · sus_apps，会写入每个目标的 applyPresets。</div></div>';

      h += '<div class="toggle-list">' +
        toggleRow('隐藏安装来源', '对目标应用隐藏安装来源信息（hideInstallationSource / hideSystemInstallationSource）', ui.hideInstallSource, 'hide-install-source') +
        toggleRow('开发者选项伪装', '在目标应用内伪装开发者选项状态（settingsPreset: dev_options）', ui.devOptions, 'dev-options') +
        '</div>';

      h += '<div class="summary-line">' +
        '<span>本次目标 <b>' + targets.length + '</b> 个</span>' +
        '<span>HMA workMode <b>' + esc(dash(hma.workMode)) + '</b></span>' +
        '<span>最近应用 <b>' + esc(fmtWhen(hma.lastBackup)) + '</b></span>' +
        '</div>';

      h += '<div class="btn-row"><button class="btn btn-primary btn-block" type="button" data-act="apply-hide">' + icon('i-eye-off') + '<span>应用隐藏配置</span></button></div>' +
        '<div class="field-help">流程：读取 hma dump → 前端合并 → 写入 hma_last.json → hma apply（写入前自动备份旧配置）。</div>';
    }
    h += '</div>';

    h += hmaBwCardHtml();

    /* 卡片 B：Zygisk Next 强化 */
    var znInstalled = store.cores.zygisksu && isOn(store.cores.zygisksu.installed);
    h += '<div class="card">' +
      '<div class="card-head"><div><div class="card-title">' + icon('i-cube') + 'Zygisk Next 强化</div>' +
      '<div class="card-sub">内存方式与 denylist 策略影响隐藏效果，部分改动需重启生效。</div></div>' +
      (znInstalled ? pill('pill-ok', '运行中', true) : pill('pill-bad', '未安装')) +
      '</div>';
    if (!znInstalled) {
      h += '<div class="info-note">' + icon('i-info') + '<span>Zygisk Next 未安装，先到「组件」页补装。</span></div>';
    } else {
      h += '<div class="field"><div class="field-label">内存方式</div>' +
        '<select class="select" data-change="zn-memory" aria-label="Zygisk 内存方式">' +
        '<option value="anonymous"' + ((zn.memory || 'anonymous') === 'anonymous' ? ' selected' : '') + '>匿名内存（推荐，隐藏性更好）</option>' +
        '<option value="default"' + (zn.memory === 'default' ? ' selected' : '') + '>默认方式（兼容性优先）</option>' +
        '</select></div>';
      h += '<div class="toggle-list">' +
        toggleRow('内置 linker', '启用 Zygisk Next 自带的 linker，减少对系统 linker 的依赖（兼容性可能下降）', isOn(zn.linker), 'zn-linker') +
        toggleRow('klog 输出', '把 Zygisk 调试日志写入内核日志（仅供排查，平时建议关闭）', isOn(zn.klog), 'zn-klog') +
        '</div>';
      h += '<div class="field"><div class="field-label">denylist 策略</div>' +
        '<select class="select" data-change="zn-enforce" aria-label="denylist 策略">' +
        '<option value=""' + (!zn.enforce ? ' selected' : '') + '>不修改（保持现状）</option>' +
        '<option value="disabled"' + (zn.enforce === 'disabled' ? ' selected' : '') + '>disabled · 关闭 denylist</option>' +
        '<option value="enabled"' + (zn.enforce === 'enabled' ? ' selected' : '') + '>enabled · 启用 denylist</option>' +
        '<option value="just_umount"' + (zn.enforce === 'just_umount' ? ' selected' : '') + '>just_umount · 只卸载模块挂载</option>' +
        '</select></div>';
      h += '<div class="btn-row"><button class="btn btn-sm btn-primary" type="button" data-act="zn-recommended">' + icon('i-zap') + '<span>一键推荐：仅还原挂载 + 匿名内存 + 内置 linker</span></button></div>' +
        '<div class="field-help">推荐组合会同时执行 memory-type anonymous、linker 1、enforce-denylist just_umount，并写入 config.ini，开机自动重放。</div>';
      if (zn.statusRaw) {
        h += '<details class="raw-box"><summary>' + icon('i-chevron') + 'ZN 状态原文</summary><pre>' + esc(zn.statusRaw) + '</pre></details>';
      }
    }
    h += '</div>';

    /* 卡片 C：Keybox */
    var kb = (store.keybox && store.keybox.current) || {};
    h += '<div class="card">' +
      '<div class="card-head"><div><div class="card-title">' + icon('i-key') + 'Keybox（OhMyKeymint）</div>' +
      '<div class="card-sub">替换 keybox 后 keymint 服务会重启，注入器约 1-2 分钟生效。</div></div>' +
      (isOn(omk.installed) ? pill('pill-ok', '已接管', true) : pill('pill-bad', '未安装')) +
      '</div>';
    if (!omkInstalled) {
      h += '<div class="info-note">' + icon('i-info') + '<span>OhMyKeymint 未安装，无法管理 keybox。</span></div>';
    } else {
      h += '<div class="keybox-grid">' +
        '<div class="keybox-cell"><div class="ver-k">DEVICEID</div><div class="ver-v">' + esc(shortSha(omk.keyboxDeviceId || kb.deviceId, 16)) + '</div></div>' +
        '<div class="keybox-cell"><div class="ver-k">算法</div><div class="ver-v">' + esc(dash(omk.keyboxAlg || kb.algos)) + '</div></div>' +
        '<div class="keybox-cell"><div class="ver-k">条目 / 证书</div><div class="ver-v">' + esc(dash(omk.keyboxEntries || kb.entries)) + ' / ' + esc(dash(kb.certs)) + '</div></div>' +
        '<div class="keybox-cell"><div class="ver-k">SHA-256</div><div class="ver-v">' + esc(shortSha(omk.keyboxSha || kb.sha256, 12)) + '</div></div>' +
        '<div class="keybox-cell"><div class="ver-k">文件大小</div><div class="ver-v">' + esc(dash(kb.size)) + ' B</div></div>' +
        '<div class="keybox-cell"><div class="ver-k">更新时间</div><div class="ver-v">' + esc(fmtWhen(kb.mtime)) + '</div></div>' +
        '</div>' +
        '<div class="btn-row">' +
        '<button class="btn btn-sm btn-ghost" type="button" data-act="keybox-builtin">' + icon('i-key') + '<span>使用内置 keybox</span></button>' +
        '<button class="btn btn-sm btn-ghost" type="button" data-act="keybox-pick">' + icon('i-file') + '<span>从手机存储选择</span></button>' +
        '<button class="btn btn-sm btn-ghost" type="button" data-act="keybox-paste">' + icon('i-copy') + '<span>粘贴 XML</span></button>' +
        '</div>' +
        '<div class="info-note">' + icon('i-info') + '<span>keybox 详情只显示摘要，不会回显私钥内容；操作前会自动备份旧 keybox。</span></div>';
    }
    h += '</div>';

    /* 卡片 D：系统加固 */
    var featureIds = splitCsv(ksu.features);
    var featureRows = '';
    FEATURE_DEFS.forEach(function (f) {
      if (featureIds.indexOf(f.id) < 0) return;
      var val = f.id === 'selinux_hide' ? ksu.selinuxHide : (f.id === 'sulog' ? ksu.sulog : ksu.adbRoot);
      featureRows += toggleRow(f.label, f.desc, isOn(val), 'ksu-feature', { arg: f.id });
    });
    h += '<div class="card">' +
      '<div class="card-head"><div><div class="card-title">' + icon('i-shield') + '系统加固（可选）</div>' +
      '<div class="card-sub">KernelSU feature 与调试通道开关，默认保持关闭。</div></div></div>';
    if (isOn(ksu.featuresSupported) && featureRows) {
      h += '<div class="toggle-list">' + featureRows + '</div>' +
        '<div class="field-help">这些开关修改后需要重启才能完全生效；部分 KernelSU 版本不支持对应 feature。</div>';
    } else if (isOn(ksu.featuresSupported)) {
      h += '<div class="info-note">' + icon('i-info') + '<span>当前 KernelSU 支持 features，但没有匹配到可用的加固项。</span></div>';
    } else {
      h += '<div class="info-note">' + icon('i-info') + '<span>当前 Root 实现不支持 KernelSU features（或非 KernelSU），该区域不可用。</span></div>';
    }
    h += '<div class="divider"></div>' +
      '<div class="toggle-list">' +
      toggleRow('无线调试（adb_wifi_enabled）', '开启无线调试会暴露一个 ADB 入口，建议隐藏完成后保持关闭。', isOn(wl.adbWifi), 'wireless') +
      '</div>' +
      '<div class="risk-note">' + icon('i-warn') + '<span>关闭无线调试会立即断开当前的无线 ADB 连接（包括 DSH / 电脑调试），需要重新连接才能继续操作。此开关默认关闭，属于高风险操作。</span></div>' +
      '<div class="btn-row"><button class="btn btn-sm btn-danger" type="button" data-act="wireless-off">' + icon('i-power') + '<span>立即关闭无线调试</span></button></div>' +
      (wl.adbEnabled ? '<div class="field-help">当前 adb_enabled=' + esc(dash(wl.adbEnabled)) + ' · usbDebug=' + esc(dash(wl.usbDebug)) + '</div>' : '') +
      '</div>';

    /* 卡片 E：自定义隐藏名单 */
    h += '<div class="card">' +
      '<div class="card-head"><div><div class="card-title">' + icon('i-plus') + '自定义隐藏名单（extras）</div>' +
      '<div class="card-sub">除目标应用外，额外加入每个目标 HMA scope 的 extraAppList（例如 HMA 自身、键盘、常用工具）。</div></div></div>' +
      '<div class="chips">' + (ui.extras.length
        ? ui.extras.map(function (p) {
          return '<button type="button" class="chip-btn is-active is-removable" data-act="extra-remove" data-arg="' + esc(p) + '" title="点击移除">' + esc(pkgLabel(p)) + '</button>';
        }).join('')
        : '<span class="muted small">还没有自定义包名</span>') + '</div>' +
      '<div class="inline-input-row field"><input class="input" id="extraInput" type="text" placeholder="com.example.app" autocomplete="off" autocapitalize="off" spellcheck="false"><button class="btn btn-sm" type="button" data-act="extra-add">' + icon('i-plus') + '<span>添加</span></button></div>' +
      '<div class="btn-row"><button class="btn btn-sm btn-ghost" type="button" data-act="extras-save">' + icon('i-check') + '<span>保存名单</span></button></div>' +
      '<div class="field-help">保存后会写入 config.ini 的 extras；下次「应用隐藏配置」时生效。</div>' +
      '</div>';

    return h;
  };

  /* =========================================================
   * 10. 页面：工具
   * ========================================================= */

  function logFilterBtn(v, label) {
    return '<button type="button" class="filter-btn' + (ui.logFilter === v ? ' is-active' : '') + '" data-act="log-filter" data-arg="' + v + '">' + esc(label) + '</button>';
  }

  function renderLogList() {
    return '<div class="log-list" id="logListBox">' + renderLogLines() + '</div>';
  }

  PAGE_RENDER.tools = function () {
    var cfg = store.config || {};
    var h = '';

    /* 内置资源下载 */
    h += '<div class="card">' +
      '<div class="card-head"><div><div class="card-title">' + icon('i-download') + '内置资源一键下载</div>' +
      '<div class="card-sub">把模块内置的 HMA-OSS APK、7 个检测软件、组件包、keybox/HMA 配置和源码复制到手机下载目录，全程离线。</div></div>' +
      '<span class="tag">/sdcard/Download/一键隐藏</span></div>' +
      '<div class="tool-grid">' +
      '<button class="btn btn-sm btn-primary" type="button" data-act="download" data-arg="all">' + icon('i-download') + '<span>全部下载</span></button>' +
      '<button class="btn btn-sm btn-ghost" type="button" data-act="download" data-arg="hma">' + icon('i-shield') + '<span>HMA-OSS APK</span></button>' +
      '<button class="btn btn-sm btn-ghost" type="button" data-act="download" data-arg="detect">' + icon('i-bug') + '<span>检测软件（7 个）</span></button>' +
      '<button class="btn btn-sm btn-ghost" type="button" data-act="download" data-arg="payload">' + icon('i-cube') + '<span>组件安装包</span></button>' +
      '<button class="btn btn-sm btn-ghost" type="button" data-act="download" data-arg="config">' + icon('i-key') + '<span>keybox / 配置</span></button>' +
      '<button class="btn btn-sm btn-ghost" type="button" data-act="download" data-arg="source">' + icon('i-file') + '<span>模块源码</span></button>' +
      '</div>' +
      '<div class="btn-row"><button class="btn btn-sm btn-ghost" type="button" data-act="hma-install">' + icon('i-play') + '<span>安装 / 更新 HMA-OSS 管理端</span></button></div>' +
      '<div class="info-note">' + icon('i-info') + '<span>「全部下载」约 174MB，复制期间请保持 WebUI 在前台；下载完成后可直接在文件管理器里点 APK 安装。</span></div>' +
      '</div>';

    /* 配置 */
    h += '<div class="card">' +
      '<div class="card-head"><div><div class="card-title">' + icon('i-settings') + '配置与自动应用</div>' +
      '<div class="card-sub">开机自动应用会读取 hma_last.json 并写入 HMA；修改后下次开机会执行。</div></div></div>' +
      '<div class="toggle-list">' +
      toggleRow('开机自动应用', '开机时自动应用最近一次保存的 HMA 配置（需 service.sh 支持）', isOn(cfg.autoApply), 'autoapply') +
      '</div>' +
      '<div class="field"><div class="field-label">配置方案</div>' +
      segHtml('profile', [
        { value: 'recommended', label: '推荐' },
        { value: 'aggressive', label: '激进' },
        { value: 'custom', label: '自定义' }
      ], cfg.profile || 'recommended') +
      '<div class="field-help">推荐 = 覆盖常用检测；激进 = 更多预设与系统应用隐藏；自定义 = 完全手动。</div></div>' +
      '<div class="tool-grid">' +
      '<button class="btn btn-sm btn-ghost" type="button" data-act="export-config">' + icon('i-download') + '<span>导出配置</span></button>' +
      '<button class="btn btn-sm btn-ghost" type="button" data-act="import-config">' + icon('i-upload') + '<span>导入配置</span></button>' +
      '<button class="btn btn-sm btn-ghost" type="button" data-act="backup-now">' + icon('i-database') + '<span>立即备份</span></button>' +
      '<button class="btn btn-sm btn-ghost" type="button" data-act="restore-list">' + icon('i-refresh') + '<span>恢复备份</span></button>' +
      '</div>' +
      '<div class="summary-line"><span>配置版本 <b>' + esc(dash(store.hide ? store.hide.hma.configVersion : '')) + '</b></span>' +
      '<span>预设 <b>' + esc(dash(cfg.presets)) + '</b></span>' +
      '<span>最近备份 <b>' + esc(fmtWhen(store.hide ? store.hide.hma.lastBackup : '')) + '</b></span></div>' +
      '</div>';

    /* 日志 */
    h += '<div class="card">' +
      '<div class="card-head"><div><div class="card-title">' + icon('i-terminal') + '运行日志</div>' +
      '<div class="card-sub">' + esc(dash(store.logMeta && store.logMeta.path)) + '</div></div>' +
      '<button class="btn btn-sm btn-ghost" type="button" data-act="log-refresh">' + icon('i-refresh') + '<span>刷新</span></button></div>' +
      '<div class="log-toolbar">' +
      logFilterBtn('all', '全部') + logFilterBtn('info', '信息') + logFilterBtn('warn', '警告') + logFilterBtn('error', '错误') +
      '<label class="auto-refresh">自动刷新' + switchHtml('log-auto', ui.logAuto) + '</label>' +
      '</div>' +
      renderLogList() +
      '<div class="tool-grid">' +
      '<button class="btn btn-sm btn-ghost" type="button" data-act="log-clear">' + icon('i-trash') + '<span>清空日志</span></button>' +
      '<button class="btn btn-sm btn-ghost" type="button" data-act="log-export">' + icon('i-download') + '<span>导出日志</span></button>' +
      '<button class="btn btn-sm btn-ghost" type="button" data-act="log-copy">' + icon('i-copy') + '<span>复制日志</span></button>' +
      '</div></div>';

    /* 高级只读 */
    h += '<div class="card">' +
      '<div class="card-head"><div><div class="card-title">' + icon('i-file') + '高级（只读查看）</div>' +
      '<div class="card-sub">直接查看后端真实文件，便于排查问题；不会修改任何内容。</div></div></div>' +
      '<div class="tool-grid">' +
      '<button class="btn btn-sm btn-ghost" type="button" data-act="adv-hma">' + icon('i-file') + '<span>HMA 配置 JSON</span></button>' +
      '<button class="btn btn-sm btn-ghost" type="button" data-act="adv-state">' + icon('i-file') + '<span>state.ini</span></button>' +
      '<button class="btn btn-sm btn-ghost" type="button" data-act="adv-injector">' + icon('i-file') + '<span>injector.toml</span></button>' +
      '<button class="btn btn-sm btn-ghost" type="button" data-act="adv-omk-config">' + icon('i-file') + '<span>OMK 配置</span></button>' +
      '<button class="btn btn-sm btn-ghost" type="button" data-act="adv-config">' + icon('i-file') + '<span>config.ini</span></button>' +
      '<button class="btn btn-sm btn-ghost" type="button" data-act="adv-init">' + icon('i-refresh') + '<span>重新初始化</span></button>' +
      '</div></div>';

    /* 维护 */
    h += '<div class="card">' +
      '<div class="card-head"><div><div class="card-title">' + icon('i-activity') + '维护</div>' +
      '<div class="card-sub">清理类操作会二次确认，不会删除用户数据。</div></div></div>' +
      '<div class="tool-grid">' +
      '<button class="btn btn-sm btn-ghost" type="button" data-act="maint-clear-jobs">' + icon('i-trash') + '<span>清空任务记录</span></button>' +
      '<button class="btn btn-sm btn-ghost" type="button" data-act="backup-now">' + icon('i-database') + '<span>重建 HMA 备份</span></button>' +
      '<button class="btn btn-sm btn-ghost" type="button" data-act="maint-restart-omk">' + icon('i-zap') + '<span>重启 keymint</span></button>' +
      '</div>' +
      '<div class="info-note">' + icon('i-info') + '<span>「重启 keymint」会触发 keymint / injector 重启，期间 keybox 短暂失效，约 1-2 分钟后恢复。</span></div>' +
      '</div>';

    return h;
  };

  /* =========================================================
   * 11. 页面：关于
   * ========================================================= */

  function faqItem(idx, q, a) {
    var open = ui.faqOpen === idx;
    return '<div class="faq-item' + (open ? ' is-open' : '') + '">' +
      '<button class="faq-q" type="button" data-act="faq-toggle" data-arg="' + idx + '">' + esc(q) + icon('i-chevron-down') + '</button>' +
      '<div class="faq-a">' + esc(a) + '</div></div>';
  }

  var FAQS = [
    ['HMA 配置是即时生效吗？', '是。写入后 HMA 通过 FileObserver 热重载，通常数秒内生效。若返回 reloaded=0，说明 HMA 还没加载到新配置，重启后一定会生效。'],
    ['为什么 Zygisk Next / 组件需要重启？', 'Zygisk 在系统启动阶段注入，keymint 注入器也在服务启动时接管，这两类改动必须重启才能完全生效。WebUI 绝不会自动帮你重启。'],
    ['替换 keybox 有风险吗？', '有。请使用可信来源的 keybox；被公开滥用的 keybox 可能被检测端标记，反而增加暴露风险。替换时旧文件会自动备份，随时可以恢复。'],
    ['卸载模块会删用户数据吗？', '不会。卸载只移除模块与内置组件状态，不删除用户应用数据；HMA 配置、keybox 与备份会保留在 /data/adb/oneclickhide/backups。'],
    ['检测软件显示异常怎么办？', '先运行自检，确认 HMA workMode 与目标列表；再看检测软件是否被加入了目标；必要时重启后复测。LSPosed 首次使用需联网申请授权，属正常现象。'],
    ['WebUI 点按钮没反应？', '请在内核管理器（KernelSU / Magisk / APatch）的模块页面打开 WebUI，而不是普通浏览器；普通浏览器会显示演示模式，所有写操作都不会执行。']
  ];

  function diagnosticsText() {
    var env = store.env || {};
    var lines = [];
    lines.push(APP_NAME + ' ' + (env.moduleVersion || APP_VERSION) + ' · 诊断信息');
    lines.push('生成时间: ' + new Date().toLocaleString());
    lines.push('环境: root=' + dash(env.root) + ' rootVer=' + dash(env.rootVer) + ' android=' + dash(env.android) + ' API=' + dash(env.sdk) + ' arch=' + dash(env.arch) + ' device=' + dash(env.device) + ' model=' + dash(env.model));
    lines.push('模块版本: ' + dash(env.moduleVersion) + ' · stateDir=' + dash(env.stateDir) + ' · pendingReboot=' + (pendingReboot() ? '1' : '0'));
    lines.push('组件:');
    CORES.forEach(function (c) {
      var d = store.cores[c.id] || {};
      lines.push('  - ' + c.id + ': installed=' + dash(d.installed) + ' active=' + dash(d.active) + ' version=' + dash(d.version) + ' bundled=' + dash(d.bundledVersion) + ' update=' + dash(d.updateAvailable));
    });
    var hide = hideData();
    if (hide.hma) lines.push('HMA: workMode=' + dash(hide.hma.workMode) + ' targets=' + dash(hide.hma.targets) + ' service=' + dash(hide.hma.service) + ' configVersion=' + dash(hide.hma.configVersion));
    if (hide.zn) lines.push('ZN: memory=' + dash(hide.zn.memory) + ' linker=' + dash(hide.zn.linker) + ' enforce=' + dash(hide.zn.enforce) + ' klog=' + dash(hide.zn.klog));
    if (hide.omk) lines.push('OMK: installed=' + dash(hide.omk.installed) + ' daemon=' + dash(hide.omk.daemon) + ' injector=' + dash(hide.omk.injector) + ' keyboxDeviceId=' + dash(hide.omk.keyboxDeviceId) + ' keyboxAlg=' + dash(hide.omk.keyboxAlg));
    if (store.selfcheck) lines.push('自检: score=' + store.selfcheck.score + ' pass=' + store.selfcheck.pass + ' warn=' + store.selfcheck.warn + ' fail=' + store.selfcheck.fail);
    if (store.detect) lines.push('检测软件: ' + store.detect.installedCount + '/' + store.detect.total + ' 已安装');
    if (store.errors && store.errors.length) {
      lines.push('数据获取错误:');
      store.errors.forEach(function (e) { lines.push('  - ' + (e.label || e.key) + ': ' + e.error); });
    }
    var tail = (store.logs || []).slice(-5);
    if (tail.length) {
      lines.push('日志尾部:');
      tail.forEach(function (l) { lines.push('  ' + l); });
    }
    lines.push('演示模式: ' + (demo.on ? '是（' + demo.reason + '）' : '否'));
    return lines.join('\n');
  }

  PAGE_RENDER.about = function () {
    var env = store.env || {};
    var h = '';

    h += '<div class="card about-hero">' +
      '<div class="about-logo">' + icon('i-shield') + '</div>' +
      '<div class="about-name">' + esc(APP_NAME) + '</div>' +
      '<div class="about-ver">' + esc(dash(env.moduleVersion || APP_VERSION)) + ' · versionCode 20000</div>' +
      '<div class="about-desc">一键部署 Zygisk Next / HMA-OSS / LSPosed / OhMyKeymint；<br>应用列表隐藏 · keybox · Root 痕迹加固 · 可视化控制台</div>' +
      '</div>';

    /* 版本信息 */
    h += '<div class="card">' +
      '<div class="card-head"><div><div class="card-title">' + icon('i-info') + '版本信息</div></div>' +
      pill('pill-ok', 'v2.1 fix 全量版', false) + '</div>' +
      '<div class="about-rows">' +
      '<div class="about-row"><span class="k">作者</span><span class="v">LianXue</span></div>' +
      '<div class="about-row"><span class="k">Root 实现</span><span class="v">' + esc(rootLabel(env.root)) + ' · ' + esc(dash(env.rootVer)) + '</span></div>' +
      '<div class="about-row"><span class="k">系统</span><span class="v">Android ' + esc(dash(env.android)) + ' / API ' + esc(dash(env.sdk)) + ' · ' + esc(dash(env.arch)) + '</span></div>' +
      '<div class="about-row"><span class="k">设备</span><span class="v">' + esc(dash(env.device)) + ' · ' + esc(dash(env.model)) + '</span></div>' +
      '<div class="about-row"><span class="k">状态目录</span><span class="v">' + esc(dash(env.stateDir)) + '</span></div>' +
      '<div class="about-row"><span class="k">WebUI</span><span class="v">' + (demo.on ? '演示模式（无 window.ksu）' : 'KernelSU 注入') + '</span></div>' +
      '</div></div>';

    /* 组件版本 */
    h += '<div class="card"><div class="card-head"><div><div class="card-title">' + icon('i-cube') + '组件版本清单</div>' +
      '<div class="card-sub">内置包版本 vs 已安装版本</div></div></div><div class="about-rows">' +
      CORES.map(function (c) {
        var d = store.cores[c.id] || {};
        var st = coreStatus(c, d);
        return '<div class="about-row"><span class="k">' + esc(c.name) + '</span><span class="v">' +
          esc(isOn(d.installed) ? 'v' + dash(d.version) : '未安装') + ' / 内置 v' + esc(dash(d.bundledVersion)) + ' · ' + esc(st.text) + '</span></div>';
      }).join('') +
      '</div></div>';

    /* 检测软件库 */
    var det = store.detect || { installedCount: 0, total: DETECT_TOTAL };
    h += '<div class="card"><div class="card-head"><div><div class="card-title">' + icon('i-bug') + '内置检测软件库</div>' +
      '<div class="card-sub">内置 ' + esc(dash(det.total || DETECT_TOTAL)) + ' 款常见检测软件识别规则，已安装 ' + esc(dash(det.installedCount)) + ' 款</div></div></div>' +
      '<div class="field-help">检测软件清单来自 detector-apps.ini，用于自动生成隐藏目标；可到「隐藏」页手动补充自定义包名。</div></div>';

    /* 使用 4 步 */
    h += '<div class="card"><div class="card-head"><div><div class="card-title">' + icon('i-book') + '使用方法</div>' +
      '<div class="card-sub">4 步完成部署</div></div></div><div class="steps">' +
      '<div class="step"><span class="step-num">1</span><span class="step-body"><b>刷入模块</b><span>在内核管理器里刷入 一键隐藏Pro-v2.1-fix-全量包.zip，刷入后重启一次。</span></span></div>' +
      '<div class="step"><span class="step-num">2</span><span class="step-body"><b>重启设备</b><span>重启让 Zygisk Next 与模块二进制生效，然后打开本 WebUI。</span></span></div>' +
      '<div class="step"><span class="step-num">3</span><span class="step-body"><b>一键补装</b><span>在「组件」页补装 HMA-OSS / LSPosed / OhMyKeymint（已内置，离线安装）。</span></span></div>' +
      '<div class="step"><span class="step-num">4</span><span class="step-body"><b>应用隐藏</b><span>在「隐藏」页选择目标与预设，点「应用隐藏配置」；需要重启的项会提示。</span></span></div>' +
      '</div></div>';

    /* FAQ */
    h += '<div class="card"><div class="card-head"><div><div class="card-title">' + icon('i-search') + 'FAQ</div></div></div><div class="faq">' +
      FAQS.map(function (f, i) { return faqItem(i, f[0], f[1]); }).join('') + '</div></div>';

    /* 免责声明 */
    h += '<div class="card"><div class="disclaimer"><b>免责声明</b><br>' +
      '本模块仅供个人学习与研究使用，刷机与修改系统组件存在风险，请自行承担。请遵守当地法律法规与软件许可协议；' +
      '不要用于绕过支付风控、身份验证等正当安全机制。因使用本模块造成的设备异常、数据丢失或账号问题，作者不承担责任。</div></div>';

    /* 复制诊断 */
    h += '<div class="card"><div class="card-head"><div><div class="card-title">' + icon('i-bug') + '诊断信息</div>' +
      '<div class="card-sub">汇总环境、组件、自检与错误，便于反馈问题</div></div></div>' +
      '<button class="btn btn-primary btn-block" type="button" data-act="diag-copy">' + icon('i-copy') + '<span>复制诊断信息</span></button>' +
      '<div class="field-help text-center">不包含 keybox 私钥与用户应用数据</div></div>';

    return h;
  };

  /* =========================================================
   * 12. 写操作封装（loading / 成功 toast / 失败 modal）
   * ========================================================= */

  var lastSheetText = '';

  async function writeOp(opts) {
    if (demo.on && !opts.demoSim) {
      toast('演示模式，未执行：' + (opts.label || '该操作'), 'info');
      return { ok: false, demo: true };
    }
    var btn = opts.btn || null;
    if (btn) setLoading(btn, true);
    try {
      var res = await lx(opts.sub, opts.timeout || 45000);
      if (res.errno !== 0) {
        var err = new Error(errText(res));
        err.tail = outputTail(res, 20).join('\n');
        throw err;
      }
      var parsed = parseOutput(res.stdout);
      if (opts.success) toast(opts.success, 'ok');
      if (opts.after) { try { await opts.after(parsed); } catch (e) { /* 后处理失败不否定主操作 */ } }
      return { ok: true, parsed: parsed, res: res };
    } catch (e) {
      showErrorModal(opts.errorTitle || ((opts.label || '操作') + '失败'), e, 'sh ' + LX + ' ' + opts.sub, e.tail || '');
      return { ok: false, error: e };
    } finally {
      if (btn) setLoading(btn, false);
    }
  }

  /* ---------- 重启 ---------- */
  async function doReboot() {
    var ok = await confirmDialog({
      title: '确认重启设备？',
      body: '重启会断开当前调试连接，并让 Zygisk / keymint 等更改生效。设备大约需要 1-2 分钟重新启动。',
      risk: '本 WebUI 绝不自动重启，只有你在这里确认后才会执行。',
      confirmLabel: '确认重启'
    });
    if (!ok) return;
    if (demo.on) { toast('演示模式，未执行：重启设备', 'info'); return; }
    try {
      var res = await lx('reboot', 20000);
      if (res.errno !== 0) throw new Error(errText(res));
      toast('已发送重启指令，设备即将重启…', 'ok');
    } catch (e) {
      showErrorModal('重启失败', e, 'sh ' + LX + ' reboot');
    }
  }

  /* ---------- 打开应用 / 管理器 ---------- */
  async function openTarget(target, isPkg) {
    if (!target) return;
    if (demo.on) { toast('演示模式，未执行：打开 ' + target, 'info'); return; }
    try {
      var res = await lx('open ' + q(target), 25000);
      if (res.errno !== 0) throw new Error(errText(res));
      toast('已打开 ' + (isPkg ? pkgLabel(target) : target), 'ok');
    } catch (e) {
      showErrorModal('打开失败', e, 'sh ' + LX + ' open ' + q(target));
    }
  }

  /* ---------- 自检 ---------- */
  function selfcheckSheet(sc) {
    var body = '<div class="summary-line"><span>得分 <b>' + sc.score + '</b></span>' +
      '<span>通过 <b>' + sc.pass + '</b></span><span>警告 <b>' + sc.warn + '</b></span><span>失败 <b>' + sc.fail + '</b></span></div>' +
      '<div class="det-list mt-10">' +
      (sc.items.length ? sc.items.map(function (it) {
        var cls = it.status === 'pass' ? 'pill-ok' : (it.status === 'fail' ? 'pill-bad' : 'pill-warn');
        var txt = it.status === 'pass' ? '通过' : (it.status === 'fail' ? '失败' : '警告');
        return '<div class="det-item"><span class="det-main"><span class="det-name">' + esc(it.name) + '</span>' +
          '<span class="det-cat">' + esc(it.detail) + '</span></span>' + pill(cls, txt) + '</div>';
      }).join('') : '<div class="empty"><div class="empty-text">没有自检项</div></div>') +
      '</div>';
    openModal({
      title: '自检结果',
      icon: 'i-activity',
      body: body,
      buttons: [
        { label: '复制结果', act: 'copy-sheet', variant: 'btn-ghost', icon: 'i-copy' },
        { label: '关闭', act: 'modal-close', variant: 'btn-primary', icon: 'i-check' }
      ]
    });
    lastSheetText = '自检 score=' + sc.score + ' pass=' + sc.pass + ' warn=' + sc.warn + ' fail=' + sc.fail + '\n' +
      sc.items.map(function (it) { return '[' + it.status + '] ' + it.name + '：' + it.detail; }).join('\n');
  }

  async function runSelfcheck(btn) {
    setLoading(btn, true);
    try {
      var res = await lx('selfcheck', 50000);
      if (res.errno !== 0) throw new Error(errText(res));
      var sc = parseSelfcheck(res.stdout);
      store.selfcheck = sc;
      renderPage();
      selfcheckSheet(sc);
      if (demo.on) toast('演示模式：展示模拟自检结果', 'info');
    } catch (e) {
      showErrorModal('自检失败', e, 'sh ' + LX + ' selfcheck');
    } finally {
      setLoading(btn, false);
    }
  }

  /* =========================================================
   * 13. HMA 配置合并（严格按 SPEC §6.3，在浏览器端完成）
   * ========================================================= */

  function cloneJson(v) { return JSON.parse(JSON.stringify(v)); }

  function mergeHmaConfig(base, opts) {
    opts = opts || {};
    var cfg = (base && typeof base === 'object' && !Array.isArray(base)) ? cloneJson(base) : {};

    /* 顶层开关：保留未知字段，强制保守配置 */
    cfg.configVersion = typeof cfg.configVersion === 'number' ? cfg.configVersion : 95;
    cfg.detailLog = false;
    cfg.errorOnlyLog = true;
    cfg.maxLogSize = 256;
    cfg.forceMountData = true;
    cfg.skipSystemAppDataIsolation = true;
    cfg.altAppDataIsolation = false;
    cfg.altVoldAppDataIsolation = false;
    cfg.disableActivityLaunchProtection = false;

    /* 这 5 个字段原样保留 */
    ['templates', 'settingsTemplates', 'disabledHooks', 'ignoredPackagesForPresets', 'defaultConfig'].forEach(function (k) {
      if (cfg[k] === undefined) {
        cfg[k] = (k === 'templates' || k === 'settingsTemplates' || k === 'defaultConfig') ? {} : [];
      }
    });

    var scope = (cfg.scope && typeof cfg.scope === 'object' && !Array.isArray(cfg.scope)) ? cfg.scope : {};
    var presets = uniq(opts.presets || []);
    var settingsPresets = opts.devOptions ? ['dev_options'] : [];
    var extras = uniq(opts.extras || []);
    var targets = uniq(opts.targets || []);

    targets.forEach(function (t) {
      var cur = (scope[t] && typeof scope[t] === 'object' && !Array.isArray(scope[t])) ? scope[t] : {};
      var next = {};
      Object.keys(cur).forEach(function (k) { next[k] = cur[k]; });
      next.useWhitelist = false;
      next.excludeSystemApps = true;
      next.hideInstallationSource = !!opts.hideInstallSource;
      next.hideSystemInstallationSource = true;
      next.applyPresets = uniq((Array.isArray(next.applyPresets) ? next.applyPresets : []).concat(presets));
      next.applySettingsPresets = uniq((Array.isArray(next.applySettingsPresets) ? next.applySettingsPresets : []).concat(settingsPresets));
      next.applyTemplates = Array.isArray(next.applyTemplates) ? next.applyTemplates : [];
      next.extraAppList = uniq((Array.isArray(next.extraAppList) ? next.extraAppList : []).concat(extras));
      scope[t] = next;
    });
    cfg.scope = scope;
    return cfg;
  }

  async function applyHideConfig(btn) {
    if (demo.on) { toast('演示模式，未执行：应用隐藏配置', 'info'); return; }
    if (!(store.cores.hma_oss_zygisk && isOn(store.cores.hma_oss_zygisk.installed))) {
      toast('HMA-OSS 未安装，请先到组件页补装', 'bad');
      return;
    }
    if (!ui.presets.length) { toast('至少选择一个隐藏预设', 'bad'); return; }
    var targets = hideTargetList();
    if (!targets.length) { toast('目标应用为空，请先选择隐藏范围', 'bad'); return; }
    if (btn) setLoading(btn, true);
    try {
      toast('正在读取 HMA 现有配置…', 'info');
      var dumpRes = await lx('hma dump', 30000);
      if (dumpRes.errno !== 0) throw new Error('读取现有配置失败：' + errText(dumpRes));
      var base = {};
      var b64 = String(dumpRes.stdout || '').trim();
      if (b64) {
        try { base = JSON.parse(b64decode(b64)); }
        catch (e) { throw new Error('HMA 现有配置解析失败：' + e.message); }
      }
      var merged = mergeHmaConfig(base, {
        targets: targets,
        presets: ui.presets,
        extras: ui.extras,
        hideInstallSource: ui.hideInstallSource,
        devOptions: ui.devOptions
      });
      var json = JSON.stringify(merged, null, 2);
      if (byteLen(json) > 1048576) throw new Error('合并后的 HMA 配置超过 1 MB，已中止（请减少目标数量）');
      var w = await lx('b64-write ' + q(STATE + '/hma_last.json') + ' ' + b64encode(json), 30000);
      if (w.errno !== 0) throw new Error('写入 hma_last.json 失败：' + errText(w));

      /* 覆盖统计用的目标列表（失败不阻断主流程） */
      try {
        var tRes = await lx('b64-write ' + q(STATE + '/targets.txt') + ' ' + b64encode(targets.join('\n') + '\n'), 30000);
        if (tRes.errno !== 0) toast('目标列表写入失败（不影响主配置）', 'bad');
      } catch (e2) { /* ignore */ }

      toast('正在应用隐藏配置（写入后自动备份旧配置）…', 'info');
      var applyRes = await lx('hma apply', 60000);
      if (applyRes.errno !== 0) throw new Error('hma apply 失败：' + errText(applyRes));
      var applyKv = kvOf(parseOutput(applyRes.stdout), 'hmaApply');
      var mode = applyKv.mode || '';
      var reloaded = applyKv.reloaded || '0';

      /* 成功后把选择持久化到 config.ini（失败只提示，不影响已应用的配置） */
      try {
        var ps = await lx('presets-set ' + q(ui.presets.join(',')), 20000);
        var ts = await lx('targets-set ' + q(ui.targetMode === 'detector' ? '' : targets.join(',')), 20000);
        var es = await lx('extras-set ' + q(ui.extras.join(',')), 20000);
        if (ps.errno !== 0 || ts.errno !== 0 || es.errno !== 0) toast('配置已应用，但部分选择未能写回 config.ini', 'bad');
      } catch (e3) { /* ignore */ }

      ui.hmaDirty = false;
      await refreshAll({ silent: true });
      var msg = reloaded === '1'
        ? '配置已写入，HMA 已触发热重载，通常数秒内生效。'
        : '配置已写入，但 HMA 暂未热重载（reloaded=0）；HMA 下次加载或重启后生效。';
      openModal({
        title: '隐藏配置已应用',
        icon: 'i-check',
        body: '<p class="modal-text">' + esc(msg) + '</p>' +
          '<div class="summary-line"><span>目标 <b>' + targets.length + '</b></span>' +
          '<span>workMode <b>' + esc(dash(mode)) + '</b></span>' +
          '<span>reloaded <b>' + esc(reloaded) + '</b></span></div>' +
          '<div class="info-note">' + icon('i-info') + '<span>如需让所有检测软件都看不到目标应用，可到检测软件里复测；失败可到「工具 → 恢复备份」回滚。</span></div>',
        buttons: [{ label: '好', act: 'modal-close', variant: 'btn-primary', icon: 'i-check' }]
      });
      toast('隐藏配置已应用', 'ok');
    } catch (e) {
      showErrorModal('应用隐藏配置失败', e, 'hma dump → merge → b64-write → hma apply');
    } finally {
      if (btn) setLoading(btn, false);
    }
  }

  async function quickApply(btn) {
    var targets = hideTargetList();
    var ok = await confirmDialog({
      title: '应用隐藏配置？',
      body: '将把当前隐藏范围（目标 <b>' + targets.length + '</b> 个应用）与已选预设写入 HMA，写入前会自动备份旧配置。',
      danger: false,
      confirmLabel: '应用配置'
    });
    if (!ok) return;
    await applyHideConfig(btn);
  }

  /* =========================================================
   * 14. Keybox / 自定义名单
   * ========================================================= */

  function validateKeyboxXml(text) {
    var s = String(text || '');
    if (!s.trim()) return '内容为空，请粘贴 keybox XML';
    var size = byteLen(s);
    if (size > 65536) return '文件超过 64 KB（当前 ' + size + ' 字节）';
    var required = ['<AndroidAttestation', '<Keybox', '<PrivateKey', '<Certificate'];
    for (var i = 0; i < required.length; i++) {
      if (s.indexOf(required[i]) < 0) return '缺少必需节点 ' + required[i];
    }
    try {
      var doc = new DOMParser().parseFromString(s, 'application/xml');
      var errs = doc.getElementsByTagName('parsererror');
      if (errs && errs.length) return 'XML 解析失败，请检查格式是否完整';
    } catch (e) {
      return 'XML 解析失败：' + e.message;
    }
    return '';
  }

  async function keyboxBuiltin(btn) {
    var ok = await confirmDialog({
      title: '使用内置 keybox？',
      body: '将把模块内置 keybox 写入 /data/misc/keystore/omk/keybox.xml，旧文件自动备份，keymint 服务随后重启。',
      risk: '使用公开 / 共享 keybox 可能被检测端标记，请确认来源可信。',
      confirmLabel: '写入内置 keybox'
    });
    if (!ok) return;
    if (demo.on) { toast('演示模式，未执行：使用内置 keybox', 'info'); return; }
    var r = await writeOp({ sub: 'omk keybox builtin', label: '写入内置 keybox', btn: btn, success: '内置 keybox 已写入，keymint 将重启' });
    if (r.ok) setTimeout(function () { refreshAll({ silent: true }); }, 800);
  }

  async function keyboxUseFile(path) {
    if (!path) return;
    var ok = await confirmDialog({
      title: '使用这个 keybox？',
      body: '将用 <b>' + esc(path) + '</b> 替换当前 keybox，旧文件自动备份，keymint 服务随后重启。',
      risk: '请确认该 XML 来源可信；错误的 keybox 可能导致部分应用校验失败。',
      confirmLabel: '写入 keybox'
    });
    if (!ok) return;
    if (demo.on) { toast('演示模式，未执行：写入 keybox', 'info'); return; }
    var r = await writeOp({ sub: 'omk keybox ' + q(path), label: '写入 keybox', success: 'keybox 已写入，keymint 将重启' });
    if (r.ok) setTimeout(function () { refreshAll({ silent: true }); }, 800);
  }

  async function keyboxPick() {
    try {
      var dirs = ['/sdcard/Download', '/sdcard'];
      var files = [];
      var seen = {};
      for (var i = 0; i < dirs.length; i++) {
        var res = await lx('files ' + q(dirs[i]) + ' xml', 20000);
        if (res.errno !== 0) continue;
        parseFiles(res.stdout).forEach(function (f) {
          var path = dirs[i] + '/' + f.name;
          if (seen[path]) return;
          seen[path] = 1;
          files.push({ name: f.name, path: path, size: f.size, mtime: f.mtime });
        });
      }
      if (!files.length) {
        openModal({
          title: '没有找到 XML 文件',
          icon: 'i-file',
          body: '<p class="modal-text">在 /sdcard/Download 与 /sdcard 根目录都没有找到 xml 文件。请先把 keybox.xml 放到手机下载目录，或使用「粘贴 XML」。</p>',
          buttons: [{ label: '关闭', act: 'modal-close', variant: 'btn-primary' }]
        });
        return;
      }
      openSheet({
        title: '选择 keybox 文件',
        icon: 'i-key',
        body: '<div class="info-note">' + icon('i-info') + '<span>只会读取 XML 内容做校验，不会回显私钥。</span></div>' +
          '<div class="pick-list">' + files.map(function (f) {
            return '<div class="det-item"><span class="det-main"><span class="det-name">' + esc(f.name) + '</span>' +
              '<span class="det-cat">' + esc(f.path) + ' · ' + esc(dash(f.size)) + ' B</span></span>' +
              '<button class="btn btn-sm btn-ghost" type="button" data-act="keybox-file" data-arg="' + esc(f.path) + '">使用</button></div>';
          }).join('') + '</div>',
        buttons: [{ label: '关闭', act: 'modal-close', variant: 'btn-primary' }]
      });
    } catch (e) {
      showErrorModal('读取文件列表失败', e, 'files /sdcard/Download xml');
    }
  }

  function keyboxPaste() {
    openSheet({
      title: '粘贴 keybox XML',
      icon: 'i-key',
      body: '<p class="modal-text">粘贴完整的 keybox XML 内容。前端会校验大小（≤64 KB）与必需节点，然后写入状态目录并交给 OhMyKeymint。</p>' +
        '<textarea class="textarea" id="keyboxXmlInput" placeholder="&lt;?xml version=&quot;1.0&quot;?&gt;&#10;&lt;AndroidAttestation&gt;…" spellcheck="false"></textarea>' +
        '<div id="keyboxXmlError" class="field-help"></div>' +
        '<div class="info-note">' + icon('i-info') + '<span>写入前会自动备份旧 keybox；操作会触发 keymint 重启。</span></div>',
      buttons: [
        { label: '取消', act: 'modal-close', variant: 'btn-ghost' },
        { label: '校验并写入', act: 'keybox-paste-submit', variant: 'btn-primary', icon: 'i-check' }
      ]
    });
  }

  async function keyboxPasteSubmit() {
    var ta = $('#keyboxXmlInput');
    var errBox = $('#keyboxXmlError');
    var text = ta ? ta.value : '';
    var err = validateKeyboxXml(text);
    if (errBox) {
      errBox.textContent = err;
      errBox.className = err ? 'risk-note' : 'field-help';
    }
    if (err) return;
    if (demo.on) { toast('演示模式，未执行：写入 keybox', 'info'); closeModal(); return; }
    var path = STATE + '/tmp/keybox-paste-' + Date.now() + '.xml';
    var r = await writeOp({ sub: 'b64-write ' + q(path) + ' ' + b64encode(text), label: '上传 keybox', success: 'keybox 上传成功' });
    if (!r.ok) return;
    var r2 = await writeOp({ sub: 'omk keybox ' + q(path), label: '写入 keybox', success: 'keybox 已写入，keymint 将重启' });
    if (r2.ok) { closeModal(); setTimeout(function () { refreshAll({ silent: true }); }, 800); }
  }

  function pkgValid(pkg) {
    return /^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z][A-Za-z0-9_]*)+$/.test(String(pkg || ''));
  }

  function addExtra() {
    var input = $('#extraInput');
    if (!input) return;
    var v = String(input.value || '').trim();
    if (!pkgValid(v)) { toast('包名格式不正确（示例：com.example.app）', 'bad'); return; }
    if (ui.extras.indexOf(v) >= 0) { toast('该包名已在名单里', 'bad'); return; }
    ui.extras.push(v);
    ui.hmaDirty = true;
    renderPage();
    var again = $('#extraInput');
    if (again && again.focus) again.focus();
    toast('已加入自定义名单，记得保存', 'ok');
  }

  function removeExtra(pkg) {
    ui.extras = ui.extras.filter(function (p) { return p !== pkg; });
    ui.hmaDirty = true;
    renderPage();
  }

  async function saveExtras(btn) {
    var r = await writeOp({ sub: 'extras-set ' + q(ui.extras.join(',')), label: '保存自定义名单', btn: btn, success: '自定义名单已保存' });
    if (r.ok) refreshAll({ silent: true });
  }

  /* =========================================================
   * 15. 工具页动作
   * ========================================================= */

  function readonlySheet(title, content, emptyHint) {
    lastSheetText = content || '';
    var body = content
      ? '<pre class="modal-pre code-view">' + esc(content) + '</pre>'
      : '<div class="empty"><div class="empty-ico">' + icon('i-file') + '</div><div class="empty-text">' + esc(emptyHint || '内容为空') + '</div></div>';
    var buttons = [];
    if (content) buttons.push({ label: '复制内容', act: 'copy-sheet', variant: 'btn-ghost', icon: 'i-copy' });
    buttons.push({ label: '关闭', act: 'modal-close', variant: 'btn-primary' });
    openSheet({ title: title, icon: 'i-file', body: body, buttons: buttons });
  }

  async function showHmaJson() {
    try {
      var res = await lx('hma dump', 30000);
      if (res.errno !== 0) throw new Error(errText(res));
      var b64 = String(res.stdout || '').trim();
      if (!b64) { readonlySheet('HMA 配置 JSON', '', 'HMA 还没有生成运行配置（config.json 不存在），先应用一次隐藏配置。'); return; }
      var obj = JSON.parse(b64decode(b64));
      readonlySheet('HMA 配置 JSON（只读）', JSON.stringify(obj, null, 2));
    } catch (e) {
      showErrorModal('读取 HMA 配置失败', e, 'sh ' + LX + ' hma dump');
    }
  }

  async function showStateIni() {
    try {
      var res = await lx('b64-read ' + q(STATE + '/state.ini'), 20000);
      if (res.errno !== 0) throw new Error(errText(res));
      readonlySheet('state.ini（只读）', b64decode(String(res.stdout || '').trim()));
    } catch (e) {
      showErrorModal('读取 state.ini 失败', e, 'b64-read ' + STATE + '/state.ini');
    }
  }

  async function showInjector() {
    try {
      var text = '';
      var res = await lx('omk injector-get', 20000);
      if (res.errno === 0) {
        var kv = kvOf(parseOutput(res.stdout), 'injector');
        if (kv.data) text = b64decode(kv.data);
        if (!text && kv.path) lastSheetText = kv.path;
      }
      if (!text) {
        var r2 = await lx('b64-read ' + q('/data/misc/keystore/omk/injector.toml'), 20000);
        if (r2.errno === 0 && String(r2.stdout || '').trim()) text = b64decode(String(r2.stdout).trim());
      }
      if (!text) { readonlySheet('injector.toml（只读）', '', 'OhMyKeymint 未提供 injector.toml（可能尚未接管或路径不同）。'); return; }
      readonlySheet('injector.toml（只读）', text);
    } catch (e) {
      showErrorModal('读取 injector.toml 失败', e, 'omk injector-get');
    }
  }

  async function showOmkConfig() {
    try {
      var text = '';
      var res = await lx('omk config-get', 20000);
      if (res.errno === 0) {
        var kv = kvOf(parseOutput(res.stdout), 'config');
        if (kv.data) text = b64decode(kv.data);
      }
      if (!text) {
        var r2 = await lx('b64-read ' + q('/data/misc/keystore/omk/omk.toml'), 20000);
        if (r2.errno === 0 && String(r2.stdout || '').trim()) text = b64decode(String(r2.stdout).trim());
      }
      if (!text) { readonlySheet('OhMyKeymint 配置', '', '没有读到 OMK 配置文件（可能尚未接管）。'); return; }
      readonlySheet('OhMyKeymint 配置（只读）', text);
    } catch (e) {
      showErrorModal('读取 OMK 配置失败', e, 'omk config-get');
    }
  }

  async function refreshLogs(btn) {
    setLoading(btn, true);
    try {
      await fetchLogs(120);
      toast('日志已刷新', 'ok');
    } catch (e) {
      showErrorModal('刷新日志失败', e, 'log 120');
    } finally {
      setLoading(btn, false);
    }
  }

  async function clearLogs(btn) {
    var ok = await confirmDialog({
      title: '清空运行日志？',
      body: '将清空 run.log（脚本会先备份旧日志），已导出的日志文件不受影响。',
      confirmLabel: '清空日志'
    });
    if (!ok) return;
    var r = await writeOp({ sub: 'logclear', label: '清空日志', btn: btn, success: '日志已清空' });
    if (r.ok) { await fetchLogs(80).catch(function () { /* ignore */ }); }
  }

  async function exportLogs(btn) {
    var r = await writeOp({ sub: 'logexport', label: '导出日志', btn: btn, success: '日志已导出' });
    if (!r.ok) return;
    var kv = kvOf(r.parsed, 'export');
    openModal({
      title: '日志已导出',
      icon: 'i-check',
      body: '<p class="modal-text">导出文件：</p><div class="modal-cmd"><code>' + esc(dash(kv.path)) + '</code></div>' +
        '<p class="modal-text">可以直接在文件管理器打开，或到「恢复备份」附近查看下载目录。</p>',
      buttons: [
        { label: '复制路径', act: 'copy-text', arg: kv.path || '', variant: 'btn-ghost', icon: 'i-copy' },
        { label: '关闭', act: 'modal-close', variant: 'btn-primary' }
      ]
    });
    lastSheetText = kv.path || '';
  }

  async function exportConfig(btn) {
    var r = await writeOp({ sub: 'export', label: '导出配置', btn: btn, success: '配置包已导出' });
    if (!r.ok) return;
    var kv = kvOf(r.parsed, 'export');
    openModal({
      title: '配置已导出',
      icon: 'i-check',
      body: '<p class="modal-text">导出文件：</p><div class="modal-cmd"><code>' + esc(dash(kv.path)) + '</code></div>' +
        '<p class="modal-text">该文件包含 config.ini 与 hma_last.json，可通过「导入配置」恢复。</p>',
      buttons: [
        { label: '复制路径', act: 'copy-text', arg: kv.path || '', variant: 'btn-ghost', icon: 'i-copy' },
        { label: '关闭', act: 'modal-close', variant: 'btn-primary' }
      ]
    });
    lastSheetText = kv.path || '';
  }

  async function listImportFiles() {
    var dirs = [DOWNLOAD_DIR, '/sdcard/Download'];
    var files = [];
    for (var i = 0; i < dirs.length; i++) {
      var res = await lx('files ' + q(dirs[i]) + ' json', 20000);
      if (res.errno !== 0) continue;
      parseFiles(res.stdout).forEach(function (f) {
        files.push({ name: f.name, path: dirs[i] + '/' + f.name, size: f.size, mtime: f.mtime });
      });
      if (files.length) break;
    }
    return files;
  }

  async function openImportList() {
    try {
      var files = await listImportFiles();
      if (!files.length) {
        openModal({
          title: '没有找到配置包',
          icon: 'i-upload',
          body: '<p class="modal-text">在下载目录没有找到 json 配置包。请先在「工具」页导出配置，或把配置包放到 /sdcard/Download。</p>',
          buttons: [{ label: '关闭', act: 'modal-close', variant: 'btn-primary' }]
        });
        return;
      }
      openSheet({
        title: '导入配置包',
        icon: 'i-upload',
        body: '<div class="risk-note">' + icon('i-warn') + '<span>导入会覆盖当前配置，脚本会先自动备份；导入前请确认文件来源可信。</span></div>' +
          '<div class="pick-list">' + files.map(function (f) {
            return '<div class="det-item"><span class="det-main"><span class="det-name">' + esc(f.name) + '</span>' +
              '<span class="det-cat">' + esc(dash(f.size)) + ' B · ' + esc(fmtWhen(f.mtime)) + '</span></span>' +
              '<button class="btn btn-sm btn-ghost" type="button" data-act="import-file" data-arg="' + esc(f.path) + '">导入</button></div>';
          }).join('') + '</div>',
        buttons: [{ label: '关闭', act: 'modal-close', variant: 'btn-primary' }]
      });
    } catch (e) {
      showErrorModal('读取配置包列表失败', e, 'files ' + DOWNLOAD_DIR + ' json');
    }
  }

  async function importFile(path) {
    if (!path) return;
    var ok = await confirmDialog({
      title: '导入这个配置包？',
      body: '将从 <b>' + esc(path) + '</b> 导入配置，覆盖当前 config.ini 与 hma_last.json。脚本会先自动做一次备份。',
      risk: '危险操作：可能改变隐藏范围与预设。',
      confirmLabel: '导入配置'
    });
    if (!ok) return;
    var r = await writeOp({ sub: 'import ' + q(path), label: '导入配置', success: '配置已导入' });
    if (r.ok) { closeModal(); refreshAll({ silent: true }); }
  }

  async function backupNow(btn) {
    var r = await writeOp({ sub: 'backup', label: '立即备份', btn: btn, success: '备份完成' });
    if (!r.ok) return;
    var kv = kvOf(r.parsed, 'backup');
    lockToast('备份完成：' + dash(kv.id));
    refreshAll({ silent: true });
  }

  function lockToast(msg) { toast(msg, 'ok'); }

  async function openRestoreList() {
    try {
      var res = await lx('backups', 20000);
      if (res.errno !== 0) throw new Error(errText(res));
      var rows = parseBackups(res.stdout);
      if (!rows.length) {
        openModal({
          title: '还没有备份',
          icon: 'i-refresh',
          body: '<p class="modal-text">备份目录为空。可以在「工具」页点「立即备份」手动创建一份，或在应用隐藏 / keybox 变更时脚本会自动备份。</p>',
          buttons: [{ label: '关闭', act: 'modal-close', variant: 'btn-primary' }]
        });
        return;
      }
      openSheet({
        title: '恢复备份',
        icon: 'i-refresh',
        body: '<div class="risk-note">' + icon('i-warn') + '<span>恢复会用备份覆盖当前配置与 keybox。恢复前脚本会自动再备份一次当前状态，但请确认要从哪一份恢复。</span></div>' +
          '<div class="pick-list">' + rows.map(function (b) {
            return '<div class="det-item"><span class="det-main"><span class="det-name">' + esc(b.id) + '</span>' +
              '<span class="det-cat">' + esc(fmtWhen(b.mtime)) + ' · ' + esc(fmtKB(b.sizeKB)) + '</span></span>' +
              '<button class="btn btn-sm btn-danger" type="button" data-act="restore-id" data-arg="' + esc(b.id) + '">恢复</button></div>';
          }).join('') + '</div>',
        buttons: [{ label: '关闭', act: 'modal-close', variant: 'btn-primary' }]
      });
    } catch (e) {
      showErrorModal('读取备份列表失败', e, 'sh ' + LX + ' backups');
    }
  }

  async function restoreBackup(id) {
    var ok = await confirmDialog({
      title: '恢复这个备份？',
      body: '将从备份 <b>' + esc(id) + '</b> 恢复配置与 keybox。恢复前会自动备份当前状态，但恢复后需要重启让部分改动生效。',
      risk: '危险操作：会覆盖当前配置。',
      confirmLabel: '确认恢复'
    });
    if (!ok) return;
    var r = await writeOp({ sub: 'restore ' + q(id), label: '恢复备份', success: '已从备份恢复' });
    if (r.ok) { closeModal(); refreshAll({ silent: true }); }
  }

  async function initStateDir(btn) {
    var ok = await confirmDialog({
      title: '重新初始化状态目录？',
      body: '将确保 /data/adb/oneclickhide 下的目录、默认 config.ini 与日志存在（幂等操作，不会删除已有配置）。',
      danger: false,
      confirmLabel: '初始化'
    });
    if (!ok) return;
    var r = await writeOp({ sub: 'init', label: '初始化状态目录', btn: btn, success: '状态目录已就绪' });
    if (r.ok) refreshAll({ silent: true });
  }

  async function clearJobs(btn) {
    var ok = await confirmDialog({
      title: '清空任务记录？',
      body: '将删除 /data/adb/oneclickhide/jobs 下的历史任务记录（日志与状态文件），不影响已安装组件。',
      confirmLabel: '清空记录'
    });
    if (!ok) return;
    var r = await writeOp({ sub: 'jobs-clear', label: '清空任务记录', btn: btn, success: '任务记录已清空' });
    if (r.ok) {
      ui.job = null;
      if (pollingTimer) { clearTimeout(pollingTimer); pollingTimer = null; }
      renderPage();
    }
  }

  async function restartOmk(btn) {
    var ok = await confirmDialog({
      title: '重启 keymint 服务？',
      body: '将触发 keymint / injector 重启，期间 keybox 短暂失效，约 1-2 分钟后恢复；正在使用银行类应用时不要操作。',
      risk: '重启期间部分依赖 keymint 的应用可能校验失败。',
      confirmLabel: '重启服务'
    });
    if (!ok) return;
    var r = await writeOp({ sub: 'omk restart', label: '重启 keymint 服务', btn: btn, success: '已触发 keymint 重启（约 1-2 分钟恢复）' });
    if (r.ok) setTimeout(function () { refreshAll({ silent: true }); }, 2000);
  }

  /* ---------- 设备信息 / 更多菜单 / 错误列表 ---------- */
  function showDeviceInfo() {
    var env = store.env || {};
    var rows = [
      ['设备', dash(env.device) + ' · ' + dash(env.model)],
      ['系统', 'Android ' + dash(env.android) + ' / API ' + dash(env.sdk)],
      ['架构', dash(env.arch)],
      ['Root', rootLabel(env.root) + ' ' + dash(env.rootVer)],
      ['模块版本', dash(env.moduleVersion)],
      ['状态目录', dash(env.stateDir)],
      ['待重启', pendingReboot() ? '是' : '否'],
      ['WebUI', demo.on ? '演示模式' : 'KernelSU 注入']
    ];
    openSheet({
      title: '设备信息',
      icon: 'i-device',
      body: '<div class="about-rows">' + rows.map(function (r) {
        return '<div class="about-row"><span class="k">' + esc(r[0]) + '</span><span class="v">' + esc(r[1]) + '</span></div>';
      }).join('') + '</div>',
      buttons: [{ label: '关闭', act: 'modal-close', variant: 'btn-primary' }]
    });
    lastSheetText = rows.map(function (r) { return r[0] + ': ' + r[1]; }).join('\n');
  }

  function showMoreSheet() {
    var items = [
      { act: 'export-config', label: '导出配置', icon: 'i-download' },
      { act: 'import-config', label: '导入配置', icon: 'i-upload' },
      { act: 'backup-now', label: '立即备份', icon: 'i-database' },
      { act: 'restore-list', label: '恢复备份', icon: 'i-refresh' },
      { act: 'log-clear', label: '清空日志', icon: 'i-trash' },
      { act: 'go-about', label: '关于', icon: 'i-info' }
    ];
    openSheet({
      title: '更多操作',
      icon: 'i-more',
      body: '<div class="tool-grid">' + items.map(function (it) {
        return '<button class="btn btn-sm btn-ghost" type="button" data-act="' + it.act + '">' + icon(it.icon) + '<span>' + esc(it.label) + '</span></button>';
      }).join('') + '</div>',
      buttons: [{ label: '关闭', act: 'modal-close', variant: 'btn-primary' }]
    });
  }

  function showErrorsSheet() {
    var errors = store.errors || [];
    var body = errors.length
      ? '<div class="pick-list">' + errors.map(function (e) {
        return '<div class="det-item"><span class="det-main"><span class="det-name">' + esc(e.label || e.key) + '</span>' +
          '<span class="det-cat">' + esc(e.error) + '</span></span></div>';
      }).join('') + '</div>'
      : '<div class="empty"><div class="empty-text">没有错误</div></div>';
    openSheet({
      title: '数据获取失败详情',
      icon: 'i-warn',
      body: '<p class="modal-text">以下只读命令失败，界面已降级显示可用部分：</p>' + body,
      buttons: [
        { label: '复制详情', act: 'copy-sheet', variant: 'btn-ghost', icon: 'i-copy' },
        { label: '重试刷新', act: 'refresh', variant: 'btn-primary', icon: 'i-refresh' }
      ]
    });
    lastSheetText = errors.map(function (e) { return (e.label || e.key) + ': ' + e.error; }).join('\n');
  }

  /* ---------- 自定义目标选择器 ---------- */
  function openTargetPicker() {
    var apps = uniq((store.apps || []).concat(ui.customTargets || []));
    var selected = {};
    (ui.customTargets || []).forEach(function (p) { selected[p] = 1; });
    var body = '<p class="modal-text">勾选需要纳入 HMA 隐藏的应用，然后点「确定」。</p>' +
      '<div class="inline-input-row field"><input class="input" id="pickSearch" type="text" placeholder="搜索包名" autocomplete="off" spellcheck="false"></div>' +
      '<div class="pick-list" id="pickList">' + apps.map(function (p) {
        return '<button type="button" class="pick-item' + (selected[p] ? ' is-checked' : '') + '" data-act="pick-app" data-arg="' + esc(p) + '">' +
          '<span class="pick-name">' + esc(p) + '</span><span class="pick-check">' + icon('i-check') + '</span></button>';
      }).join('') + '</div>';
    openSheet({
      title: '选择隐藏目标',
      icon: 'i-eye-off',
      body: body,
      buttons: [
        { label: '取消', act: 'modal-close', variant: 'btn-ghost' },
        { label: '确定', act: 'pick-confirm', variant: 'btn-primary', icon: 'i-check' }
      ],
      onMount: function (host) {
        var search = host.querySelector('#pickSearch');
        if (!search) return;
        search.addEventListener('input', function () {
          var kw = String(search.value || '').trim().toLowerCase();
          $$('#pickList .pick-item').forEach(function (item) {
            var pkg = item.getAttribute('data-arg') || '';
            item.classList.toggle('is-hidden', kw !== '' && pkg.toLowerCase().indexOf(kw) < 0);
          });
        });
      }
    });
  }

  /* =========================================================
   * 16. 动作分发
   * ========================================================= */

  function togglePreset(id) {
    var i = ui.presets.indexOf(id);
    if (i >= 0) {
      if (ui.presets.length <= 1) { toast('至少保留一个预设', 'bad'); return; }
      ui.presets.splice(i, 1);
    } else {
      ui.presets.push(id);
    }
    ui.hmaDirty = true;
    renderPage();
  }

  function goToolsLog() {
    ui.logFilter = 'all';
    navTo('tools');
    setTimeout(function () {
      var box = $('#logListBox');
      if (box && box.parentNode && box.parentNode.scrollIntoView) box.parentNode.scrollIntoView({ block: 'center' });
    }, 120);
  }

  async function handleAction(act, arg, node, ev) {
    if (!act) return;
    switch (act) {
      case 'refresh': closeModal(false); refreshAll(); break;
      case 'retry': location.reload(); break;
      case 'demo-mode':
        demo.on = true; demo.reason = '用户从错误页切换到演示模式'; bridge.real = false;
        refreshAll();
        break;
      case 'copy-diag': copyText(buildDiagText(), '诊断信息已复制'); break;
      case 'theme': toggleTheme(); break;
      case 'device-info': showDeviceInfo(); break;
      case 'more': showMoreSheet(); break;
      case 'show-errors': showErrorsSheet(); break;
      case 'demo-delay':
        demo.simDelay = !demo.simDelay;
        updateBanners();
        toast(demo.simDelay ? '已开启模拟后台延迟（展示 loading / 骨架屏）' : '已关闭模拟延迟', 'info');
        break;
      case 'go-overview': navTo('overview'); break;
      case 'go-components': navTo('components'); break;
      case 'go-hide': navTo('hide'); break;
      case 'go-tools': navTo('tools'); break;
      case 'go-about': navTo('about'); break;
      case 'go-tools-log': goToolsLog(); break;
      case 'go-core':
        if (arg) ui.expandedCore = arg;
        navTo('components');
        break;
      case 'core-expand':
        ui.expandedCore = ui.expandedCore === arg ? null : arg;
        renderPage();
        break;
      case 'reboot': await doReboot(); break;
      case 'install-all':
        navTo('components');
        setTimeout(function () { startInstallJob('all'); }, 60);
        break;
      case 'install-core':
        navTo('components');
        setTimeout(function () { startInstallJob(arg); }, 60);
        break;
      case 'job-copy': copyText(((ui.job && ui.job.lines) || []).join('\n'), '任务日志已复制'); break;
      case 'job-retry':
        if (ui.job && ui.job.actionArg) startInstallJob(ui.job.actionArg);
        else toast('没有可重试的任务', 'bad');
        break;
      case 'job-close':
        ui.job = null;
        if (pollingTimer) { clearTimeout(pollingTimer); pollingTimer = null; }
        renderPage();
        break;
      case 'job-reboot': await doReboot(); break;
      case 'open-app': await openTarget(arg, true); break;
      case 'open-target': await openTarget(arg, false); break;
      case 'run-selfcheck': await runSelfcheck(node); break;
      case 'quick-apply': await quickApply(node); break;
      case 'target-mode':
        ui.targetMode = arg || 'detector';
        ui.hmaDirty = true;
        renderPage();
        break;
      case 'pick-targets': openTargetPicker(); break;
      case 'pick-app':
        if (node) node.classList.toggle('is-checked');
        break;
      case 'pick-confirm': {
        var picked = $$('#pickList .pick-item.is-checked').map(function (n) { return n.getAttribute('data-arg'); }).filter(Boolean);
        ui.customTargets = uniq(picked);
        ui.targetMode = 'custom';
        ui.hmaDirty = true;
        closeModal();
        renderPage();
        toast('已选择 ' + ui.customTargets.length + ' 个目标应用', 'ok');
        break;
      }
      case 'preset-toggle': togglePreset(arg); break;
      case 'apply-hide': await applyHideConfig(node); break;
      case 'hma-bw-preview': await previewHmaBw(node); break;
      case 'hma-bw-apply': await applyHmaBw(node); break;
      case 'download': await downloadBundle(arg, node); break;
      case 'hma-install': await doHmaInstall(node); break;
      case 'zn-recommended': await doZnRecommended(node); break;
      case 'wireless-off': await doWirelessOff(node); break;
      case 'bw-mode': ui.bwMode = arg || 'both'; ui.bwStats = null; renderPage(); break;
      case 'bw-scope': ui.bwScope = arg || 'auto'; ui.bwStats = null; renderPage(); break;
      case 'keybox-builtin': await keyboxBuiltin(node); break;
      case 'keybox-pick': await keyboxPick(); break;
      case 'keybox-paste': keyboxPaste(); break;
      case 'keybox-file': await keyboxUseFile(arg); break;
      case 'keybox-paste-submit': await keyboxPasteSubmit(); break;
      case 'extra-add': addExtra(); break;
      case 'extra-remove': removeExtra(arg); break;
      case 'extras-save': await saveExtras(node); break;
      case 'log-filter': ui.logFilter = arg || 'all'; renderPage(); break;
      case 'log-refresh': await refreshLogs(node); break;
      case 'log-clear': await clearLogs(node); break;
      case 'log-export': await exportLogs(node); break;
      case 'log-copy': copyText((store.logs || []).join('\n'), '日志已复制'); break;
      case 'export-config': await exportConfig(node); break;
      case 'import-config': await openImportList(); break;
      case 'import-file': await importFile(arg); break;
      case 'backup-now': await backupNow(node); break;
      case 'restore-list': await openRestoreList(); break;
      case 'restore-id': await restoreBackup(arg); break;
      case 'adv-hma': await showHmaJson(); break;
      case 'adv-state': await showStateIni(); break;
      case 'adv-injector': await showInjector(); break;
      case 'adv-omk-config': await showOmkConfig(); break;
      case 'adv-config': readonlySheet('config.ini（只读）', store.configRaw || '', '还没有读到 config.ini'); break;
      case 'adv-init': await initStateDir(node); break;
      case 'maint-clear-jobs': await clearJobs(node); break;
      case 'maint-restart-omk': await restartOmk(node); break;
      case 'diag-copy': copyText(diagnosticsText(), '诊断信息已复制'); break;
      case 'faq-toggle':
        ui.faqOpen = (ui.faqOpen === toInt(arg, -1)) ? null : toInt(arg, null);
        renderPage();
        break;
      case 'copy-error': copyText(lastErrorText, '错误信息已复制'); break;
      case 'copy-sheet': copyText(lastSheetText, '已复制到剪贴板'); break;
      case 'copy-text': copyText(arg || '', '已复制'); break;
      case 'modal-ok': closeModal(true); break;
      case 'modal-cancel': closeModal(false); break;
      case 'modal-close': closeModal(false); break;
      case 'modal-close-bg': closeModal(false); break;
      default:
        break;
    }
  }

  /* ---------- change 事件：开关 / 下拉 ---------- */
  async function handleChange(act, target) {
    var checked = !!target.checked;
    switch (act) {
      case 'bw-include-all':
        ui.bwIncludeAll = checked;
        ui.bwStats = null;
        renderPage();
        break;
      case 'bw-hide-install':
        ui.bwHideInstall = checked;
        ui.bwStats = null;
        renderPage();
        break;
      case 'hide-install-source':
        ui.hideInstallSource = checked;
        ui.hmaDirty = true;
        break;
      case 'dev-options':
        ui.devOptions = checked;
        ui.hmaDirty = true;
        break;
      case 'autoapply': {
        var r = await writeOp({ sub: 'autoapply ' + (checked ? 'on' : 'off'), label: '修改开机自动应用', success: checked ? '已开启开机自动应用' : '已关闭开机自动应用' });
        if (r.ok) refreshAll({ silent: true }); else renderPage();
        break;
      }
      case 'zn-memory': {
        var mem = String(target.value || 'anonymous');
        if (['anonymous', 'default'].indexOf(mem) < 0) { renderPage(); break; }
        var r2 = await writeOp({ sub: 'zn set memory ' + mem, label: '修改 Zygisk 内存方式', success: '内存方式已更新（部分改动需重启）' });
        if (r2.ok) refreshAll({ silent: true }); else renderPage();
        break;
      }
      case 'zn-linker': {
        var r3 = await writeOp({ sub: 'zn set linker ' + (checked ? '1' : '0'), label: '修改内置 linker', success: '内置 linker 已更新（需重启）' });
        if (r3.ok) refreshAll({ silent: true }); else renderPage();
        break;
      }
      case 'zn-klog': {
        var r4 = await writeOp({ sub: 'zn set klog ' + (checked ? '1' : '0'), label: '修改 klog', success: 'klog 已更新' });
        if (r4.ok) refreshAll({ silent: true }); else renderPage();
        break;
      }
      case 'zn-enforce': {
        var val = String(target.value || '');
        if (!val) { toast('保持现状，未修改 denylist 策略', 'info'); renderPage(); break; }
        if (['disabled', 'enabled', 'just_umount'].indexOf(val) < 0) { renderPage(); break; }
        var r5 = await writeOp({ sub: 'zn set enforce ' + val, label: '修改 denylist 策略', success: 'denylist 策略已更新（需重启）' });
        if (r5.ok) refreshAll({ silent: true }); else renderPage();
        break;
      }
      case 'ksu-feature': {
        var fid = target.getAttribute('data-arg') || '';
        if (!FEATURE_DEFS.some(function (f) { return f.id === fid; })) { renderPage(); break; }
        var ok = await confirmDialog({
          title: '修改 KernelSU feature？',
          body: '将把 <b>' + esc(fid) + '</b> 设置为 <b>' + (checked ? '开启' : '关闭') + '</b>，需要重启后完全生效。',
          risk: '修改 KernelSU feature 可能影响 Root 稳定性，请确认你知道自己在做什么。',
          confirmLabel: '确认修改'
        });
        if (!ok) { renderPage(); break; }
        var r6 = await writeOp({ sub: 'ksu feature ' + q(fid) + ' ' + (checked ? '1' : '0'), label: '修改 KernelSU feature', success: 'feature 已更新（需重启）' });
        if (r6.ok) refreshAll({ silent: true }); else renderPage();
        break;
      }
      case 'wireless': {
        var turningOff = !checked;
        var ok2 = await confirmDialog({
          title: turningOff ? '关闭无线调试？' : '开启无线调试？',
          body: turningOff
            ? '将执行 settings put global adb_wifi_enabled 0，当前无线 ADB 连接会立即断开（包括 DSH / 电脑调试）。'
            : '将执行 settings put global adb_wifi_enabled 1，会暴露一个无线 ADB 调试入口，隐藏完成后建议再次关闭。',
          risk: turningOff ? '断开后需要重新连接调试通道才能继续操作，请确认你不需要继续调试。' : '开启无线调试会降低隐藏性，属于高风险操作。',
          confirmLabel: turningOff ? '确认关闭' : '确认开启'
        });
        if (!ok2) { renderPage(); break; }
        var r7 = await writeOp({ sub: 'wireless ' + (checked ? '1' : '0'), label: '修改无线调试', success: checked ? '无线调试已开启' : '无线调试已关闭' });
        if (r7.ok) refreshAll({ silent: true }); else renderPage();
        break;
      }
      case 'log-auto':
        ui.logAuto = checked;
        if (checked) startLogTimer(); else stopLogTimer();
        toast(checked ? '已开启日志自动刷新（5 秒）' : '已关闭日志自动刷新', 'info');
        break;
      default:
        break;
    }
  }

  /* =========================================================
   * 17. 事件绑定与初始化
   * ========================================================= */

  function findActionNode(start) {
    var node = start;
    while (node && node !== document && node !== window) {
      if (node.getAttribute && node.getAttribute('data-act')) return node;
      node = node.parentNode;
    }
    return null;
  }

  function findNavNode(start) {
    var node = start;
    while (node && node !== document && node !== window) {
      if (node.getAttribute && node.getAttribute('data-nav')) return node;
      node = node.parentNode;
    }
    return null;
  }

  function bindEvents() {
    document.addEventListener('click', function (ev) {
      var navNode = findNavNode(ev.target);
      if (navNode) {
        ev.preventDefault();
        navTo(navNode.getAttribute('data-nav'));
        return;
      }
      var node = findActionNode(ev.target);
      if (!node) return;
      var act = node.getAttribute('data-act');
      if (!act) return;
      if (node.tagName === 'BUTTON' || node.tagName === 'A') ev.preventDefault();
      handleAction(act, node.getAttribute('data-arg'), node, ev).catch(function (e) {
        showErrorModal('操作失败', e);
      });
    });
    document.addEventListener('change', function (ev) {
      var t = ev.target;
      var act = t && t.getAttribute ? t.getAttribute('data-change') : '';
      if (!act) return;
      handleChange(act, t).catch(function (e) {
        showErrorModal('操作失败', e);
        renderPage();
      });
    });
    document.addEventListener('keydown', function (ev) {
      if (ev.key === 'Escape') {
        var host = $('#modalHost');
        if (host && !host.hidden) closeModal(false);
      }
      if (ev.key === 'Enter' && ev.target && ev.target.id === 'extraInput') {
        ev.preventDefault();
        addExtra();
      }
    });
    window.addEventListener('hashchange', function () {
      var h = String(location.hash || '').replace('#', '');
      if (validPage(h) && h !== ui.page) navTo(h);
    });
  }

  async function waitForBridge() {
    var hasParam = /(^|[?&])demo=1(&|$)/.test(String(location.search || ''));
    if (hasParam) {
      demo.on = true;
      demo.reason = '地址带 ?demo=1';
      bridge.ready = true;
      return;
    }
    if (getKsu()) {
      demo.on = false;
      bridge.ready = true;
      bridge.real = true;
      return;
    }
    var waited = 0;
    while (waited < 1500 && !getKsu()) {
      await sleep(100);
      waited += 100;
    }
    if (getKsu()) {
      demo.on = false;
      bridge.ready = true;
      bridge.real = true;
    } else {
      demo.on = true;
      demo.reason = '未检测到 window.ksu，已自动进入演示模式';
      bridge.ready = true;
    }
  }

  function buildDiagText() {
    var lines = [];
    lines.push('一键隐藏 Pro WebUI 诊断');
    lines.push('时间: ' + new Date().toISOString());
    lines.push('URL: ' + location.href);
    lines.push('UA: ' + navigator.userAgent);
    lines.push('bridge: ' + (getKsu() ? 'window.ksu.exec 可用' : '没有 window.ksu（非管理器 WebUI 或注入失败）'));
    lines.push('demo: ' + (demo.on ? '是（' + (demo.reason || '') + '）' : '否'));
    lines.push('loaded: ' + store.loaded + ' / ready: ' + ui.ready);
    lines.push('page: ' + ui.page);
    var errs = (store.errors || []).map(function (e) { return (e.label || e.key || '?') + ': ' + e.error; });
    lines.push('errors: ' + (errs.length ? errs.join(' | ') : '无'));
    lines.push('module: ' + MOD_DIR + ' / lx: ' + LX);
    return lines.join('\n');
  }

  function showFatalScreen(err) {
    var host = $('#pageHost');
    if (!host) return;
    var msg = (err && err.message) ? err.message : String(err || '未知错误');
    var diag = buildDiagText();
    host.innerHTML = '<div class="page">' +
      '<div class="card">' +
      '<div class="card-head"><span class="card-ico">' + icon('i-warn') + '</span>' +
      '<div><div class="card-title">WebUI 加载失败</div><div class="card-sub">已停止等待，下面是可以直接排查的信息</div></div></div>' +
      '<div class="risk-note">' + icon('i-warn') + '<span>' + esc(msg) + '</span></div>' +
      '<pre class="modal-pre code-view">' + esc(diag) + '</pre>' +
      '<div class="btn-row">' +
      '<button class="btn btn-primary" type="button" data-act="retry">重新加载</button>' +
      '<button class="btn btn-ghost" type="button" data-act="demo-mode">进入演示模式</button>' +
      '<button class="btn btn-ghost" type="button" data-act="copy-diag">复制诊断信息</button>' +
      '</div>' +
      '<div class="field-help">常见原因：模块刷入后还没重启、模块未启用、管理器 WebUI 注入失败、或模块脚本执行失败。' +
      '先把上面这段诊断信息复制发我，能直接定位。</div>' +
      '</div></div>';
    ui.ready = true;
  }

  async function boot() {
    try {
      initTheme();
      bindEvents();

      var hash = String(location.hash || '').replace('#', '');
      if (validPage(hash)) ui.page = hash;

      var host = $('#pageHost');
      if (host) host.innerHTML = '<div class="page skeleton-host">' + skeletonPage() + '</div>';
      updateNav();

      var hintTimer = setTimeout(function () {
        var p = document.querySelector('.boot-screen p, .skeleton-host .muted');
        if (p) p.textContent = '模块响应较慢，仍在等待…（超过 30 秒可点右上角刷新或重启后重试）';
      }, 6000);

      await waitForBridge();
      if (!bridge.real && !demo.on) throw new Error('没有检测到 KernelSU WebUI 桥接（window.ksu）');

      var earlyTimer = setTimeout(function () {
        if (ui.ready) return;
        ui.ready = true;
        store.loaded = true;
        try { renderPage(); updateBanners(); } catch (e) { /* 交给最终渲染 */ }
      }, 4000);

      try { await refreshAll(); } finally { clearTimeout(earlyTimer); clearTimeout(hintTimer); }

      if (demo.on) toast('演示模式：仅界面预览，写操作不会执行', 'info');
    } catch (e) {
      showFatalScreen(e);
      return;
    }

    window.LX_APP = {
      ready: true,
      version: APP_VERSION,
      demo: demo.on,
      pages: PAGES.map(function (p) { return p.id; }),
      store: store,
      ui: ui
    };
    /* 暴露纯函数给自动化测试（不依赖网络，供 tests/ 冒烟使用） */
    window.__lx = {
      mergeHmaConfig: mergeHmaConfig,
      validateKeyboxXml: validateKeyboxXml,
      parseOutput: parseOutput,
      parseIni: parseIni,
      b64encode: b64encode,
      b64decode: b64decode,
      refresh: refreshAll,
      navTo: navTo,
      store: store,
      ui: ui,
      demo: demo
    };
    document.dispatchEvent(new CustomEvent('lx-ready', { detail: { demo: demo.on, version: APP_VERSION } }));
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', function () { boot(); });
  } else {
    boot();
  }

})();
