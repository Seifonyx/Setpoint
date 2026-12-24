// Nutrition labels as the iPhone hands them over (each line of text with its place): the right number must end up
// beside the right name, whatever the label's layout, language, angle or misread letters (engine/src/15-label.js).
// Real photos through the iPhone's own text reader are checked by ios/UITests/LabelTests.swift.
// Run: node engine/build.js && node engine/label-check.js
const fs = require('fs'), vm = require('vm'), path = require('path');
const c = { console }; vm.createContext(c);
vm.runInContext(fs.readFileSync(path.join(__dirname, '../ios/Setpoint/Resources/engine.js'), 'utf8'), c);
const read = (...passes) => { const r = c.SP.readLabel(JSON.stringify(passes)); return typeof r === 'string' ? JSON.parse(r) : JSON.parse(JSON.stringify(r)); };

let right = 0, total = 0;
const ok = (good, what, seen) => { total++; if (good) right++; console.log(`${good ? 'ok  ' : 'FAIL'} ${what}${good ? '' : ' · ' + seen}`); };
// Rows of [x, text] pieces (x 0 to 100), 24 apart and 16 tall, each letter 0.9 wide; turned by `deg`.
const lay = (rows, deg = 0, wobble = 0) => {
  const r = deg * Math.PI / 180, out = [];
  rows.forEach((row, i) => row.forEach(([x, t, h], j) => {
    const X1 = x * 10, X2 = X1 + t.length * 9, y = i * 24 + wobble * ((i * 7 + j * 5) % 5 - 2);
    const rot = (a, b) => [a * Math.cos(r) - b * Math.sin(r), a * Math.sin(r) + b * Math.cos(r)];
    const [x1, y1] = rot(X1, y), [x2, y2] = rot(X2, y); out.push({ t, x1, y1, x2, y2, h: h || 16 });
  }));
  return out;
};
const shuffled = (a) => a.map((x, i) => [((i * 7919) % 101), x]).sort((p, q) => p[0] - q[0]).map((p) => p[1]);
const near = (a, b) => a == null || b == null ? a === b || (a == null && b == null) : Math.abs(a - b) < 0.051;
// want: { serving: [kcal, p, c, f, grams], hundred: [kcal, p, c, f], n: {…}, use, clean }
const label = (what, lines, want) => {
  const r = read(...(Array.isArray(lines[0]) ? lines : [lines])), bad = [];
  ['serving', 'hundred'].forEach((k) => {
    const w = want[k], got = r[k];
    if (!w) { if (got && want[k] === null) bad.push(k + ' made up ' + JSON.stringify(got)); return; }
    if (!got) { bad.push('no ' + k); return; }
    ['kcal', 'p', 'c', 'f', 'g'].forEach((f, i) => { if (i < w.length && !near(got[f], w[i])) bad.push(`${k} ${f} ${got[f]} (want ${w[i]})`); });
  });
  const main = r[r.use];
  Object.entries(want.n || {}).forEach(([k, v]) => { if (!main || !near(main.n[k], v)) bad.push(`${k} ${main && main.n[k]} (want ${v})`); });
  if (want.use && r.use !== want.use) bad.push('uses ' + r.use);
  if (want.unit && main.unit !== want.unit) bad.push('unit ' + main.unit);
  if (want.clean !== undefined && (main.check.length === 0) !== want.clean) bad.push('check ' + main.check);
  if (want.sure !== undefined && r.sure !== want.sure) bad.push('sure ' + r.sure);
  ok(!bad.length, what, bad.join('; '));
};

const US = [[[0, 'Nutrition Facts', 30]], [[0, '8 servings per container']], [[0, 'Serving size'], [38, '2/3 cup (55g)']], [[0, 'Amount per serving']], [[0, 'Calories', 26], [52, '230', 34]], [[44, '% Daily Value*']],
  [[0, 'Total Fat 8g'], [55, '10%']], [[3, 'Saturated Fat 1g'], [55, '5%']], [[3, 'Trans Fat 0g']], [[0, 'Cholesterol 0mg'], [55, '0%']], [[0, 'Sodium 160mg'], [55, '7%']],
  [[0, 'Total Carbohydrate 37g'], [55, '13%']], [[3, 'Dietary Fiber 4g'], [55, '14%']], [[3, 'Total Sugars 12g']], [[6, 'Includes 10g Added Sugars'], [55, '20%']], [[0, 'Protein 3g']],
  [[0, 'Vitamin D 2mcg'], [55, '10%']], [[0, 'Calcium 260mg'], [55, '20%']], [[0, 'Iron 8mg'], [55, '45%']], [[0, 'Potassium 240mg'], [55, '6%']],
  [[0, '* The % Daily Value (DV) tells you how much a nutrient in a serving of food']], [[0, 'contributes to a daily diet. 2,000 calories a day is used for general nutrition advice.']]];
