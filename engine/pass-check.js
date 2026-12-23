// The app's questions share what they have in common until your data changes (readPass in engine/src/04-weight-maths.js).
// Asked in any order, with changes in between, every answer must be the same as when each one is worked out afresh.
// Also: the Diary's days asked in one go match each asked alone. Runs on every iPhone build after `node engine/build.js`.
const fs = require('fs'), vm = require('vm'), path = require('path');
const root = path.join(__dirname, '..');
const read = (f) => fs.readFileSync(path.join(root, f), 'utf8');
const make = () => {
  const c = { console, setTimeout }; vm.createContext(c);
  vm.runInContext(read('ios/Setpoint/Resources/engine.js'), c);
  c.SP.loadFoods(read('foods.json')); return c.SP;
};
const shared = make(), afresh = make();

// the demo diary, moved so it ends today
const dayNum = (s) => Math.round(Date.parse(s + 'T00:00:00Z') / 864e5), iso = (n) => new Date(n * 864e5).toISOString().slice(0, 10);
const t = new Date(), today = Math.round(Date.UTC(t.getFullYear(), t.getMonth(), t.getDate()) / 864e5);
const demo = read('ios/Setpoint/Resources/Demo.json'), DATE = /\d{4}-\d{2}-\d{2}/g;
const last = demo.match(DATE).filter((x) => x <= '2100').sort().pop();
const st = JSON.parse(demo.replace(DATE, (x) => iso(dayNum(x) + today - dayNum(last))));

let seed = 7;
const R = (n) => { seed = (seed * 1103515245 + 12345) % 2147483648; return seed % n; };

setTimeout(function () {
  const days = Object.keys(st.food).sort(), d = () => days[R(days.length)];
  const asks = [() => ['dayPlan', d()], () => ['trend', d()], () => ['overview'], () => ['targets', d()], () => ['highIn', 'fe', 'serving', 'lunch'],
    () => ['nutrients', d()], () => ['weekReview', ''], () => ['achievements', false], () => ['insights'], () => ['dayScore', d()], () => ['itemKinds', d()],
    () => ['nutrientSources', 'fe', d(), 7], () => ['progress'], () => ['nutrition', 60], () => ['recents', 'lunch'], () => ['mealList', 'lunch', 'frequent'],
    () => ['frequent', 'lunch'], () => ['mineAll', 'lunch', 'recent'], () => ['searchSorted', ['egg', 'chick', 'رز', '150g rice'][R(4)], 'lunch', 'best', false],
    () => ['expenditureHistory', 6], () => ['recordGoal'], () => ['tick'], () => ['getState']];
  const changes = [() => { st.food[d()].pop(); }, () => { const f = st.food[d()][0]; if (f) f.kcal += 50; }, () => { st.entries[R(st.entries.length)].kg += 0.3; },
    () => { st.settings.flex = { on: R(2) === 1, extra: 300, big: 5 }; }, () => { st.dayMode = { [d()]: 'f' }; }, () => { st.dayType = { [d()]: 't' }; },
    () => { st.profile.nutT = { fe: { goal: R(30), hi: null } }; }];
  let asked = 0; const wrong = {};
  for (let i = 0; i < 30; i++) {
    changes[R(changes.length)]();
    const txt = JSON.stringify(st); shared.setState(txt); afresh.setState(txt);
    for (let j = 0; j < 20; j++) {
      const q = asks[R(asks.length)]();
      afresh.setLang('en'); // any call that isn't a question forgets what was shared
      asked++;
      if (String(shared[q[0]](...q.slice(1))) !== String(afresh[q[0]](...q.slice(1)))) wrong[q[0]] = (wrong[q[0]] || 0) + 1;
    }
  }
  const bad = Object.keys(wrong);
  console.log((bad.length ? 'FAIL ' : 'ok   ') + asked + ' questions in any order' + (bad.length ? ', wrong: ' + JSON.stringify(wrong) : ', each answered as if asked alone'));
  const some = days.slice(-10), all = JSON.parse(shared.dayPlans(JSON.stringify(some)));
  const same = some.every((x) => JSON.stringify(all[x] || null) === JSON.stringify(JSON.parse(afresh.dayPlan(x))));
  console.log((same ? 'ok   ' : 'FAIL ') + 'ten days\' targets in one go match each day asked alone');
  const ok = (bad.length ? 0 : 1) + (same ? 1 : 0);
  console.log('pass checks: ' + ok + ' of 2 right -- ' + (ok === 2 ? 'PASS' : 'FAIL'));
  process.exit(ok === 2 ? 0 : 1);
}, 0);
