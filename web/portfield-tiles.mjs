import {freeze} from './portfield-data.mjs';
import {hash} from './portfield-sample.mjs';
const names=['north','east','south','west'];
const limit=(n,min,max)=>Number.isSafeInteger(n)&&n>=min&&n<=max;
const socket=s=>s===null||typeof s==='string'||typeof s==='boolean'||Number.isFinite(s);
const scalar=s=>socket(s)&&(typeof s!=='string'||s.length<=120);
const same=(a,b)=>a===b;

export function installTiles({ink,provide}){
  const T=ink('portfield_tiles'),S=ink('portfield_solver'),random=ink('portfield_sample');
  const sets=new WeakMap();
  function intern(){
    const values=new Map();
    return value=>{
      if(!values.has(value))values.set(value,values.size+1);
      return values.get(value);
    };
  }
  function pack(tiles,code){
    return tiles.map(({weight,sockets})=>({weight,sockets:names.map(key=>code(sockets[key]))}));
  }
  function compile(input, { matches = same } = {}) {
    if (!Array.isArray(input) || !limit(input.length, 1, 256) || typeof matches !== 'function')
      throw new Error('Tiling needs between one and 256 tile definitions');
    const indices = new Map(),
      tiles = [];
    for (const [i, tile] of input.entries()) {
      if (
        typeof tile?.id !== 'string' || tile.id.length < 1 || tile.id.length > 120 || indices.has(tile.id) ||
        (tile.sockets !== undefined && (!tile.sockets || typeof tile.sockets !== 'object' || Array.isArray(tile.sockets) ||
          Object.keys(tile.sockets).some(key => !names.includes(key) || !socket(tile.sockets[key]))))
      ) throw new Error('Tiles need unique IDs and valid directional sockets');
      const weight = tile.weight ?? 1;
      if (!Number.isFinite(weight) || weight < 1e-9 || weight > 1e9) throw new Error('Tile weights must be finite and positive');
      const sockets = Object.fromEntries(names.map(key => [key, tile.sockets?.[key] ?? null]));
      tiles.push({ id: tile.id, weight, sockets });
      indices.set(tile.id, i);
    }
    const code=intern();
    const custom=matches===same?[]:names.map((key,d)=>tiles.map(a=>tiles.map(b=>
      !!matches(a.sockets[key],b.sockets[names[(d+2)%4]],key))));
    const lib=T.compile(pack(tiles,code),custom);
    const model=Object.freeze({tiles:freeze(tiles)});
    sets.set(model,{indices,lib,code});
    return model;
  }

  function solve(model, {
    width, height, seed = 0, mask, wrap = false, boundary = {},
    pins = [], ports = [], maxCells = 16000, maxWork = 2500000, maxBacktracks = 2000
  } = {}) {
    const library = sets.get(model);
    if (
      !library || !limit(width, 1, 65536) || !limit(height, 1, 65536) || !limit(maxCells, 1, 65536) ||
      width * height > maxCells || !Number.isSafeInteger(seed) ||
      (mask !== undefined && typeof mask !== 'function') ||
      !(typeof wrap === 'boolean' || (Array.isArray(wrap) && wrap.length === 2 && wrap.every(value => typeof value === 'boolean'))) ||
      !boundary || typeof boundary !== 'object' || Array.isArray(boundary) ||
      Object.keys(boundary).some(key => !names.includes(key) || !socket(boundary[key])) ||
      !Array.isArray(pins) || pins.length > 4 * maxCells || !Array.isArray(ports) || ports.length > 8 * maxCells ||
      !limit(maxWork, 1, 30000000) || !limit(maxBacktracks, 0, 100000)
    ) throw new Error('Invalid tiling model, grid, constraints or work limits');

    const {indices,lib,code}=library;
    const position=i=>T.location(i,width);
    const active=Array.from({length:width*height},(_,i)=>{
      if(!mask)return true;
      const {x,z}=position(i);
      return !!mask(x,z);
    });
    const [wrapX,wrapZ]=Array.isArray(wrap)?wrap:[wrap,wrap];
    const grid={w:width,h:height,wrapX,wrapZ,active,seed:seed>>>0,key:hash(random,'socket-tiling',seed),
      boundary:names.map(name=>Object.hasOwn(boundary,name)?code(boundary[name]):0),limit:maxWork,back:maxBacktracks};
    function rule(spec,port){
      const data={cell:0,tiles:[],direction:4,socket:0,error:0};
      if(!limit(spec?.x,0,width-1)||!limit(spec?.z,0,height-1))return {...data,error:5};
      data.cell=T.index(spec.x,spec.z,0,0,width);
      if(!active[data.cell])return {...data,error:5};
      if(port){
        if(!names.includes(spec.direction)||!socket(spec.socket))return {...data,error:7};
        return {...data,direction:names.indexOf(spec.direction),socket:code(spec.socket)};
      }
      const allowed=spec.tiles??[spec.tile];
      if(!Array.isArray(allowed)||!limit(allowed.length,1,model.tiles.length)||allowed.some(id=>!indices.has(id)))return {...data,error:6};
      return {...data,tiles:allowed.flatMap(id=>[indices.get(id)])};
    }
    const rules=Array.from(pins,p=>rule(p,false)).concat(Array.from(ports,p=>rule(p,true)));
    const out=S.solve(lib,grid,rules);
    const {status,checks,decisions,backtracks}=out;
    if(status===5)throw new Error('Tiling pins and ports need an active grid cell');
    if(status===6)throw new Error('Tiling pins must name tiles in the model');
    if(status===7)throw new Error('Tiling ports need a direction and socket');
    const work=Object.freeze({decisions,backtracks,checks});
    const result=(status,extra)=>Object.freeze({status,width,height,...extra,work});
    if(status===4)return result('budget',{reason:'work'});
    if(status===2||status===3){
      const conflict=position(out.conflict);
      if(out.dir<4)conflict.direction=names[out.dir];
      return status===2?result('contradiction',{conflict}):result('budget',{reason:'backtracks',conflict});
    }
    if(status!==1)throw new Error('Tiling solver did not converge');
    const tiles=Object.freeze(out.ids.map(id=>model.tiles[id]?.id??null));
    return result('ok',{tiles,at:(x,z)=>limit(x,0,width-1)&&limit(z,0,height-1)?tiles[T.index(x,z,0,0,width)]:null});
  }
  function wang(model, { width, height, origin = [0, 0], labels, seed = 0, maxCells = 16000 } = {}) {
    if (
      !Array.isArray(model?.tiles) || !limit(width, 1, 65536) || !limit(height, 1, 65536) ||
      !limit(maxCells, 1, 65536) || width * height > maxCells ||
      !Array.isArray(origin) || origin.length !== 2 || !origin.every(n => limit(n, -1e9, 1e9)) ||
      !Array.isArray(labels) || !limit(labels.length, 1, 32) || !labels.every(scalar) || new Set(labels).size !== labels.length ||
      !Number.isSafeInteger(seed)
    ) throw new Error('Wang tiling needs a tile model, bounded region and distinct edge labels');
    const code=intern(),ids=labels.map(code),tiles=pack(model.tiles,code);
    const out=T.wang(tiles,{width,height,x:origin[0],z:origin[1],labels:ids,seed:seed>>>0});
    if(!out.ok){
      const sockets=Object.fromEntries(names.map((key,d)=>[key,labels[ids.indexOf(out.sockets[d])]]));
      return freeze({status:'missing',width,height,conflict:{x:out.x,z:out.z,sockets}});
    }
    const assigned=Object.freeze(out.ids.map(i=>model.tiles[i].id));
    return Object.freeze({status:'ok',width,height,origin:Object.freeze(origin.slice()),tiles:assigned,
      at:(x,z)=>limit(x,origin[0],origin[0]+width-1)&&limit(z,origin[1],origin[1]+height-1)?
        assigned[T.index(x,z,...origin,width)]:null});
  }
  const learned=new WeakMap(),patterns=ink('portfield_pattern');
  function learn(input, { size = 2, periodic = false, symmetry = false, maxPatterns = 256 } = {}) {
    if (!Array.isArray(input) || !limit(input.length, 1, 256) || !limit(size, 2, 5) ||
      typeof periodic !== 'boolean' || typeof symmetry !== 'boolean' || !limit(maxPatterns, 1, 256))
      throw new Error('Invalid swatch dimensions, overlap size or pattern budget');
    const rows = input.map(row => typeof row === 'string' ? [...row] : row),
      height = rows.length,
      width = rows[0]?.length;
    if (
      !limit(width, 1, 256) || (!periodic && (width < size || height < size)) ||
      rows.some(row => !Array.isArray(row) || row.length !== width || !row.every(scalar))
    ) throw new Error('Swatch rows must use equally sized arrays of finite primitive values');

    const labels=[],codes=new Map();
    function encode(value){
      if(!codes.has(value))codes.set(value,labels.push(value));
      return codes.get(value);
    }
    const data=rows.map(row=>Array.from(row,encode));
    const entries=patterns.learn({data,width,height,size,maximum:maxPatterns,symmetry},periodic);
    if(!entries.length)throw new Error('Swatch exceeds its distinct pattern budget');
    const definitions=freeze(entries.map(({patch,weight},i)=>({id:'pattern-'+i,weight,
      patch:patch.map(row=>row.map(id=>labels[id-1]))})));
    const model=compile(entries.map(({weight,sockets},i)=>({id:definitions[i].id,weight,
      sockets:Object.fromEntries(names.map((name,d)=>[name,JSON.stringify(sockets[d])]))})));
    const bank=Object.freeze({size,patterns:definitions});
    learned.set(bank,{model,entries,codes,labels,byId:new Map(definitions.map((row,i)=>[row.id,i]))});
    return bank;
  }
  function overlap(bank, {
    width, height, wrap = false, pins = [], seed, maxCells, maxWork, maxBacktracks
  } = {}) {
    const state = learned.get(bank);
    if (
      !state || !limit(width, 1, 65536) || !limit(height, 1, 65536) || width * height > 65536 ||
      !(typeof wrap === 'boolean' || (Array.isArray(wrap) && wrap.length === 2 && wrap.every(value => typeof value === 'boolean'))) ||
      !Array.isArray(pins) || pins.length > 4 * width * height
    ) throw new Error('Overlapping synthesis needs a learned swatch, bounded output and valid pins');
    const axes=Array.isArray(wrap)?wrap:[wrap,wrap];
    const grid=patterns.extent(width,height,bank.size,...axes);
    if(!grid.width||!grid.height)throw new Error('Unwrapped overlapping output must be at least the pattern size');
    const requests=pins.map(pin=>{
      if(!limit(pin?.x,0,width-1)||!limit(pin?.z,0,height-1)||!scalar(pin?.value))
        throw new Error('Overlapping pins need an output coordinate and a swatch value');
      return {x:pin.x,z:pin.z,value:state.codes.get(pin.value)??0};
    });
    const anchors=patterns.anchors(requests,grid,state.entries).map(({x,z,tiles},i)=>({
      x,z,tiles:tiles.map(id=>bank.patterns[id].id),original:pins[i]}));
    const unsupported = anchors.find(pin => !pin.tiles.length);
    if (unsupported)
      return Object.freeze({
        status: 'contradiction', width, height,
        conflict: Object.freeze({ x: unsupported.original.x, z: unsupported.original.z }),
        work: Object.freeze({ decisions: 0, backtracks: 0, checks: 0 })
      });
    const result = solve(state.model, { ...grid, wrap, seed, maxCells, maxWork, maxBacktracks, pins: anchors });
    if (result.status !== 'ok') return Object.freeze({ ...result, width, height });
    const ids=result.tiles.map(id=>state.byId.get(id));
    const values=Object.freeze(patterns.reconstruct(width,height,grid,state.entries,ids).map(code=>state.labels[code-1]));
    return Object.freeze({status:'ok',width,height,values,patterns:result.tiles,work:result.work,
      at:(x,z)=>limit(x,0,width-1)&&limit(z,0,height-1)?values[T.index(x,z,0,0,width)]:undefined});
  }

  function refine(coarse, model, { size = 2, template, pins = [], mask, maxCells = 16000, ...options } = {}) {
    if (
      coarse?.status !== 'ok' || !limit(coarse.width, 1, 65536) || !limit(coarse.height, 1, 65536) ||
      !Array.isArray(coarse.tiles) || coarse.tiles.length !== coarse.width * coarse.height ||
      !limit(size, 2, 32) || typeof template !== 'function' ||
      !limit(maxCells, 1, 65536) || coarse.tiles.length * size * size > maxCells ||
      !Array.isArray(pins) || (mask !== undefined && typeof mask !== 'function')
    ) throw new Error('Hierarchical tiling needs a coarse placement, bounded size and a fine template callback');
    const {width,height}=patterns.expanded(coarse.width,coarse.height,size);
    const active=(x,z)=>coarse.tiles[patterns.parent(x,z,coarse.width,size)]!==null&&(!mask||mask(x,z));
    const constraints=pins.slice();
    for(const [index,id] of coarse.tiles.entries()){
      if(id===null)continue;
      const block=patterns.block(index,coarse.width);
      const pattern=template(id,block.x,block.z);
      if(pattern==null)continue;
      if(!Array.isArray(pattern)||pattern.length!==size*size)
        throw new Error('Each fine template needs one entry per sample in its block');
      const points=patterns.fine(block,size);
      for(const [i,entry] of pattern.entries()){
        if(entry==null)continue;
        const {x,z}=points[i];
        if(active(x,z))constraints.push(typeof entry==='string'?{x,z,tile:entry}:{x,z,tiles:entry});
      }
    }
    return solve(model,{...options,width,height,maxCells,pins:constraints,mask:active});
  }
  function tiles(definitions,{mode='solve',seed=0,...options}={}){
    if(!['solve','wang'].includes(mode))throw new RangeError('Tile mode needs solve or wang');
    const {at,...result}=(mode==='solve'?solve:wang)(compile(definitions),{width:8,height:8,...options,seed});
    return result;
  }
  for(const [key,fn] of Object.entries({compile,solve,wang,learn,overlap,refine}))provide('KIT.procedural.tiles.'+key,fn);
  provide('KIT.procedural.generator.tiles',tiles);
  provide('KIT.procedural.generator.operations.proc%2Etiles.run',({definitions,options},{seed})=>
    ({value:tiles(definitions,{seed,...options})}));
}
