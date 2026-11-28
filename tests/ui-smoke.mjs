#!/usr/bin/env node
/**
 * 一键隐藏 Pro v2.1 fix 全量版 — WebUI jsdom 冒烟测试（SPEC §8.5）
 *
 * 目标：在 ?demo=1 演示模式下加载真实 webroot，验证：
 *   1. 无未捕获 JS 错误 / Promise rejection；
 *   2. 顶部出现「演示模式」提示；
 *   3. 5 个页面都能切换，内容非空、无 undefined/NaN；
 *   4. 总览包含隐藏评分；
 *   5. 无网络请求（fetch / XHR 被调用即失败）；
 *   6. 主题切换不报错。
 *
 * jsdom 不加载 CSS 布局，320px 布局问题由 tests/cases/12-webui.sh 做静态粗检 + 人工审查。
 *
 * 用法：JSDOM_PATH=/tmp/lx-qa-node/node_modules/jsdom node tests/ui-smoke.mjs [webroot]
 */
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const jsdomPath = process.env.JSDOM_PATH || 'jsdom';
let JSDOM;
try {
  ({ JSDOM } = require(jsdomPath));
} catch (e) {
  console.error('jsdom 未安装：npm install --prefix /tmp/lx-qa-node jsdom');
  console.error(String(e && e.message || e));
  process.exit(77);
}

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const webroot = process.argv[2] || path.join(__dirname, '..', 'module', 'webroot');
const indexPath = path.join(webroot, 'index.html');
const appPath = path.join(webroot, 'app.js');

let pass = 0;
const fails = [];
function ok(name, cond, detail) {
  if (cond) { pass++; console.log('PASS  ' + name); }
  else { fails.push(name + (detail ? '：' + detail : '')); console.log('FAIL  ' + name + (detail ? '：' + detail : '')); }
}
function sleep(ms) { return new Promise((r) => setTimeout(r, ms)); }

let html, appjs;
try {
  html = fs.readFileSync(indexPath, 'utf8');
  appjs = fs.readFileSync(appPath, 'utf8');
} catch (e) {
  console.error('读取 webroot 失败：' + e.message);
  process.exit(1);
}