const usWant = { serving: [230, 3, 37, 8, 55], hundred: null, n: { sat: 1, trans: 0, chol: 0, na: 160, fib: 4, sug: 12, vD: 2, ca: 260, fe: 8, k: 240 }, unit: '2/3 cup', sure: true };
label('American label', lay(US), usWant);
[-12, -5, 4, 9, 15].forEach((d) => label(`American label photographed ${d}° off`, lay(US, d), usWant));
label('American label on a curved pack', lay(US, 3, 1.6), usWant);
label('American label with its lines handed over in any order', shuffled(lay(US, 2)), usWant);
label('American label, names and numbers read apart', lay(US.map((r) => r.flatMap(([x, t, h]) => { const m = /^(\D+?) ([\d.]+m?c?g)$/.exec(t); return m ? [[x, m[1], h], [x + 32, m[2], h]] : [[x, t, h]]; }))), usWant);

const EU = [[[0, 'Nutrition information']], [[0, 'Typical values'], [45, 'Per 100g'], [65, 'Per 30g serving'], [88, '%RI*']], [[0, 'Energy'], [45, '2190kJ'], [65, '657kJ'], [88, '8%']], [[45, '525kcal'], [65, '158kcal'], [88, '8%']],
  [[0, 'Fat'], [45, '29.5g'], [65, '8.9g'], [88, '13%']], [[0, 'of which saturates'], [45, '14.2g'], [65, '4.3g'], [88, '22%']], [[0, 'Carbohydrate'], [45, '57.0g'], [65, '17.1g'], [88, '7%']],
  [[0, 'of which sugars'], [45, '48.0g'], [65, '14.4g'], [88, '16%']], [[0, 'Fibre'], [45, '2.1g'], [65, '0.6g'], [88, '-']], [[0, 'Protein'], [45, '6.6g'], [65, '2.0g'], [88, '4%']], [[0, 'Salt'], [45, '0.25g'], [65, '0.08g'], [88, '1%']],
  [[0, '*Reference intake of an average adult (8400 kJ/2000 kcal)']]];
const euWant = { hundred: [525, 6.6, 57, 29.5, 100], serving: [158, 2, 17.1, 8.9, 30], n: { sat: 4.3, sug: 14.4, fib: 0.6, na: 32 }, use: 'serving', sure: true };
label('European label with both columns', lay(EU), euWant);
label('European label with both columns, 8° off', lay(EU, 8), euWant);
label('European label, serving column first', lay(EU.map((r) => r.map(([x, t, h]) => [x === 45 ? 68 : x === 65 ? 42 : x, t, h]))), euWant);
label('European label with decimal commas', lay(EU.map((r) => r.map(([x, t, h]) => [x, t.replace(/(\d)\.(\d)/g, '$1,$2'), h]))), euWant);
label('only per 100 g, energy as "1046 kJ / 250 kcal"', lay([[[0, 'Average nutritional values per 100 g']], [[0, 'Energy'], [60, '1046 kJ / 250 kcal']], [[0, 'Fat'], [60, '10 g']], [[0, 'of which saturated fatty acids'], [60, '3,5 g']], [[0, 'Carbohydrates'], [60, '32 g']], [[0, 'of which sugars'], [60, '1,2 g']], [[0, 'Protein'], [60, '8 g']], [[0, 'Salt'], [60, '1,1 g']]]),
  { hundred: [250, 8, 32, 10, 100], serving: null, n: { sat: 3.5, sug: 1.2, na: 440 }, use: 'hundred', unit: '100 g', sure: true });
label('units in the names: "Energy (kJ/kcal)"', lay([[[0, 'Nutrition'], [60, '100 g']], [[0, 'Energy (kJ/kcal)'], [60, '1046/250']], [[0, 'Fat (g)'], [60, '10']], [[0, 'Carbohydrate (g)'], [60, '32']], [[0, 'Protein (g)'], [60, '8']]]), { hundred: [250, 8, 32, 10], sure: true });
label('only kJ', lay([[[0, 'Per 100 g']], [[0, 'Energy'], [60, '1 046 kJ']], [[0, 'Fat'], [60, '10 g']], [[0, 'Carbohydrate'], [60, '32 g']], [[0, 'Protein'], [60, '8 g']]]), { hundred: [250, 8, 32, 10] });
label('a drink, per 100 ml', lay([[[0, 'Nutrition per 100ml']], [[0, 'Energy'], [50, '180kJ/42kcal']], [[0, 'Fat'], [50, '0g']], [[0, 'Carbohydrate'], [50, '10.6g']], [[0, 'of which sugars'], [50, '10.6g']], [[0, 'Protein'], [50, '0g']], [[0, 'Salt'], [50, '0g']]]), { hundred: [42, 0, 10.6, 0, 100], unit: '100 ml', n: { sug: 10.6, na: 0 }, sure: true });

