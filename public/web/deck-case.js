// 3D view of the USB receiver's case on the landing page. Plain WebGL 2.
// The model is deck-case.json, written by UsbReceiver/case/web.py.
// Without WebGL 2 or the model, the picture already on the page stays.
(function () {
  const root = document.getElementById('case-view');
  const modelURL = new URL('deck-case.json', document.currentScript.src);
  const canvas = root.querySelector('canvas');
  const overlay = root.querySelector('svg');
  const openSlider = root.querySelector('[name="open"]');
  const cutSlider = root.querySelector('[name="cut"]');
  const viewButtons = root.querySelectorAll('[data-view]');
  const calm = matchMedia('(prefers-reduced-motion: reduce)');

  // Turn and tilt in degrees. At 0, 0 you look straight at the USB-C opening.
  const VIEWS = { iso: [32, 32], top: [0, 90], front: [0, 0], side: [90, 0], bottom: [180, -90] };
  const state = { turn: 32, tilt: 32, open: 0, cut: 0 };
  let gl, program, u, parts, sheet, min, max, queued = false, animation = 0;

  const VERTEX = `#version 300 es
    layout(location = 0) in vec3 position;
    layout(location = 1) in vec3 normal;
    uniform mat3 view;      // model to eye: x right, y up, z towards the viewer
    uniform vec3 center;
    uniform highp float lift, bias, cut;
    uniform highp int mode;
    uniform vec2 scale;
    out vec3 p, n;
    void main() {
      p = position * 32.767;
      if (mode == 2) p.y = cut;
      n = view * normal;
      vec3 e = view * (p + vec3(0, 0, lift) - center);
      gl_Position = vec4(e.xy * scale, -e.z / 60.0 - bias, 1);
    }`;
  const FRAGMENT = `#version 300 es
    precision highp float;
    in vec3 p, n;
    uniform vec3 color;
    uniform highp float cut;  // everything with y above this is cut away
    uniform highp int mode;   // 0 surface, 1 edge line, 2 cut face
    out vec4 result;
    void main() {
      if (mode == 2) {
        float d = (p.x + p.z) * 1.1;
        float hatch = 1.0 - smoothstep(0.1, 0.1 + fwidth(d), abs(fract(d) - 0.5));
        result = vec4(mix(mix(color, vec3(1.0, 0.42, 0.4), 0.62), vec3(0.25, 0.0, 0.0), hatch * 0.55), 1);
        return;
      }
      if (p.y > cut) discard;
      if (mode == 1) { result = vec4(color, 1); return; }
      vec3 m = normalize(n);
      float light = 0.6 + 0.3 * max(dot(m, normalize(vec3(-0.35, 0.8, 0.5))), 0.0) + 0.12 * max(m.z, 0.0);
      result = vec4(color * light, 1);
    }`;

  const decode = (text, Type) => new Type(Uint8Array.from(atob(text), ch => ch.charCodeAt(0)).buffer);
  const rgb = hex => [1, 3, 5].map(i => parseInt(hex.slice(i, i + 2), 16) / 255);

  function buffer(kind, data) {
    gl.bindBuffer(kind, gl.createBuffer());
    gl.bufferData(kind, data, gl.STATIC_DRAW);
  }

  function setUp(model) {
    program = gl.createProgram();
    for (const [kind, source] of [[gl.VERTEX_SHADER, VERTEX], [gl.FRAGMENT_SHADER, FRAGMENT]]) {
      const shader = gl.createShader(kind);
      gl.shaderSource(shader, source);
      gl.compileShader(shader);
      gl.attachShader(program, shader);
    }
    gl.linkProgram(program);
    if (!gl.getProgramParameter(program, gl.LINK_STATUS)) throw new Error(gl.getProgramInfoLog(program));
    gl.useProgram(program);
    u = {};
    for (const name of ['view', 'center', 'lift', 'bias', 'scale', 'color', 'cut', 'mode']) u[name] = gl.getUniformLocation(program, name);
    [min, max] = [model.min, model.max];
    parts = model.parts.map(part => {
      const faces = gl.createVertexArray();
      gl.bindVertexArray(faces);
      buffer(gl.ARRAY_BUFFER, decode(part.positions, Int16Array));
      gl.enableVertexAttribArray(0);
      gl.vertexAttribPointer(0, 3, gl.SHORT, true, 0, 0);
      buffer(gl.ARRAY_BUFFER, decode(part.normals, Int8Array));
      gl.enableVertexAttribArray(1);
      gl.vertexAttribPointer(1, 3, gl.BYTE, true, 0, 0);
      const triangles = decode(part.triangles, Uint16Array);
      buffer(gl.ELEMENT_ARRAY_BUFFER, triangles);
      const edges = gl.createVertexArray();
      gl.bindVertexArray(edges);
      const lines = decode(part.lines, Int16Array);
      buffer(gl.ARRAY_BUFFER, lines);
      gl.enableVertexAttribArray(0);
      gl.vertexAttribPointer(0, 3, gl.SHORT, true, 0, 0);
      return { faces, edges, triangles: triangles.length, points: lines.length / 3, color: rgb(part.color), lift: part.lift };
    });
    // A sheet at the cut; the stencil keeps only what lies inside a part
    sheet = gl.createVertexArray();
    gl.bindVertexArray(sheet);
    buffer(gl.ARRAY_BUFFER, new Int16Array([-32, 0, -5, 32, 0, -5, -32, 0, 25, 32, 0, 25].map(v => v * 1000)));
    gl.enableVertexAttribArray(0);
    gl.vertexAttribPointer(0, 3, gl.SHORT, true, 0, 0);
    gl.enable(gl.DEPTH_TEST);
    gl.depthFunc(gl.LEQUAL);
  }

  // Rows: screen right, screen up, towards the viewer
  function axes() {
    const a = state.turn * Math.PI / 180, b = state.tilt * Math.PI / 180;
    const [ca, sa, cb, sb] = [Math.cos(a), Math.sin(a), Math.cos(b), Math.sin(b)];
    return [[-sa, ca, 0], [-ca * sb, -sa * sb, cb], [ca * cb, sa * cb, sb]];
  }

  // Where a ray leaves a cut part more often than it enters, it passed the cut
  // inside the part. Count that in the stencil, then draw the sheet there.
  function cutFace(part) {
    gl.enable(gl.STENCIL_TEST);
    gl.colorMask(false, false, false, false);
    gl.depthMask(false);
    gl.disable(gl.DEPTH_TEST);
    gl.stencilFunc(gl.ALWAYS, 0, 255);
    gl.stencilOpSeparate(gl.BACK, gl.KEEP, gl.KEEP, gl.INCR_WRAP);
    gl.stencilOpSeparate(gl.FRONT, gl.KEEP, gl.KEEP, gl.DECR_WRAP);
    gl.drawElements(gl.TRIANGLES, part.triangles, gl.UNSIGNED_SHORT, 0);
    gl.colorMask(true, true, true, true);
    gl.depthMask(true);
    gl.enable(gl.DEPTH_TEST);
    gl.stencilFunc(gl.NOTEQUAL, 0, 255);
    gl.stencilOp(gl.KEEP, gl.KEEP, gl.KEEP);
    gl.uniform1i(u.mode, 2);
    gl.uniform1f(u.lift, 0);
    gl.bindVertexArray(sheet);
    gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);
    gl.uniform1f(u.lift, part.lift * state.open);
    gl.disable(gl.STENCIL_TEST);
    gl.clear(gl.STENCIL_BUFFER_BIT);
  }

  function draw() {
    queued = false;
    const width = canvas.clientWidth, height = canvas.clientHeight;
    if (!width || !parts) return;
    const ratio = Math.min(devicePixelRatio || 1, 2);
    if (canvas.width !== Math.round(width * ratio) || canvas.height !== Math.round(height * ratio)) {
      canvas.width = Math.round(width * ratio);
      canvas.height = Math.round(height * ratio);
    }
    const [r, up, eye] = axes();
    const rise = 16 * state.open;
    const zoom = Math.min(width / 58, height / (48 + 4 * state.open));   // pixels per mm
    const center = [(min[0] + max[0]) / 2, (min[1] + max[1]) / 2, (max[2] + rise) / 2];
    // sweeps from the near side to just past the middle
    const cut = state.cut ? max[1] - state.cut * (max[1] - min[1]) * 0.75 : 1e3;

    gl.viewport(0, 0, canvas.width, canvas.height);
    gl.clearColor(0, 0, 0, 0);
    gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT | gl.STENCIL_BUFFER_BIT);
    gl.uniformMatrix3fv(u.view, false, [r[0], up[0], eye[0], r[1], up[1], eye[1], r[2], up[2], eye[2]]);
    gl.uniform3fv(u.center, center);
    gl.uniform2f(u.scale, 2 * zoom / width, 2 * zoom / height);
    gl.uniform1f(u.cut, cut);
    for (const part of parts) {
      gl.uniform1f(u.lift, part.lift * state.open);
      gl.uniform1i(u.mode, 0);
      gl.uniform1f(u.bias, 0);
      gl.uniform3fv(u.color, part.color);
      gl.bindVertexArray(part.faces);
      gl.enable(gl.CULL_FACE);
      gl.drawElements(gl.TRIANGLES, part.triangles, gl.UNSIGNED_SHORT, 0);
      gl.disable(gl.CULL_FACE);
      if (state.cut && eye[1] > 1e-3) cutFace(part);
      gl.uniform1i(u.mode, 1);
      gl.uniform1f(u.bias, 0.0015);
      gl.uniform3fv(u.color, part.color.map(c => c * 0.12));
      gl.bindVertexArray(part.edges);
      gl.drawArrays(gl.LINES, 0, part.points);
    }

    const project = p => {
      const q = [p[0] - center[0], p[1] - center[1], p[2] - center[2]];
      const dot = v => v[0] * q[0] + v[1] * q[1] + v[2] * q[2];
      return [width / 2 + dot(r) * zoom, height / 2 - dot(up) * zoom];
    };
    dimensions(project, r, eye, width, height);
    viewButtons.forEach(button => {
      const [turn, tilt] = VIEWS[button.dataset.view];
      button.setAttribute('aria-pressed', Math.abs(state.turn - turn) < 0.5 && Math.abs(state.tilt - tilt) < 0.5);
    });
  }

  // Length, width and height, on the sides that face the viewer
  function dimensions(project, r, eye, width, height) {
    overlay.setAttribute('viewBox', `0 0 ${width} ${height}`);
    const z = max[2];
    const sx = eye[0] < -1e-6 ? -1 : 1, sy = eye[1] < -1e-6 ? -1 : 1;
    const ex = sx > 0 ? max[0] : min[0], ey = sy > 0 ? max[1] : min[1];
    const gap = 1, out = 3.4;
    const list = [
      [max[0] - min[0], [min[0], ey, 0], [max[0], ey, 0], [0, sy, 0]],
      [max[1] - min[1], [ex, min[1], 0], [ex, max[1], 0], [sx, 0, 0]],
    ];
    if (state.open === 0) {
      // The upright corner furthest to the left on screen
      const across = p => r[0] * p[0] + r[1] * p[1];
      const [x, y] = [min[0], max[0]].flatMap(x => [[x, min[1]], [x, max[1]]]).sort((a, b) => across(a) - across(b))[0];
      list.push([z, [x, y, 0], [x, y, z], [-r[0], -r[1], 0]]);
    }
    let lines = '', labels = '';
    for (const [value, a, b, side] of list) {
      const move = (p, d) => p.map((c, i) => c + side[i] * d);
      // Seen level, the ground offsets collapse: drop below the case instead
      const flat = side[2] === 0 && Math.abs(eye[2]) < 0.2 && a[2] === b[2];
      const at = (p, d) => { const q = project(flat ? p : move(p, d)); return flat ? [q[0], q[1] + d * 9] : q; };
      const [a1, b1, a2, b2, a3, b3] = [at(a, gap), at(b, gap), at(a, out), at(b, out), at(a, out + 0.8), at(b, out + 0.8)];
      const length = Math.hypot(b2[0] - a2[0], b2[1] - a2[1]);
      if (length < 34) continue;
      const seg = (p, q) => `M${p[0].toFixed(1)} ${p[1].toFixed(1)}L${q[0].toFixed(1)} ${q[1].toFixed(1)}`;
      lines += seg(a1, a3) + seg(b1, b3) + seg(a2, b2);
      const d = [(b2[0] - a2[0]) / length, (b2[1] - a2[1]) / length];
      for (const [p, s] of [[a2, 1], [b2, -1]]) {
        for (const w of [1, -1]) lines += seg(p, [p[0] + s * d[0] * 8 - w * d[1] * 3, p[1] + s * d[1] * 8 + w * d[0] * 3]);
      }
      labels += `<text x="${((a2[0] + b2[0]) / 2).toFixed(1)}" y="${((a2[1] + b2[1]) / 2).toFixed(1)}">${value.toFixed(2)}</text>`;
    }
    overlay.innerHTML = `<path d="${lines}"/>${labels}`;
  }

  function redraw() {
    if (!queued) { queued = true; requestAnimationFrame(draw); }
  }

  function animate(target, duration) {
    cancelAnimationFrame(animation);
    const from = { ...state }, start = performance.now();
    if ('turn' in target) target.turn = from.turn + ((target.turn - from.turn + 540) % 360 + 360) % 360 - 180;
    const step = now => {
      const t = calm.matches ? 1 : Math.min((now - start) / duration, 1);
      const eased = 1 - Math.pow(1 - t, 3);
      for (const key in target) state[key] = from[key] + (target[key] - from[key]) * eased;
      if ('open' in target) openSlider.value = state.open * 100;
      if (t < 1) animation = requestAnimationFrame(step);
      else state.turn = (state.turn % 360 + 360) % 360;
      redraw();
    };
    animation = requestAnimationFrame(step);
  }

  function turnBy(dx, dy) {
    cancelAnimationFrame(animation);
    state.turn = ((state.turn + dx) % 360 + 360) % 360;
    state.tilt = Math.max(-90, Math.min(90, state.tilt + dy));
    redraw();
  }

  function listen() {
    let last = null;
    canvas.addEventListener('pointerdown', event => {
      last = [event.clientX, event.clientY];
      canvas.setPointerCapture(event.pointerId);
    });
    canvas.addEventListener('pointermove', event => {
      if (!last) return;
      turnBy((last[0] - event.clientX) * 0.5, (event.clientY - last[1]) * 0.5);
      last = [event.clientX, event.clientY];
    });
    for (const name of ['pointerup', 'pointercancel']) canvas.addEventListener(name, () => { last = null; });
    canvas.addEventListener('keydown', event => {
      const step = { ArrowLeft: [10, 0], ArrowRight: [-10, 0], ArrowUp: [0, -10], ArrowDown: [0, 10] }[event.key];
      if (!step) return;
      event.preventDefault();
      turnBy(...step);
    });
    openSlider.addEventListener('input', () => { cancelAnimationFrame(animation); state.open = openSlider.value / 100; redraw(); });
    cutSlider.addEventListener('input', () => { state.cut = cutSlider.value / 100; redraw(); });
    viewButtons.forEach(button => button.addEventListener('click', () => {
      const [turn, tilt] = VIEWS[button.dataset.view];
      animate({ turn, tilt }, 500);
    }));
    new ResizeObserver(redraw).observe(canvas);
  }

  async function start(model) {
    gl = canvas.getContext('webgl2', { antialias: true, stencil: true });
    if (!gl) return;
    setUp(model);
    canvas.addEventListener('webglcontextlost', event => { event.preventDefault(); parts = null; });
    canvas.addEventListener('webglcontextrestored', () => { setUp(model); redraw(); });
    openSlider.value = cutSlider.value = 0;
    root.classList.add('live');
    listen();
    // Arrive open, then close once
    if (!calm.matches) { state.open = 1; setTimeout(() => { if (state.open === 1) animate({ open: 0 }, 1100); }, 500); }
    redraw();
  }

  const observer = new IntersectionObserver(entries => {
    if (!entries.some(entry => entry.isIntersecting)) return;
    observer.disconnect();
    fetch(modelURL).then(response => {
      if (!response.ok) throw new Error(response.status);
      return response.json();
    }).then(start).catch(error => console.warn('3D view unavailable:', error));
  }, { rootMargin: '0px' });
  observer.observe(root);
})();
