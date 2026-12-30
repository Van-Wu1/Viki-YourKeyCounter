const assert = require('node:assert/strict');
const test = require('node:test');
const fs = require('node:fs');
const path = require('node:path');
const os = require('node:os');
const { spawn } = require('node:child_process');
const { once } = require('node:events');
const { statsDay, rangeIds } = require('../ui/calendar');

test('local day at 04:00, Monday week, calendar month and year', () => {
  assert.equal(statsDay(new Date(2027, 0, 1, 3, 59)), '20261231');
  assert.equal(statsDay(new Date(2027, 0, 1, 4)), '20270101');
  assert.equal(statsDay(new Date(2024, 2, 1, 2)), '20240229');
  const days = ['20251231', '20260101', '20261130', '20261201', '20261227',
    '20261228', '20261229', '20261230', '20261231'];
  const end = '20261230';
  assert.deepEqual(rangeIds(days, 'week', end), days.slice(5, 8));
  assert.deepEqual(rangeIds(days, 'week', '20261227'), ['20261227']);
  assert.deepEqual(rangeIds(days, 'month', end), days.slice(3, 8));
  assert.deepEqual(rangeIds(days, 'year', end), days.slice(1, 8));
  assert.deepEqual(rangeIds(days, 'day', end), [end]);
});

test('isolated local API preserves totals and reports incomplete rankings', async t => {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'viki-api-'));
  const data = path.join(root, 'data');
  fs.mkdirSync(data);
  const ini = (file, body) => fs.writeFileSync(file, '\uFEFF' + body, 'utf16le');
  ini(path.join(root, 'count.ini'), '[Meta]\nDayId=20261230\n[Total]\nKeyboard=10');
  for (const [day, n] of [['20261229', 2], ['20261230', 5]]) {
    ini(path.join(data, day + '.ini'), '[Day]\nKeyboard=5\n[PerKey]\nSpace=' + n);
  }
  const api = path.resolve(__dirname, '../api');
  const port = 41000 + Math.floor(Math.random() * 10000);
  const proc = spawn(process.execPath, [path.join(api, 'index.js')], {
    cwd: root, windowsHide: true, env: { ...process.env, PORT: String(port),
      KEYCOUNTER_ROOT: root, DATA_DIR: data, COUNT_FILE: path.join(root, 'count.ini'),
      SUPABASE_URL: '', SUPABASE_SERVICE_ROLE_KEY: '', SUPABASE_ANON_KEY: '' }
  });
  t.after(async () => {
    if (proc.exitCode === null && proc.signalCode === null) {
      const done = once(proc, 'exit');
      proc.kill();
      await done;
    }
    for (const file of ['data/20261229.ini', 'data/20261230.ini', 'count.ini', 'device_id.ini']) {
      fs.rmSync(path.join(root, file), { force: true });
    }
    fs.rmdirSync(data);
    fs.rmdirSync(root);
  });
  await new Promise((resolve, reject) => {
    const timeout = setTimeout(() => reject(Error('API start timeout')), 7000);
    proc.stdout.on('data', buf => {
      if (buf.toString().includes('API server running')) { clearTimeout(timeout); resolve(); }
    });
    proc.on('exit', () => { clearTimeout(timeout); reject(Error('API stopped')); });
  });
  const get = async route => (await fetch('http://127.0.0.1:' + port + '/api/' + route)).json();
  const summary = await get('summary');
  assert.equal(summary.totals.keyboard, 10);
  assert.ok(summary.guiIni.Preferences);
  assert.deepEqual((await get('days-lite')).days.map(d => d.keyMismatch), [true, false]);
  assert.deepEqual((await get('perkey/top?from=20261230')).top, [{key:'Space', count:5}]);
});
