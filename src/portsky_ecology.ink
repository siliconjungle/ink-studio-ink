module StudioEcology;
import "portsky_order.ink" as stable;
import "rig.ink" as r;
import "js_math.ink" as m;
import "js_number.ink" as n;

pub fn clamp(v:f64,lo:f64,hi:f64)->f64 {return m.max(lo,m.min(hi,v));}
fn unit(v:f64)->f64 {return clamp(v,0f64,1f64);}
pub fn diffusion(rate:f64,h:f64,size:f64)->f64 {return (1f64-m.exp(-rate*h/(size*size)))/4f64;}
record Flux {forward:Bool,active:Bool,amount:f64,}
pub fn transfer(a:f64,b:f64,k:f64)->Flux {
    let d=a-b;
    return Flux{forward:d>0f64,active:d>0f64||d<0f64,amount:m.abs(d)*k};
}
pub fn limit(amount:f64,a:f64,b:f64,lo:f64,hi:f64)->f64 {return m.max(0f64,m.min(amount,m.min(a-lo,hi-b)));}
record Random {state:f64,value:f64,}
pub fn random(seed:f64)->Random {
    let a=n.uint32(seed);
    let b=a^wrapping_shl(a,13);
    let c=b^wrapping_shr(b,17);
    let d=c^wrapping_shl(c,5);
    return Random{state:f64_from_i32(n.int32(f64_from_u32(d))),value:f64_from_u32(d)/4294967296f64};
}
pub fn signature(seed:f64,bytes:List<f64>)->f64 {
    var hash:u32=n.uint32(seed);
    for b in bytes {hash=word_narrow_u64_to_u32(word_widen_u32_to_u64(hash^n.uint32(b))*16777619);}
    return f64_from_u32(hash);
}
record Grid {width:f64,height:f64,x:f64,z:f64,size:f64,}
pub fn center(g:Grid,index:f64)->r.Point {
    let j=floor(index/g.width);
    return r.point(g.x+(index-j*g.width+0.5f64)*g.size,0f64,g.z+(j+0.5f64)*g.size);
}
pub fn index(g:Grid,x:f64,z:f64)->f64 {
    let i=floor((x-g.x)/g.size);
    let j=floor((z-g.z)/g.size);
    if i<0f64||j<0f64||i>=g.width||j>=g.height {return -1f64;}
    return j*g.width+i;
}
fn indices(count:f64)->List<u32> {
    return buffer_fill(n.uint32(count),0).freeze().map_indexed(fn(i)=>fn(x)=>i);
}
pub fn disc(g:Grid,x:f64,z:f64,radius:f64)->List<f64> {
    let margin=radius+g.size*0.7071067811865476f64;
    let x0=m.max(0f64,floor((x-margin-g.x)/g.size));
    let x1=m.min(g.width-1f64,floor((x+margin-g.x)/g.size));
    let z0=m.max(0f64,floor((z-margin-g.z)/g.size));
    let z1=m.min(g.height-1f64,floor((z+margin-g.z)/g.size));
    if x1<x0||z1<z0 {return [];}
    let width=x1-x0+1f64;
    var cells:Buffer<f64>=Buffer.empty();
    for k in indices(width*(z1-z0+1f64)) {
        let i=f64_from_u32(k);
        let j=floor(i/width);
        let id=(z0+j)*g.width+x0+(i-j*width);
        let p=center(g,id);
        if m.hypot_all([m.fround(p.x)-x,m.fround(p.z)-z])<=margin {cells=cells.push(id);}
    }
    return cells.freeze();
}
record Edge {a:f64,b:f64,}
pub fn edges(g:Grid)->List<Edge> {
    var out:Buffer<Edge>=Buffer.empty();
    let count=g.width*g.height;
    for k in indices(count) {
        let i=f64_from_u32(k);
        if i-floor(i/g.width)*g.width<g.width-1f64 {out=out.push(Edge{a:i,b:i+1f64});}
        if i+g.width<count {out=out.push(Edge{a:i,b:i+g.width});}
    }
    return out.freeze();
}
record Burn {fuel:f64,heat:f64,charred:f64,burning:f64,exhausted:Bool,}
pub fn burn(old:f64,before:f64,after:f64,capacity:f64,heat:f64,active:Bool)->Burn {
    let used=m.min(old,m.max(0f64,after-before));
    let fuel=old-used;
    return Burn{fuel:fuel,heat:m.min(1f64,heat),charred:used/m.max(0.001f64,capacity),
        burning:if active&&fuel>0f64 {1f64} else {0f64},exhausted:old>0f64&&fuel<=0f64};
}
pub fn ignition(fuel:f64,last:f64)->Bool {return fuel>last+1e-6f64;}
pub fn changed(heat:f64,last:f64)->Bool {return m.abs(heat-last)>1e-6f64;}
record Climate {winter:f64,rain:f64,wx:f64,wz:f64,}
pub fn climate(env:Climate)->Climate {
    return Climate{winter:unit(env.winter),rain:unit(env.rain),wx:clamp(env.wx,-1f64,1f64),wz:clamp(env.wz,-1f64,1f64)};
}
record Style {value:f64,low:f64,high:f64,weight:f64,colored:Bool,color:r.Point,opacity:f64,}
record Coeff {gain:f64,rgb:r.Point,alpha:f64,}
pub fn coefficients(styles:List<Style>)->Coeff {
    var gain:f64=1f64;
    var rgb:r.Point=r.zero();
    var alpha:f64=1f64;
    for s in styles {
        let amount=unit((s.value-s.low)/(s.high-s.low))*s.weight;
        if s.colored {
            gain=gain*(1f64-amount);
            rgb=r.add(r.scale(rgb,1f64-amount),r.scale(s.color,amount));
        }
        alpha=alpha*(1f64+(s.opacity-1f64)*amount);
    }
    return Coeff{gain:gain,rgb:rgb,alpha:alpha};
}
record Light {p:r.Point,radius:f64,intensity:f64,color:r.Point,}
fn brighten(v:f64,amount:f64,tint:f64)->f64 {return v+amount*tint*(0.25f64+0.5f64*v);}
pub fn shade(p:r.Point,rgb:r.Point,alpha:f64,c:Coeff,lights:List<Light>)->List<f64> {
    var color:r.Point=r.add(r.scale(rgb,c.gain),c.rgb);
    for light in lights {
        let delta=r.sub(p,light.p);
        let d=m.hypot_all([delta.x,delta.y,delta.z]);
        if d<light.radius {
            let falloff=1f64-d/light.radius;
            let amount=falloff*falloff*light.intensity;
            color=r.point(brighten(color.x,amount,light.color.x),brighten(color.y,amount,light.color.y),brighten(color.z,amount,light.color.z));
        }
    }
    return [unit(color.x),unit(color.y),unit(color.z),alpha*c.alpha];
}
record Lamp {id:u32,value:f64,}
pub fn rank(values:List<f64>,threshold:f64,limit:u32)->List<Lamp> {
    var top:Buffer<Lamp>=buffer_fill(limit,Lamp{id:0,value:threshold});
    var id:u32=0;
    let slots=indices(f64_from_u32(limit));
    for value in values {
        if value>threshold {
            var candidate:Lamp=Lamp{id:id,value:value};
            for k in slots {
                let previous=top.at_or(k,Lamp{id:0,value:threshold});
                if candidate.value>previous.value||(candidate.value==previous.value&&candidate.id<previous.id) {
                    top=top.set(k,candidate);
                    candidate=previous;
                }
            }
        }
        id=id+1;
    }
    return top.freeze().filter(fn(row)=>row.value>threshold);
}
pub fn powered(value:f64,intensity:f64)->f64 {return value*intensity;}
pub fn raise(y:f64,height:f64)->f64 {return y+height;}
pub fn budget(length:f64,limit:f64)->Bool {return length<=limit;}
pub fn byte(value:f64)->f64 {return n.round(value*255f64);}

