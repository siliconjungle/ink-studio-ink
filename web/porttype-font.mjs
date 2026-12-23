import {trueTypeReader} from './porttype-truetype.mjs';
import {glyphs,pairs} from './porttype-sans.mjs';
import {fontMap} from './porttype-grid.mjs';

export function installFonts({ink,provide,original,load},known){
  const I=ink('porttype_font'),source=original('Typography');
  const check=(ok,message)=>{if(!ok)throw new RangeError('Typography: '+message);};
  const kinds=['M','L','Q','C','Z'],arity=[2,2,4,6,0];
  function commands(input){
    check(Array.isArray(input)&&input.length<=65536,'expected bounded M/L/Q/C/Z command arrays');
    const stream=input.map(c=>{
      if(!Array.isArray(c))return 5;
      const op=kinds.indexOf(c[0]);
      return op>=0&&c.length===arity[op]+1&&c.slice(1).every(x=>Number.isFinite(x)&&Math.abs(x)<=1e9)?op:5;
    });
    const error=I.commands(stream);
    check(!error,['','invalid outline command','close each contour with Z','outline must start with M'][error]);
    return input.map(c=>c.slice());
  }
  function font(def){
    check(def&&[def.unitsPerEm,def.ascender,def.descender].every(Number.isFinite)&&
      I.validFont(def.unitsPerEm,def.ascender,def.descender),'invalid font metrics');
    check(def.glyphs&&['object','function'].includes(typeof def.glyphs),'expected glyph dictionary or provider');
    const dictionary=typeof def.glyphs==='function'?null:new Map(Object.entries(def.glyphs).map(([ch,g])=>
      [ch,{...g,commands:commands(g.commands??[])}]));
    // The native renderer and inspection tools require the private font brand.
    const result=source.font({name:def.name,unitsPerEm:def.unitsPerEm,ascender:def.ascender,descender:def.descender,
      lineGap:def.lineGap,fallback:def.fallback,kerning:def.kerning,glyphs:dictionary?ch=>dictionary.get(ch):def.glyphs});
    known.add(result);
    return result;
  }
  const trueType=trueTypeReader(I,font);
  for(const key of ['Typography','KIT.typography']){
    provide(key+'.font',font,{partial:true});
    provide(key+'.trueType',trueType,{partial:true});
  }
  let bitmapFont,sansFont;
  function bitmap(){
    return bitmapFont??=load('Typography.bitmapFont')(fontMap(load('KIT.ascii.atlas')()));
  }
  function sans(){
    return sansFont??=font({name:'Ink Sans',unitsPerEm:1000,ascender:750,descender:-150,lineGap:150,kerning:pairs,
      glyphs:ch=>{
        const shape=glyphs[ch.toUpperCase()];
        if(shape)return shape;
        const fallback=bitmap().glyph(ch);
        const [advance,...values]=I.fallback(fallback.advance,fallback.commands.map(c=>c.slice(1)));
        return {advance:advance[0],commands:values.map((v,i)=>[fallback.commands[i][0],...v])};
      }});
  }
  provide('KIT.typography.fonts.bitmap',bitmap,{partial:true});
  provide('KIT.typography.fonts.sans',sans,{partial:true});
  return font;
}
