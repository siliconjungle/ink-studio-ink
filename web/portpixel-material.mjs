import {axes,xyz} from './geometry-values.mjs';
import {numberValue as num} from './numeric-values.mjs';

export function installMaterials({ink,original,load,provide}){
  const I=ink('portpixel_material'),pixel=original('KIT.pixel');
  const point=(v,i=0)=>({x:+v[i],y:+v[i+1],z:+v[i+2]});
  const norm=v=>xyz(I.normal(point(v))).map(num);
  // Object identities (including non-serializable specs) stay on the host.
  const handles=new Map(),variants=new Map();
  function handle(value){
    if(!handles.has(value))handles.set(value,handles.size+1);
    return handles.get(value);
  }
  function withEdge(spec,mp){
    const edge=mp&&mp.edge;
    const key=I.edge_key(edge?handle(spec):0,edge?handle(edge):0);
    if(!key)return spec;
    if(!variants.has(key))variants.set(key,Object.assign({},spec,{edge}));
    return variants.get(key);
  }
  const leafSpecs=new Map(),needleSpecs=new Map();
  const leafSpec=o=>{
    const sun=norm(o.sun||[.4,.8,.4]);
    const q={cluster:o.cluster||6,mix:o.mix===undefined?.55:o.mix,sunK:o.sunK===undefined?.6:o.sunK,sun,seed:o.seed||29};
    const key=JSON.stringify(q);
    if(!leafSpecs.has(key))leafSpecs.set(key,{kind:'leaves',o:q});
    return leafSpecs.get(key);
  };
  const needlesSpec=o=>{
    const q={tier:num(I.tier(+(o.tier||0))),seed:o.seed||37},key=JSON.stringify(q);
    if(!needleSpecs.has(key))needleSpecs.set(key,{kind:'needles',o:q});
    return needleSpecs.get(key);
  };

  function leaves(o){
    const sun=point(norm(o.sun||[.4,.8,.4])),seed=o.seed||29;
    const {mix=.55,marks=.3,sunK=.6}=o;
    const {VIEW:view,CELL:cell}=pixel;
    function cellAt(x,y,z,ny,t,nx,nz,AA,fp,ramp,form){
      const v={x:+x,y:+y,z:+z},normal=form?point(form):{x:+nx,y:+ny,z:+nz};
      const r=ramp||o.r,px=num(I.level(+(o.px||pixel.px||.08),+(fp||0)));
      const hit=I.leaf(v,normal,+t,sun,px,+(o.cluster||6),+seed,+mix,+sunK,r.length);
      const band=num(hit.band);
      let body=r[band];
      if(view.on&&marks>0){
        const {ortho,oh,asp,tp,W:w,H:h,x,y}=view;
        const camera={axes:axes(view.R),eye:point(view.e),ortho:!!ortho,oh,asp,tp,w,h,x,y};
        if(I.marked(v,px,+(view.fp||px),+(o.mark||4),+seed,+marks,camera,pixel.LEAFM)){
          const color=r[I.adjacent(band,r.length)];
          if(color>=0)body=color;
        }
      }
      cell.body=cell.below=cell.above=cell.left=body;
      return num(hit.key);
    }
    const tex=(x,y,z,ny,t,nx,nz,AA,fp,ramp,form)=>{
      cellAt(x,y,z,ny,t,nx,nz,AA,fp,ramp,form);
      return cell.body;
    };
    return Object.assign({},o,{pat:{kind:'leaves',o},cellAt,tex});
  }

  function anchors(world){
    if(world._anchors!==undefined)return world._anchors;
    const {pats=[],pix,data}=world,detail=+(world.detail||12);
    let out=null;
    if(pix&&(pats||[]).some(p=>p&&p.edge&&p.edge.up.length+p.edge.side.length+p.edge.down.length)){
      const best=new Map();
      for(let i=0;i<world.count;i++){
        const k=pix[i*8+2]-1;
        if(k<0||k>=32||!pix[i*8])continue;
        const e=pats[k]?.edge;
        if(!e)continue;
        const v=point(data,i*16),hit=I.candidate(v,k,+(e.every||6),detail);
        const key=num(hit.key),prior=best.get(key);
        if(!prior||num(hit.d2)<num(prior.hit.d2))best.set(key,{i,k,v,hit});
      }
      const rows=new Float32Array(best.size*12);
      let at=0;
      for(const {i,k,v,hit} of best.values()){
        const row=I.anchor(v,point(pix,i*8+3),hit.center,hit.cell,k,detail,i,+pix[i*8],+pix[i*8+1]);
        rows.set(row.map(num),at);
        at+=12;
      }
      out={n:best.size,data:rows};
    }
    world._anchors=out;
    return out;
  }
  const gpu = W => {
    const kinds = new Float32Array(32),
      params = new Float32Array(32 * 16),
      ramps = new Float32Array(64 * 8),
      lens = new Float32Array(64);
    (W.ramps || []).slice(0, 64).forEach((r, k) => {
      lens[k] = I.ramp_length(r.length,!!W.rampOff?.[k]);
      for (let i = 0; i < Math.min(8, r.length); i++) ramps[k * 8 + i] = r[i];
    });
    (W.pats || []).slice(0, 32).forEach((pt, k) => {
      const o = pt.o,
        q = params.subarray(k * 16, k * 16 + 16);
      kinds[k]=I.code(typeof pt.kind==='string'?pt.kind:'');
      if (pt.kind === 'masonry') {
        q.set([
          o.stone ? o.stone[0] : 9,
          o.stone ? o.stone[1] : 5,
          o.joint === undefined ? 2 : o.joint,
          o.vary === undefined ? 0.25 : o.vary,
          o.seed || 7
        ]);
      } else if (pt.kind === 'planks') {
        q.set([o.width || 5, o.along === 'z' ? 1 : o.along === 'y' ? 2 : 0, 0, 0, o.seed || 11]);
      } else if (pt.kind === 'tiles') {
        q.set([o.tile ? o.tile[0] : 5, o.tile ? o.tile[1] : 4, 0, 0, o.seed || 13]);
      } else if (pt.kind === 'turf') {
        const fl = (o.flowers || []).slice(0, 2);
        q.set([
          o.clump || 6,
          o.tufts === undefined ? 0.7 : o.tufts,
          o.patch || 1.6,
          fl.length,
          o.seed || 23,
          o.clumps || 0,
          o.base || 0,
          o.wind === undefined ? 1 : o.wind
        ]);
        fl.forEach((f, i) => q.set([f[0], f[1], f[2] === undefined ? f[0] : f[2]], 8 + i * 3));
      } else if (pt.kind === 'water') {
        q.set([o.ripple || 7, o.ripples === undefined ? 0.35 : o.ripples, o.twinkle || 0.6, 0, o.seed || 19]);
      } else if (pt.kind === 'needles') {
        q.set([(o.tier || 0) + 1, o.marks === undefined ? 0.45 : o.marks, o.mark || 4, 0, o.seed || 37]);
      } else if (pt.kind === 'rock') {
        q.set([o.mark || 5, o.marks === undefined ? 0.3 : o.marks, 0, 0, o.seed || 41]);
      } else if (pt.kind === 'thatch') {
        q.set([o.course || 5, o.bundle || 2, o.droop === undefined ? 2 : o.droop, 0, o.seed || 31]);
      } else if (pt.kind === 'leaves') {
        q.set([
          o.cluster || 6,
          o.mix === undefined ? 0.55 : o.mix,
          o.sunK === undefined ? 0.6 : o.sunK,
          o.marks === undefined ? 0.3 : o.marks,
          o.seed || 29,
          o.sun[0],
          o.sun[1],
          o.sun[2],
          o.mark || 4
        ]);
      } else if (pt.kind === 'lawn') {
        const fl = (o.flowers || []).slice(0, 3);
        q.set([o.tufts === undefined ? 0.22 : o.tufts, o.cell || 6, o.patch || 1.6, fl.length, o.seed || 17]);
        fl.forEach((f, i) => q.set([f[0], f[1], f[2] === undefined ? f[0] : f[2]], 5 + i * 3));
      }
    });
    return { kinds, params, ramps, lens };
  };
  const list = (v, seed) => (!v ? [] : typeof v === 'string' ? load('KIT.sprite.set')(v,{seed}) : Array.isArray(v) ? v : [v]);
  // a pattern-less material, so a plain ramp can carry edge sprites (and anything else a pattern carries)
  const spec = (kind, o) => ({
    kind,
    o: JSON.parse(JSON.stringify(o, (k, v) => (typeof v === 'function' || k === 'px' || k === 'fl' ? undefined : v)))
  });
  const edge = (mat, o) => {
    o = o || {};
    // (a material with no pattern gets a plain one, which only carries the sprites: it is coloured as it was)
    const base = mat.pat ? mat : Object.assign({}, mat, { pat: spec('plain', {}) }),
      edge = {
        up: list(o.up, o.seed),
        side: list(o.side, o.seed),
        down: list(o.down, o.seed),
        every: o.every || 6,
        share: o.share === undefined ? 0.7 : o.share,
        seed: o.seed || 1
      };
    for (const s of edge.up.concat(edge.side, edge.down))
      if (!s || !s.cells || !I.valid_sprite(+s.w,+s.h))
        throw new Error('K.pixel.edge: a sprite is not one K.sprite made');
    return Object.assign({}, base, { pat: Object.assign({}, base.pat, { edge }) });
  };
  const edgeTable = W => {
    const pats = (W.pats || []).slice(0, 32),
      sprites = [],
      ix = new Map(),
      per = new Float32Array(32 * 8);
    // (each list is one run in the table; a list used by two materials is there once)
    const add = arr => {
      if (!arr.length) return [0, 0];
      const key = JSON.stringify(arr);
      if (!ix.has(key)) {
        if (!I.fits(sprites.length,arr.length)) return [0, 0];
        ix.set(key, sprites.length);
        sprites.push(...arr);
      }
      return [ix.get(key), arr.length];
    };
    let any = false;
    pats.forEach((pt, k) => {
      const e = pt && pt.edge;
      if (!e) return;
      const u = add(e.up || []),
        s = add(e.side || []),
        d = add(e.down || []);
      per.set(I.edge_table(...u,...s,...d,+(e.every||6),e.share===undefined?.7:+e.share).map(num),k*8);
      if (u[1] + s[1] + d[1]) any = true;
    });
    return { any, per, sprites: sprites.slice(0, 64) };
  };

  for(const [key,fn] of Object.entries({leafSpec,needlesSpec,leaves,anchors,gpu,edge,edgeTable,withEdge}))
    provide('KIT.pixel.'+key,fn);
}
