import {numberValue} from './numeric-values.mjs';

export function textures(I,load){
  function upload(gl, data, first, last, rowWidth = 512) {
    if (
      !Number.isSafeInteger(rowWidth) ||
      rowWidth < 1 ||
      !Number.isSafeInteger(first) ||
      !Number.isSafeInteger(last) ||
      first < 0 ||
      last < first ||
      last * 16 > data.length
    )
      throw new RangeError('Invalid splat texture range');
    for(const r of I.upload(first,last,rowWidth))
      gl.texSubImage2D(gl.TEXTURE_2D,0,r.x,r.y,r.width,r.height,gl.RGBA,gl.FLOAT,data,r.offset);
  }
  function grid() {
    const rows = new Float32Array(48),
      strength = new Float32Array(12),
      cells = new Float32Array(64);
    const pins = new Float32Array(96),
      load = new Float32Array(4);
    function pin(index, x, y, z, dx, dz, length, width, opacity) {
      if (
        !Number.isInteger(index) ||
        index < 0 ||
        index >= 12 ||
        !(Math.abs(opacity) > 0.003 && length >= 0.001 && width >= 0.001 && length <= 32 && width <= 32) ||
        !Number.isFinite(x + y + z + dx + dz + length + width + opacity)
      )
        return false;
      const j=4*index;
      pins.set([x,y,z,opacity],j);
      pins.set(I.pin(dx,dz,length,width),48+j);
      return true;
    }
    function finish(count, pinCount = 0, players = 0, customRadius = 0) {
      if (
        !Number.isInteger(count) ||
        count < 0 ||
        count > 12 ||
        !Number.isInteger(pinCount) ||
        pinCount < 0 ||
        pinCount > 12 ||
        !Number.isInteger(players) ||
        players < 0 ||
        players > Math.min(4, count)
      )
        throw new RangeError('Contact grid capacity exceeded');
      cells.set(I.finish([...rows],[...strength],[...pins],[...load],count,pinCount,players,+customRadius).map(numberValue));
      return cells;
    }
    return { rows, strength, cells, pins, load, pin, finish };
  }
  function lightMap({ step, dx = 0, dz = 0 }) {
    if (!Number.isFinite(step) || step <= 0 || !Number.isFinite(dx) || !Number.isFinite(dz))
      throw new RangeError('Invalid light map transform');
    const map = { step, dx, dz, version: 0, active: false, pixels: null, install, mix, dispose };
    let fields = [],
      texture,
      context,
      uploaded,
      texWidth,
      texHeight;
    function install(list) {
      if (!list.length) {
        fields = [];
        map.pixels = null;
        map.active = false;
        map.version++;
        return;
      }
      for (const b of list) {
        if (
          ![b.x, b.z, b.width, b.height].every(Number.isSafeInteger) ||
          b.width < 1 ||
          b.height < 1 ||
          b.light?.length !== b.width * b.height ||
          !Number.isFinite(b.y) ||
          b.colour?.length !== 3 ||
          !b.colour.every(v => Number.isFinite(v) && v >= 0)
        )
          throw new RangeError('Invalid light rectangle');
      }
      const {x,z,width,height,starts}=I.bounds(list.map(({x,z,width,height})=>({x,z,width,height})),step);
      if (![width,height].every(v=>Number.isSafeInteger(v)&&v>0))
        throw new RangeError('Invalid light map extents');
      Object.assign(map,{x:numberValue(x),z:numberValue(z),width,height});
      if (map.pixels?.length !== 4 * map.width * map.height) map.pixels = new Uint8Array(4 * map.width * map.height);
      fields = list.map((b,i)=>({...b,start:starts[i]}));
      map.active = false;
    }
    function mix(enabled) {
      if (!fields.length) return false;
      const { pixels, width } = map;
      pixels.fill(0);
      let active = false;
      for (const b of fields) {
        if (b.index != null && enabled && !enabled(b.index)) continue;
        active = true;
        const [r,g,blue]=b.colour;
        for(let v=0;v<b.height;v++){
          const at=(b.start+v*width)*4;
          const values=Array.from({length:b.width},(_,u)=>+b.light[v*b.width+u]);
          const prior=Array.from(pixels.subarray(at,at+4*b.width));
          pixels.set(I.mix(values,prior,+r,+g,+blue,b.y).map(numberValue),at);
        }
      }
      map.version++;
      map.active = active;
      return active;
    }
    // A switch changes pixels without reallocating the backing texture.
    map.bind = (gl, unit) => {
      if (!map.pixels || !map.active) throw new Error('Cannot bind an inactive light map');
      gl.activeTexture(gl.TEXTURE0 + unit);
      if (context !== gl) {
        if (texture) context.deleteTexture(texture);
        context = gl;
        texture = null;
      }
      if (!texture) {
        texture = gl.createTexture();
        gl.bindTexture(gl.TEXTURE_2D, texture);
        for (const p of [gl.TEXTURE_MIN_FILTER, gl.TEXTURE_MAG_FILTER]) gl.texParameteri(gl.TEXTURE_2D, p, gl.LINEAR);
        for (const p of [gl.TEXTURE_WRAP_S, gl.TEXTURE_WRAP_T]) gl.texParameteri(gl.TEXTURE_2D, p, gl.CLAMP_TO_EDGE);
        uploaded = -1;
        texWidth = texHeight = 0;
      } else gl.bindTexture(gl.TEXTURE_2D, texture);
      const plan=I.target(!!texture,texWidth,texHeight,map.width,map.height,uploaded!==map.version);
      if (plan.allocate || plan.refresh) {
        if (plan.allocate) {
          gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, map.width, map.height, 0, gl.RGBA, gl.UNSIGNED_BYTE, map.pixels);
          texWidth = map.width;
          texHeight = map.height;
        } else gl.texSubImage2D(gl.TEXTURE_2D, 0, 0, 0, map.width, map.height, gl.RGBA, gl.UNSIGNED_BYTE, map.pixels);
        uploaded = map.version;
      }
    };
    function dispose() {
      if (texture) context.deleteTexture(texture);
      context = texture = null;
      fields = [];
      map.pixels = null;
      map.active = false;
    }
    return map;
  }
  function edgeAntialias(gl, program, vertex, vao, unit = 8) {
    let shader,
      texture,
      framebuffer,
      width = 0,
      height = 0,
      complete = false;
    if (!Number.isInteger(unit) || unit < 0) throw new RangeError('Expected a texture unit index');

    function target(w, h) {
      if (!Number.isInteger(w) || !Number.isInteger(h) || w < 1 || h < 1) return null;
      const plan=I.target(!!framebuffer,width,height,w,h,true);
      if (plan.create) {
        shader = program(vertex,load('KIT.rendering.edgeAntialias.fragment'));
        framebuffer = gl.createFramebuffer();
        texture = gl.createTexture();
      }
      if (plan.allocate) {
        width = w;
        height = h;
        gl.activeTexture(gl.TEXTURE0 + unit);
        gl.bindTexture(gl.TEXTURE_2D, texture);
        gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR);
        gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
        gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
        gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
        gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, w, h, 0, gl.RGBA, gl.UNSIGNED_BYTE, null);
        gl.bindFramebuffer(gl.FRAMEBUFFER, framebuffer);
        gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, texture, 0);
        complete = gl.checkFramebufferStatus(gl.FRAMEBUFFER) === gl.FRAMEBUFFER_COMPLETE;
        gl.bindFramebuffer(gl.FRAMEBUFFER, null);
        gl.activeTexture(gl.TEXTURE0);
      }
      return complete ? framebuffer : null;
    }

    function present(w, h) {
      gl.bindFramebuffer(gl.FRAMEBUFFER, null);
      gl.viewport(0, 0, w, h);
      gl.disable(gl.BLEND);
      gl.disable(gl.DEPTH_TEST);
      gl.useProgram(shader.p);
      gl.bindVertexArray(vao);
      gl.activeTexture(gl.TEXTURE0 + unit);
      gl.bindTexture(gl.TEXTURE_2D, texture);
      gl.uniform1i(shader.u.u_edgeSource, unit);
      gl.drawArrays(gl.TRIANGLES, 0, 3);
      gl.activeTexture(gl.TEXTURE0);
    }
    // The host owns the program and vertex array.
    function dispose() {
      if (texture) gl.deleteTexture(texture);
      if (framebuffer) gl.deleteFramebuffer(framebuffer);
      texture = framebuffer = shader = null;
      width = height = 0;
      complete = false;
    }
    return { target, present, dispose };
  }
  return {upload,grid,lightMap,edgeAntialias};
}