const AR = [[[30, 'القيمة الغذائية']], [[25, 'لكل ١٠٠ جم'], [70, 'العناصر']], [[25, '٤٥٠ سعر حراري'], [70, 'الطاقة']], [[25, '٧٫٥ جم'], [70, 'بروتين']], [[25, '٦٠ جم'], [70, 'كربوهيدرات']], [[25, '١٢ جم'], [70, 'سكريات']], [[25, '٢٠ جم'], [70, 'الدهون الكلية']], [[25, '٩ جم'], [70, 'دهون مشبعة']], [[25, '٣ جم'], [70, 'ألياف غذائية']], [[25, '٣٢٠ مجم'], [70, 'صوديوم']]];
const arWant = { hundred: [450, 7.5, 60, 20, 100], serving: null, n: { sug: 12, sat: 9, fib: 3, na: 320 }, sure: true };
label('Arabic label with Arabic digits', lay(AR), arWant);
label('Arabic label, 6° off', lay(AR, -6), arWant);
label('Arabic label, each name and number read as one line', lay(AR.map((r) => r.length > 1 && !/العناصر/.test(r[1][1]) ? [[25, r[1][1] + ' ' + r[0][1]]] : [r[0]])), arWant);
label('English and Arabic side by side', lay([[[0, 'Nutrition Facts'], [70, 'القيمة الغذائية']], [[0, 'Serving Size 25 g'], [70, 'حجم الحصة ٢٥ جم']], [[0, 'Calories'], [40, '130 kcal'], [70, 'السعرات الحرارية']], [[0, 'Total Fat'], [40, '7 g'], [70, 'إجمالي الدهون']], [[0, 'Saturated Fat'], [40, '3 g'], [70, 'دهون مشبعة']], [[0, 'Trans Fat'], [40, '0 g'], [70, 'دهون متحولة']], [[0, 'Sodium'], [40, '170 mg'], [70, 'صوديوم']],
  [[0, 'Total Carbohydrate'], [40, '15 g'], [70, 'إجمالي الكربوهيدرات']], [[0, 'Sugars'], [40, '1 g'], [70, 'سكريات']], [[0, 'Protein'], [40, '2 g'], [70, 'بروتين']]]), { serving: [130, 2, 15, 7, 25], hundred: null, n: { sat: 3, trans: 0, na: 170, sug: 1 }, sure: true });
label('all in one paragraph', lay([[[0, 'Nutrition Facts: Serving Size 1 bar (40g), Calories 190, Total Fat 7g (9% DV), Sat. Fat 2.5g (13% DV),']], [[0, 'Trans Fat 0g, Cholest. 5mg (2% DV), Sodium 140mg (6% DV), Total Carb. 22g (8% DV), Fiber 3g, Total Sugars 8g,']], [[0, 'Protein 10g. Vit. D 0mcg, Calcium 80mg']]]), { serving: [190, 10, 22, 7, 40], n: { sat: 2.5, trans: 0, chol: 5, na: 140, fib: 3, sug: 8, ca: 80 }, unit: 'bar' });
label('two halves side by side', lay([[[0, 'Serving size 30g'], [50, 'Calories 120']], [[0, 'Total Fat 3g'], [30, '4%'], [50, 'Total Carb. 20g'], [85, '7%']], [[0, 'Sat. Fat 1g'], [30, '5%'], [50, 'Fiber 2g'], [85, '7%']], [[0, 'Sodium 95mg'], [30, '4%'], [50, 'Protein 3g']]]), { serving: [120, 3, 20, 3, 30], n: { sat: 1, fib: 2, na: 95 } });
label('per serving and per container', lay([[[0, 'Serving size 1 cup (240ml)']], [[30, 'Per serving'], [65, 'Per container']], [[0, 'Calories'], [32, '150'], [67, '600']], [[0, 'Total Fat'], [32, '8g'], [67, '32g']], [[0, 'Total Carb.'], [32, '12g'], [67, '48g']], [[0, 'Protein'], [32, '8g'], [67, '32g']]]), { serving: [150, 8, 12, 8, 240], hundred: null, unit: 'cup' });
label('French label', lay([[[0, 'Valeurs nutritionnelles'], [60, 'Pour 100 g']], [[0, 'Énergie'], [60, '1590 kJ / 380 kcal']], [[0, 'Matières grasses'], [60, '12 g']], [[0, 'dont acides gras saturés'], [60, '5 g']], [[0, 'Glucides'], [60, '58 g']], [[0, 'dont sucres'], [60, '20 g']], [[0, 'Protéines'], [60, '9 g']], [[0, 'Sel'], [60, '0,8 g']]]), { hundred: [380, 9, 58, 12], n: { sat: 5, sug: 20, na: 320 } });
label('German label', lay([[[0, 'Nährwerte'], [60, 'pro 100 g']], [[0, 'Brennwert'], [60, '1590 kJ / 380 kcal']], [[0, 'Fett'], [60, '12 g']], [[0, 'davon gesättigte Fettsäuren'], [60, '5 g']], [[0, 'Kohlenhydrate'], [60, '58 g']], [[0, 'davon Zucker'], [60, '20 g']], [[0, 'Eiweiß'], [60, '9 g']], [[0, 'Salz'], [60, '0,8 g']]]), { hundred: [380, 9, 58, 12], n: { sat: 5, sug: 20, na: 320 } });

