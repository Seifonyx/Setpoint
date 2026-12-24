// Snap your plate (engine/src/15-plate.js): the foods Gemini names on a photo become the right foods from Setpoint's
// own list, at the right amount, and an answer that makes no sense never gets in. No photo and no internet here: the
// answers are written out. (A real photo, with your own key: node engine/plate-photo.js photo.jpg)
//     node engine/build.js && node engine/plate-check.js
const fs = require('fs'), vm = require('vm'), path = require('path');
const root = path.join(__dirname, '..');
const ctx = { console, setTimeout }; vm.createContext(ctx);
vm.runInContext(fs.readFileSync(path.join(root, 'ios/Setpoint/Resources/engine.js'), 'utf8'), ctx);
const SP = ctx.SP;
SP.loadFoods(fs.readFileSync(path.join(root, 'foods.json'), 'utf8'));
SP.setState('{}');
let right = 0, total = 0;
const ok = (yes, what, seen) => { total++; if (yes) right++; console.log((yes ? 'ok   ' : 'FAIL ') + what + (yes || !seen ? '' : ' · ' + seen)); };
const food = (name, arabic, also, grams, count, n, more) => Object.assign({ name, arabic, also, brand: '', grams, weighed: false, count, kcal100: n[0], protein100: n[1], carbs100: n[2], fat100: n[3], sure: 'yes', y: 500, x: 500 }, more);
// as Gemini sends it: its thoughts first, then the JSON
const wrap = (text) => JSON.stringify({ candidates: [{ content: { parts: [{ text: 'Looking at the plate', thought: true }, { text }] }, finishReason: 'STOP' }] });
const read = (items) => JSON.parse(SP.plateRead(wrap(JSON.stringify({ items }))));
// [the food Gemini names, the list's food it must become, how much its calories may differ from Gemini's (0.25 = a quarter)]
const FOODS = [
  [food('Koshari', 'كشري', ['Lentils, rice and pasta', 'koshari'], 420, 0, [150, 5, 27, 3]), /^Koshari ·/],
  [food('White rice, cooked', 'رز أبيض', ['Steamed rice', 'rice'], 180, 0, [130, 2.7, 28, 0.3]), /^White rice.*cooked/],
  [food('Egyptian rice with vermicelli', 'رز بالشعرية', ['White rice, cooked', 'rice'], 200, 0, [160, 3, 29, 3.5]), /shaareya/],
  [food('Chicken breast, grilled', 'صدور فراخ مشوية', ['Grilled chicken', 'chicken breast'], 160, 1, [165, 31, 0, 3.6]), /^Chicken breast.*grilled/],
  [food('Roast chicken, with skin', 'فراخ محمرة', ['Roasted chicken', 'chicken'], 220, 0, [220, 25, 0, 13]), /^Chicken, with skin, roasted/],
  [food('Beef kofta, grilled', 'كفتة مشوية', ['Kofta', 'Ground beef patty'], 150, 3, [250, 18, 5, 18]), /^Kofta \(grilled\)/],
  [food('Balah el sham', 'بلح الشام', ['Fried choux pastry in syrup', 'churros'], 27, 1, [370, 4, 46, 19], { weighed: true }), /^Balah el sham/],
  [food('Potato, french fries', 'بطاطس محمرة', ['French fries', 'fries'], 120, 0, [312, 3.4, 41, 15]), /french fries/i],
  [food('Egg, fried', 'بيض مقلي', ['Fried egg', 'egg'], 92, 2, [196, 13.6, 0.8, 15]), /^Egg, fried/],
  [food('Boiled egg', 'بيض مسلوق', ['Egg, hard-boiled', 'egg'], 100, 2, [155, 12.6, 1.1, 10.6]), /boiled/i],
  [food('Aish baladi', 'عيش بلدي', ['Whole wheat pita bread', 'bread'], 90, 1, [250, 9, 52, 1.2]), /^Aish baladi/],
  [food('Ful medames', 'فول مدمس', ['Stewed fava beans', 'fava beans'], 200, 0, [110, 7.6, 18, 1]), /^Ful medames \(foul\)/],
  [food('Taameya', 'طعمية', ['Egyptian falafel', 'falafel'], 75, 3, [330, 13, 32, 18]), /^Taameya|^Falafel/],
  [food('Molokhia', 'ملوخية', ['Jute leaf stew', 'molokhia'], 220, 0, [55, 3, 5, 2.5]), /^Molokhia ·/],
  [food('Mixed green salad', 'سلطة خضرا', ['Tomato and cucumber salad', 'salad'], 150, 0, [25, 1.2, 5, 0.3]), /salad|lettuce/i],
  [food('Cucumber, raw', 'خيار', ['cucumber'], 80, 1, [15, 0.7, 3.6, 0.1]), /^Cucumber/],
  [food('Spaghetti with meat sauce', 'مكرونة بولونيز', ['Spaghetti bolognese', 'spaghetti'], 350, 0, [140, 7, 17, 4.5]), /^Spaghetti with meat sauce/],
  [food('Macaroni bechamel', 'مكرونة بشاميل', ['Baked pasta with bechamel and beef', 'pasta'], 300, 1, [170, 8, 18, 7]), /^Macarona bechamel/],
  [food('Pepperoni pizza', 'بيتزا بيبروني', ['Pizza with pepperoni', 'pizza'], 220, 2, [280, 12, 31, 12]), /pepperoni/i],
  [food('Cheeseburger', 'برجر بالجبنة', ['Beef burger with cheese', 'burger'], 200, 1, [265, 14, 23, 13]), /^Cheeseburger/],
  [food('Salmon, grilled', 'سلمون مشوي', ['Baked salmon', 'salmon'], 150, 1, [206, 22, 0, 12]), /^Salmon/],
  [food('Hawawshi', 'حواوشي', ['Meat-stuffed bread', 'hawawshi'], 220, 1, [260, 13, 24, 12]), /^Hawawshi ·/],
  [food('Beef shawarma sandwich', 'ساندوتش شاورما لحمة', ['Shawarma wrap', 'shawarma'], 250, 1, [230, 13, 22, 10]), /shawarma sandwich/i],
  [food('Orange juice', 'عصير برتقال', ['juice'], 250, 0, [45, 0.7, 10, 0.2]), /^Orange juice/],
  [food('Lentil soup', 'شوربة عدس', ['soup'], 300, 0, [70, 4, 10, 1.5]), /^Lentil soup/],
  [food('Banana', 'موز', ['banana'], 118, 1, [89, 1.1, 23, 0.3]), /^Bananas/],
  [food('Dates', 'تمر', ['Medjool dates', 'dates'], 48, 2, [277, 1.8, 75, 0.2]), /^Dates?/],
  [food('Tahini sauce', 'طحينة', ['Tahini', 'sesame sauce'], 30, 0, [300, 8, 10, 27]), /^Tahina salad/],
  [food('Fried chicken drumstick', 'فراخ مقلية', ['Fried chicken', 'chicken'], 150, 2, [250, 22, 9, 14]), /^Chicken drumstick.*fried/],
  [food('Fried fish', 'سمك مقلي', ['Tilapia, fried', 'fish'], 200, 1, [210, 20, 8, 11]), /^Fried tilapia/],
  [food('Coca-Cola', 'كوكاكولا', ['Cola soft drink', 'cola'], 330, 1, [42, 0, 10.6, 0], { brand: 'Coca-Cola' }), /^Coca.cola/i]
];
setTimeout(() => { // the food list has loaded by then
for (let o = 0; o < FOODS.length; o += 10) {
  const part = FOODS.slice(o, o + 10), r = read(part.map((x) => x[0]));
  part.forEach(([f, want], i) => {
    const x = r.items[i], h = x && x.found && x.hits[0], k = h ? h.per[0] * h.qty : 0, said = f.kcal100 * f.grams / 100;
    ok(h && want.test(h.name) && Math.abs(k - said) <= Math.max(30, said * 0.3), f.name, h ? `${h.name}, ${h.qty} ${h.unit}, ${Math.round(k)} kcal (about ${Math.round(said)})` : 'nothing');
  });
}
// amounts
const first = (f) => read([f]).items[0].hits[0];
let h = first(food('Egg, fried', '', ['egg'], 92, 2, [196, 13.6, 0.8, 15]));
ok(h.qty === 2 && !/^g$/.test(h.unit), 'two eggs are 2 eggs, not grams', h.qty + ' ' + h.unit);
h = first(food('Balah el sham', 'بلح الشام', [], 27, 1, [370, 4, 46, 19], { weighed: true }));
ok(h.qty === 27 && h.unit === 'g', 'a kitchen scale\'s reading is used as it is', h.qty + ' ' + h.unit);
h = first(food('White rice, cooked', '', ['rice'], 183, 0, [130, 2.7, 28, 0.3]));
ok(h.qty === 185 && h.unit === 'g', 'a guessed weight is rounded, not dressed up as exact', h.qty + ' ' + h.unit);
const item = JSON.parse(SP.item(h.id, h.qty, h.unit, 'lunch'));
ok(item.kcal === Math.round(h.per[0] * h.qty) && item.protein === Math.round(h.per[1] * h.qty), 'what the page shows is what the diary gets', item.kcal + ' and ' + h.per[0] * h.qty);
// foods with the same name are told apart by what they hold
ok(/no skin|skinless/i.test(first(food('Chicken breast, cooked', '', ['chicken breast'], 150, 0, [160, 31, 0, 3.6])).name), 'lean chicken breast is the one without skin');
// what the list doesn't have
let x = read([food('Zorblax', '', ['zorblax'], 200, 0, [150, 8, 12, 8])]).items[0];
ok(x && !x.found && !x.hits.length && x.name === 'Zorblax', 'a food that isn\'t in the list is left for you to choose', JSON.stringify(x));
x = read([food('Zorblax casserole', '', ['zorblax'], 200, 0, [150, 8, 12, 8])]).items[0];
ok(!x.found || x.sure !== 'yes', 'a loose match is never called sure', JSON.stringify(x.hits[0]));
ok(read([food('Koshari', '', [], 400, 0, [150, 5, 27, 3], { sure: 'no' })]).items[0].sure === 'no', 'Gemini\'s own doubt is kept');
// your own foods
SP.setState(JSON.stringify({ myFoods: [{ id: 'cabc123', name: 'Mama\'s koshari', unit: 'plate', g: 400, kcal: 640, p: 20, c: 110, f: 13 }] }));
h = first(food('Koshari', 'كشري', ['koshari'], 400, 0, [150, 5, 27, 3]));
ok(h.name === 'Mama\'s koshari', 'your own koshari comes before the list\'s', h.name);
SP.setState('{}');
// Arabic
SP.setLang('ar');
x = read([food('Zorblax', 'زوربلاكس', [], 200, 0, [150, 8, 12, 8]), food('Koshari', 'كشري', [], 400, 0, [150, 5, 27, 3])]).items;
ok(x[0].name === 'زوربلاكس' && /كشري/.test(x[1].hits[0].name), 'names are Arabic when the app is', x.map((y) => y.name).join(', '));
SP.setLang('en');
// answers that aren't one
const empty = JSON.parse(SP.plateRead(wrap('{"items":[]}')));
ok(empty.ok && !empty.items.length, 'no food in the photo is an answer');
[['nothing', ''], ['not JSON', 'sorry'], ['cut off', wrap('{"items":[{"name":"Ri')], ['refused', '{"promptFeedback":{"blockReason":"OTHER"}}'], ['no text', '{"candidates":[{"finishReason":"SAFETY"}]}'], ['a list of nothing', wrap('{"foods":1}')]]
  .forEach(([w, a]) => { let r = null; try { r = JSON.parse(SP.plateRead(a)); } catch (e) { r = { ok: e.message }; } ok(r.ok === false && r.items.length === 0, `${w}: said to have failed`, JSON.stringify(r)); });
const odd = read([null, 5, {}, { name: 'Rice' }, { name: 'Rice', grams: -4 }, { name: 'Rice', grams: 'a lot' }, { name: 'Rice', grams: '150' }, { name: 'Rice', grams: 1e9, count: 'x', also: 'rice', kcal100: 1e6 }]);
ok(odd.ok && odd.items.length === 2 && odd.items.every((y) => y.hits.every((z) => z.qty <= 3000)), 'odd foods are left out, and no amount is absurd', JSON.stringify(odd.items.map((y) => y.hits[0])));
ok(JSON.parse(SP.plateRead(wrap('```json\n{"items":[]}\n```'))).ok, 'JSON in a code block is read');
// the question
const ask = JSON.parse(SP.plateAsk('half of it was left')), text = JSON.stringify(ask);
ok((text.match(/@PHOTO@/g) || []).length === 1 && text.includes('half of it was left') && ask.generationConfig.responseSchema.properties.items, 'the question has a place for the photo, and what you said');
ok(!JSON.stringify(JSON.parse(SP.plateAsk(''))).includes('says this about it'), 'and nothing extra when you said nothing');
console.log(`Plate checks: ${right} of ${total} right -- ${right === total ? 'PASS' : 'FAIL'}`);
process.exitCode = right === total ? 0 : 1;
}, 50);
