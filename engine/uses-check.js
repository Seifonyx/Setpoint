// Changing one of your foods, recipes or meals: every place that uses it is found and redone with the new numbers
// (refreshItems), so the app can offer to update them. Runs on every iPhone build after `node engine/build.js`.
const fs = require('fs'), vm = require('vm'), path = require('path');
const root = path.join(__dirname, '..');
const ctx = { console, setTimeout }; vm.createContext(ctx);
vm.runInContext(fs.readFileSync(path.join(root, 'ios/Setpoint/Resources/engine.js'), 'utf8'), ctx);
const SP = ctx.SP;
SP.loadFoods(fs.readFileSync(path.join(root, 'foods.json'), 'utf8'));

// A shake (one scoop = 30 g, 120 kcal), a recipe that uses it, and the diary as it was logged with the old numbers.
const shake = { id: 'cshake', name: 'Shake', unit: 'scoop', g: 30, kcal: 120, p: 24, c: 3, f: 1.5, n: {} };
const bowl = { id: 'rbowl', name: 'Bowl', servings: 2, cookedG: null, items: [{ ref: 'cshake', name: 'Shake', g: 60, qty: 2, unit: 'scoop' }] };
const logged = { id: 'a1', ref: 'cshake', name: 'Shake', g: 30, qty: 1, unit: 'scoop', kcal: 120, protein: 24, carbs: 3, fat: 2, meal: 'breakfast' };
const inMeal = { id: 'a2', name: 'Breakfast', mid: 'm1', mi: [{ ref: 'cshake', name: 'Shake', g: 60, qty: 2, unit: 'scoop', kcal: 240, protein: 48, carbs: 6, fat: 3 },
  { name: 'Coffee', kcal: 5, protein: 0, carbs: 1, fat: 0 }], kcal: 245, protein: 48, carbs: 7, fat: 3 };
const recipeLog = { id: 'a3', ref: 'rbowl', name: 'Bowl', g: 30, qty: 1, unit: 'serving', kcal: 120, protein: 24, carbs: 3, fat: 2 };
const other = { id: 'a4', ref: 'cother', name: 'Toast', g: 40, qty: 1, unit: 'slice', kcal: 100, protein: 3, carbs: 18, fat: 1 };
const state = (s) => JSON.stringify({ myFoods: [s, { id: 'cother', name: 'Toast', unit: 'slice', g: 40, kcal: 100, p: 3, c: 18, f: 1, n: {} }],
  recipes: [bowl], meals: [], food: {} });

setTimeout(function () {
  const checks = [];
  const check = (ok, what) => { checks.push(ok); console.log((ok ? 'ok   ' : 'FAIL ') + what); };

  // the shake now has 150 kcal a scoop and a new name
  SP.setState(state(Object.assign({}, shake, { name: 'Vanilla shake', kcal: 150, p: 30 })));
  const r = JSON.parse(SP.refreshItems(JSON.stringify([logged, inMeal, recipeLog, other]), JSON.stringify(['cshake']),
    JSON.stringify({ cshake: { from: 'Shake', to: 'Vanilla shake' } })));
  check(r[0].hit && r[0].changed && r[0].item.kcal === 150 && r[0].item.protein === 30 && r[0].item.id === 'a1', 'a logged shake gets the new numbers and keeps its id');
  check(r[0].item.name === 'Vanilla shake', 'a logged shake follows the rename');
  check(r[1].hit && r[1].changed && r[1].item.mi[0].kcal === 300 && r[1].item.kcal === 305 && r[1].item.mi[1].kcal === 5, 'a meal logged as one entry: its shake and its total are redone, the rest kept');
  check(r[2].hit && r[2].changed && r[2].item.kcal === 150, 'a logged recipe that has the shake in it is redone');
  check(!r[3].hit && !r[3].changed && r[3].item.kcal === 100, 'a food that has nothing to do with it is left alone');

  // saved again with nothing different: found, but nothing to update
  SP.setState(state(shake));
  const same = JSON.parse(SP.refreshItems(JSON.stringify([logged]), JSON.stringify(['cshake']), '{}'));
  check(same[0].hit && !same[0].changed, 'nothing changed: it uses the shake, but there is nothing to update');

  // a bigger scoop (40 g, same label per scoop): "1 scoop" follows the new serving weight
  SP.setState(state(Object.assign({}, shake, { g: 40 })));
  const big = JSON.parse(SP.refreshItems(JSON.stringify([logged]), JSON.stringify(['cshake']), '{}'));
  check(big[0].changed && big[0].item.g === 40 && big[0].item.kcal === 120, 'a new serving weight: one scoop is still one scoop');

  // the recipe itself changed (3 servings): a serving of it logged before is redone
  SP.setState(JSON.stringify({ myFoods: [shake], recipes: [Object.assign({}, bowl, { servings: 3 })], meals: [], food: {} }));
  const rc = JSON.parse(SP.refreshItems(JSON.stringify([recipeLog]), JSON.stringify(['rbowl']), '{}'));
  check(rc[0].hit && rc[0].changed && rc[0].item.kcal === 80, 'a recipe now making 3 servings: a serving logged before is redone');

  const ok = checks.filter(Boolean).length;
  console.log('uses checks: ' + ok + ' of ' + checks.length + ' right -- ' + (ok === checks.length ? 'PASS' : 'FAIL') + ' (changes reach where a food is used)');
  process.exit(ok === checks.length ? 0 : 1);
}, 500);
