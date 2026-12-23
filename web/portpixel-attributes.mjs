import {view} from './portpixel-rows.mjs';
import {validPalette as paletteType} from './portpixel-values.mjs';
const int=(v,a,b)=>Number.isSafeInteger(v)&&v>=a&&v<=b;
const tuple=(v,n,test=Number.isFinite)=>Array.isArray(v)&&v.length===n&&Array.from(v).every(test);
const record=v=>v!=null&&typeof v==='object'&&[Object.prototype,null].includes(Object.getPrototypeOf(v));
export function installAttributes({ink,load,provide},{channel}){
  const I=ink('portpixel_attributes');
  function compile(source, palette, { tileSize = 8, defaults = { ink: 1, paper: 0 }, cells = [] } = {}) {
    const { width, height, data, channels = data.length / (width * height), pivot } = view(source);
    if (channels !== 1 || !data.every(bit => bit === 0 || bit === 1))
      throw new RangeError('Tile attributes need a one-channel bitmap of 0 (paper) and 1 (ink)');
    if (pivot !== undefined && !tuple(pivot, 2)) throw new TypeError('Bitmap pivot needs two finite coordinates');
    const bitmap = Uint8Array.from(data), anchor = pivot?.slice();
    const [tileWidth, tileHeight] = Array.isArray(tileSize) && tileSize.length === 2 ? tileSize : [tileSize, tileSize];
    if (![tileWidth, tileHeight].every(size => int(size, 1, 8192)))
      throw new RangeError('Tile size needs positive integer pixel dimensions');
    if (!paletteType(palette)) throw new TypeError('Tile attributes need an indexed palette');
    const parse=load('KIT.procedural.materials.perceptual.parse');
    const swatches=I.palette(Array.from(palette.palette??palette,c=>parse(c)));
    const colors=[[],[],...swatches];
    const roles={...palette.roles};
    const g=I.grid(width,height,tileWidth,tileHeight),{cols,rows}=g;
    const slot = value => typeof value === 'string' && Object.hasOwn(roles, value) ? roles[value] : value;
    const index = value => {
      if (!tuple(value, 2, Number.isSafeInteger) || !int(value[0], 0, cols - 1) || !int(value[1], 0, rows - 1))
        throw new RangeError('Tile coordinate is outside the attribute map');
      return I.index(g,...value);
    };

    function attributes(input, { partial = false, priority = 0 } = {}) {
      if (!record(input) || Object.keys(input).some(key => !['ink', 'paper', 'priority'].includes(key)))
        throw new TypeError('Expected tile ink and paper attributes');
      const result = {};
      for (const key of ['ink', 'paper']) {
        if (partial && !Object.hasOwn(input, key)) continue;
        const value = input[key];
        if (value !== null && !int(slot(value), 0, swatches.length - 1))
          throw new RangeError('Tile ' + key + ' must be a palette slot, role, or null');
        result[key] = value;
      }
      result.priority = priority;
      if (!Number.isFinite(result.priority)) throw new RangeError('Tile priority must be finite');
      return Object.freeze(result);
    }

    const base = attributes(defaults, { priority: defaults?.priority ?? 0 });
    function edit(map, changes) {
      if (!Array.isArray(changes)) throw new TypeError('Tile paint needs an array of cell edits');
      const next = new Map(map);
      for (const change of changes) {
        const id = index(change?.cell), paint = change.attributes;
        if (paint === null) next.delete(id);
        else {
          const current = next.get(id) ?? base;
          const patch = attributes(paint, { partial: true, priority: paint?.priority ?? current.priority });
          next.set(id, Object.freeze({ ...current, ...patch }));
        }
      }
      return next;
    }

    function hit(write) {
      const { cells, rect, mask, at = [0, 0], channel: maskChannel, threshold = 1 } = write;
      if (Number(cells !== undefined) + Number(rect !== undefined) + Number(mask !== undefined) !== 1)
        throw new TypeError('A tile write needs exactly one footprint: cells, rect, or mask');
      if (cells !== undefined) {
        if (!Array.isArray(cells)) throw new TypeError('Tile write cells need an array of coordinates');
        return Array.from(cells,index);
      }

      let bounds = rect, samples;
      if (mask !== undefined) {
        if (!tuple(at, 2, Number.isSafeInteger) || !Number.isFinite(threshold))
          throw new TypeError('Tile coverage needs an integer pixel origin and a finite threshold');
        const { width, height } = view(mask);
        bounds = [...at, width, height];
        samples = channel(mask, maskChannel);
      }
      if (!tuple(bounds, 4, Number.isSafeInteger) || bounds[2] <= 0 || bounds[3] <= 0 ||
          !Number.isSafeInteger(bounds[0] + bounds[2]) || !Number.isSafeInteger(bounds[1] + bounds[3]))
        throw new RangeError('Tile footprint needs an integer pixel rectangle with positive size');
      const [x, y, w, h] = bounds;
      return I.hit(g,{x,y,w,h,threshold:samples?threshold:0},Array.from(samples??[]));
    }
    // Reserve zero for an absent attribute and one for transparent paint.
    const resolve=v=>v===undefined?0:v===null?1:slot(v)+2;
    const encode=({ink,paper,priority})=>({ink:resolve(ink),paper:resolve(paper),priority});
    function surface(map) {
      function frame({ writes = [] } = {}) {
        if (!Array.isArray(writes)) throw new TypeError('Tile attribute writes need an ordered array');
        const candidates=[],commands=[];
        for (const write of writes) {
          if (!record(write) || write.id !== undefined && (typeof write.id !== 'string' || !write.id.length))
            throw new TypeError('Tile attribute writes need records with optional nonempty string IDs');
          const patch = attributes(write.attributes, { partial: true, priority: write.priority ?? 1 });
          if (Object.keys(patch).length < 2) throw new TypeError('Tile writes must set ink or paper');
          candidates.push({patch,id:write.id??null});
          commands.push({ids:hit(write),paint:encode(patch)});
        }
        const cells=Array.from(map,([id,paint])=>({id,paint:encode(paint)}));
        const {indices,inks,papers}=I.resolve(g,encode(base),cells,commands);
        const rgba=new Uint8Array(bitmap.length*4);
        const step=Math.max(1,Math.floor(8192/width));
        for(let y=0;y<height;y+=step){
          const lo=Math.floor(y/tileHeight)*cols,hi=Math.ceil((y+step)/tileHeight)*cols;
          const bits=Array.from(bitmap.subarray(y*width,(y+step)*width));
          rgba.set(I.render(g,y,bits,inks.slice(lo,hi),papers.slice(lo,hi),colors),y*width*4);
        }
        const value = { width, height, channels: 4, data: rgba, ...(anchor && { pivot: anchor.slice() }) };
        function inspect(cell) {
          const id = index(cell), painted = map.get(id) ?? base, winner = candidates[indices[id]-1];
          return { painted, attributes: { ...painted, ...winner?.patch }, winner: winner?.id ?? null, overridden: !!winner };
        }
        return { value, inspect };
      }

      return Object.freeze({
        width, height, cols, rows, tileSize: Object.freeze([tileWidth, tileHeight]), defaults: base,
        paint: changes => surface(edit(map, changes)),
        tileMap:()=>I.cells(g,[...map.keys()]).map(cell=>({cell,attributes:map.get(index(cell))})),
        frame
      });
    }
    return surface(edit(undefined, cells));
  }

  const prefix='KIT.procedural.pixelEffects.';
  provide(prefix+'tileAttributes.compile',compile);
  provide(prefix+'operations.fx%2EtileAttributes.run',({source,palette,writes,options})=>
    ({value:compile(source,palette,options).frame({writes}).value}));
}