// app.js 内联前避免提前闭合 script
const safeApp = appjs.replace(/<\/script/gi, '<\\/script');
// 注意：必须用函数式替换，否则 app.js 里的 $$/$& 会被 String.replace 当成替换模式
const injected = html.replace(
  /<script[^>]*src=["']\.?\/?app\.js["'][^>]*><\/script>/i,
  () => '<script>' + safeApp + '</script>'
);
if (injected === html) {
  console.error('index.html 中未找到 app.js 引用，无法注入');
  process.exit(1);
}

const errors = [];
const netCalls = [];
const dom = new JSDOM(injected, {
  url: 'http://localhost/?demo=1',
  runScripts: 'dangerously',
  pretendToBeVisual: true,
  beforeParse(window) {
    // jsdom 没有 matchMedia / IntersectionObserver，按需补桩
    window.matchMedia = window.matchMedia || function () {
      return {
        matches: false, media: '',
        addListener() {}, removeListener() {},
        addEventListener() {}, removeEventListener() {}, dispatchEvent() { return false; }
      };
    };
    window.scrollTo = window.scrollTo || function () {};
    window.addEventListener('error', (ev) => {
      errors.push((ev && ev.message) || String(ev));
    });
    window.addEventListener('unhandledrejection', (ev) => {
      errors.push('unhandledrejection: ' + String(ev && ev.reason));
    });
    const origFetch = window.fetch;
    window.fetch = function () {
      netCalls.push('fetch');
      return Promise.reject(new Error('network disabled in smoke test'));
    };
    if (window.XMLHttpRequest) {
      const origOpen = window.XMLHttpRequest.prototype.open;
      window.XMLHttpRequest.prototype.open = function () {
        netCalls.push('xhr');
        return origOpen.apply(this, arguments);
      };
    }
    // 记录 console.error，便于定位（不算失败，页面可能主动降级）
    window.__smokeConsoleErrors = [];
    const origErr = window.console.error;
    window.console.error = function () {
      window.__smokeConsoleErrors.push(Array.prototype.slice.call(arguments).join(' '));
      return origErr.apply(this, arguments);
    };
    window.__smoke = { origFetch };
  }
});

const { window } = dom;
const document = window.document;

function bodyText() { return (document.body && document.body.textContent) || ''; }
function hostText() {
  const host = document.getElementById('pageHost');
  return (host && host.textContent) || '';
}
function visibleText() {
  const nav = document.getElementById('nav');
  let navText = nav ? nav.textContent : '';
  return bodyText().replace(navText, '');
}

await new Promise((resolve) => {
  if (document.readyState === 'complete') resolve();
  else window.addEventListener('load', resolve, { once: true });
});
// 等演示模式初始化 + 首次渲染
await sleep(1200);
// 若还在 boot 屏，再等一会（最多 4s）
for (let i = 0; i < 20; i++) {
  if (!document.querySelector('.boot-screen')) break;
  await sleep(200);
}

ok('页面完成首次渲染（非 boot 屏）', !document.querySelector('.boot-screen'),
  '仍停留在 boot 屏');
ok('顶部显示演示模式提示', /演示模式/.test(bodyText()), '未找到「演示模式」');
ok('无未捕获 JS 错误', errors.length === 0, errors.slice(0, 3).join(' | '));
ok('无网络请求', netCalls.length === 0, netCalls.slice(0, 3).join(', '));

const navBtns = Array.from(document.querySelectorAll('[data-nav]'));
ok('底部导航 5 项', navBtns.length === 5, '实际 ' + navBtns.length);

const pageLabels = ['总览', '组件', '隐藏', '工具', '关于'];
ok('导航标签完整', pageLabels.every((p) => bodyText().includes(p)),
  '缺少：' + pageLabels.filter((p) => !bodyText().includes(p)).join(','));

for (const label of pageLabels) {
  const btn = navBtns.find((b) => ((b.getAttribute('aria-label') || b.textContent || '').includes(label)));
  if (!btn) { fails.push('找不到导航按钮：' + label); continue; }
  const before = hostText();
  btn.dispatchEvent(new window.MouseEvent('click', { bubbles: true }));
  await sleep(250);
  const after = hostText();
  // 总览是初始页，点击它内容可能不变；其他页必须发生切换
  const changed = after !== before || label === '总览';
  ok('页面「' + label + '」切换渲染', after.length > 20 && changed,
    '内容长度 ' + after.length);
  ok('页面「' + label + '」无 undefined/NaN',
    !/undefined|\bNaN\b/.test(after),
    (after.match(/undefined|NaN/g) || []).slice(0, 3).join(','));
}

// 回到总览检查评分
const overviewBtn = navBtns.find((b) => (b.getAttribute('aria-label') || '').includes('总览'));
if (overviewBtn) {
  overviewBtn.dispatchEvent(new window.MouseEvent('click', { bubbles: true }));
  await sleep(250);
}
const ovText = hostText();
ok('总览包含隐藏评分', /隐藏评分|评分/.test(ovText), '未找到评分文案');
ok('总览评分是数字', /\b\d{1,3}\b/.test(ovText), '未找到数字');

// 主题切换
const themeBtn = document.getElementById('themeBtn');
if (themeBtn) {
  themeBtn.dispatchEvent(new window.MouseEvent('click', { bubbles: true }));
  await sleep(150);
  ok('主题切换无报错', errors.length === 0, errors.slice(0, 2).join(' | '));
}

// 演示模式下写操作应只弹 toast，不报错：点一个快捷按钮
const quick = document.querySelector('[data-act="refresh"]');
if (quick) {
  quick.dispatchEvent(new window.MouseEvent('click', { bubbles: true }));
  await sleep(300);
  ok('刷新按钮无报错', errors.length === 0, errors.slice(0, 2).join(' | '));
}

ok('页面无未捕获错误（最终）', errors.length === 0, errors.slice(0, 3).join(' | '));

console.log('');
console.log('ui-smoke：PASS=' + pass + ' FAIL=' + fails.length);
if (fails.length) {
  console.log('失败项：');
  fails.forEach((f) => console.log('  - ' + f));
  process.exit(1);
}
console.log('ui-smoke OK（演示模式无 JS 报错、5 页可切换、零网络请求）');
process.exit(0);
