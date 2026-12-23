const check=(ok,message)=>{if(!ok)throw new TypeError(message);};
const keys=(raw,fields,name)=>check(raw&&typeof raw==='object'&&!Array.isArray(raw)&&
  Object.keys(raw).every(k=>fields.includes(k)),'Invalid '+name);
const bounded=(x,min,max)=>Number.isFinite(x)&&x>=min&&x<=max;
const tuple=(a,n)=>Array.isArray(a)&&a.length===n&&Array.from(a).every(x=>bounded(x,-1e12,1e12));
function position(a,name){
  check(tuple(a,2),name+' needs a finite XY vector');
  return {x:a[0],y:a[1]};
}
function ring(a,n,name){
  check(Array.isArray(a)&&a.length>=n&&a.length<=4096,name+' needs '+n+' to 4096 points');
  return Array.from(a,p=>position(p,name));
}
function color(value){
  check(typeof value==='string'&&/^#[0-9a-f]{6}([0-9a-f]{2})?$/i.test(value),'Drawing color must be #rrggbb or #rrggbbaa');
  return [parseInt(value.slice(1,7),16)-1,value.length===9?parseInt(value.slice(7),16):255];
}
const zero={x:0,y:0};
function fade(I,raw,alpha=255){
  if(raw===undefined||raw===false)return I.fade('',zero,zero,1,0,false,alpha);
  keys(raw,['type','from','to','center','radii','opacity','curve'],'drawing falloff');
  const {type='linear',opacity=[1,0],curve='smooth'}=raw;
  check(tuple(opacity,2)&&opacity.every(value=>bounded(value,0,1))&&['linear','smooth'].includes(curve),
    'Drawing falloff needs two opacities in [0, 1] and a linear or smooth curve');
  if(type==='linear'){
    check(raw.center===undefined&&raw.radii===undefined,'Linear falloff uses from and to');
    const f=I.fade(type,position(raw.from,'Falloff start'),position(raw.to,'Falloff end'),...opacity,curve==='smooth',alpha);
    check(f.scale>=1e-16,'Linear falloff needs distinct endpoints');
    return f;
  }
  check(type==='radial'&&raw.from===undefined&&raw.to===undefined,'Drawing falloff must be linear or radial');
  const center=position(raw.center,'Falloff center'),radii=position(raw.radii,'Falloff radii');
  check(radii.x>=0&&radii.y>radii.x,'Radial falloff needs increasing nonnegative radii');
  return I.fade(type,center,radii,...opacity,curve==='smooth',alpha);
}
export function stroke(I,{shape:raw,slot}){
  const {type:kind,rect,falloff,points,weights,fill,stroke}=raw;
  const out={kind,slot:slot??-1,rect:[],rings:[],weights:[],width:1,closed:false,fill:false,outline:false,stroke:-1};
  if(kind==='rect'){
    keys(raw,['type','rect','color','falloff'],'rectangle command');
    if(!Array.isArray(rect)||rect.length!==4||!Array.from(rect).every(Number.isFinite)||rect[2]<=0||rect[3]<=0)
      throw new RangeError('A rectangle needs finite XY and positive size');
    const style=fade(I,falloff);
    return {...out,rect,style,border:style};
  }
  const base=['type','space','widthUnits','width','color','falloff'];
  check((raw.widthUnits??'px')==='px','widthUnits must be px or world units on a world primitive');
  out.width=raw.width??1;
  check(bounded(out.width,1e-8,1e9),'Stroke width must be positive and finite');
  out.style=out.border=fade(I,falloff);
  if(kind==='path'){
    keys(raw,[...base,'points','closed','weights'],'path command');
    out.closed=raw.closed??false;
    check(typeof out.closed==='boolean','Path closed flag must be boolean');
    out.rings=[ring(points,2,'Path')];
    check(weights===undefined||tuple(weights,points.length)&&weights.every(v=>bounded(v,0,16)),
      'Path weights need one multiplier in [0, 16] per point');
    out.weights=weights??[];
    return out;
  }
  keys(raw,[...base,'points','rings','fill','stroke','fillFalloff','strokeFalloff'],'polygon command');
  check((points===undefined)!==(raw.rings===undefined),'Polygon needs points or rings');
  const rings=raw.rings??[points];
  check(Array.isArray(rings)&&rings.length>0&&rings.length<=64,'Polygon needs 1 to 64 rings');
  out.rings=Array.from(rings,r=>ring(r,3,'Polygon ring'));
  check(out.rings.reduce((n,r)=>n+r.length,0)<=4096,'Polygon exceeds its vertex budget');
  out.fill=fill!==false;
  out.outline=stroke!==undefined&&stroke!==false;
  check(out.fill||out.outline,'Polygon needs a fill or stroke');
  const [id,a]=out.fill&&fill!=null?color(fill):[out.slot,255];
  out.slot=id;
  out.style=fade(I,raw.fillFalloff===undefined?falloff:raw.fillFalloff,a);
  out.border=fade(I,raw.strokeFalloff===undefined?falloff:raw.strokeFalloff);
  if(out.outline){
    const [s,b]=color(stroke);
    out.stroke=s;
    out.border=fade(I,raw.strokeFalloff===undefined?falloff:raw.strokeFalloff,b);
  }
  return out;
}
