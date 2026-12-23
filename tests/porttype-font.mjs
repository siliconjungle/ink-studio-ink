import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/porttype/font.mjs';
import {installFonts} from '../web/porttype-font.mjs';
const {near,report}=suite('font providers and TrueType');
const get=path=>path.split('.').reduce((v,k)=>v[k],original);
const ports={},known=new WeakSet();
installFonts({ink:key=>{assert.equal(key,'porttype_font');return I;},original:get,load:get,
  provide(path,fn,{partial}){assert.equal(partial,true);ports[path]=fn;}},known);
function invalid(a,b){
  let err;
  try{a();}catch(e){err=e;}
  assert.ok(err);
  assert.throws(b,{name:err.name,message:err.message});
}
function compare(a,b,text){
  for(const key of ['name','unitsPerEm','ascender','descender','lineGap'])near(a[key],b[key]);
  for(const ch of text){
    near(a.glyph(ch),b.glyph(ch),ch);
    near(a.has(ch),b.has(ch));
    near(a.kerning(ch,'V'),b.kerning(ch,'V'));
    near(original.Typography.outline(a,ch),original.Typography.outline(b,ch));
  }
}
for(const name of ['sans','bitmap']){
  const key='KIT.typography.fonts.'+name;
  const f=ports[key]();
  assert.equal(f,ports[key]());
  compare(get(key)(),f,' ABCDEFGHIJKLMNOPQRSTUVWXYZaz~☺😀');
}
const u16=x=>[x>>8&255,x&255],u32=x=>[...u16(x>>>16),...u16(x)];
function ttf({short=false,format=12,recursive=false,truncated=false}={}){
  const header=Array(54).fill(0),hhea=Array(36).fill(0);
  header.splice(18,2,...u16(1000));header.splice(50,2,...u16(+!short));
  hhea.splice(4,6,...u16(700),...u16(-200),...u16(30));hhea.splice(34,2,...u16(3));
  // Three on-curve and two adjacent off-curve points, including signed deltas.
  const simple=[...u16(1),...Array(8).fill(0),...u16(4),0,0,49,58,1,1,1,40,40,
    ...u16(20),...u16(-100),...u16(100),...u16(-100)];
  if(simple.length%2)simple.push(0);
  if(truncated)simple.splice(-4);
  const composite=[255,255,...Array(8).fill(0),...u16(0x080f),...u16(recursive?2:1),
    ...u16(8),...u16(-4),...u16(8192)];
  const locations=[0,0,simple.length,simple.length+composite.length];
  const cm=format===12?[...u16(12),0,0,...u32(28),...u32(0),...u32(1),...u32(65),...u32(66),...u32(1)]:
    [...u16(4),...u16(24),0,0,...u16(2),0,0,0,0,0,0,...u16(66),0,0,...u16(65),...u16(-64),0,0];
  const tables={head:header,hhea,maxp:[...u32(0),...u16(3)],loca:locations.flatMap(v=>short?u16(v/2):u32(v)),
    glyf:[...simple,...composite],hmtx:[300,510,600].flatMap(n=>[...u16(n),0,0]),
    cmap:[0,0,0,1,0,3,0,1,...u32(12),...cm],
    kern:[0,0,0,1,0,0,...u16(20),0,1,0,1,...Array(6).fill(0),0,1,0,2,...u16(-23)]};
  const entries=Object.entries(tables),dir=[...u32(65536),...u16(entries.length),...Array(6).fill(0)],data=[];
  for(const [name,values] of entries){
    dir.push(...Array.from(name,c=>c.charCodeAt(0)),0,0,0,0,...u32(12+entries.length*16+data.length),...u32(values.length));
    data.push(...values);
  }
  return Uint8Array.from([...dir,...data]);
}
for(const prefix of ['Typography.','KIT.typography.']){
  const old=get(prefix+'font'),next=ports[prefix+'font'];
  const def={unitsPerEm:10,ascender:7,descender:-2,glyphs:{A:{advance:5,commands:[['M',0,0],['L',1,1],['Z']]}}};
  const f=next(def);
  assert.ok(known.has(f));
  compare(old(def),f,'A?');
  compare(old({...def,glyphs:()=>({advance:2})}),next({...def,glyphs:()=>({advance:2})}),'a');
  for(const commands of [[['M',0,0]],[['Q',1,2,3,4]],[['X']],[['M',0,0],['M',1,1]]]){
    const bad={...def,glyphs:{x:{advance:1,commands}}};
    invalid(()=>old(bad),()=>next(bad));
  }
  const a=get(prefix+'trueType'),b=ports[prefix+'trueType'];
  for(const opts of [{},{short:true,format:4}]){
    const data=ttf(opts);
    for(const input of [data,data.buffer,new DataView(data.buffer)]){
      const left=a(input),right=b(input);
      compare(left,right,'AB?');
      near(left.kerning('A','B'),right.kerning('A','B'));
      assert.equal(right.kerning('A','B'),-23);
      compare(a(input,{kerning:{'A,V':3}}),b(input,{kerning:{'A,V':3}}),'A');
    }
  }
  for(const raw of [null,new Uint8Array(3),ttf().slice(0,80)])invalid(()=>a(raw),()=>b(raw));
  for(const opts of [{recursive:true},{truncated:true}]){
    const bytes=ttf(opts);
    invalid(()=>a(bytes).glyph('B'),()=>b(bytes).glyph('B'));
  }
}
report();
