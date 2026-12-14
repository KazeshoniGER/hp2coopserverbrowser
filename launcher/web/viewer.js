// viewer.js - small WebGL viewer for HP2 character models.
// Reads the ActorX .psk the launcher exported from the player's own game
// files (standing in its idle pose with a wand when the launcher could
// make that, pose.go; otherwise the bind pose) and draws it with its skin
// textures.
// Drag to rotate; it turns slowly on its own.
"use strict";

const ModelViewer = (() => {
  // ---- PSK parsing ----
  function parsePSK(buf) {
    const dv = new DataView(buf);
    const td = new TextDecoder("latin1");
    const chunk = {};
    let o = 0;
    while (o + 32 <= buf.byteLength) {
      const name = td.decode(new Uint8Array(buf, o, 20)).replace(/\0.*$/s, "");
      const size = dv.getInt32(o + 24, true);
      const count = dv.getInt32(o + 28, true);
      o += 32;
      if (size < 0 || count < 0 || o + size * count > buf.byteLength) throw new Error("bad psk");
      chunk[name] = { off: o, size, count };
      o += size * count;
    }
    const P = chunk.PNTS0000, W = chunk.VTXW0000, F = chunk.FACE0000, M = chunk.MATT0000;
    if (!P || !W || !F) throw new Error("incomplete psk");
    if (P.count > 200000 || W.count > 400000 || F.count > 400000) throw new Error("model too large");

    const pts = new Float32Array(P.count * 3);
    for (let i = 0; i < P.count; i++)
      for (let k = 0; k < 3; k++) pts[i * 3 + k] = dv.getFloat32(P.off + i * 12 + k * 4, true);

    const wide = W.size === 16 && P.count > 65535;
    const wedges = [];
    for (let i = 0; i < W.count; i++) {
      const b = W.off + i * W.size;
      const pi = wide ? dv.getUint32(b, true) : dv.getUint16(b, true);
      wedges.push({ p: Math.min(pi, P.count - 1), u: dv.getFloat32(b + 4, true), v: dv.getFloat32(b + 8, true) });
    }
    const mats = [], masked = [];
    if (M) for (let i = 0; i < M.count; i++) {
      mats.push(td.decode(new Uint8Array(buf, M.off + i * M.size, 64)).replace(/\0.*$/s, ""));
      masked.push((dv.getUint32(M.off + i * M.size + 68, true) & 2) !== 0);   // PF_Masked: glasses etc.
    }

    // Group triangles by material.
    const groups = {};
    for (let i = 0; i < F.count; i++) {
      const b = F.off + i * F.size;
      const w = [dv.getUint16(b, true), dv.getUint16(b + 2, true), dv.getUint16(b + 4, true)];
      const mat = dv.getUint8(b + 6);
      (groups[mat] = groups[mat] || []).push(w);
    }
    return { pts, wedges, mats, masked, groups };
  }

  // ---- WebGL ----
  const VS = `
    attribute vec3 aPos; attribute vec2 aUV; attribute vec3 aN;
    uniform mat4 uMVP; uniform mat4 uRot;
    varying vec2 vUV; varying float vLight;
    void main() {
      vUV = aUV;
      vec3 n = normalize((uRot * vec4(aN, 0.0)).xyz);
      vLight = 0.55 + 0.45 * abs(dot(n, normalize(vec3(0.3, 0.5, 1.0))));
      gl_Position = uMVP * vec4(aPos, 1.0);
    }`;
  const FS = `
    precision mediump float;
    uniform sampler2D uTex; uniform float uHasTex; uniform vec3 uColor;
    varying vec2 vUV; varying float vLight;
    void main() {
      vec4 c = uHasTex > 0.5 ? texture2D(uTex, vUV) : vec4(uColor, 1.0);
      if (c.a < 0.5) discard;   // see-through parts of masked skins
      gl_FragColor = vec4(c.rgb * vLight, 1.0);
    }`;

  function compile(gl, type, src) {
    const s = gl.createShader(type);
    gl.shaderSource(s, src);
    gl.compileShader(s);
    if (!gl.getShaderParameter(s, gl.COMPILE_STATUS)) throw new Error(gl.getShaderInfoLog(s));
    return s;
  }

  function mul(a, b) {
    const r = new Float32Array(16);
    for (let i = 0; i < 4; i++)
      for (let j = 0; j < 4; j++) {
        let s = 0;
        for (let k = 0; k < 4; k++) s += a[k * 4 + j] * b[i * 4 + k];
        r[i * 4 + j] = s;
      }
    return r;
  }
  function rotY(a) {
    const c = Math.cos(a), s = Math.sin(a);
    return new Float32Array([c, 0, -s, 0, 0, 1, 0, 0, s, 0, c, 0, 0, 0, 0, 1]);
  }
  function persp(fov, aspect, near, far) {
    const f = 1 / Math.tan(fov / 2), nf = 1 / (near - far);
    return new Float32Array([f / aspect, 0, 0, 0, 0, f, 0, 0, 0, 0, (far + near) * nf, -1, 0, 0, 2 * far * near * nf, 0]);
  }
  function translate(x, y, z) {
    return new Float32Array([1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, x, y, z, 1]);
  }

  // Creates a viewer in a canvas. textureFor(materialIndex, materialName)
  // returns the URL of the texture for that material, or "".
  function create(canvas, pskURL, textureFor) {
    const gl = canvas.getContext("webgl", { antialias: true });
    if (!gl) return { destroy() {}, error: "webgl" };
    const prog = gl.createProgram();
    gl.attachShader(prog, compile(gl, gl.VERTEX_SHADER, VS));
    gl.attachShader(prog, compile(gl, gl.FRAGMENT_SHADER, FS));
    gl.linkProgram(prog);
    const loc = {
      pos: gl.getAttribLocation(prog, "aPos"), uv: gl.getAttribLocation(prog, "aUV"), n: gl.getAttribLocation(prog, "aN"),
      mvp: gl.getUniformLocation(prog, "uMVP"), rot: gl.getUniformLocation(prog, "uRot"),
      tex: gl.getUniformLocation(prog, "uTex"), hasTex: gl.getUniformLocation(prog, "uHasTex"),
      color: gl.getUniformLocation(prog, "uColor"),
    };

    let parts = [], center = [0, 0, 0], radius = 50, angle = 0.6, dragging = false, lastX = 0, alive = true, raf = 0, zoom = 1;
    let idleSince = performance.now();

    function loadTexture(url) {
      const t = { tex: gl.createTexture(), ready: false };
      const img = new Image();
      img.onload = () => {
        if (!alive) return;
        gl.bindTexture(gl.TEXTURE_2D, t.tex);
        gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, img);   // RGBA: masked skins keep their see-through parts
        gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR);
        gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
        gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.REPEAT);
        gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.REPEAT);
        t.ready = true;
      };
      img.src = url;
      return t;
    }

    function build(m) {
      // Unreal is Z-up and left-handed: (x, y, z) -> (x, z, -y).
      const P = (i) => [m.pts[i * 3], m.pts[i * 3 + 2], -m.pts[i * 3 + 1]];
      let min = [1e9, 1e9, 1e9], max = [-1e9, -1e9, -1e9];
      for (let i = 0; i < m.pts.length / 3; i++) {
        const p = P(i);
        for (let k = 0; k < 3; k++) { min[k] = Math.min(min[k], p[k]); max[k] = Math.max(max[k], p[k]); }
      }
      center = min.map((v, k) => (v + max[k]) / 2);
      radius = Math.max(max[0] - min[0], max[1] - min[1], max[2] - min[2]) * 0.6 || 50;

      for (const [mat, tris] of Object.entries(m.groups)) {
        const pos = [], uv = [], nrm = [];
        for (const t of tris) {
          const ws = t.map((wi) => m.wedges[Math.min(wi, m.wedges.length - 1)]);
          const ps = ws.map((w) => P(w.p));
          const e1 = ps[1].map((v, k) => v - ps[0][k]), e2 = ps[2].map((v, k) => v - ps[0][k]);
          const n = [e1[1] * e2[2] - e1[2] * e2[1], e1[2] * e2[0] - e1[0] * e2[2], e1[0] * e2[1] - e1[1] * e2[0]];
          for (let k = 0; k < 3; k++) {
            pos.push(...ps[k].map((v, j) => v - center[j]));
            uv.push(ws[k].u, ws[k].v);
            nrm.push(...n);
          }
        }
        const mk = (arr) => { const b = gl.createBuffer(); gl.bindBuffer(gl.ARRAY_BUFFER, b); gl.bufferData(gl.ARRAY_BUFFER, new Float32Array(arr), gl.STATIC_DRAW); return b; };
        const wand = m.mats[mat] === "CoopWand";   // pose.go: drawn wand-brown, no texture
        let url = wand ? "" : textureFor(Number(mat), m.mats[mat] || "");
        if (url && m.masked[Number(mat)]) url += "?masked=1";   // as PNG with the see-through parts
        parts.push({ pos: mk(pos), uv: mk(uv), n: mk(nrm), count: pos.length / 3, tex: url ? loadTexture(url) : null,
          color: wand ? [0.36, 0.22, 0.12] : [0.6, 0.6, 0.65] });
      }
    }

    function draw() {
      if (!alive) return;
      const w = canvas.clientWidth, h = canvas.clientHeight;
      if (canvas.width !== w || canvas.height !== h) { canvas.width = w; canvas.height = h; }
      gl.viewport(0, 0, w, h);
      gl.clearColor(0.06, 0.05, 0.04, 1);
      gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT);
      gl.enable(gl.DEPTH_TEST);
      if (!dragging && performance.now() - idleSince > 1500) angle += 0.008;
      const rot = rotY(angle);
      // Zooming moves the camera closer and up towards the face.
      const zt = (zoom - 1) / 3;
      const mvp = mul(persp(0.7, w / Math.max(h, 1), 1, radius * 20),
        mul(translate(0, -radius * 0.78 * zt, -radius * 2.6 / zoom), rot));
      gl.useProgram(prog);
      gl.uniformMatrix4fv(loc.mvp, false, mvp);
      gl.uniformMatrix4fv(loc.rot, false, rot);
      for (const p of parts) {
        gl.bindBuffer(gl.ARRAY_BUFFER, p.pos); gl.enableVertexAttribArray(loc.pos); gl.vertexAttribPointer(loc.pos, 3, gl.FLOAT, false, 0, 0);
        gl.bindBuffer(gl.ARRAY_BUFFER, p.uv); gl.enableVertexAttribArray(loc.uv); gl.vertexAttribPointer(loc.uv, 2, gl.FLOAT, false, 0, 0);
        gl.bindBuffer(gl.ARRAY_BUFFER, p.n); gl.enableVertexAttribArray(loc.n); gl.vertexAttribPointer(loc.n, 3, gl.FLOAT, false, 0, 0);
        const has = p.tex && p.tex.ready;
        gl.uniform1f(loc.hasTex, has ? 1 : 0);
        gl.uniform3fv(loc.color, p.color);
        if (has) { gl.activeTexture(gl.TEXTURE0); gl.bindTexture(gl.TEXTURE_2D, p.tex.tex); gl.uniform1i(loc.tex, 0); }
        gl.drawArrays(gl.TRIANGLES, 0, p.count);
      }
      raf = requestAnimationFrame(draw);
    }

    const down = (e) => { dragging = true; lastX = e.clientX; canvas.setPointerCapture(e.pointerId); };
    const move = (e) => { if (!dragging) return; angle += (e.clientX - lastX) * 0.01; lastX = e.clientX; };
    const up = () => { dragging = false; idleSince = performance.now(); };
    canvas.addEventListener("pointerdown", down);
    canvas.addEventListener("pointermove", move);
    canvas.addEventListener("pointerup", up);
    canvas.addEventListener("pointercancel", up);
    canvas.addEventListener("wheel", (e) => {
      e.preventDefault();
      zoom = Math.min(4, Math.max(1, zoom * (e.deltaY < 0 ? 1.15 : 1 / 1.15)));
      idleSince = performance.now();
    }, { passive: false });
    canvas.addEventListener("dblclick", () => { zoom = zoom > 1 ? 1 : 3.2; });

    fetch(pskURL)
      .then((r) => { if (!r.ok) throw new Error("http " + r.status); return r.arrayBuffer(); })
      .then((buf) => { if (alive) { build(parsePSK(buf)); draw(); } })
      .catch((e) => { canvas.dispatchEvent(new CustomEvent("viewer-error", { detail: String(e) })); });

    return {
      destroy() {
        alive = false;
        cancelAnimationFrame(raf);
        const ext = gl.getExtension("WEBGL_lose_context");
        if (ext) ext.loseContext();
      },
    };
  }

  return { create };
})();
