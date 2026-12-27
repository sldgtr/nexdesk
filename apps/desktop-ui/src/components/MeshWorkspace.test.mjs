import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { createRequire } from 'node:module';
import path from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';

const { chromium } = createRequire(import.meta.url)(process.env.NEXDESK_PLAYWRIGHT_MODULE || 'playwright');
const dist = process.env.NEXDESK_UI_DIST ?? fileURLToPath(new URL('../../dist', import.meta.url));

test('mesh only installs on request, reports failure and allows retry', { timeout: 30_000 }, async (t) => {
  const browser = await chromium.launch(process.env.NEXDESK_CHROME ? { executablePath: process.env.NEXDESK_CHROME } : {});
  t.after(() => browser.close());
  const page = await browser.newPage();
  page.setDefaultTimeout(8000);
  const pageErrors = [];
  page.on('pageerror', (error) => pageErrors.push(error.message));
  page.on('console', (entry) => { if (entry.type() === 'error') pageErrors.push(entry.text()); });
  await page.addInitScript(() => {
    window.EventSource = class { close() {} };
    window.WebSocket = class { close() {} };
  });

  let room = { embedded: true, running: false, state: 'Stopped', engineInstalled: false, peers: [] };
  let downloads = 0;
  await page.route('**/*', async (route) => {
    const request = route.request();
    const pathname = new URL(request.url()).pathname;
    if (pathname === '/' || pathname.startsWith('/assets/')) {
      const asset = pathname === '/' ? 'index.html' : pathname.slice(1);
      const contentType = pathname === '/' ? 'text/html' : asset.endsWith('.js') ? 'application/javascript' : 'text/css';
      return route.fulfill({ body: await readFile(path.join(dist, asset)), contentType });
    }
    const reply = (json) => route.fulfill({ json });
    if (pathname === '/api/status') return reply({ activeSessions: [], connectedToSignaling: false });
    if (pathname === '/api/devices') return reply({ devices: [] });
    if (pathname === '/api/audit') return reply({ events: [] });
    if (pathname === '/api/saved-hosts') return reply({ hosts: [] });
    if (pathname === '/api/mesh/status') return reply(room);
    if (pathname === '/api/mesh/engine/download') {
      assert.equal(request.method(), 'POST');
      downloads++;
      room = { ...room, isDownloading: true, downloadProgress: '正在校验 EasyTier SHA-256…' };
      return reply({ ok: true });
    }
    return reply({});
  });

  await page.goto('http://127.0.0.1:21795/');
  const button = (name) => page.getByRole('button', { name, exact: true });
  await button('异地游戏联机').click();
  const install = button('下载并安装 EasyTier');
  await install.waitFor();
  await page.getByText(/EasyTier\/EasyTier.*v2\.6\.4/).waitFor();
  await page.getByText(/NEXDESK_EASYTIER_DIR/).waitFor();
  assert.equal(await button('创建并进入').isDisabled(), true);
  assert.equal(downloads, 0);
  await install.click();
  await button('正在安装…').waitFor();
  assert.equal(await button('正在安装…').isDisabled(), true);
  assert.equal(downloads, 1);
  room = { ...room, isDownloading: false, downloadProgress: '下载失败：SHA-256 校验失败' };
  await page.getByText(room.downloadProgress).waitFor();
  await install.click();
  await button('正在安装…').waitFor();
  room = { ...room, isDownloading: false, engineInstalled: true, engineVersion: '2.6.4', downloadProgress: '' };
  await page.getByText('EasyTier 2.6.4', { exact: true }).waitFor();
  assert.equal(await install.count(), 0);
  assert.equal(await button('创建并进入').isEnabled(), true);
  await button('一键体检与日志').click();
  await button('修复引擎').waitFor();
  assert.equal(downloads, 2);
  assert.deepEqual(pageErrors, []);
});
