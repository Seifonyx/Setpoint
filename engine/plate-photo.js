// A real photo through Snap your plate, as the app does it: what Gemini sees, and the foods it becomes. It needs a
// Gemini key of your own in GEMINI_API_KEY (aistudio.google.com/apikey), and the photo goes to Google.
//     node engine/plate-photo.js photo.jpg "what you'd tell it"
const fs = require('fs'), vm = require('vm'), path = require('path');
const root = path.join(__dirname, '..'), ctx = { console, setTimeout }; vm.createContext(ctx);
vm.runInContext(fs.readFileSync(path.join(root, 'ios/Setpoint/Resources/engine.js'), 'utf8'), ctx);
const SP = ctx.SP; SP.loadFoods(fs.readFileSync(path.join(root, 'foods.json'), 'utf8')); SP.setState('{}');
const key = process.env.GEMINI_API_KEY, [photo, note] = process.argv.slice(2);
if (!key || !photo) { console.log('Set GEMINI_API_KEY, then: node engine/plate-photo.js photo.jpg'); process.exit(1); }
(async () => {
  const t = Date.now(), body = SP.plateAsk(note || '').replace('@PHOTO@', fs.readFileSync(photo).toString('base64'));
  const r = await fetch(`https://generativelanguage.googleapis.com/v1beta/models/${process.env.MODEL || 'gemini-3.8-flash'}:generateContent`, { method: 'POST', headers: { 'content-type': 'application/json', 'x-goog-api-key': key }, body });
  const a = await r.text(); if (!r.ok) { console.log(r.status, a.slice(0, 600)); process.exit(1); }
  const seen = JSON.parse(a).candidates[0].content.parts.filter((p) => !p.thought).map((p) => p.text).join('');
  console.log(seen + '\n');
  JSON.parse(SP.plateRead(a)).items.forEach((x) => console.log(`${x.name}, ${x.grams} g (${x.sure}) -> ` + (x.found ? x.hits.map((h) => `${h.name}, ${h.qty} ${h.unit}, ${Math.round(h.per[0] * h.qty)} kcal`).join('  |  ') : 'not in the list')));
  console.log(((Date.now() - t) / 1000).toFixed(1) + ' s');
})();