// misread letters
const swap = (rows, pairs) => lay(rows.map((r) => r.map(([x, t, h]) => [x, pairs.reduce((s, [a, b]) => s.replace(a, b), t), h])));
label('"0g" read as "Og" and "1g" as "lg"', swap(US, [['Trans Fat 0g', 'Trans Fat Og'], ['Saturated Fat 1g', 'Saturated Fat lg'], ['Cholesterol 0mg', 'Cholesterol Omg']]), usWant);
label('names with a wrong letter', swap(US, [['Protein', 'Proteln'], ['Carbohydrate', 'Carbohydrale'], ['Sodium', 'Sodiurn'], ['Calories', 'Calorles']]), usWant);
label('"8g" read as "89": put right by its % and the calories', swap(US, [['Total Fat 8g', 'Total Fat 89']]), { serving: [230, 3, 37, 8, 55] });
label('every "g" read as "9"', swap(US, [['Total Fat 8g', 'Total Fat 89'], ['Total Carbohydrate 37g', 'Total Carbohydrate 379'], ['Protein 3g', 'Protein 39']]), { serving: [230, 3, 37, 8, 55] });
label('a lost decimal point is put right and named to check', lay([[[0, 'Per 100 g']], [[0, 'Energy'], [60, '250 kcal']], [[0, 'Fat'], [60, '105 g']], [[0, 'Carbohydrate'], [60, '31 g']], [[0, 'Protein'], [60, '8 g']]]), { hundred: [250, 8, 31, 10.5], clean: false, sure: false });
label('numbers that disagree are never called sure', lay([[[0, 'Per 100 g']], [[0, 'Energy'], [60, '520 kcal']], [[0, 'Fat'], [60, '4 g']], [[0, 'Carbohydrate'], [60, '31 g']], [[0, 'Protein'], [60, '8 g']]]), { hundred: [520, 8, 31, 4], clean: false, sure: false });
label('a misread column shows against the other one', lay(EU.map((r) => r.map(([x, t, h]) => [x, t === '8.9g' ? '6.9g' : t, h]))), { serving: [158, 2, 17.1, 6.9, 30], clean: false });
label('what the label leaves out stays empty', lay([[[0, 'Per 100 g']], [[0, 'Energy'], [60, '250 kcal']], [[0, 'Protein'], [60, '8 g']]]), { hundred: [250, 8, null, null], sure: false });
label('no serving size and no "per 100 g": the numbers, but not sure', lay([[[0, 'Calories 250']], [[0, 'Fat 10 g']], [[0, 'Carbohydrate 32 g']], [[0, 'Protein 8 g']]]), { serving: [250, 8, 32, 10, null], sure: false });
label('sugar-free gum: polyols aren\'t a mistake in the sugars', lay([[[0, 'Per 100 g']], [[0, 'Energy'], [60, '1590 kJ / 380 kcal']], [[0, 'Fat'], [60, '12 g']], [[0, 'Carbohydrate'], [60, '58 g']], [[0, 'of which sugars'], [60, '0 g']], [[0, 'of which polyols'], [60, '18 g']], [[0, 'Protein'], [60, '9 g']]]), { hundred: [380, 9, 58, 12], n: { sug: 0 } });
label('"<0.5 g"', lay([[[0, 'Per 100 g']], [[0, 'Energy'], [60, '350 kcal']], [[0, 'Fat'], [60, '<0.5 g']], [[0, 'Carbohydrate'], [60, '78 g']], [[0, 'Protein'], [60, '8 g']]]), { hundred: [350, 8, 78, 0.5] });
// several readings of one photo
label('what one reading missed comes from another', [lay(EU.filter((r) => r[0][1] !== 'Protein')), lay(EU, 1)], euWant);
label('Arabic from the second reading', [lay([[[30, 'jjall äoill']], [[25, '100']]]), lay(AR)], arWant);
[['nothing', []], ['a page of words', lay([[[0, 'Ingredients: wheat flour, sugar, palm oil, salt']], [[0, 'Best before 12/2026'], [50, 'Net weight 90 g']]])], ['a receipt', lay([[[0, 'Milk 1L'], [60, '45.00']], [[0, 'Total'], [60, '245.50']]])]]
  .forEach(([w, l]) => { const r = read(l); ok(!r.found && !r.serving && !r.hundred, `${w} isn't a label`, JSON.stringify(r)); });
