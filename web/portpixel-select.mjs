export function installSelections({ink,provide,load}){
  const I=ink('portpixel_select');
  const grid=(width,height)=>({width,height});
  const fields = (value, keys) => value && Object.getPrototypeOf(value) === Object.prototype &&
    Object.keys(value).every(key => keys.includes(key));
  const integer = (value,min,max) => Number.isSafeInteger(value) && value >= min && value <= max;
  const types = new Map([
    ['rectangle',['rect']],['ellipse',['rect']],['lasso',['points']],['polygon',['points']],
    ['wand',['at','tolerance','connected']]
  ]);
  const semanticTypes = new Map([
    ['swatch',['id','at']],['binding',['id','scope']],['object',['id','at']],['part',['id','at','object','entity']],
    ['material',['id','at']],['depth',['range']],['channel',['channel','destination','component','range']]
  ]);
  const label = value => typeof value === 'string' && value.trim().length > 0;
  const bindingScopes = Object.freeze(['visible','isolated-part','through-layers']);
  const mergeTypes = ['combine','subtract','intersect'];
  const modifyTypes = new Map([
    ['invert',[]],['grow',['amount']],['shrink',['amount']],['outline',['amount','side']]
  ]);

  function gridSize(width,height,large) {
    const size=typeof width==='number'&&typeof height==='number'&&I.grid(width,height,!!large);
    if (!size)
      throw new RangeError(large ? 'Selection exceeds the material canvas budget' : 'Pixel selections need a canvas from 1 to 512 pixels on each axis');
    return size;
  }

  function contains(width,height,value){
    return Array.isArray(value)&&value.length===2&&Array.from(value).every(Number.isSafeInteger)&&I.contains(+width,+height,...value);
  }
  function fromPixels(width,height,pixels,large=false){
    const count=gridSize(width,height,large);
    if(!Array.isArray(pixels)||pixels.length>count)throw new TypeError('A pixel mask needs a list of native coordinates');
    const values=I.literal(grid(width,height),Array.from(pixels,p=>Array.isArray(p)&&p.length===2&&Array.from(p).every(Number.isSafeInteger)?p:[]));
    if(values[0]===2)throw new RangeError('A selection pixel is outside the native grid');
    if(values[0]===3)throw new RangeError('A selection mask repeats a pixel');
    return Uint8Array.from(values);
  }
  function mask(width,height,query,read,recall,matches,intent,large = false) {
    const size = gridSize(width,height,large);
    let remaining = 32;
    function evaluate(query) {
      if (--remaining < 0) throw new RangeError('A selection query supports at most 32 operations');
      const type = query?.type;
      if (type === 'recall') {
        if (!fields(query,['type','id']) || typeof query.id !== 'string' || typeof recall !== 'function')
          throw new TypeError('Recall needs a saved selection ID');
        return fromPixels(width,height,recall(query.id),large);
      }
      if (type === 'pixels') {
        if (!fields(query,['type','pixels'])) throw new TypeError('A literal selection needs native pixels');
        return fromPixels(width,height,query.pixels,large);
      }
      if (mergeTypes.includes(type)) {
        if (!fields(query,['type','base','with'])) throw new TypeError('Combine, subtract and intersect need base and with masks');
        return combine(type,evaluate(query.base),evaluate(query.with));
      }
      if (modifyTypes.has(type)) {
        const { source,...operation } = query;
        if (!fields(query,['type','source',...modifyTypes.get(type)]))
          throw new TypeError('A selection modifier needs a source mask and valid options');
        return modify(width,height,evaluate(source),operation,large);
      }
      if (type === 'cluster') {
        if (!fields(query,['type','at','source','connectivity']) || !contains(width,height,query.at) ||
            query.connectivity !== undefined && ![4,8].includes(query.connectivity))
          throw new TypeError('A cluster needs a native seed and optional 4 or 8 connectivity');
        const source = evaluate(query.source === undefined ? { type:'swatch',at:query.at } : query.source);
        return Uint8Array.from(I.cluster(grid(width,height),Array.from(source),...query.at,query.connectivity===8));
      }
      if (semanticTypes.has(type)) {
        validateMeaning(width,height,query);
        if (typeof matches !== 'function') throw new TypeError('A semantic selection needs a source for '+type);
        const match = matches(query);
        const result = new Uint8Array(width*height);
        for (let p = 0; p < result.length; p++) result[p] = Number(Boolean(match(p)));
        return result;
      }
      const resolved = intent?.(query);
      if (resolved) {
        requireMask(resolved,size);
        return resolved;
      }
      const keys = types.get(type);
      if (!keys || !fields(query,['type',...keys]))
        throw new TypeError('Choose a rectangle, ellipse, lasso, polygon, wand or selection operation');
      return toolMask(width,height,query,read);
    }
    return evaluate(query);
  }

  function validateMeaning(width,height,query) {
    const { type,id,at,range,channel,destination,component,object,entity,scope } = query;
    if (!fields(query,['type',...semanticTypes.get(type)])) throw new TypeError('Unknown '+type+' selection field');
    if (type === 'binding') {
      if (!label(id) || scope !== undefined && !bindingScopes.includes(scope))
        throw new TypeError('Choose a scene binding ID and selection scope visible, isolated-part, or through-layers');
      return;
    }
    if (type === 'depth' || type === 'channel') {
      if (!Array.isArray(range) || range.length !== 2 || !Number.isFinite(range[0]) ||
          !Number.isFinite(range[1]) || range[0] > range[1])
        throw new RangeError('A '+type+' selection needs an inclusive finite [min, max] range');
      if (type === 'channel' && ((channel === undefined) === (destination === undefined) ||
          !label(channel ?? destination) || component !== undefined && (!integer(component,0,3) || destination !== undefined)))
        throw new TypeError('Choose a render channel or a bound material destination and optional render component');
      return;
    }
    if ((id === undefined) === (at === undefined) ||
        (id !== undefined ? !label(id) : !contains(width,height,at)) ||
        (object !== undefined && !label(object)) || (entity !== undefined && !label(entity)))
      throw new TypeError('Choose a '+type+' ID or a native seed pixel and optional part scope');
  }

  function swatch(width,query,slots,alpha,ids){
    const visible=p=>I.visible(slots[p]??-1,alpha?.[p]??255);
    const slot=query.at?visible(I.index(width,...query.at)):ids?.indexOf(query.id)??-1;
    return p=>slot>=0&&visible(p)===slot;
  }
  function requireMask(value,size) {
    if (!(value instanceof Uint8Array) || value.length !== size)
      throw new TypeError('A selection mask must match the native grid');
  }

  function combine(type,base,operand) {
    if (!mergeTypes.includes(type) || !(base instanceof Uint8Array))
      throw new TypeError('Choose combine, subtract or intersect for two selection masks');
    requireMask(operand,base.length);
    const out=new Uint8Array(base.length);
    for(let i=0;i<base.length;i+=8192)out.set(I.merge(Array.from(base.subarray(i,i+8192)),Array.from(operand.subarray(i,i+8192)),type),i);
    return out;
  }
  function modify(width,height,mask,operation,large = false) {
    requireMask(mask,gridSize(width,height,large));
    const keys = modifyTypes.get(operation?.type);
    if (!keys || !fields(operation,['type',...keys]))
      throw new TypeError('Choose invert, grow, shrink or outline for the selection');
    const { type,amount = 1,side = 'inside' } = operation;
    if (type!=='invert'&&(!integer(amount,1,512) || !['inside','outside','both'].includes(side)))
      throw new RangeError('Selection radius must be 1–512 pixels and outline side must be inside, outside or both');
    return Uint8Array.from(I.modify(grid(width,height),Array.from(mask),type,amount,side));
  }

  function toolMask(width,height,query,read) {
    const {type}=query;
    const point = value => contains(width,height,value);

    if (type === 'rectangle' || type === 'ellipse') {
      const { rect } = query;
      if (!Array.isArray(rect) || rect.length !== 4 || !point(rect.slice(0,2)) ||
          !integer(rect[2],1,width-rect[0]) || !integer(rect[3],1,height-rect[1]))
        throw new RangeError('A marquee needs an in-bounds [x, y, width, height] rectangle');
      return Uint8Array.from(I.marquee(grid(width,height),...rect,type==='ellipse'));
    } else if (type === 'wand') {
      const { at,tolerance = 0,connected = true } = query;
      if (!point(at) || !integer(tolerance,0,255) || typeof connected !== 'boolean' || typeof read !== 'function')
        throw new TypeError('A wand needs a native seed, a tolerance from 0 to 255, and an optional connected flag');
      const seed=read(I.index(width,...at));
      const matches=p=>I.wand(+read(p),+seed,tolerance);
      if(connected){
        const positions=load('KIT.pixelPaintTools.region')(width,height,at,matches);
        return Uint8Array.from(I.sites(width*height,Array.from(positions)));
      }
      return Uint8Array.from({length:width*height},(_,p)=>matches(p));
    } else {
      const { points } = query;
      const polygon = type === 'polygon';
      if (!Array.isArray(points) || !integer(points.length,polygon ? 3 : 1,polygon ? 128 : 4096) ||
          !Array.from(points).every(point))
        throw new RangeError('A lasso needs 1–4096 native points or a polygon needs 3–128 native vertices');
      return Uint8Array.from(I.lasso(grid(width,height),points));
    }
  }
  function pixels(width,mask){
    const out=[];
    for(let i=0;i<mask.length;i+=8192)
      out.push(...I.pixels(width,Array.from(mask.slice(i,i+8192),v=>v?1:0),i));
    return out;
  }
  for(const [name,fn] of Object.entries({contains,fromPixels,pixels,combine,modify,swatch,mask}))
    provide('KIT.pixelSelections.'+name,fn,{partial:name==='mask'});
}
