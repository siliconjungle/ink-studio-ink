import {textMethods} from './porttype-text.mjs';
import {bindings,charts} from './porttype-bindings.mjs';
import {axes,point,xyz} from './geometry-values.mjs';
import {screenPrint} from './porttype-print.mjs';
import {engraving} from './porttype-engraving.mjs';
import {stippling} from './porttype-stipple.mjs';

function typography(I){
  function transform(frame,p){
    return xyz(I.transform(axes(frame.matrix),point(p),point(frame.position)));
  }
  function strokes(loops,progress=1){
    if(!Number.isFinite(progress)||progress<0||progress>1)
      throw new RangeError('Typography: write-on progress must be 0..1');
    const length=(a,b)=>I.distance(a[0],a[1],b[0],b[1]);
    const lengths=loops.map(l=>l.reduce((s,p,i)=>I.add(s,length(p,l[(i+1)%l.length])),0));
    let left=I.product(lengths.reduce((a,b)=>I.add(a,b),0),progress);
    const out=[];
    for(const l of loops){
      if(left<=0)break;
      const stroke=[l[0].slice()];
      for(let i=0;i<l.length&&left>0;i++){
        const a=l[i],b=l[(i+1)%l.length],len=length(b,a);
        if(!len)continue;
        const t=I.fraction(left,len);
        stroke.push(a.map((v,k)=>I.interpolate(v,b[k],t)));
        left=I.delta(left,I.product(len,t));
      }
      if(stroke.length>1)out.push(stroke);
    }
    return out;
  }
  function flatten(input,tolerance=1){
    const check=(ok,msg)=>{if(!ok)throw new RangeError('Typography: '+msg);};
    check(Number.isFinite(tolerance)&&tolerance>=1e-5&&tolerance<=1e6,'invalid outline tolerance');
    check(Array.isArray(input)&&input.length<=65536,'expected bounded M/L/Q/C/Z command arrays');
    const arity={M:2,L:2,Q:4,C:6,Z:0};
    let open=false;
    const commands=input.map(c=>{
      check(Array.isArray(c)&&Object.hasOwn(arity,c[0])&&c.length===arity[c[0]]+1&&
        c.slice(1).every(x=>Number.isFinite(x)&&Math.abs(x)<=1e9),'invalid outline command');
      if(c[0]==='M'){
        check(!open,'close each contour with Z');
        open=true;
      }else{
        check(open,'outline must start with M');
        if(c[0]==='Z')open=false;
      }
      return c.slice();
    });
    check(!open,'close each contour with Z');
    const loops=[];
    let loop,last,total=0;
    function add(q){
      check(++total<=200000&&loop.length<65536,'outline subdivision budget exceeded');
      if(!last||I.distance(q.x,q.y,last.x,last.y)>1e-10)loop.push([q.x,q.y]);
      last=q;
    }
    function curve(a,b,c,d,cubic,depth=0){
      const s=I.subdivide(a,b,c,d,cubic,tolerance,depth);
      if(s.flat)return add(d);
      curve(a,s.ab,cubic?s.abc:s.ab,s.center,cubic,depth+1);
      curve(s.center,cubic?s.bcd:s.cd,s.cd,d,cubic,depth+1);
    }
    for(const [op,x,y,u,v,w,h] of commands){
      if(op==='M'){
        last=null;
        loop=[];
        loops.push(loop);
        add({x,y});
      }else if(op==='L')add({x,y});
      else if(op==='Q')curve(last,{x,y},{x,y},{x:u,y:v},false);
      else if(op==='C')curve(last,{x,y},{x:u,y:v},{x:w,y:h},true);
      else if(loop.length>1&&I.distance(...loop[0],...loop.at(-1))<1e-10)loop.pop();
    }
    return loops.filter(l=>l.length>=3);
  }
  return {transform,strokes,flatten};
}

export function install({ink,provide,original,load}){
  const I=ink('porttype_core');
  const print=screenPrint(I,original('ScreenPrint'));
  function register(paths,methods,partial=[]){
    for(const [name,fn] of Object.entries(methods))
      for(const path of paths)provide(path+'.'+name,fn,{partial:partial.includes(name)});
  }
  register(['ScreenPrint','Engraving.print','KIT.engraving.print','KIT.screenPrint'],print);
  const etch=engraving(I,original('Engraving'),print);
  Object.assign(etch,bindings(I,etch.prepare,load));
  register(['Engraving','KIT.engraving'],etch,['bind','bindMany']);
  register(['KIT.screenPrint'],charts(print,etch),['bind']);
  const type=typography(I);
  register(['Typography','KIT.typography'],type);
  const {layout,...text}=textMethods(I,original('Typography'),type.flatten);
  register(['Typography','KIT.typography'],text,Object.keys(text));
  provide('Typography.layout',layout,{partial:true});
  provide('KIT.typography.layout',(value,{font=load('KIT.typography.fonts.sans')(),...options}={})=>
    layout(value,font,options),{partial:true});
  provide('KIT.ascii.zone',function zone(o){
    const grow=o.grow||2,back=o.back||grow,start=o.t0||0,r=o.r,soft=o.soft||3;
    return {soft,at(t){
      const frame=I.zoneFrame(t,start,grow,back,o.hold??0,o.hold!==undefined,+r,soft);
      if(!frame.active)return null;
      const p=typeof o.at==='function'?o.at(t):o.at;
      return [p[0],p[1],p[2],frame.radius];
    }};
  });
  register(['Stippling'],stippling(I));
}
