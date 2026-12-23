const check=(ok,message)=>{if(!ok)throw new TypeError('Paint: '+message);};
const fields=(v,keys)=>v&&typeof v==='object'&&!Array.isArray(v)&&
  [Object.prototype,null].includes(Object.getPrototypeOf(v))&&Object.keys(v).every(k=>keys.includes(k));
const arrayLike=v=>Array.isArray(v)||(ArrayBuffer.isView(v)&&typeof v.length==='number');
const id=v=>typeof v==='string'&&v.length>0&&v.length<=128&&!['__proto__','prototype','constructor'].includes(v);
const unit=v=>Number.isFinite(v)&&v>=0&&v<=1;
const sizeOk=(n,max)=>Number.isSafeInteger(n)&&n>=2&&n<=max;
const output=out=>check(out&&out.length>=3,'output needs three components');

export function installPigment({ink,provide,load}){
  const I=ink('portcolor_pigment'),root='KIT.paint.';
  const freeze=value=>load('KIT.procedural.data.freeze')(value);
  function coordinates(weights){
    check(arrayLike(weights)&&weights.length>=1&&weights.length<=64&&weights.every(v=>Number.isFinite(v)&&v>=0),
      'weights must be finite and nonnegative');
    check(weights.some(x=>x>0),'a mixture needs positive total weight');
    return I.coordinates(Array.from(weights));
  }
  function rampAPI(rgb){
    const toHex=load('KIT.procedural.materials.perceptual.toHex');
    return freeze({
      rgb,hex:rgb.map(toHex),
      sample(t,out=[0,0,0]){
        check(Number.isFinite(t),'ramp coordinate must be finite');
        output(out);
        const [a,b,mix]=I.ramp_at(t,rgb.length);
        const row=I.blend(rgb[a],rgb[b],mix);
        for(let c=0;c<3;c++)out[c]=row[c];
        return out;
      },
      snapshot:()=>({format:'ink-studio/paint-ramp',version:1,rgb:rgb.map(v=>v.slice())})
    });
  }
  function bakeRamp(input,options={}){
    check(fields(options,['steps']),'invalid ramp settings');
    const {steps=256}=options;
    check(sizeOk(steps,4096),'ramp size must be 2–4096');
    const source=load(root+'gradient')(input);
    return rampAPI(Array.from({length:steps},(_,i)=>source.sample(I.parameter(i,steps)).rgb.slice()));
  }
  function restoreRamp(definition){
    check(fields(definition,['format','version','rgb'])&&definition.format==='ink-studio/paint-ramp'&&
      definition.version===1,'invalid paint ramp format');
    const {rgb}=definition;
    check(Array.isArray(rgb)&&sizeOk(rgb.length,4096)&&Array.from(rgb).every(c=>
      Array.isArray(c)&&c.length===3&&Array.from(c).every(unit)),'invalid paint ramp data');
    return rampAPI(rgb.map(c=>c.slice()));
  }
  function tableAPI(size,dimensions,data,names){
    const [width,height,depth,count,cube]=I.shape(size,dimensions);
    function at(coords,out=[0,0,0]){
      output(out);
      out.fill(0);
      // Store each corner separately. Typed outputs round on every write.
      for(const {offset,weight} of I.corners(size,coords)){
        for(let c=0;c<3;c++)out[c]=I.accumulate(out[c],data[offset+c],weight);
      }
      return out;
    }
    function lookup(weights){
      check(arrayLike(weights)&&weights.length===dimensions+1,'wrong paint count');
      return coordinates(weights);
    }
    return freeze({
      size,dimensions,data,names,coordinates:lookup,
      sample(weights,out){return at(lookup(weights),out);},
      rgba(){
        const rgba=new Uint8Array(count*4);
        for(let p=0;p<count;p++)rgba.set(I.texel(data[p*3],data[p*3+1],data[p*3+2]),p*4);
        return {width,height,depth,data:rgba};
      },
      asLUT(){
        const values=[];
        for(let i=0;i<cube;i++)values.push(...at(I.grid(i,size,dimensions)));
        return {format:'ink-studio/lut',version:1,title:'Pigment mixture coordinates',size,interpolation:'trilinear',data:values};
      },
      snapshot:()=>({format:'ink-studio/paint-table',version:1,size,dimensions,names:names.slice(),data:data.slice()})
    });
  }
  function restoreTable(definition){
    check(fields(definition,['format','version','size','dimensions','names','data'])&&
      definition.format==='ink-studio/paint-table'&&definition.version===1,'invalid paint table format');
    const {size,dimensions,names,data}=definition;
    check(sizeOk(size,33)&&Number.isSafeInteger(dimensions)&&dimensions>=1&&dimensions<=3&&
      Array.isArray(names)&&names.length===dimensions+1&&names.every(id)&&Array.isArray(data)&&
      data.length===I.shape(size,dimensions)[3]*3&&Array.from(data).every(unit),'invalid paint table data');
    return tableAPI(size,dimensions,data.slice(),names.slice());
  }
  function bakeTable(definition={}){
    check(fields(definition,['paints','size']),'invalid table settings');
    const {paints:inputs,size=17}=definition;
    check(Array.isArray(inputs)&&sizeOk(inputs.length,4)&&sizeOk(size,33),'table needs 2–4 paints and size 2–33');
    const pigments=inputs.map(load(root+'swatch')),mix=load(root+'mix');
    const dimensions=pigments.length-1,count=I.shape(size,dimensions)[3],data=[];
    for(let i=0;i<count;i++){
      const weights=I.weights(i,size,dimensions);
      data.push(...mix(pigments.map((paint,j)=>({paint,weight:weights[j]}))).rgb);
    }
    return tableAPI(size,dimensions,data,pigments.map(p=>p.name));
  }
  provide(root+'coordinates',coordinates);
  // The immutable object registry is private to Studio. Baking also uses its
  // branded gradient and spectral pigment services.
  for(const [key,fn] of Object.entries({restoreRamp,bakeRamp,restoreTable,bakeTable}))provide(root+key,fn,{partial:true});
}
