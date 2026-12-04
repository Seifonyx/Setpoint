// The string catalog (ios/Setpoint/Resources/Localizable.xcstrings): every string has its Egyptian Arabic, the keys are
// sorted, and the file is 2-space JSON as kept by hand. One line per check, then "strings checks: X of Y right -- PASS".
//     node ci/strings-check.js
const fs = require('fs'), path = require('path');
const file = path.join(__dirname, '..', 'ios', 'Setpoint', 'Resources', 'Localizable.xcstrings');
let right = 0, total = 0;
function check(ok, what, seen) {
  total++; if (ok) right++;
  console.log((ok ? 'ok   ' : 'FAIL ') + what + (seen ? ' · ' + seen : ''));
}
const text = fs.readFileSync(file, 'utf8');
let cat = null;
try { cat = JSON.parse(text); } catch (e) { /* reported below */ }
check(!!cat, 'the catalog is valid JSON', cat ? '' : 'it does not parse');
if (cat) {
  const keys = Object.keys(cat.strings || {});
  const missing = keys.filter(function (k) {
    const s = cat.strings[k];
    if (s.shouldTranslate === false) return false;
    const ar = s.localizations && s.localizations.ar;
    if (!ar) return true;
    if (ar.stringUnit) return ar.stringUnit.state !== 'translated' || !ar.stringUnit.value;
    return !ar.variations; // plural forms are fine
  });
  check(missing.length === 0, 'every string has its Arabic', missing.length ? missing.length + ' without: ' + missing.slice(0, 8).map(JSON.stringify).join(', ') : keys.length + ' strings');
  const sorted = keys.slice().sort(function (a, b) { return a < b ? -1 : a > b ? 1 : 0; });
  const at = keys.findIndex(function (k, i) { return k !== sorted[i]; });
  check(at < 0, 'the keys are sorted', at < 0 ? '' : 'first out of place: ' + JSON.stringify(keys[at]));
  check(JSON.stringify(cat, null, 2) + '\n' === text, 'the file is 2-space JSON ending in a newline');
}
console.log('strings checks: ' + right + ' of ' + total + ' right -- ' + (right === total ? 'PASS' : 'FAIL'));
process.exit(right === total ? 0 : 1);
