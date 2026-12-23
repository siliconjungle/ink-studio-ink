import {point} from './geometry-values.mjs';

export function depthBands(I,load){
  const name = /^[a-zA-Z][ a-zA-Z0-9_-]{0,79}$/;
  const plain = value => value && Object.getPrototypeOf(value) === Object.prototype;
  const xyz = value => Array.isArray(value) && value.length === 3 && Array.from(value).every(Number.isFinite);
  const within = (value,min,max) => Number.isFinite(value) && I.bounded(value,min,max);
  function fields(value, keys, label) {
    if (!plain(value) || Object.keys(value).some(key=>!keys.includes(key)))
      throw new TypeError('Invalid atmosphere depth band '+label);
    return value;
  }
  function interval(value,min,max,label) {
    if (!Array.isArray(value) || value.length!==2 || !Array.from(value).every(n=>within(n,min,max)) || value[0]>=value[1])
      throw new RangeError('Atmosphere depth band '+label+' needs two increasing scene distances');
    return value.slice();
  }
  function feather(value, span, label) {
    const sides=Array.isArray(value) ? value : [value,value];
    if (sides.length!==2 || !Array.from(sides).every(n=>within(n,0,span)) || !I.validFeather(sides[0],sides[1],span))
      throw new RangeError('Atmosphere depth band '+label+' needs nonnegative distances within its range');
    return sides.slice();
  }
  function texture(value) {
    if (value === undefined || value === false) return null;
    const { scale=2, strength=.85, seed=0, velocity=[0,0,0], windInfluence=0 } =
      fields(value,['scale','strength','seed','velocity','windInfluence'],'texture');
    const size=Array.isArray(scale) ? scale : [scale,scale,scale];
    if (!xyz(size) || !size.every(n=>within(n,.01,1e5)) || !within(strength,0,1) ||
        !Number.isSafeInteger(seed) || !xyz(velocity) || !velocity.every(n=>Math.abs(n)<=1e4) || !within(windInfluence,0,4))
      throw new RangeError('Invalid depth band texture scale, strength, seed or motion');
    return strength ? { scale:size.slice(), strength, seed, velocity:velocity.slice(), windInfluence } : null;
  }
  function settings(authored,override,palette) {
    const value=override===true ? authored : override ?? authored;
    if (value===undefined || value===false) return [];
    if (!Array.isArray(value) || value.length>16) throw new TypeError('Atmosphere depth bands need a list of up to 16 bands');
    const ids=new Set();
    return Array.from(value,item=>{
      const { id, depth, height, density=.06, color='#a7bdcc', texture:pattern, step, tags } =
        fields(item,['id','depth','feather','height','heightFeather','density','color','texture','step','tags'],'settings');
      if (typeof id!=='string' || !name.test(id) || ids.has(id)) throw new TypeError('Atmosphere depth bands require unique named IDs');
      ids.add(id);
      const validColor=typeof color==='string' && /^#[a-f0-9]{6}$/i.test(color) ||
        Number.isSafeInteger(color) && color>=0 && (!palette || color<palette.length) ||
        xyz(color) && color.every(n=>within(n,0,1));
      if (!validColor || !within(density,0,8) || step!==undefined && !within(step,.015,100) ||
          tags!==undefined && (!Array.isArray(tags) || !Array.from(tags).every(tag=>typeof tag==='string' && tag.trim())))
        throw new RangeError('Invalid depth band color, density, step or tags');
      const band=interval(depth,0,1e5,'depth'), span=band[1]-band[0];
      const elevation=height===undefined ? null : interval(height,-1e5,1e5,'height');
      if (!elevation && item.heightFeather!==undefined) throw new TypeError('Depth band height feather needs a height range');
      return { id,depth:band,density,color:Array.isArray(color)?color.slice():color, tags:tags?.slice(),
        feather:feather(item.feather??I.feather(span),span,'feather'),
        height:elevation,heightFeather:elevation && feather(item.heightFeather??0,elevation[1]-elevation[0],'height feather'),
        texture:texture(pattern),step };
    });
  }

  function frame(bands,camera,{time=0,seed=0}={}){
    const {origin,forward}=camera;
    if(!bands.length)return [];
    const length=xyz(forward)&&Math.hypot(...forward);
    if(!xyz(origin)||!length||!Number.isFinite(length)||!Number.isFinite(time))
      throw new TypeError('Depth bands need a nominal camera origin, forward direction and finite time');
    const axis=forward.map(n=>I.divide(n,length)),offset=I.dot(point(origin),point(axis));
    return bands.filter(band=>band.density>0).map(band=>{
      const {id,depth,feather,height,heightFeather,density,color,texture,tags}=band;
      const fade=feather.some(Boolean),fadeHeight=heightFeather?.some(Boolean);
      const pattern=texture&&load('KIT.procedural.fields.compile')(
        {type:'fbm',octaves:2,source:{type:'simplex',scale:texture.scale}},{seed:(seed+texture.seed)|0});
      const wind=texture?.windInfluence??0;
      const scales=[...feather,...(heightFeather??[]),...(texture?.scale??[])];
      const step=band.step??scales.reduce((step,n)=>n>0?I.march(step,n):step,1.25);
      const sample=fade||fadeHeight||pattern?(x,y,z,options)=>{
        const at=I.depth({x,y,z},point(axis),offset);
        const weight=I.multiply(fade?I.envelope(at,depth,feather):1,fadeHeight?I.envelope(y,height,heightFeather):1);
        if(!pattern||!weight)return weight;
        const drift=wind&&options?.windOffset?.(x,y,z);
        const shift=i=>wind?(drift?.[i]??I.multiply(options?.wind?.[i]??0,time)):0;
        const [vx,vy,vz]=texture.velocity;
        return I.texture(weight,pattern(I.advect(x,vx,time,wind,shift(0)),I.advect(y,vy,time,0,0),
          I.advect(z,vz,time,wind,shift(1))),texture.strength);
      }:undefined;
      return {type:'fog',id,mediumKind:'fog',tags,color,density,bottom:height?.[0],top:height?.[1],
        depthBand:{axis,low:I.add(offset,depth[0]),high:I.add(offset,depth[1]),step,sample,wind}};
    });
  }
  return {settings,frame};
}
