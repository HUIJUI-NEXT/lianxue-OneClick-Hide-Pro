/* ============================================================
 * 一键隐藏 Pro v2.1 fix 全量版 · HMA 黑白名单生成器
 * 纯函数、无 DOM、无外部依赖，可在 WebUI 与 Node 测试中复用。
 * 输入：HMA-OSS config.json（可为空对象）+ 本机应用列表 + 选项
 * 输出：可直接写入 HMA 的完整 config 对象 + 统计
 * ============================================================ */
(function (root, factory) {
  if (typeof module === 'object' && module.exports) module.exports = factory();
  else root.HMABW = factory();
})(typeof globalThis !== 'undefined' ? globalThis : this, function () {
  'use strict';

  /* 内置检测软件（来自 detector-apps.ini 的 |detector 条目） */
  var DETECTORS = [
    'icu.nullptr.applistdetector', 'com.zhenxi.hunter', 'luna.safe.luna',
    'icu.nullptr.nativetest', 'com.envdetector', 'com.chunqiunativecheck',
    'com.reveny.nativecheck', 'io.github.rabehx.securify', 'io.github.vvb2060.mahoshojo',
    'io.github.huskydg.memorydetector', 'org.akanework.checker', 'com.byxiaorun.detector',
    'com.kimchangyoun.rootbeerFresh.sample', 'com.androidfung.drminfo', 'com.kikyps.crackme',
    'org.matrix.demo', 'com.rem01gaming.disclosure', 'com.detect.mt',
    'io.liankong.riskdetector', 'com.suisho.rc', 'com.ahmed.security_tester',
    'wu.Zygisk.Detector', 'com.atominvention.rootchecker', 'com.joeykrim.rootcheck',
    'com.longz.detector', 'com.anycheck.app', 'com.juanma0511.rootdetector',
    'com.lingqing.detector', 'com.android.nativetest', 'com.youhu.laifu',
    'wu.Rookie.Detector', 'com.fkjc.zcro', 'wu.keyChain.test',
    'at.persie0.root_detection_app', 'at.austriao.fake_gps_detector_app',
    'io.ngankbakaa.lineage.detector', 'com.dexprotector.detector.envchecks',
    'com.bryancandi.knoxcheck', 'krypton.tbsafetychecker', 'gr.nikolasspyr.integritycheck',
    'com.henrikherzig.playintegritychecker', 'com.thend.integritychecker',
    'com.flinkapps.safteynet', 'io.github.vvb2060.keyattestation', 'com.eltavine.duckdetector'
  ];

  /* 白名单基线：系统关键组件 + 常用通讯/输入法；HMA 会忽略未安装项 */
  var ESSENTIALS = [
    'android', 'com.android.systemui', 'com.android.settings', 'com.android.phone',
    'com.android.shell', 'com.android.bluetooth', 'com.android.nfc',
    'com.android.certinstaller', 'com.android.packageinstaller',
    'com.google.android.packageinstaller', 'com.android.permissioncontroller',
    'com.google.android.permissioncontroller', 'com.android.webview',
    'com.google.android.webview', 'com.android.providers.contacts',
    'com.android.providers.telephony', 'com.android.providers.media',
    'com.android.providers.downloads', 'com.android.providers.settings',
    'com.android.documentsui', 'com.google.android.documentsui',
    'com.android.launcher3', 'com.google.android.apps.nexuslauncher',
    'com.miui.home', 'com.bbk.launcher2', 'com.oppo.launcher',
    'com.huawei.android.launcher', 'com.sec.android.app.launcher',
    'com.android.inputmethod.latin', 'com.google.android.inputmethod.latin',
    'com.sohu.inputmethod.sogou', 'com.iflytek.inputmethod', 'com.baidu.input',
    'com.tencent.mm', 'com.tencent.mobileqq', 'com.eg.android.AlipayGphone',
    'com.unionpay', 'com.android.mms', 'com.google.android.apps.messaging',
    'com.android.dialer', 'com.google.android.dialer', 'com.android.contacts',
    'com.google.android.contacts', 'com.android.camera', 'com.google.android.GoogleCamera',
    'com.android.gallery3d', 'com.google.android.apps.photos'
  ];

  var ROOTISH = [
    'me.weishu.kernelsu', 'com.huijui.su', 'com.rifsxd.ksunext', 'com.sukisu.ultra',
    'com.topjohnwu.magisk', 'me.bmax.apatch', 'org.lsposed.manager',
    'org.frknkrc44.hma_oss', 'com.dergoogler.mmrl', 'com.fox2code.mmm',
    'bin.mt.plus', 'bin.mt.plus.canary', 'com.termux', 'com.omarea.vtools',
    'com.byxiaorun.detector', 'com.reveny.nativecheck', 'io.github.vvb2060.mahoshojo'
  ];

  var ROOTISH_RE = /(magisk|kernelsu|ksunext|sukisu|apatch|zygisk|lsposed|xposed|edxposed|shamiko|hma[_-]?oss|hide[_-]?my[_-]?applist|playintegrity|keymint|keybox|termux|mt\.plus|scene|supersu|rootcheck|detector|nativecheck|nativetest|applist|hunter|luna)/i;

  function isObj(v) { return !!v && typeof v === 'object' && !Array.isArray(v); }
  function clone(v) { return JSON.parse(JSON.stringify(v)); }
  function uniq(arr) {
    var seen = {}, out = [];
    (arr || []).forEach(function (v) {
      if (typeof v !== 'string') return;
      v = v.trim();
      if (!v || seen[v]) return;
      seen[v] = 1;
      out.push(v);
    });
    return out;
  }
  function validPkg(p) {
    return typeof p === 'string' && p.length > 0 && p.length <= 255 &&
      /^[A-Za-z0-9_]+(\.[A-Za-z0-9_]+)*$/.test(p);
  }
  function detectorSet() {
    var s = {};
    DETECTORS.forEach(function (p) { s[p.toLowerCase()] = 1; });
    return s;
  }
  var DSET = detectorSet();

  function isDetector(pkg) {
    return !!pkg && !!DSET[String(pkg).toLowerCase()];
  }
  function isRootish(pkg) {
    if (!pkg) return false;
    if (isDetector(pkg)) return true;
    if (ROOTISH.indexOf(pkg) >= 0) return true;
    return ROOTISH_RE.test(pkg);
  }
  function templateList(cfg, name) {
    if (!isObj(cfg.templates) || !isObj(cfg.templates[name])) return [];
    var a = cfg.templates[name].appList;
    return Array.isArray(a) ? a : [];
  }

  /**
   * build(base, opts)
   * opts.mode: 'both'（检测软件白名单，其余黑名单）| 'black' | 'white'
   * opts.targets: 目标包名数组；为空时使用 base.scope 的全部 key
   * opts.apps: 本机第三方应用包名数组
   * opts.includeAll: 是否把所有第三方应用加入黑名单
   * opts.blackExtras / opts.whiteExtras: 手动追加
   * opts.hideInstallSource: 是否隐藏安装来源
   */
  function build(base, opts) {
    opts = opts || {};
    var cfg = isObj(base) ? clone(base) : {};
    var mode = (opts.mode === 'black' || opts.mode === 'white') ? opts.mode : 'both';
    var scope = isObj(cfg.scope) ? cfg.scope : {};
    var targets = uniq((opts.targets || []).filter(validPkg));
    if (!targets.length) targets = Object.keys(scope).filter(validPkg);

    var apps = uniq((opts.apps || []).filter(validPkg));
    var black = uniq(templateList(cfg, '黑名单')
      .concat(apps.filter(isRootish))
      .concat(DETECTORS)
      .concat(opts.blackExtras || []));
    if (opts.includeAll) black = uniq(black.concat(apps));
    var white = uniq(templateList(cfg, '白名单')
      .concat(ESSENTIALS)
      .concat(opts.whiteExtras || []));

    /* 目标自身不放进名单，避免自隐藏/自白名单 */
    var targetMap = {};
    targets.forEach(function (p) { targetMap[p] = 1; });
    black = black.filter(function (p) { return validPkg(p) && !targetMap[p]; });
    white = white.filter(function (p) { return validPkg(p) && !targetMap[p]; });
    if (!white.length) white = ['android', 'com.android.systemui', 'com.android.settings'];

    var whiteTargets = 0, blackTargets = 0, outScope = {};
    targets.forEach(function (pkg) {
      var cur = isObj(scope[pkg]) ? scope[pkg] : {};
      var next = {};
      Object.keys(cur).forEach(function (k) { next[k] = cur[k]; });
      var useWhite = (mode === 'white') || (mode === 'both' && isDetector(pkg));
      if (useWhite) whiteTargets++; else blackTargets++;
      next.useWhitelist = useWhite;
      next.applyTemplates = [useWhite ? '白名单' : '黑名单'];
      /* 清空预设，避免 root_apps / detector_apps 与模板重复或反向覆盖 */
      next.applyPresets = [];
      next.excludeSystemApps = true;
      if (typeof opts.hideInstallSource === 'boolean') next.hideInstallSource = opts.hideInstallSource;
      next.hideSystemInstallationSource = true;
      outScope[pkg] = next;
    });

    cfg.configVersion = typeof cfg.configVersion === 'number' ? cfg.configVersion : 95;
    cfg.detailLog = false;
    cfg.errorOnlyLog = true;
    cfg.maxLogSize = 256;
    cfg.forceMountData = true;
    cfg.skipSystemAppDataIsolation = true;
    cfg.altAppDataIsolation = false;
    cfg.altVoldAppDataIsolation = false;
    cfg.disableActivityLaunchProtection = false;
    if (!isObj(cfg.templates)) cfg.templates = {};
    cfg.templates['黑名单'] = { isWhitelist: false, appList: black };
    cfg.templates['白名单'] = { isWhitelist: true, appList: white };
    cfg.scope = outScope;

    return {
      config: cfg,
      stats: {
        mode: mode,
        targets: targets.length,
        blackTargets: blackTargets,
        whiteTargets: whiteTargets,
        black: black.length,
        white: white.length,
        apps: apps.length,
        detectors: targets.filter(isDetector).length
      }
    };
  }

  return {
    build: build,
    isDetector: isDetector,
    isRootish: isRootish,
    DETECTORS: DETECTORS,
    ESSENTIALS: ESSENTIALS
  };
});