// broken input never stops it
let broke = ''; ['', '100', '%', '....', '٪', 'g', 'per 100', 'serving', 'calories calories', '1,,2..3 g fat', 'fat '.repeat(400)].forEach((t) => { [[{ t, x1: 0, y1: 0, x2: 0, y2: 0, h: 0 }], [{ t }], [{}]].forEach((l) => { try { read(l); } catch (e) { broke += t.slice(0, 20) + ': ' + e.message + '; '; } }); });
ok(!broke, 'odd text never stops it', broke);
const t0 = Date.now(); for (let i = 0; i < 20; i++) read(lay(US), lay(EU, 3)); ok(Date.now() - t0 < 1500, 'it answers at once', (Date.now() - t0) / 20 + ' ms each');
// Two photos as the iPhone really read them (text and place), once with each line's own slope and with it a few degrees
// out: the rows must still pair up.
const asRead = (text, h, w, slope) => text.split(' | ').map((s) => { const m = /^(.*) @(\d+),(\d+)$/.exec(s), W = m[1].length * w; return { t: m[1], x1: +m[2], y1: +m[3], x2: +m[2] + W, y2: +m[3] + W * Math.tan(slope * Math.PI / 180), h }; });
const wafers = 'Typical values @216,614 | Energy @209,681 | Fat @199,836 | of which saturates @219,910 | Carbohydrate @183,988 | of which sugars @207,1060 | Fibre @172,1141 | Protein @165,1218 | Salt @161,1292 | Per 100g @637,634 | 2190kJ @671,713 | 525kcal @659,788 | 29.5g @691,871 | 14.2g @688,946 | 57.0g @681,1019 | 48.0g @673,1101 | 2.1g @691,1179 | 6.6g @688,1257 | 0.25g @647,1336 | Per 30g serving @866,647 | 657kJ @1075,735 | 158kcal @1036,811 | 8.9g @1098,895 | 4.3g @1090,972 | 17.1g @1063,1050 | 14.4g @1056,1122 | 0.6g @1075,1207 | 2.0g @1069,1286 | 0.08g @1040,1362 | %RI* @1248,666 | 8% @1277,748 | 8% @1274,823 | 13% @1251,901 | 22% @1242,980 | 7% @1259,1059 | 16% @1233,1135 | 4% @1242,1293 | 1% @1242,1374';
const far = 'Average nutritional values @462,882 | Energy @462,922 | Fat @462,964 | of which saturated @483,1002 | Carbohydrates @471,1041 | of which sugars @486,1081 | Protein @474,1123 | Salt @474,1167 | per 100 g @914,857 | 1046 kJ / 250 kcal @822,904 | 10 g @987,934 | 3,5 g @978,978 | 32 g @993,1016 | 1,2 g @981,1060 | 8 g @1010,1098 | 1,1 g @987,1142';
[4, 0, 2, 7].forEach((d) => label(`wafers in a real photo, slope read as ${d}°`, asRead(wafers, 38, 18, d), { serving: [158, 2, 17.1, 8.9, 30], hundred: [525, 6.6, 57, 29.5], n: { sat: 4.3, sug: 14.4, fib: 0.6, na: 32 }, use: 'serving', sure: true }));
[-3.2, 0, -1.5, -6].forEach((d) => label(`a label far away in a real photo, slope read as ${d}°`, asRead(far, 24, 11, d), { serving: null, hundred: [250, 8, 32, 10], n: { sat: 3.5, sug: 1.2, na: 440 }, use: 'hundred', sure: true }));

console.log(`Label checks: ${right} of ${total} right -- ${right === total ? 'PASS' : 'FAIL'}`);
process.exitCode = right === total ? 0 : 1;
