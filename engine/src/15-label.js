  // Nutrition labels: the app photographs one, the iPhone reads the text on it (each line with its place), and this works
  // out which number belongs to what. Lines are { t: text, x1, y1, x2, y2, h }: the middle of the line's left and right
  // ends and its height, in any unit, y going down. Nothing is made up: what the label doesn't say (or couldn't be read)
  // stays empty, and anything that doesn't add up is named in `check` so the app can ask you to look at it.

  // Arabic digits to 0-9, and Arabic letters written in different ways to one spelling.
  function lbNorm(s) {
    return String(s || '').replace(/[٠-٩]/g, function (d) { return d.charCodeAt(0) - 0x660; }).replace(/[۰-۹]/g, function (d) { return d.charCodeAt(0) - 0x6F0; })
      .replace(/٫/g, '.').replace(/٬/g, ',').replace(/٪/g, '%').replace(/[\u064B-\u0652\u0640\u200e\u200f\u202a-\u202e\u2066-\u2069]/g, '')
      .replace(/[أإآ]/g, 'ا').replace(/ة/g, 'ه').replace(/ى/g, 'ي').replace(/[–—−]/g, '-').replace(/μ/g, 'µ').toLowerCase();
  }
  // What a label calls each thing (the first that matches wins, so the longer names come first). null: a number to skip.
  const LB_KEYS = [
    [null, /incl[a-z.]*\s*[\doil.,<]+\s*[g9q]?\s*(?:of\s*)?added\s*sugars?|added\s*sugars?|سكر(?:يات)?\s*(?:ال)?مضاف[ها]*|calories\s*from\s*fat|سعرات\s*(?:حراريه\s*)?من\s*الدهون/],
    ['poly', /poly\s*-?\s*unsaturate[sd]?(?:\s*fat(?:ty acids)?)?|polyinsatur[a-z]*|(?:دهون\s*)?(?:غير\s*مشبعه\s*)?متعدده(?:\s*(?:عدم\s*)?التشبع)?/],
    ['mono', /mono\s*-?\s*unsaturate[sd]?(?:\s*fat(?:ty acids)?)?|monoinsatur[a-z]*|(?:دهون\s*)?(?:غير\s*مشبعه\s*)?احاديه(?:\s*(?:عدم\s*)?التشبع)?/],
    [null, /unsaturated\s*fat|(?:دهون\s*)?غير\s*(?:ال)?مشبعه/],
    ['sat', /(?:of\s*which\s*)?(?:sat(?:urated|\.)?\s*fat(?:ty\s*acids)?|saturate[sd]?)|(?:dont\s*)?(?:acides\s*gras\s*)?satur[ée]s|ges[äa]ttigte\s*fetts[äa]uren|(?:grasas\s*)?saturadas|(?:acidi\s*grassi\s*)?saturi|(?:ال)?(?:دهون|احماض دهنيه)\s*(?:ال)?مشبعه|(?:منها\s*)?(?:ال)?مشبعه/],
    ['trans', /trans\s*-?\s*(?:fat(?:ty\s*acids)?)?(?![a-z])|(?:ال)?دهون\s*(?:ال)?(?:متحوله|تقابليه)|(?:دهون\s*)?ترانس|متحوله/],
    ['chol', /cholest(?:erol|\.)?|كوليسترول|كولسترول/],
    ['fib', /(?:dietary\s*|total\s*)?fib(?:er|re)s?(?:\s*alimentaires)?|ballaststoffe|fibra(?:\s*alimentar[ie]a?)?|(?:ال)?الياف(?:\s*(?:ال)?غذائيه)?/],
    [null, /sugar\s*alcohols?|polyols?|starch|كحول(?:يات)?\s*(?:ال)?سكر(?:يه)?/],
    ['sug', /(?:of\s*which\s*)?(?:total\s*)?sugars?|(?:dont\s*)?sucres|(?:davon\s*)?zucker|az[úu]cares|zuccheri|(?:منها\s*)?(?:ال)?سكر(?:يات)?/],
    ['c', /(?:total\s*|available\s*)?carb(?:ohydrates?|o\s*hydrates?|s|\.)?(?![a-z])|glucides|kohlenhydrate|hidratos\s*de\s*carbono|carboidrati|(?:اجمالي\s*|مجموع\s*)?(?:ال)?(?:كربوهيدرات|كاربوهيدرات|كربوهيدرايت|نشويات)(?:\s*(?:ال)?كليه)?/],
    ['p', /proteins?|prot[ée]ines?|eiwei(?:ß|ss)|prote[íi]nas?|(?:ال)?بروتين(?:ات)?/],
    ['f', /(?:total\s*)?(?:fats?|lipids?)(?![a-z])|mati[èe]res\s*grasses|lipides|fett(?![a-z])|grasas(?:\s*totales)?|grassi|(?:اجمالي\s*|مجموع\s*)?(?:ال)?دهون(?:\s*(?:ال)?كليه)?/],
    ['salt', /salt(?:\s*equivalent)?(?![a-z])|(?<![a-z])sel(?![a-z])|salz|(?:ال)?ملح/],
    ['na', /sodium|sodio|natrium|(?:ال)?صوديوم/],
    ['k', /potas(?:sium|\.)?|(?:ال)?بوتاسيوم/], ['ca', /calcium|(?:ال)?كالسيوم/], ['mg', /magnesium|(?:ال)?ماغنسيوم|(?:ال)?مغنيسيوم/], ['ph', /phosphorus|(?:ال)?فوسفور/],
    ['fe', /iron(?![a-z])|(?:ال)?حديد/], ['zn', /zinc|(?:ال)?زنك/],
    ['vD', /vit(?:amin|\.)?\s*d\s*3?(?![a-z\d])|فيتامين\s*د\s*3?/], ['vC', /vit(?:amin|\.)?\s*c(?![a-z])|فيتامين\s*(?:ج|سي)/], ['vA', /vit(?:amin|\.)?\s*a(?![a-z])|فيتامين\s*ا(?![\u0621-\u064a])/],
    ['vE', /vit(?:amin|\.)?\s*e(?![a-z])/], ['vK', /vit(?:amin|\.)?\s*k(?![a-z])/], ['b12', /(?:vit(?:amin|\.)?\s*)?b\s*-?12/], ['b6', /(?:vit(?:amin|\.)?\s*)?b\s*-?6(?!\d)/],
    ['b1', /thiamine?(?:\s*\(?(?:vitamin\s*)?b1\)?)?/], ['b2', /riboflavin(?:\s*\(?(?:vitamin\s*)?b2\)?)?/], ['b3', /niacin(?:\s*\(?(?:vitamin\s*)?b3\)?)?/], ['fol', /fol(?:ate|ic\s*acid)/],
    ['caff', /caffeine|كافيين/],
    ['kcal', /energy(?:\s*value)?|calories?(?![a-z])|[ée]nergie|valeur\s*[ée]nerg[ée]tique|brennwert|valor\s*energ[ée]tico|(?:ال)?(?:قيمه\s*)?(?:ال)?طاقه|(?:ال)?سعرات(?:\s*(?:ال)?حراريه)?|(?:ال)?سعر\s*حراري(?=[^\d]*$)/]
  ];
  // The core words, to catch one misread letter ("Proteln", "Carbohydrale").
  const LB_WORDS = ['protein', 'proteins', 'carbohydrate', 'carbohydrates', 'calories', 'energy', 'sodium', 'saturated', 'saturates', 'sugars', 'dietary', 'cholesterol', 'serving',
    'fibre', 'fiber', 'potassium', 'calcium', 'بروتين', 'كربوهيدرات', 'الكربوهيدرات', 'الدهون', 'صوديوم', 'الطاقه', 'سكريات', 'مشبعه'];
  // (words that are one letter away from another one and mean something else are left alone)
  const LB_KEEP = /^(serving|servings|sugar|energie|proteine|proteines|fibres?|fibers?)$/;
  function lbNear(a, b, max) { // letters to change to get from a to b, up to max
    if (Math.abs(a.length - b.length) > max) return max + 1;
    var prev = [], i, j; for (j = 0; j <= b.length; j++) prev.push(j);
    for (i = 1; i <= a.length; i++) {
      var row = [i], low = i;
      for (j = 1; j <= b.length; j++) { row[j] = Math.min(prev[j] + 1, row[j - 1] + 1, prev[j - 1] + (a[i - 1] === b[j - 1] ? 0 : 1)); if (row[j] < low) low = row[j]; }
      if (low > max) return max + 1; prev = row;
    }
    return prev[b.length];
  }
  function lbSpell(t) {
    return t.replace(/[a-z\u0621-\u064a][a-z\u0621-\u064a01|]{4,}/g, function (w) {
      var u = w.replace(/0/g, 'o').replace(/[1|]/g, 'l');
      if (LB_KEEP.test(u) || LB_WORDS.indexOf(u) >= 0) return u;
      var rn = u.replace(/rn/g, 'm'); if (LB_WORDS.indexOf(rn) >= 0) return rn;
      for (var i = 0; i < LB_WORDS.length; i++) if (lbNear(u, LB_WORDS[i], LB_WORDS[i].length >= 8 ? 2 : 1) <= (LB_WORDS[i].length >= 8 ? 2 : 1)) return LB_WORDS[i];
      return w;
    });
  }
  const LB_UNIT = [['kcal', /^(?:kcals?|k\s?cal|cals?(?![a-z])|calories|كيلو\s*كالوري|ك\.?\s*كالوري|كالوري|كيلو\s*سعر|سعر(?:ه|ات)?(?:\s*حراري[ه]?)?)/], ['kj', /^(?:k\s?j(?![a-z])|كيلو\s*جول|ك\.?\s?ج(?![\u0621-\u064a]))/],
    ['ug', /^(?:µg|mcg|ug|ميكرو\s*جرام|ميكروغرام|مكجم|مكغ)/], ['mg', /^(?:mg|mq|m9|ملليجرام|مليجرام|ملليغرام|ملجم|ملغم|ملغ|مجم|مغ)/], ['ml', /^(?:ml|مللي|ملليلتر|مل)/], ['iu', /^(?:i\.?u|وحده)/],
    ['g', /^(?:g|gr|gm|grams?|q|جرام|غرام|جم|غم|غ|ج)(?![a-z\u0621-\u064a])/], ['%', /^%/]];
  // Every number in a text: its value, unit, where it starts, and whether it might be a misread ("89" for "8g").
  function lbNumbers(t) {
    var out = [], re = /[<~]?\s*(\d[\d.,]*|(?:^|(?<=[\s(<]))[oil|][\d.,oil|]*(?=\s?m?g(?![a-z])))/g, m;
    // "1 046 kJ" (a space for thousands)
    t = t.replace(/(\d) (\d{3})(?=\s*k\s?j)/g, '$1\u2009$2').replace(/(\d)[oO](?=[\d\s.]*m?g(?![a-z]))/g, '$10').replace(/(\d\.)o/g, '$10').replace(/(\d)[il|](?=\s?m?g(?![a-z]))/g, '$11');
    while ((m = re.exec(t.replace(/\u2009/g, ',')))) {
      var raw = m[1].replace(/o/g, '0').replace(/[il|]/g, '1').replace(/[.,]+$/, ''), rest = t.slice(m.index + m[0].length).replace(/^\s*/, ''), u = '';
      for (var i = 0; i < LB_UNIT.length && !u; i++) if (LB_UNIT[i][1].test(rest)) u = LB_UNIT[i][0];
      var s = raw;
      if (/^[1-9]\d{0,2}(,\d{3})+(\.\d+)?$/.test(s)) s = s.replace(/,/g, ''); // 1,046
      else if (/^[1-9]\d{0,2}\.\d{3}$/.test(s) && u === 'kj') s = s.replace('.', ''); // 1.046 kJ
      else s = s.replace(/,/g, '.');
      var v = parseFloat(s); if (!isFinite(v)) continue;
      out.push({ v: v, raw: s, u: u, i: m.index + m[0].length - m[1].length, end: m.index + m[0].length });
    }
    return out;
  }
  const LB_100 = /(?:^|[^\d.,])100\s*(g|gr|gm|grams?|ml|جرام|غرام|جم|غم|غ|مللي|ملليلتر|مل)(?![a-z\u0621-\u064a])/;
  const LB_SERV = /serving|portion|per\s*(?:piece|bar|biscuit|cookie|slice|scoop|sachet|pack|bottle|can|cup|unit)|(?:لكل|كل|في)\s*(?:قطعه|عبوه|كيس|كوب|شريحه)|(?:ال)?حصه|(?:ال)?وجبه/;
  const LB_PCT = /%|daily\s*value|\bdv\b|\bri\b|\bnrv\b|\brda\b|\bgda\b|الاحتياج|القيمه\s*اليوميه|النسبه/;
  const LB_OTHER = /per\s*(?:container|package|pack(?!et))|as\s*(?:prepared|consumed)|with\s*[\d.,]*\s*(?:ml\s*)?(?:of\s*)?(?:skimmed\s*)?milk/;
  // Lines that talk about a whole day's food rather than this one.
  const LB_DAY = /2[.,]?\s?000|8[.,]?400|a\s*day|daily\s*(?:diet|intake)|average\s*adult|calories?\s*per\s*gram|يوميا|نظام\s*غذائي/;

  // One reading of the label. Returns { cols: { serving, hundred }, g, ml, name, score }.
  // One reading of a photo. In a photo taken at an angle a row's numbers sit higher or lower than its name, and how much
  // decides which row they belong to: so the likely tilts are tried, and the one whose numbers add up best is kept.
  function lbPass(lines) {
    var L = (lines || []).map(function (l) { return { t: lbSpell(lbNorm(l.t)), x1: +l.x1, y1: +l.y1, x2: +l.x2, y2: +l.y2, h: Math.max(1e-6, +l.h) }; }).filter(function (l) { return l.t.trim() && isFinite(l.x1 + l.y1 + l.x2 + l.y2 + l.h); });
    if (!L.length) return null;
    // the names on each line, and what's left of it once they're taken out
    L.forEach(function (l) {
      l.day = LB_DAY.test(l.t); l.keys = []; var t = l.t, m;
      LB_KEYS.forEach(function (k) {
        var re = new RegExp(k[1].source, 'g');
        while ((m = re.exec(t))) {
          if (!m[0].trim()) { re.lastIndex++; continue; }
          if (k[0] === 'kcal' && /^calories?$/.test(m[0]) && /\d\s*$/.test(t.slice(0, m.index))) continue; // "250 calories": a unit
          l.keys.push({ k: k[0], i: m.index, end: m.index + m[0].length });
          t = t.slice(0, m.index) + new Array(m[0].length + 1).join('\u0001') + t.slice(m.index + m[0].length);
        }
      });
      l.keys.sort(function (p, q) { return p.i - q.i; });
      l.nums = lbNumbers(t.replace(/\u0001/g, ' '));
      l.words = /[a-z\u0621-\u064a]{3,}/.test(t.replace(/\u0001/g, ' ').replace(/kcal|kj|mcg|جرام|غرام|كالوري|سعر|حراري|كيلو/g, ' '));
    });
    var mid = L.map(function (l) { return { x: (l.x1 + l.x2) / 2, y: (l.y1 + l.y2) / 2, h: l.h, name: /[a-z\u0621-\u064a]{4,}/.test(l.t), num: /^[^a-z\u0621-\u064a]*\d/.test(l.t) }; });
    var names = mid.filter(function (m) { return m.name; }), nums = mid.filter(function (m) { return m.num && !m.name; });
    var slopes = L.filter(function (l) { return Math.abs(l.x2 - l.x1) > 3 * l.h; }).map(function (l) { return Math.atan2(l.y2 - l.y1, l.x2 - l.x1); }).sort(function (a, b) { return a - b; });
    var usual = slopes.length ? slopes[slopes.length >> 1] : 0, deg = Math.PI / 180;
    // how well the numbers line up with names at a tilt, 0 to 1
    var rows = function (a) {
      var sin = Math.sin(-a), cos = Math.cos(-a), sum = 0, at = names.map(function (m) { return m.x * sin + m.y * cos; });
      for (var i = 0; i < nums.length; i++) {
        var n = nums[i], y = n.x * sin + n.y * cos, d = 1;
        for (var j = 0; j < at.length; j++) {
          var h = names[j].h, e = (at[j] - y) / (h > n.h ? h : n.h); if (e < 0) e = -e; if (e < d) d = e;
        }
        if (d < 0.5) sum += 1 - d * d * 4;
      }
      return nums.length ? sum / nums.length : 1;
    };
    var tilts = [{ a: usual, fit: rows(usual) }];
    if (nums.length > 2 && names.length > 2) {
      var all = []; for (var i = -40; i <= 40; i++) { var a = usual + i * 0.25 * deg; all.push({ a: a, fit: rows(a) }); }
      tilts = tilts.concat(all.filter(function (t, i) { return t.fit > 0.4 && t.fit >= (all[i - 1] || t).fit && t.fit >= (all[i + 1] || t).fit; }).sort(function (p, q) { return q.fit - p.fit; }).slice(0, 6));
    }
    var best = null;
    var tried = [];
    tilts.forEach(function (t) {
      // nearly the same tilt again, or one that can't win any more (all four numbers, agreeing, rows straight): skipped
      if (tried.some(function (a) { return Math.abs(a - t.a) < 0.2 * deg; }) || (best && best.fine && best.fit > t.fit)) return; tried.push(t.a);
      var r = lbPassAt(L, t.a); if (!r) return; lbAgree(r);
      var s = lbScore(r) + 6 * t.fit - 0.4 * Math.abs(t.a - usual) / deg;
      var c = r.cols, fine = r.known && [c.serving, c.hundred].every(function (q) { return !q || (q.found === 4 && !q.check.length); });
      if (!best || s > best.s) best = { s: s, r: r, fit: t.fit, fine: fine };
    });
    return best && best.r;
  }
  function lbScore(r) {
    var c = r.cols.serving || r.cols.hundred, d = r.cols.hundred || c, b = c.found >= d.found ? c : d;
    return b.found * 10 - b.check.length * 6 + Math.min(8, Object.keys(b.n).length) + (r.known ? 3 : 0) + (r.cols.serving && r.cols.hundred ? 2 + Math.min(c.found, d.found) : 0);
  }
  // The two columns say the same thing at different sizes: that catches a misread in either.
  function lbAgree(r) {
    var s = r.cols.serving, h = r.cols.hundred;
    if (s && h && r.g > 0) ['kcal', 'p', 'c', 'f'].forEach(function (k) {
      if (s[k] == null || h[k] == null) return;
      var want = h[k] * r.g / 100; if (Math.abs(want - s[k]) > Math.max(k === 'kcal' ? 6 : 0.8, 0.12 * want)) { if (s.check.indexOf(k) < 0) s.check.push(k); if (h.check.indexOf(k) < 0) h.check.push(k); }
    });
  }
  function lbPassAt(lines, a) {
    var L = lines.map(function (l) { return Object.assign({}, l); });
    var cos = Math.cos(-a), sin = Math.sin(-a);
    L.forEach(function (l) {
      var x1 = l.x1 * cos - l.y1 * sin, y1 = l.x1 * sin + l.y1 * cos, x2 = l.x2 * cos - l.y2 * sin, y2 = l.x2 * sin + l.y2 * cos;
      l.x1 = Math.min(x1, x2); l.x2 = Math.max(x1, x2); l.y = (y1 + y2) / 2;
    });
    var W = Math.max.apply(null, L.map(function (l) { return l.x2; })) - Math.min.apply(null, L.map(function (l) { return l.x1; })) || 1;
    var at = function (l, i) { return l.x1 + (l.x2 - l.x1) * Math.min(1, Math.max(0, i / l.t.length)); };

    // the serving: "Serving size 2/3 cup (55g)", "Per 30 g serving", "حجم الحصة ٣٠ جم"
    var g = null, ml = false, name = '';
    var heads = [], firstRow = Math.min.apply(null, L.filter(function (l) { return !l.day && l.keys.some(function (k) { return ['p', 'c', 'f'].indexOf(k.k) >= 0; }); }).map(function (l) { return l.y; }).concat([Infinity]));
    var weight = function (n) { return (n.u === 'g' || n.u === 'ml') && n.v > 0 && n.v <= 2000 && n.v !== 100; };
    L.forEach(function (l) {
      if (l.day) return;
      var nutrient = l.keys.some(function (k) { return k.k && k.k !== 'kcal'; }), t = l.t, m;
      if (nutrient && !/per|size|لكل|حجم/.test(t)) return;
      if ((m = LB_100.exec(t))) heads.push({ type: 'hundred', x: at(l, m.index + m[0].length / 2), y: l.y, h: l.h, ml: /^(ml|مل)/.test(m[1]) });
      if ((m = LB_OTHER.exec(t)) && !/servings?\s*per/.test(t)) heads.push({ type: 'other', x: at(l, m.index + m[0].length / 2), y: l.y, h: l.h });
      else if ((m = LB_SERV.exec(t)) && !/servings?\s*(?:per|in)|عدد\s*الحصص/.test(t)) {
        var size = /size|حجم|مقدار/.test(t), next = l.keys.filter(function (k) { return k.i > m.index; })[0],
          w = l.nums.filter(weight).filter(function (n) { return !next || n.i < next.i; });
        // the weight on this line (the one in brackets, or the last), else beside or just under it
        var from = l, pick = w[w.length - 1];
        if (!pick) {
          var near = L.filter(function (o) { return o !== l && !o.keys.length && !LB_SERV.test(o.t) && o.nums.some(weight) && Math.abs(o.y - l.y) < 2.2 * Math.max(l.h, o.h) && (Math.abs(o.y - l.y) < 0.7 * Math.max(l.h, o.h) || (o.x1 < l.x2 + l.h && o.x2 > l.x1 - l.h)); })
            .sort(function (p, q) { return Math.abs(p.y - l.y) - Math.abs(q.y - l.y); })[0];
          if (near) { from = near; pick = near.nums.filter(weight).pop(); }
        }
        if (pick && (g == null || size)) {
          g = pick.v; ml = pick.u === 'ml';
          // what the serving is called: "2/3 cup", "1 bar"
          var nm = /(\d+\s*\/\s*\d+|\d+(?:\.\d+)?)\s*(cups?|bars?|slices?|pieces?|cookies?|biscuits?|scoops?|tbsp|tsp|tablespoons?|teaspoons?|sachets?|cans?|bottles?|packs?|crackers?|pots?)(?![a-z])/.exec(from.t) || /(\d+\s*\/\s*\d+|\d+(?:\.\d+)?)\s*(cups?|bars?|slices?|pieces?|cookies?|biscuits?|scoops?|tbsp|tsp|tablespoons?|teaspoons?|sachets?|cans?|bottles?|packs?|crackers?|pots?)(?![a-z])/.exec(t);
          name = nm ? (nm[1].replace(/\s/g, '') === '1' ? nm[2] : nm[1].replace(/\s/g, '') + ' ' + nm[2]) : '';
        }
        if (!size) heads.push({ type: 'serving', x: at(l, m.index + m[0].length / 2), y: l.y, h: l.h });
      }
      if (!l.keys.length && LB_PCT.test(t) && !/\d\s*%/.test(t)) heads.push({ type: 'pct', x: (l.x1 + l.x2) / 2, y: l.y, h: l.h });
    });
    // a column headed only by its weight ("30 g" beside "100 g")
    var hundred = heads.filter(function (h) { return h.type === 'hundred'; })[0];
    if (hundred && !heads.some(function (h) { return h.type === 'serving'; })) L.forEach(function (l) {
      if (!l.keys.length && !l.day && Math.abs(l.y - hundred.y) < 0.8 * Math.max(l.h, hundred.h)) l.nums.filter(weight).forEach(function (n) {
        heads.push({ type: 'serving', x: at(l, (n.i + n.end) / 2), y: l.y, h: l.h }); if (g == null) { g = n.v; ml = n.u === 'ml'; }
      });
    });
    // (a heading below the numbers is a note, not a column)
    heads = heads.filter(function (h) { return h.y < firstRow + 1.2 * h.h || h.type !== 'pct'; });

    // each number with the name it sits beside
    var vals = [];
    var take = function (key, n, l) { if (key) vals.push({ k: key, v: n.v, raw: n.raw, u: n.u, x: at(l, (n.i + n.end) / 2), y: l.y, h: l.h }); };
    L.forEach(function (l) {
      if (l.day || !l.nums.length) return;
      var named = l.keys.filter(function (k) { return k.k !== undefined; });
      if (named.length) {
        l.nums.forEach(function (n) {
          var before = named.filter(function (k) { return k.i <= n.i; }).pop();
          // (a paragraph's numbers come after their names: one before the first name is the serving's)
          if (before || named.length === 1) take((before || named[0]).k, n, l);
        });
        return;
      }
      if (LB_100.test(l.t) && !/k\s?cal|k\s?j/.test(l.t)) return;
      if (LB_SERV.test(l.t)) return;
      var best = null;
      L.forEach(function (o) {
        if (o === l || o.day || !(o.keys.length || o.words)) return;
        var dy = Math.abs(o.y - l.y) / Math.max(l.h, o.h); if (dy > 0.75) return;
        var key = o.keys.length ? o.keys[o.x1 > l.x1 ? 0 : o.keys.length - 1].k : undefined;
        var gap = o.x2 <= l.x1 ? l.x1 - o.x2 : o.x1 >= l.x2 ? o.x1 - l.x2 : 0;
        var score = dy + 0.6 * gap / W + (o.x1 >= l.x2 ? 0.12 : 0) + (key === undefined ? 0.35 : 0);
        if (!best || score < best.score) best = { score: score, key: key };
      });
      if (best && best.key) { l.nums.forEach(function (n) { take(best.key, n, l); }); return; }
      // calories on a line of their own ("1046 kJ" with "250 kcal" under it)
      l.nums.forEach(function (n) { if (n.u === 'kcal' || n.u === 'kj') take('kcal', n, l); });
    });

    // which column each number is in
    var pct = heads.some(function (h) { return h.type === 'pct'; }), real = heads.filter(function (h) { return h.type !== 'pct'; });
    var types = real.map(function (h) { return h.type; }).filter(function (t, i, all) { return all.indexOf(t) === i; });
    var only = types.length === 1 ? types[0] : types.length === 0 ? 'serving' : '';
    var cols = { serving: {}, hundred: {}, other: {} };
    var colOf = function (v) {
      if (!types.length || (only && !pct)) return only || 'serving';
      var b = null; heads.forEach(function (h) {
        if (h.y > v.y + h.h) return; var d = Math.abs(h.x - v.x); if (!b || d < b.d) b = { d: d, t: h.type };
      });
      return b ? (only && b.t !== 'pct' ? only : b.t) : only || 'serving';
    };
    // (names the values can have a "%" column of: bare numbers there aren't grams)
    vals.forEach(function (v) {
      if (v.u === '%') return; var t = v.u && v.u !== '%' ? (only || colOf(v)) : colOf(v); if (t === 'pct') return;
      if (only && t !== only) return;
      (cols[t][v.k] = cols[t][v.k] || []).push(v);
    });
    var out = {};
    ['serving', 'hundred'].forEach(function (t) {
      var c = lbColumn(cols[t], vals.filter(function (v) { return v.u === '%'; })); if (c) out[t] = c;
    });
    if (!out.serving && !out.hundred) return null;
    return { cols: out, g: g, ml: ml || !!(hundred && hundred.ml), per100ml: !!(hundred && hundred.ml), name: name, known: types.length > 0 || g != null };
  }

  const LB_DV = { f: 78, sat: 20, chol: 300, na: 2300, c: 275, fib: 28 }; // the US label's daily values, to check a number against its %
  const LB_MAX = { p: 200, c: 400, f: 250, sat: 150, trans: 50, mono: 150, poly: 150, fib: 100, sug: 400, chol: 3000, na: 20000 };
  // One column's numbers, in Setpoint's units: { kcal, p, c, f, n: {…}, check: […] }.
  function lbColumn(c, pcts) {
    var out = { kcal: null, p: null, c: null, f: null, n: {}, check: [] };
    var first = function (k) { return (c[k] || []).slice().sort(function (a, b) { return (b.u ? 1 : 0) - (a.u ? 1 : 0) || a.y - b.y || a.x - b.x; })[0]; };
    var unitOf = {}; NUTS.forEach(function (n) { unitOf[n[0]] = n[2] === 'µg' ? 'ug' : n[2]; });
    var to = { g: { g: 1, mg: 0.001, ug: 1e-6 }, mg: { g: 1000, mg: 1, ug: 0.001 }, ug: { g: 1e6, mg: 1000, ug: 1 } };
    var options = {};
    Object.keys(c).forEach(function (k) {
      if (k === 'kcal') return; var v = first(k), want = k === 'salt' ? 'g' : unitOf[k] || 'g', core = ['p', 'c', 'f'].indexOf(k) >= 0; if (!v) return;
      var x = null, alt = [];
      if (v.u === 'iu') { if (k === 'vD') x = v.v / 40; } else if (v.u && to[want][v.u] != null) x = v.v * to[want][v.u];
      else if (!v.u) {
        if (want === 'g' || k === 'na' || k === 'chol') x = v.v; else return; // a vitamin with no unit: probably its %
        // "8g" read as "89": without the g, a last 9 is probably it
        if (/\d9$/.test(v.raw)) alt.push(parseFloat(v.raw.slice(0, -1)));
      } else return;
      if (x == null) return;
      if (/^\d{3,}$/.test(v.raw) && want === 'g') alt.push(v.v / 10); // a lost decimal point
      x = Math.round(x * 1000) / 1000; options[k] = [x].concat(alt.filter(function (a) { return isFinite(a); }));
      // its "% Daily Value", when the label has one, says which reading is right
      var dv = LB_DV[k], pc = dv && pcts.filter(function (p) { return p.k === k; })[0];
      if (pc && options[k].length > 1) {
        var off = function (a) { return Math.abs(a / dv * 100 - pc.v); };
        var b = options[k].slice().sort(function (a, z) { return off(a) - off(z); })[0];
        if (b !== x && off(b) < 3 && off(x) > 6) { options[k] = [b]; x = b; }
      }
      if (LB_MAX[k] && x > LB_MAX[k]) { x = options[k].filter(function (a) { return a <= LB_MAX[k]; })[0]; if (x == null) return; out.check.push(k); }
      if (core) out[k] = x; else if (k === 'salt') out.salt = x; else out.n[k] = x;
    });
    if (out.salt != null) { if (out.n.na == null) out.n.na = Math.round(out.salt * 400); delete out.salt; }

    // calories: the kcal figure, or the pair's smaller one (a kJ is about a quarter of a kcal), or the kJ worked back
    var est = function (p, cc, f) { return 4 * (p || 0) + 4 * (cc || 0) + 9 * (f || 0); };
    var e = c.kcal || [], kc = e.filter(function (v) { return v.u === 'kcal'; })[0], kj = e.filter(function (v) { return v.u === 'kj'; })[0], bare = e.filter(function (v) { return !v.u; });
    var pair = null; e.forEach(function (a) { e.forEach(function (b) { if (b.v > 5 && a.v / b.v > 3.9 && a.v / b.v < 4.5) pair = pair || b; }); });
    var have = [out.p, out.c, out.f].filter(function (v) { return v != null; }).length, E = est(out.p, out.c, out.f);
    if (pair) out.kcal = pair.v;
    else if (kc) out.kcal = kc.v;
    else if (kj) out.kcal = Math.round(kj.v / 4.184);
    else if (bare.length) {
      out.kcal = bare[0].v;
      if (have === 3 && E > 20 && Math.abs(out.kcal / 4.184 - E) < 0.12 * E) out.kcal = Math.round(out.kcal / 4.184);
    }
    if (out.kcal != null && (out.kcal > 5000 || (out.kcal === 0 && E > 20))) { out.kcal = null; }

    // Do the calories and the macros agree? If one misread number explains it, that one is put right (and named, to check).
    if (out.kcal != null && have === 3) {
      var fits = function (p, cc, f, tight) {
        var a = est(p, cc, f), fb = (out.n.fib || 0) * 2, k = out.kcal, lim = tight ? Math.max(6, 0.05 * k) : Math.max(15, 0.2 * k);
        return Math.min(Math.abs(a - k), Math.abs(a + fb - k), Math.abs(a - 2 * fb - k)) <= lim;
      };
      if (!fits(out.p, out.c, out.f)) {
        var fix = [];
        ['p', 'c', 'f'].forEach(function (k) {
          (options[k] || []).slice(1).forEach(function (a) { var t = { p: out.p, c: out.c, f: out.f }; t[k] = a; if (fits(t.p, t.c, t.f, true)) fix.push([k, a]); });
        });
        // several numbers lost their "g" at once
        var all = { p: out.p, c: out.c, f: out.f }, n = 0; ['p', 'c', 'f'].forEach(function (k) { if ((options[k] || []).length > 1) { all[k] = options[k][1]; n++; } });
        if (fix.length === 1) { out[fix[0][0]] = fix[0][1]; out.check.push(fix[0][0]); }
        else if (!fix.length && n > 1 && fits(all.p, all.c, all.f, true)) { ['p', 'c', 'f'].forEach(function (k) { if (all[k] !== out[k]) { out[k] = all[k]; out.check.push(k); } }); }
        else out.check.push('kcal');
      }
    }
    // a part can't be more than its whole
    var part = function (k, whole) {
      if (out.n[k] == null || out[whole] == null || out.n[k] <= out[whole] + 0.6) return;
      var ok = (options[k] || []).filter(function (a) { return a <= out[whole] + 0.6; })[0];
      if (ok != null) out.n[k] = ok; else out.check.push(k);
    };
    part('sat', 'f'); part('trans', 'f'); part('mono', 'f'); part('poly', 'f'); part('sug', 'c');
    var core = ['kcal', 'p', 'c', 'f'].filter(function (k) { return out[k] != null; }).length;
    if (!core) return null;
    out.found = core;
    return out;
  }

  // The label from one or more readings of the same photo (English, Arabic, turned, sharpened): the best one, with what
  // it missed filled in from the others when they agree on the rest.
  function readLabel(passes) {
    var rs = (passes || []).map(lbPass).filter(Boolean).sort(function (a, b) { return lbScore(b) - lbScore(a); });
    if (!rs.length) return { found: 0, sure: false };
    var r = rs[0];
    rs.slice(1).forEach(function (o) {
      if (r.g == null && o.g != null) { r.g = o.g; r.ml = o.ml; r.name = r.name || o.name; r.known = true; }
      ['serving', 'hundred'].forEach(function (t) {
        var a = r.cols[t], b = o.cols[t]; if (!a || !b) return;
        var same = 0, diff = 0; ['kcal', 'p', 'c', 'f'].forEach(function (k) { if (a[k] != null && b[k] != null) { if (Math.abs(a[k] - b[k]) < 0.11) same++; else diff++; } });
        if (!same || diff) return;
        ['kcal', 'p', 'c', 'f'].forEach(function (k) { if (a[k] == null && b[k] != null) { a[k] = b[k]; a.found++; } });
        Object.keys(b.n).forEach(function (k) { if (a.n[k] == null) a.n[k] = b.n[k]; });
      });
    });
    lbAgree(r);
    var s = r.cols.serving, h = r.cols.hundred;
    var shape = function (c, g, unit) { return c && { kcal: c.kcal, p: c.p, c: c.c, f: c.f, n: c.n, check: c.check, g: g, unit: unit }; };
    var out = { serving: shape(s, r.g, r.name), hundred: shape(h, 100, r.per100ml ? '100 ml' : '100 g'), known: r.known };
    var main = out.serving || out.hundred;
    if (out.serving && out.hundred && h.found > s.found) main = out.hundred;
    out.use = main === out.serving ? 'serving' : 'hundred';
    out.found = ['kcal', 'p', 'c', 'f'].filter(function (k) { return main[k] != null; }).length;
    out.sure = out.found === 4 && !main.check.length && r.known;
    return out;
  }
