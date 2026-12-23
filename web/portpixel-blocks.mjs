import {view} from './portpixel-rows.mjs';
const record=v=>v!=null&&typeof v==='object'&&[Object.prototype,null].includes(Object.getPrototypeOf(v));
const int=(v,min,max)=>Number.isSafeInteger(v)&&v>=min&&v<=max;
const tuple=(v,n,test=Number.isFinite)=>Array.isArray(v)&&v.length===n&&Array.from(v).every(test);

export function installBlocks({ink,provide},{channel}){
  const I=ink('portpixel_blocks');
  const isByte = data => data instanceof Uint8Array || data instanceof Uint8ClampedArray;
  const coordinates = value => int(value, -2147483648, 2147483647);

  function blockSubstitute(source, {blocks = [], banks = {}, mask, maskChannel = 'luma', maskThreshold = 128} = {}) {
    const {width, height, data, pivot} = view(source);
    if (pivot !== undefined && !tuple(pivot, 2)) throw new TypeError('Raster pivot needs two finite coordinates');
    if (!record(banks) || !Array.isArray(blocks) || blocks.length > 4096 || !Number.isFinite(maskThreshold))
      throw new RangeError('Block substitutions need named banks, up to 4096 blocks, and a finite mask threshold');
    if (mask !== undefined && (mask?.width !== width || mask?.height !== height))
      throw new RangeError('Block substitution mask must align to the source');
    const gate = mask === undefined ? null : channel(mask, maskChannel);
    const channels = source.channels ?? data.length / (width * height);
    const original = {width, height, data: ArrayBuffer.isView(data) ? data : Float64Array.from(data)};
    const donors = new Map();
    let visits = 0, bytes = isByte(data);

    function donorFor(name) {
      if (name === undefined) return original;
      if (typeof name !== 'string' || !name.length || !Object.hasOwn(banks, name))
        throw new RangeError('Unknown block substitution bank ' + String(name));
      if (!donors.has(name)) {
        const bank = view(banks[name]);
        if ((bank.channels ?? bank.data.length / (bank.width * bank.height)) !== channels)
          throw new RangeError('Block substitution bank needs matching channel counts');
        donors.set(name, {width: bank.width, height: bank.height,
          data: ArrayBuffer.isView(bank.data) ? bank.data : Float64Array.from(bank.data)});
      }
      return donors.get(name);
    }

    const placements = [];
    for (const block of blocks) {
      if (!record(block) || !tuple(block.rect, 4, coordinates))
        throw new TypeError('Block substitution needs an integer rectangle');
      const [x, y, w, h] = block.rect;
      const {from = [x, y], bank} = block;
      if (!tuple(from, 2, coordinates) || w <= 0 || h <= 0)
        throw new RangeError('Block substitution needs a positive size and integer source origin');
      const donor = donorFor(bank);
      const plan=I.place(block.rect,from,width,height,donor.width,donor.height,visits,bytes,isByte(donor.data));
      if(plan.visits>64e6)throw new RangeError('Block substitution exceeds its pixel visit budget');
      visits=plan.visits;
      bytes=plan.bytes;
      if(plan.rows)placements.push({plan,donor});
    }

    const result=bytes?Uint8Array.from(data):Float64Array.from(data);
    const replaced=new Uint8Array(width*height);
    for(const {plan,donor} of placements){
      for(const row of I.rows(plan,width,donor.width)){
        const values=gate?Array.from(gate.subarray(row.dst,row.dst+row.cols)):[];
        for(const {a,b,dst,start,end} of I.spans(row,channels,values,maskThreshold)){
          result.set(donor.data.subarray(a,b),dst);
          replaced.fill(255,start,end);
        }
      }
    }
    return {value:{width,height,channels,data:result,...(pivot!==undefined&&{pivot:[...pivot]})},
      mask:{width,height,channels:1,data:replaced}};
  }
  const prefix='KIT.procedural.pixelEffects.';
  provide(prefix+'blockSubstitute',blockSubstitute);
  provide(prefix+'operations.fx%2EblockSubstitute.run',({source,banks,options})=>blockSubstitute(source,{...options,banks}));
}
