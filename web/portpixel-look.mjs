import {numberValue as num} from './numeric-values.mjs';
import {xyz} from './geometry-values.mjs';

export function installLook({ink,provide,original}){
  const I=ink('portpixel_look'),G=ink('portpixel_grade');
  const view=original('KIT.pixel.VIEW');
  function atom(x,y,z,level,seed,volume){
    let p={x,y,z};
    for(let l=level;l>-2;l--)p=I.descend(p,+l,+seed,volume);
    return xyz(p).slice(0,volume?3:2).map(num);
  }
  const nest={
    atom2:(x,z,l,s)=>atom(x,z,0,l,s,false),
    atom3:(x,y,z,l,s)=>atom(x,y,z,l,s,true),
    shown2:(x,z,l,f,s)=>I.shown({x:+x,y:+z,z:0},+l,+f,+s,false),
    shown3:(x,y,z,l,f,s)=>I.shown({x:+x,y:+y,z:+z},+l,+f,+s,true),
    nestL(p){
      const q=I.nest(+p,+(view.fp||p));
      return [num(q.x),num(q.y)];
    }
  };
  const pixel={
    worley(x,y,z,cell,seed){
      const s=seed||1;
      const q=I.worley(+x,+y,+z,+cell,+s,+(s+1),+(s+2));
      return [num(q.distance),...xyz(q.position).map(num)];
    },
    unfold(a,b){return a>8?null:xyz(I.unfold(+a,+b)).map(num);},
    anchorKeep:(world,fp)=>num(I.keep(+(world.detail||12),+fp)),
    plain(o){
      const r=o.r;
      const pat={kind:'plain',o:JSON.parse(JSON.stringify({r},(key,v)=>
        typeof v==='function'||key==='px'||key==='fl'?undefined:v))};
      return Object.assign({},o,{pat,tex:(x,y,z,ny,t,nx,nz,AA,fp,ramp)=>{
        const rr=ramp||r;
        return rr[num(I.band(+t,rr.length))];
      }});
    },
    grade(pal,o={}){
      const {cool=.3,warm=.22,hueCool=250,hueWarm=52,sat=.15,contrast=1.08}=o;
      const keep=new Set(o.keep||[]);
      return pal.map((c,i)=>keep.has(i)?c:G.grade(+c,+cool,+warm,+hueCool,+hueWarm,+sat,+contrast));
    }
  };
  function nearest(c,palette,solid){
    let best=solid&&palette.length>1?1:0,distance=Infinity;
    for(let i=best;i<palette.length;i++){
      const d=c.reduce((sum,v,k)=>num(I.distance(sum,+v,+palette[i][k],k)),0);
      if(d<distance){distance=d;best=i;}
    }
    return best;
  }
  function toneIndex(tone,r,g,b,x,y,trace){
    if(trace)trace.method='tone';
    const light=num(I.brightness(+r,+g,+b));
    if(light<=tone.cutoff){if(trace)trace.method='cutoff';return 0;}
    const v=num(I.normalized(light,+tone.cutoff)),stops=tone.stops;
    let low=0;
    while(low<stops.length-2&&v>stops[low+1][0])low++;
    const rank=tone.thresholds[num(I.tile(+x,+y,+tone.width,+tone.height))];
    const q=I.tone(v,+stops[low][0],+stops[low+1][0],+rank,+tone.amount,low);
    if(trace&&tone.amount)trace.dither={mode:'tone',pattern:tone.pattern,coordinates:[x,y],
      pair:tone.palette.slice(low,low+2),rank,threshold:num(q.y),strength:tone.amount,share:num(q.x)};
    return q.z;
  }
  function paletteSelector(colors,roles){
    const index=i=>{
      if(!Number.isSafeInteger(i)||!I.valid_index(i,colors.length))throw new RangeError('Palette index out of range: '+i);
      return i;
    };
    return from=>{
      if(typeof from==='number')return [index(from)];
      if(typeof from!=='string'||!from)throw new TypeError('Expected a palette index, #rrggbb swatch or role');
      if(/^#[0-9a-f]{6}$/i.test(from)){
        const value=parseInt(from.slice(1),16),matches=[];
        colors.forEach((v,i)=>{if(v===value)matches.push(i);});
        if(!matches.length)throw new RangeError('Swatch is missing from the palette: '+from);
        return matches;
      }
      const at=from.lastIndexOf('.'),whole=Object.hasOwn(roles,from)||at<0;
      const name=whole?from:from.slice(0,at),ramp=Object.hasOwn(roles,name)&&roles[name];
      if(!Array.isArray(ramp)||!ramp.length)throw new RangeError('Unknown or empty palette role: '+name);
      if(whole)return Array.from(ramp,index);
      const stop=from.slice(at+1);
      const step=num(I.stop(stop,ramp.length,/^(0|[1-9]\d*)$/.test(stop)?Number(stop):-1));
      if(step<0||step>=ramp.length)throw new RangeError('Unknown palette ramp stop: '+from);
      return [index(ramp[step])];
    };
  }
  function bindRoles(palette,roles,aliases){
    const scene=roles??{};
    if(aliases===undefined)return scene;
    if(!aliases||Object.getPrototypeOf(aliases)!==Object.prototype||Object.keys(aliases).length>64)
      throw new TypeError('Surface paletteRoles needs a map of up to 64 local names');
    const select=paletteSelector(palette,scene);
    const bindings=Object.entries(aliases).map(([name,value])=>{
      if(!name.trim()||name.startsWith('#'))throw new TypeError('Surface paletteRoles needs named aliases');
      return [name,select(value)];
    });
    return {...scene,...Object.fromEntries(bindings)};
  }
  function roleColor(name,palette,roles={}){
    const slots=paletteSelector(palette,roles)(name);
    if(slots.length!==1)throw new RangeError('Palette role '+name+' needs a specific stop for a single color');
    const c=palette[slots[0]];
    if(!Number.isSafeInteger(c)||!I.valid_index(c,0x1000000))
      throw new RangeError('Palette role '+name+' needs a packed RGB swatch');
    return c;
  }
  const look={
    nearest,toneIndex,paletteSelector,bindRoles,roleColor,
    bayerRank:(x,y)=>I.bayer(+x,+y),
    gradePalette:grade=>Array.from({length:grade.length/3},(_,i)=>G.pack(+grade[i*3],+grade[i*3+1],+grade[i*3+2])),
    ink(body){
      const shade=body.map(v=>num(I.shade(+v)));
      const light=shade.reduce((sum,v,k)=>num(I.luma(sum,v,k)),0);
      return shade.map(v=>num(I.outline(v,light)));
    }
  };
  for(const [prefix,api] of [['KIT.pixel.',pixel],['KIT.pixel.nest.',nest],['PixelLook.',look]])
    for(const [key,fn] of Object.entries(api))provide(prefix+key,fn);
  return look;
}