record Vertex {p:r.Point,u:f64,v:f64,}
record UV {u:f64,v:f64,x:f64,y:f64,}
pub fn texel(i:f64,width:f64,height:f64)->UV {
    let y=floor(i/width);
    let x=i-y*width;
    return UV{u:(x+0.5f64)/width,v:(y+0.5f64)/height,x:x,y:y};
}
record Box {den:f64,x0:f64,y0:f64,x1:f64,y1:f64,visits:f64,}
fn low(a:f64,b:f64,c:f64)->f64 {return m.max(0f64,ceil(m.min(a,m.min(b,c))-0.5f64-1e-6f64));}
fn high(a:f64,b:f64,c:f64,size:f64)->f64 {return m.min(size-1f64,floor(m.max(a,m.max(b,c))-0.5f64+1e-6f64));}
pub fn triangle(a:Vertex,b:Vertex,c:Vertex,width:f64,height:f64)->Box {
    let den=(b.v-c.v)*(a.u-c.u)+(c.u-b.u)*(a.v-c.v);
    let x0=low(a.u,b.u,c.u);
    let y0=low(a.v,b.v,c.v);
    let x1=high(a.u,b.u,c.u,width);
    let y1=high(a.v,b.v,c.v,height);
    return Box{den:den,x0:x0,y0:y0,x1:x1,y1:y1,visits:m.max(0f64,x1-x0+1f64)*m.max(0f64,y1-y0+1f64)};
}
record Pixel {index:f64,p:r.Point,}
pub fn scanline(a:Vertex,b:Vertex,c:Vertex,box:Box,y:f64,width:f64)->List<Pixel> {
    var pixels:Buffer<Pixel>=Buffer.empty();
    for i in indices(m.max(0f64,box.x1-box.x0+1f64)) {
        let x=box.x0+f64_from_u32(i);
        let u=((b.v-c.v)*(x+0.5f64-c.u)+(c.u-b.u)*(y+0.5f64-c.v))/box.den;
        let w=((c.v-a.v)*(x+0.5f64-c.u)+(a.u-c.u)*(y+0.5f64-c.v))/box.den;
        let z=1f64-u-w;
        if m.min(u,m.min(w,z))>=-1e-5f64 {
            let p=r.add(r.add(r.scale(a.p,u),r.scale(b.p,w)),r.scale(c.p,z));
            pixels=pixels.push(Pixel{index:y*width+x,p:p});
        }
    }
    return pixels.freeze();
}
pub fn same(a:r.Point,b:r.Point)->Bool {
    let d=r.sub(a,b);
    return m.hypot_all([d.x,d.y,d.z])<0.001f64;
}
pub fn revision(first:f64,last:f64,requested:f64,current:f64)->Bool {
    return first==requested+1f64&&last==current;
}
pub fn due(time:f64,step:f64)->Bool {return time+1e-10f64>=step;}
pub fn advance(time:f64,step:f64)->f64 {return m.max(0f64,time-step);}
pub fn ready(at:f64,time:f64,step:f64)->Bool {return at<=time+step+1e-9f64;}

pub fn contacts(times:List<f64>,time:f64,step:f64)->List<u32> {
    let order:List<u32>=indices(f64_from_u32(length(times))).filter(fn(i)=>ready(times.at_or(i,0f64),time,step));
    return stable.sortedIndices(times,order);
}
pub fn centers(g:Grid,first:f64,count:f64)->List<r.Point> {
    return indices(count).map(fn(i)=>center(g,first+f64_from_u32(i)));
}
record Channel {before:List<f64>,after:List<f64>,}
pub fn edits(first:u32,count:u32,fields:List<Channel>)->List<u32> {
    var mask:Buffer<Bool>=buffer_fill(count,false);
    for field in fields {
        var i:u32=0;
        for value in field.before {
            if value!=field.after.at_or(i,0f64) {mask=mask.set(i,true);}
            i=i+1;
        }
    }
    let flags=mask.freeze();
    return indices(f64_from_u32(count)).filter(fn(i)=>flags.at_or(i,false)).map(fn(i)=>first+i);
}
pub fn revisions(values:List<f64>,since:f64)->List<u32> {
    return indices(f64_from_u32(length(values))).filter(fn(i)=>values.at_or(i,0f64)>since);
}
