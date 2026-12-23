import {numberValue} from './numeric-values.mjs';
export function budgetService(I){
  const maxSprites = 512;
  const integer = (value, low, high) => Number.isSafeInteger(value) && value >= low && value <= high;

  function prepare(options) {
    if (!options || typeof options !== 'object' || Array.isArray(options))
      throw new TypeError('A sprite scanline budget needs an options object');
    const { limit = 8, rotate = false, holdFrames = 1, fps = 60 } = options;
    if (!integer(limit, 0, maxSprites) || typeof rotate !== 'boolean' ||
        !integer(holdFrames, 1, 4096) || !(Number.isFinite(fps) && fps > 0 && fps <= 240))
      throw new RangeError('Invalid sprite scanline limit, rotation, hold, or frame rate');
    return { limit, rotate, holdFrames, fps };
  }

  function evaluate(sprites, { height, budget = {}, time = 0, frame } = {}) {
    const { limit, rotate, holdFrames, fps } = prepare(budget);
    const tick = frame ?? numberValue(I.tick(+time,fps));
    if (!integer(height, 1, 8192) || !Number.isSafeInteger(tick) || !Array.isArray(sprites) ||
        sprites.length > maxSprites)
      throw new RangeError('Invalid sprite scanline canvas, frame, or sprite count');
    const ids = new Set(), clamp = y => I.clamp(y,height);
    const entries = Array.from(sprites, (input, index) => {
      const { id = String(index), priority = 0, top, bottom } = input ?? {};
      if (typeof id !== 'string' || !id.trim() || ids.has(id) || !Number.isFinite(priority) ||
          !Number.isInteger(top) || !Number.isInteger(bottom) || top > bottom)
        throw new TypeError('Sprite scanline entries need distinct IDs, integer row bounds, and finite priorities');
      ids.add(id);
      return { id, priority, index, top: clamp(top), bottom: clamp(bottom), dropped: [] };
    });

    const plan=I.plan(entries.map(({index,priority,top,bottom})=>({index,priority,top,bottom})),height,limit,tick,holdFrames,rotate);
    const allowed=new Uint8Array(height*entries.length);
    for(const {index,drops} of plan.rows){
      const entry=entries[index],base=index*height;
      allowed.fill(1,base+entry.top,base+entry.bottom);
      for(const {first,last} of drops){
        allowed.fill(0,base+first,base+last);
        entry.dropped.push([first,last]);
      }
    }
    const report={limit,frame:tick,phase:plan.phase,used:Uint16Array.from(plan.used),droppedCounts:Uint16Array.from(plan.counts),
      sprites:entries.map(({index,...rest})=>rest)};
    return {report,allows:(index,row)=>allowed[index*height+row]===1};
  }
  return {evaluate};
}
