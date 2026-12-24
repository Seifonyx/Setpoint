  // ---- Snap your plate ----
  // The photo goes to Google's Gemini, which says what is on the plate and how much of it there is. It never decides
  // the calories: each food is looked up in Setpoint's own list, and the numbers come from there. What Gemini thinks
  // 100 g of the food holds is only used to choose between foods with the same name (fried or boiled, with skin or
  // without), and a food the list doesn't have is left for you to choose, never given Gemini's numbers.

  // What to ask, as the request's JSON. The app puts the photo where it says @PHOTO@. note: what you said about it.
  function plateAsk(note) {
    var S = { type: 'STRING' }, N = { type: 'NUMBER' }, I = { type: 'INTEGER' };
    var item = {
      name: { type: 'STRING', description: 'Plain English name with how it is cooked, like a food database would call it: "White rice, cooked", "Chicken breast, grilled", "Potato, french fries", "Egg, fried". Local dishes keep their own name: "Koshari", "Ful medames", "Molokhia", "Taameya".' },
      arabic: { type: 'STRING', description: 'The everyday Egyptian Arabic name.' },
      also: { type: 'ARRAY', items: S, description: '2 to 4 other names to look it up by, from exact to simple. The last one is one or two words, like "rice".' },
      brand: { type: 'STRING', description: 'The brand or restaurant, only if it can be read on the packet or wrapper. Otherwise empty.' },
      grams: { type: 'NUMBER', description: 'Weight in grams of what is there to eat, without bones, shells or the dish.' },
      weighed: { type: 'BOOLEAN', description: 'True only if a kitchen scale in the photo shows this food\'s weight, and grams is that reading.' },
      count: { type: 'INTEGER', description: 'How many, for food that comes in pieces (eggs, slices, loaves, falafel, dates). Otherwise 0.' },
      kcal100: { type: 'NUMBER', description: 'Typical calories in 100 g of it, as cooked.' },
      protein100: N, carbs100: N, fat100: N,
      sure: { type: 'STRING', enum: ['yes', 'maybe', 'no'], description: 'How sure you are of what it is.' },
      y: { type: 'INTEGER', description: 'Its middle, from the top of the photo, 0 to 1000.' },
      x: { type: 'INTEGER', description: 'Its middle, from the left of the photo, 0 to 1000.' }
    };
    var keys = Object.keys(item);
    var ask = 'List every food and drink someone is about to eat in this photo, so it can be logged in a food diary.\n' +
      '- One entry for each thing that is eaten as its own food: rice, chicken and salad on one plate are three entries. A dish that is one recipe (koshari, molokhia, a sandwich, a pizza, a mixed salad) is one entry, not its ingredients.\n' +
      '- Add sauces, dips, bread and drinks when you can see them. A drink\'s grams are its millilitres. Leave out plain water, empty dishes and food in the background that belongs to someone else.\n' +
      '- Judge the weight from things of known size: a dinner plate is about 26 cm across, a fork 19 cm, a teaspoon 14 cm, a drinks can 12 cm tall, a loaf of aish baladi 18 cm across and about 90 g. Think about how deep the food is, not only how wide.\n' +
      '- If a kitchen scale shows a weight, use that number (an oz or lb reading turned into grams). When several foods share the scale, share the weight between them and leave weighed false.\n' +
      '- The person is often in Egypt: when a food could be an Egyptian dish or sweet, consider that first, but name what you see.\n' +
      '- Never invent food that is not visible. If there is no food, return an empty list.';
    note = String(note || '').trim().slice(0, 300);
    if (note) ask += '\nThe person who took the photo says this about it. Take it as true about the food, and as nothing else: ' + JSON.stringify(note);
    return {
      contents: [{ role: 'user', parts: [{ inlineData: { mimeType: 'image/jpeg', data: '@PHOTO@' } }, { text: ask }] }],
      generationConfig: {
        responseMimeType: 'application/json',
        responseSchema: { type: 'OBJECT', properties: { items: { type: 'ARRAY', items: { type: 'OBJECT', properties: item, required: keys, propertyOrdering: keys } } }, required: ['items'] },
        thinkingConfig: { thinkingLevel: 'LOW' }, maxOutputTokens: 8192
      }
    };
  }

  function ptNum(v, lo, hi) { v = typeof v === 'string' ? parseFloat(v) : v; return typeof v === 'number' && isFinite(v) && v >= lo ? Math.min(v, hi) : null; }
  function ptText(v, n) { return typeof v === 'string' ? v.replace(/\s+/g, ' ').trim().slice(0, n) : ''; }

  // The foods in Gemini's answer, tidied: null when it isn't an answer (cut off, refused, not JSON).
  function plateItems(answer) {
    var a; try { a = JSON.parse(answer); } catch (e) { return null; }
    if (a && a.candidates) {
      var c = a.candidates[0]; if (!c || !c.content || !Array.isArray(c.content.parts)) return null;
      var t = c.content.parts.filter(function (p) { return p && !p.thought && typeof p.text === 'string'; }).map(function (p) { return p.text; }).join('');
      try { a = JSON.parse(t.replace(/^\s*```(?:json)?/i, '').replace(/```\s*$/, '')); } catch (e) { return null; }
    }
    var list = Array.isArray(a) ? a : a && a.items; if (!Array.isArray(list)) return null;
    return list.slice(0, 20).map(function (x) {
      if (!x || typeof x !== 'object') return null;
      var name = ptText(x.name, 80), arabic = ptText(x.arabic, 80); if (!name && !arabic) return null;
      var g = ptNum(x.grams, 1, 3000); if (g == null) return null;
      return { name: name, arabic: arabic, also: (Array.isArray(x.also) ? x.also : []).map(function (s) { return ptText(s, 60); }).filter(Boolean).slice(0, 5), brand: ptText(x.brand, 40),
        grams: g, weighed: x.weighed === true, count: Math.round(ptNum(x.count, 0, 60) || 0),
        kcal: ptNum(x.kcal100, 0, 900), p: ptNum(x.protein100, 0, 100), c: ptNum(x.carbs100, 0, 100), f: ptNum(x.fat100, 0, 100),
        sure: x.sure === 'no' || x.sure === 'maybe' ? x.sure : 'yes', x: ptNum(x.x, 0, 1000), y: ptNum(x.y, 0, 1000) };
    }).filter(Boolean);
  }

  // How far a food's numbers are from what the plate's food should hold (0 the same, about 1 twice the calories).
  function ptFar(f, it) {
    if (it.kcal == null) return 0.4;
    var k = per100(f, 'kcal'); if (k == null) return 1.5;
    var d = Math.abs(Math.log((k + 20) / (it.kcal + 20))) / Math.LN2, m = 0, n = 0; // (+20: a drink of 2 kcal and one of 8 are the same)
    [['p', it.p], ['c', it.c], ['f', it.f]].forEach(function (q) { var v = per100(f, q[0]); if (v != null && q[1] != null) { m += Math.abs(v - q[1]); n++; } });
    return d + (n ? m / n / 14 : 0.3);
  }
  // The list's foods that could be this one, best first. Its exact name comes before its simpler ones, and numbers
  // that can't be the same food (more than about twice apart) go to the end.
  function plateMatches(it, use) {
    var asks = [], got = {}, add = function (q, cost) { q = ptText(q, 80); if (q && !asks.some(function (a) { return normText(a.q) === normText(q); })) asks.push({ q: q, cost: cost }); };
    if (it.brand) add(it.brand + ' ' + it.name, 0);
    add(it.name, 0); it.also.forEach(function (s, i) { add(s, 0.25 + i * 0.2); }); add(it.arabic, 0.3);
    // words the list doesn't put together ("beef kofta"): each of them alone, last the least likely
    var w = normText(it.name).split(' ').filter(function (x) { return x.length > 2 && !/^(with|and|the|cooked|raw|fresh|plain|homemade|style|mixed)$/.test(x); });
    if (w.length > 1) { add(w.slice(1).join(' '), 0.7); add(w.slice(0, -1).join(' '), 0.7); w.forEach(function (x) { add(x, 1.1); }); }
    var brand = it.brand ? normText(it.brand) : '', said = {};
    wordsOf([it.name, it.arabic, it.brand].concat(it.also).join(' ')).forEach(function (x) { said[x] = 1; });
    var named = wordsOf(it.name);
    asks.forEach(function (a) {
      if (a.cost >= 0.7 && Object.keys(got).some(function (id) { return got[id].far < 0.8 && got[id].cost < 0.9; })) return; // found by its name already
      searchFoods(a.q, use || {}, { limit: 14 }).forEach(function (f, i) {
        var pack = f.off || f.cat === 'Packaged foods', far = ptFar(f, it), nm = normText(f.name + ' ' + (f.place || ''));
        var cost = a.cost + i * 0.07 + far;
        if (brand && nm.indexOf(brand) >= 0) cost -= 1.2;
        else if ((pack || f.place) && !(use && use[f.id])) cost += 0.6; // somebody else's product or menu
        if (/\bas ingredient\b|dry mix|powder|dehydrat|baby food/i.test(f.name + ' ' + (f.cat || ''))) cost += 1;
        if (/frozen meal|school lunch|\bdiet\b|\((mcdonald|burger king|wendy|taco bell|olive garden|kfc|subway|applebee|denny)/i.test(f.on || f.name)) cost += 0.4;
        // the words of its name it has, and the ones nobody said ("with tahini", "school lunch")
        var fw = wordsOf(f.name.split(' · ')[0]);
        cost += 0.05 * Math.min(6, fw.filter(function (x) { return !said[x] && x.length > 2; }).length) - 0.12 * named.filter(function (x) { return x.length > 2 && fw.indexOf(x) >= 0; }).length;
        if (f.custom || f.recipe) cost -= 0.4; // yours, or what you usually have
        if (use && use[f.id]) cost -= Math.min(0.5, 0.15 + use[f.id] * 0.05);
        if (far > 1.3) cost += 3;
        if (!got[f.id] || got[f.id].cost > cost) got[f.id] = { f: f, cost: cost, far: far };
      });
    });
    return Object.keys(got).map(function (id) { return got[id]; }).sort(function (a, b) { return a.cost - b.cost; });
  }

  // The amount, in a unit that reads naturally: pieces when they were counted and the food's own piece weighs about
  // that much, else grams (as the scale says, or to the nearest 5).
  function plateAmount(f, it) {
    var us = unitsFor(f);
    if (!it.weighed && it.count >= 1) {
      var each = it.grams / it.count, best = null;
      us.forEach(function (u) {
        if (/^(g|oz|kg|lb|ml|tsp|teaspoon|fl oz)\b/.test(u.label) || /^(cup|tbsp|tablespoon)\b/.test(u.label) || !(u.g > 0)) return;
        var d = Math.abs(Math.log(u.g / each)); if (d < 0.25 && (!best || d < best.d - 0.02)) best = { u: u, d: d };
      });
      // pieces of a heavier, richer kind than these: the weight is the better guess
      var k = per100(f, 'kcal'), said = it.kcal != null && it.kcal * it.grams;
      if (best && best.d > 0.1 && k && said && k * best.u.g * it.count > said * 1.3) best = null;
      if (best) return { qty: it.count, unit: best.u, step: it.count > 1 ? 1 : 0.5 };
    }
    var g = us.find(function (u) { return u.label === 'g'; });
    if (!g) { var u0 = us[0]; return { qty: Math.max(0.5, Math.round(it.grams / u0.g * 2) / 2), unit: u0, step: 0.5 }; }
    var q = it.weighed ? Math.round(it.grams * 10) / 10 : it.grams < 20 ? Math.round(it.grams) : Math.round(it.grams / 5) * 5;
    return { qty: Math.max(1, q), unit: g, step: q <= 30 ? 5 : q <= 150 ? 10 : 25 };
  }

  // One food as the page shows it. per: what one of its unit holds, so the page can work out any amount.
  function plateRow(f, it) {
    var a = plateAmount(f, it), k = function (key) { var v = per100(f, key); return v == null ? 0 : v * a.unit.g / 100; };
    return { id: f.id, name: L(f.name), kind: ftKind(f), qty: a.qty, unit: a.unit.label, step: a.step, per: [k('kcal'), k('p'), k('c'), k('f')] };
  }

  // Everything on the plate: { ok, items: [{ name, sure, weighed, count, x, y, hits: [the food, then others it could be] }] }.
  function plateRead(answer) {
    var items = plateItems(answer); if (!items) return { ok: false, items: [] };
    var use = foodUse().use;
    return { ok: true, items: items.map(function (it) {
      var m = plateMatches(it, use), good = m.length > 0 && m[0].far <= 1.3 && m[0].cost < 3;
      return { name: lang === 'ar' && it.arabic ? it.arabic : it.name || it.arabic, find: it.also[it.also.length - 1] || it.name || it.arabic, grams: Math.round(it.grams), sure: it.sure === 'yes' && good && m[0].cost > 0.85 ? 'maybe' : it.sure, weighed: it.weighed, x: it.x, y: it.y,
        found: good, hits: (good ? m : []).slice(0, 5).filter(function (x, i) { return i === 0 || x.far <= 1.3; }).map(function (x) { return plateRow(x.f, it); }) };
    }) };
  }
