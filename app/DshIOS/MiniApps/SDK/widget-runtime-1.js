// What a Mini App's home-screen widget of `"api": 1` runs on (docs/mini-app-widgets.md): its modules,
// the elements it imports from `fishpocket/widget`, and the way from what it draws to what the app's
// own SwiftUI code shows. Run after miniapp-background.js and miniapp-sdk.js, with `__widgetApi` (the
// elements and props of this generation, widget-api.json), `__widgetSdk` (the version app.json asks
// for) and `__widgetSettle`, the app's side.
// The checker (skills/mini-apps/scripts/check-widgets.mjs) runs this same file.
//
// Widgets people have on their home screens rely on every rule here: what one of them means may
// never change. A new generation gets a file of its own, and this one stays.
(function (api, settle, sdk) {
  'use strict';
  var g = globalThis;
  try { delete g.__widgetApi; delete g.__widgetSettle; delete g.__widgetSdk; } catch (e) { /* not configurable */ }

  // ---- What the app may use ----

  // Anything that came after the `sdk` the app asks for does not exist for it: a name an old widget
  // happens to have written must not start to mean something when a later version adds it.
  function newer(since) {
    var a = String(since).split('.').map(Number), b = String(sdk || api.since).split('.').map(Number);
    return a[0] !== b[0] ? a[0] > b[0] : (a[1] || 0) > (b[1] || 0);
  }

  function trim(value) {
    if (!value || typeof value !== 'object') return;
    if (Array.isArray(value)) { value.forEach(trim); return; }
    if (value.valuesSince) value.values = value.values.filter(function (one) { return !value.valuesSince[one] || !newer(value.valuesSince[one]); });
    Object.keys(value).forEach(function (name) {
      var part = value[name];
      if (part && typeof part === 'object' && typeof part.since === 'string' && newer(part.since)) delete value[name];
      else if (name !== 'values' && name !== 'default') trim(part);
    });
  }
  trim(api);

  // ---- Time ----

  // While a picture is drawn the time is the moment it is for, often a later one: code shared with the
  // page asks the clock itself.
  var RealDate = g.Date, moment = null;
  g.Date = new Proxy(RealDate, {
    construct: function (target, args, as) { return Reflect.construct(target, args.length || moment === null ? args : [moment], as === g.Date ? target : as); },
    apply: function () { return String(new g.Date()); },
    get: function (target, name) {
      if (name === 'now') return function () { return moment === null ? RealDate.now() : moment; };
      return target[name];
    },
  });

  function at(time, body) {
    moment = time;
    try { return body(); } finally { moment = null; }
  }

  // ---- Elements ----

  var NODE = Symbol('widget node');
  var Fragment = { name: 'Fragment' };
  var elements = {};
  Object.keys(api.elements).forEach(function (name) { elements[name] = Object.freeze({ element: name }); });

  function jsx(type, props) {
    var node = { type: type, props: props || {} };
    node[NODE] = true;
    return node;
  }

  // Anything else imported from here does not exist: said where it is used, not by a crash.
  var library = new Proxy(elements, { get: function (all, name) {
    if (typeof name === 'symbol' || name === '__esModule' || name === 'default') return undefined;
    return Object.prototype.hasOwnProperty.call(all, name) ? all[name] : { element: String(name), unknown: true };
  } });

  // ---- Modules ----

  var starts = {}, modules = {};
  var loaded = {};
  var widget = null;

  // As MiniAppWidgetBundler.resolve.
  function resolve(spec, from) {
    var parts = from.split('/').slice(0, -1);
    spec.split('/').forEach(function (part) {
      if (part === '.' || part === '') return;
      if (part === '..') { if (!parts.length) throw new Error('"' + spec + '" is outside the app\'s folder'); parts.pop(); } else parts.push(part);
    });
    return parts.join('/');
  }

  function load(path) {
    if (loaded[path]) return loaded[path].exports;
    if (!Object.prototype.hasOwnProperty.call(modules, path)) throw new Error(path + ' does not exist');
    var module = loaded[path] = { exports: {} };
    modules[path].call(undefined, module, module.exports, function (spec) {
      if (spec === 'fishpocket/widget') return library;
      if (spec === 'fishpocket/widget/jsx-runtime') return { jsx: jsx, jsxs: jsx, Fragment: Fragment };
      if (spec.charAt(0) === '.') return load(resolve(spec, path));
      throw new Error('"' + spec + '" cannot be used in a widget: it has \'fishpocket/widget\' and the app\'s own files');
    });
    return module.exports;
  }

  // ---- Checking a value against the contract ----

  var kinds = {
    string: function (v) { return typeof v === 'string'; },
    number: function (v) { return typeof v === 'number' && isFinite(v); },
    integer: function (v) { return typeof v === 'number' && Math.floor(v) === v; },
    boolean: function (v) { return typeof v === 'boolean'; },
    'enum': function () { return true; },
    object: function (v) { return v !== null && typeof v === 'object' && !Array.isArray(v); },
    array: function (v) { return Array.isArray(v); },
  };
  var patterns = {};

  function show(value) {
    var text;
    try { text = typeof value === 'function' ? 'a function' : JSON.stringify(value); } catch (e) { text = String(value); }
    text = text === undefined ? String(value) : text;
    return text.length > 60 ? text.slice(0, 57) + '…' : text;
  }

  // What fits, in words, for the agent that wrote it.
  function wanted(entry) {
    if (entry.anyOf) return entry.anyOf.map(wanted).join(', or ');
    if (entry.type === 'enum') return 'one of ' + entry.values.join(', ');
    if (!kinds[entry.type]) {
      var named = api.types[entry.type];
      if (entry.type === 'color' || entry.type === 'plainColor') return 'a colour name, #RRGGBB, or {light, dark}';
      return named.anyOf || named.props || named.type === 'enum' ? wanted(named) : named.summary || wanted(named);
    }
    if (entry.type === 'number' || entry.type === 'integer') {
      var what = entry.type === 'integer' ? 'a whole number' : 'a number';
      if (entry.min !== undefined && entry.max !== undefined) return what + ' from ' + entry.min + ' to ' + entry.max;
      return what;
    }
    if (entry.props) return 'an object with ' + Object.keys(entry.props).join(', ');
    return entry.summary || (entry.type === 'object' ? 'an object' : 'a ' + entry.type);
  }

  // The nearest number `entry` takes, for one that is out of its range; undefined when that is not what is wrong.
  function nearest(value, entry) {
    if (typeof value !== 'number' || value !== value) return undefined;
    if (entry.anyOf) {
      for (var i = 0; i < entry.anyOf.length; i++) { var found = nearest(value, entry.anyOf[i]); if (found !== undefined) return found; }
      return undefined;
    }
    if (!kinds[entry.type]) return api.types[entry.type] && nearest(value, api.types[entry.type]);
    if (entry.type !== 'number' && entry.type !== 'integer') return undefined;
    if (entry.min === undefined && entry.max === undefined) return undefined;
    var bound = Math.min(Math.max(value, entry.min === undefined ? value : entry.min), entry.max === undefined ? value : entry.max);
    return entry.type === 'integer' ? Math.round(bound) : bound;
  }

  var BAD = { bad: true };
  var known = {};

  // `value` as the app draws it, or BAD. Called for every prop of every element at every moment drawn
  // ahead, in a process with little memory: it makes nothing it does not return.
  function fit(value, entry) {
    var i, name, of, part;
    if (entry.anyOf) {
      for (i = 0; i < entry.anyOf.length; i++) {
        part = fit(value, entry.anyOf[i]);
        if (part !== BAD) return part;
      }
      return BAD;
    }
    if (!kinds[entry.type]) {
      if (entry.type === 'time' && value instanceof RealDate) value = value.getTime();
      // A name or a colour comes many times over.
      var seen = typeof value === 'string' && value.length < 40 ? known[entry.type] || (known[entry.type] = new Map()) : null;
      if (seen && seen.has(value)) return seen.get(value);
      part = fit(value, api.types[entry.type]);
      if (part !== BAD) {
        if (entry.type === 'colorName') part = api.types.colorName.colors[value];
        else if (entry.type === 'hexColor') part = { light: value, dark: value };
        // A pair of colours: the light one's light, the dark one's dark.
        else if (entry.type === 'color' && typeof value === 'object') part = { light: part.light.light, dark: part.dark.dark };
      }
      if (seen) seen.set(value, part);
      return part;
    }
    if (!kinds[entry.type](value)) return BAD;
    if (entry.type === 'enum' && entry.values.indexOf(value) < 0) return BAD;
    var measure = entry.type === 'array' ? value.length : value;
    if ((entry.min !== undefined && measure < entry.min) || (entry.max !== undefined && measure > entry.max)) return BAD;
    if (entry.type === 'array' && entry.items) {
      var list = new Array(value.length);
      for (i = 0; i < value.length; i++) {
        if (value[i] === null || value[i] === undefined) { if (!entry.items.nullable) return BAD; list[i] = null; continue; }
        if ((list[i] = fit(value[i], entry.items)) === BAD) return BAD;
      }
      return list;
    }
    if (entry.pattern && !(patterns[entry.pattern] || (patterns[entry.pattern] = new RegExp(entry.pattern))).test(value)) return BAD;
    if (!entry.props) return value;
    for (name in value) if (Object.prototype.hasOwnProperty.call(value, name) && !entry.props[name]) return BAD;
    var fields = {};
    for (name in entry.props) {
      of = entry.props[name];
      if (value[name] === undefined || value[name] === null) {
        if (of.required) return BAD;
        fields[name] = of.default;
      } else {
        part = fit(value[name], of);
        if (part === BAD) return BAD;
        fields[name] = part;
      }
    }
    return fields;
  }

  // Why `value` is BAD for `entry`, in words.
  function why(value, entry) {
    var asked = entry;
    while (!entry.anyOf && !kinds[entry.type]) entry = api.types[entry.type];
    // An object where one may stand: which of its fields is wrong.
    if (entry.anyOf && kinds.object(value)) {
      var shape = entry.anyOf.filter(function (one) { return one.props; })[0];
      if (shape) return why(value, shape);
    }
    if (entry.props && kinds.object(value)) {
      for (var name in value) {
        if (Object.prototype.hasOwnProperty.call(value, name) && !entry.props[name]) return 'has no "' + name + '" (it has ' + Object.keys(entry.props).join(', ') + ')';
      }
      for (var field in entry.props) {
        var given = value[field];
        if (given === undefined || given === null) { if (entry.props[field].required) return 'needs "' + field + '"'; }
        else if (fit(given, entry.props[field]) === BAD) return '"' + field + '" ' + why(given, entry.props[field]);
      }
    }
    if (entry.items && Array.isArray(value) && (entry.max === undefined || value.length <= entry.max)) {
      for (var i = 0; i < value.length; i++) {
        if (value[i] === undefined || value[i] === null ? !entry.items.nullable : fit(value[i], entry.items) === BAD) return '[' + i + '] is ' + show(value[i]) + ' and ' + why(value[i], entry.items);
      }
    }
    if (entry.pattern && kinds[entry.type](value)) return 'should be ' + (entry.summary || 'of the form ' + entry.pattern);
    return 'should be ' + wanted(asked);
  }

  // ---- From what the widget returns to what the app draws ----

  // `{e: element, p: props with their defaults, c: children, t: text}`.
  function Drawing(actions) {
    this.actions = actions;
    this.count = 0;
    this.problems = [];
  }

  Drawing.prototype.problem = function (text) {
    if (this.problems.length < 30 && this.problems.indexOf(text) < 0) this.problems.push(text);
  };

  // Every child, with components and fragments opened up: elements, and the text between them.
  Drawing.prototype.flatten = function (value, into, depth) {
    if (value === null || value === undefined || typeof value === 'boolean') return into;
    if (depth > 100) throw new Error('components are nested too deep: does one draw itself?');
    if (Array.isArray(value)) {
      for (var i = 0; i < value.length; i++) this.flatten(value[i], into, depth + 1);
      return into;
    }
    if (typeof value === 'string' || typeof value === 'number') { into.push(String(value)); return into; }
    if (!value[NODE]) throw new Error('cannot draw ' + show(value) + ': a widget draws elements, text and numbers');
    if (value.type === Fragment) return this.flatten(value.props.children, into, depth + 1);
    if (typeof value.type === 'function') return this.flatten(value.type(value.props), into, depth + 1);
    if (!value.type || !value.type.element) throw new Error('<' + show(value.type) + '> is not an element: import elements from \'fishpocket/widget\'');
    into.push(value);
    return into;
  };

  Drawing.prototype.element = function (node, inside) {
    var name = node.type.element, entry = api.elements[name];
    if (node.type.unknown || !entry) {
      this.problem('<' + name + '> does not exist. There are: ' + Object.keys(api.elements).join(', '));
      return null;
    }
    this.count += 1;
    if (this.count > api.limits.elements.value) throw new Error('more than ' + api.limits.elements.value + ' elements');
    if (inside.length >= api.limits.depth.value) throw new Error('elements more than ' + api.limits.depth.value + ' deep');
    var drawn = { e: name, p: this.props(name, node.props) };
    if (!drawn.p && entry.children !== 'one') return null;
    inside.push(name);
    this.children(name, entry, node.props.children, inside, drawn);
    inside.pop();
    if (entry.children !== 'one') return drawn;
    // A button or link that cannot work still shows what is in it.
    if (!drawn.c.length) return null;
    var within = (entry.notInside || []).filter(function (outer) { return inside.indexOf(outer) >= 0; })[0];
    if (within) this.problem('<' + name + '> inside <' + within + '>: only one of them can be tapped');
    return drawn.p && !within ? drawn : drawn.c[0];
  };

  // What each element may have: its own props and the common ones, each with the value it has when it is not given.
  var tables = {};
  function table(name) {
    if (tables[name]) return tables[name];
    var entry = api.elements[name], rows = [], names = {};
    function row(prop, of, own) {
      var fallback = own ? of.default : undefined;
      names[prop] = true;
      // Common props at their default change nothing: left out.
      rows.push({ prop: prop, of: of, fallback: fallback === undefined || fallback === null ? undefined : of.type === 'object' ? fallback : fit(fallback, of) });
    }
    Object.keys(entry.props).forEach(function (prop) { row(prop, entry.props[prop], true); });
    (entry.common === true ? Object.keys(api.common) : entry.common || []).forEach(function (prop) {
      if (!entry.props[prop] && api.common[prop]) row(prop, api.common[prop], false);
    });
    return tables[name] = { rows: rows, names: names };
  }

  // null when something required is missing or wrong.
  Drawing.prototype.props = function (name, given) {
    var known = table(name), out = {}, missing = false, prop;
    for (prop in given) {
      if (prop !== 'children' && prop !== 'key' && !known.names[prop]) this.problem('<' + name + '> has no "' + prop + '". It has: ' + Object.keys(known.names).join(', '));
    }
    for (var i = 0; i < known.rows.length; i++) {
      var of = known.rows[i].of, value = given[prop = known.rows[i].prop], fallback = known.rows[i].fallback;
      if (value === undefined || value === null || (value === false && of.type !== 'boolean')) {
        if (of.required) { this.problem('<' + name + '> needs "' + prop + '"'); missing = true; }
      } else {
        var fitting = fit(value, of);
        if (fitting === BAD) {
          this.problem('<' + name + ' ' + prop + '=' + (typeof value === 'string' ? show(value) : '{' + show(value) + '}') + '> ' + why(value, of));
          var close = nearest(value, of);
          if (close !== undefined) fitting = fit(close, of);
        }
        if (fitting !== BAD) { out[prop] = fitting; continue; }
        if (of.required) missing = true;
      }
      for (var other in of.defaultBy || {}) if (of.defaultBy[other][given[other]] !== undefined) fallback = of.defaultBy[other][given[other]];
      if (fallback !== undefined) out[prop] = fallback;
    }
    if (missing) return null;
    if (name === 'Button') {
      if (!this.actions || typeof this.actions[out.action] !== 'function') {
        this.problem('<Button action="' + out.action + '">: the file exports no such action' + (this.actions ? ' (it has ' + Object.keys(this.actions).join(', ') + ')' : ': export const actions = { ' + out.action + '() {} }'));
        return null;
      }
      out.args = JSON.stringify(out.args === undefined ? {} : out.args);
      if (out.args.length > api.limits.argsBytes.value) {
        this.problem('<Button action="' + out.action + '">: args larger than ' + api.limits.argsBytes.value + ' bytes. Pass an id and look the rest up in storage');
        return null;
      }
    }
    return out;
  };

  Drawing.prototype.children = function (name, entry, given, inside, drawn) {
    var list = this.flatten(given, [], 0), self = this;
    if (entry.children === 'text') {
      drawn.t = list.map(function (item) {
        if (typeof item === 'string') return item;
        self.problem('<' + item.type.element + '> inside <' + name + '>: it holds only text');
        return '';
      }).join('');
      if (drawn.t.length > api.limits.textLength.value) drawn.t = drawn.t.slice(0, api.limits.textLength.value - 1) + '…';
      return;
    }
    drawn.c = [];
    if (entry.children === 'none') {
      if (list.length) this.problem('<' + name + '> holds nothing: what is inside it is left out');
      return;
    }
    list.forEach(function (item) {
      if (typeof item === 'string') {
        if (item.trim()) self.problem('text ' + show(item.trim()) + ' straight inside <' + name + '>: put it in <Text>');
        return;
      }
      if (entry.children === 'one' && drawn.c.length) {
        self.problem('<' + name + '> holds one element: put them in a stack');
        return;
      }
      var child = self.element(item, inside);
      if (child) drawn.c.push(child);
    });
    if (entry.children === 'one' && !drawn.c.length) this.problem('<' + name + '> holds no element');
  };

  function picture(drawn, actions) {
    var drawing = new Drawing(actions), list = drawing.flatten(drawn, [], 0);
    if (!list.length) throw new Error('the widget drew nothing: return one element');
    if (list.length > 1) drawing.problem('the widget returns ' + list.length + ' elements: return one, with the rest inside it');
    if (typeof list[0] === 'string') throw new Error('the widget returns text: put it in <Text>');
    var tree = drawing.element(list[0], []);
    if (!tree) throw new Error(drawing.problems[0] || 'the widget drew nothing');
    return { tree: tree, problems: drawing.problems };
  }

  // ---- What the app calls ----

  function failure(error) {
    if (!(error instanceof Error)) return String(error);
    var where = /fishapp:\/\/[^\s)]*?\.js:(\d+)/.exec(String(error.stack || ''));
    return (error.name === 'Error' ? '' : error.name + ': ') + error.message + (where ? place(Number(where[1])) : '');
  }

  // Which line of which of the app's files a line of the script is: compiling keeps lines where they are.
  function place(line) {
    var file = Object.keys(starts).filter(function (name) { return starts[name] < line; }).sort(function (a, b) { return starts[b] - starts[a]; })[0];
    return file ? ' (' + file + ':' + (line - starts[file]) + ')' : '';
  }

  // Runs `body` and tells the app how it came out: a promise, a value, or a throw.
  function run(id, body) {
    var result;
    try { result = body(); } catch (error) { settle(id, false, failure(error)); return; }
    if (result && typeof result.then === 'function') {
      result.then(function (value) { settle(id, true, value); }, function (error) { settle(id, false, failure(error)); });
    } else settle(id, true, result);
  }

  function exported() {
    if (!widget) {
      var module = load(entry);
      if (typeof module.default !== 'function') throw new Error(entry + ' needs a default export: the function that draws the widget');
      widget = module;
    }
    return widget;
  }

  // JSON, as `what` must be: the value is read again for every drawing.
  function json(value, what) {
    var text;
    try { text = JSON.stringify(value === undefined ? null : value); } catch (error) { throw new Error(what + ' cannot be kept as JSON: ' + error.message); }
    return text === undefined ? 'null' : text;
  }

  function milliseconds(time) { return time instanceof RealDate ? time.getTime() : typeof time === 'number' ? time : NaN; }

  var entry = null;
  g.__widget = {
    // `lines`: the line each file begins after.
    define: function (all, first, lines) { modules = all; entry = first; starts = lines || {}; },
    load: function (id, now) {
      run(id, function () {
        var module = exported();
        if (module.load === undefined) return 'null';
        if (typeof module.load !== 'function') throw new Error('"load" should be a function');
        return Promise.resolve(module.load({ now: now })).then(function (data) {
          var text = json(data, 'what load returns'), most = api.limits.dataBytes.value;
          // Each picture starts from a copy of it.
          if (text.length > most) throw new Error('load returns ' + Math.round(text.length / 1024) + ' KB: at most ' + (most >> 10) + '. Return only what the picture shows');
          return text;
        });
      });
    },
    act: function (id, name, args, now) {
      run(id, function () {
        var actions = exported().actions;
        if (!actions || !Object.prototype.hasOwnProperty.call(actions, name) || typeof actions[name] !== 'function') throw new Error('there is no action "' + name + '"');
        return Promise.resolve(actions[name]({ args: JSON.parse(args), now: now })).then(function () { return ''; });
      });
    },
    // The later times to draw for: midnight always, so that what says "today" never goes stale.
    moments: function (id, data, now, most) {
      run(id, function () {
        var module = exported(), times = [], said = null;
        if (module.redrawAt !== undefined) {
          try {
            times = at(now, function () { return module.redrawAt({ data: JSON.parse(data), now: now }); });
            if (!Array.isArray(times)) throw new Error('should return an array of times' + (times && typeof times.then === 'function' ? ': it cannot be async' : ''));
          } catch (error) {
            // As if it were not there: the widget still shows.
            said = 'redrawAt: ' + failure(error);
            times = [];
          }
        }
        var midnight = new RealDate(now);
        midnight.setHours(24, 0, 0, 0);
        times = times.map(milliseconds).concat(midnight.getTime())
          .filter(function (time) { return isFinite(time) && time > now; }).sort(function (a, b) { return a - b; });
        return JSON.stringify({ times: times.filter(function (time, i) { return time !== times[i - 1]; }).slice(0, most), problem: said });
      });
    },
    draw: function (id, data, name, width, height, now) {
      run(id, function () {
        var module = exported();
        return at(now, function () {
          var drawn = module.default({ data: JSON.parse(data), now: now, size: { name: name, width: width, height: height } });
          if (drawn && typeof drawn.then === 'function') throw new Error('the widget is drawn at once: it cannot be async. Get its data in load');
          return JSON.stringify(picture(drawn, module.actions));
        });
      });
    },
    // For the checker: a value against an entry of the contract, and what the file exports.
    check: function (value, entry) { return fit(value, entry) === BAD ? why(value, entry) : null; },
    exports: function () { return Object.keys(load(entry)).filter(function (name) { return name !== '__esModule'; }); },
  };
})(globalThis.__widgetApi, globalThis.__widgetSettle, globalThis.__widgetSdk);
