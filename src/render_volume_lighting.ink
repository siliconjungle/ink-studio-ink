module Studio.RenderVolumeLighting;

import "rig.ink" as r;
import "js_math.ink" as math;

// The six packed symmetric covariance entries in a Studio splat are
// (xx,xy,xz) followed by (yy,yz,zz). Columns and rows coincide.
pub fn covariance(a:r.Point,b:r.Point)->r.Matrix {
    return r.axes(a,r.point(a.y,b.x,b.y),r.point(a.z,b.y,b.z));
}

fn unitOr(p:r.Point, fallback:r.Point, epsilon:f64)->r.Point {
    let length=r.magnitude(p);
    return if length>epsilon {r.scale(p,1f64/length)} else {fallback};
}

// Studio's shortest-axis estimate is four powers of trace(C) I - C,
// not an eigenvector with a new arbitrary sign on every frame.
pub fn dabNormal(c:r.Matrix,toward:r.Point)->r.Point {
    let hint=unitOr(toward,r.point(0f64,1f64,0f64),1e-6f64);
    let trace=c.x.x+c.y.y+c.z.z;
    let d=r.diagonal(trace,trace,trace);
    let a=r.axes(r.sub(d.x,c.x),r.sub(d.y,c.y),r.sub(d.z,c.z));
    let square=r.multiply(a,a);
    return unitOr(r.apply(square,r.apply(square,hint)),hint,1e-20f64);
}
pub fn normal(c:r.Matrix,supplied:r.Point)->r.Point {
    if r.dot(supplied,supplied)>0.25f64 {return r.unit(supplied);}
    return dabNormal(c,r.point(0.03f64,1f64,0.02f64));
}
fn encode(x:f64)->u32 {return uint(floor(r.min(255f64,r.max(0f64,127.5f64+127.5f64*x))));}
pub fn normalWord(n:r.Point)->u32 {
    if n.x==0f64 && n.y==0f64 && n.z==0f64 {return 0x808080;}
    return encode(n.x) | wrapping_shl(encode(n.y),8) | wrapping_shl(encode(n.z),16);
}
fn decode(byte:u32)->f64 {return f64_from_u32(byte & 255)/127.5f64-1f64;}
pub fn decodeNormal(word:u32)->r.Point {
    return r.point(decode(word),decode(wrapping_shr(word,8)),decode(wrapping_shr(word,16)));
}

record Grid {origin:r.Point,nx:u32,ny:u32,nz:u32,cell:f64,dark:f64,}
record Field {grid:Grid,words:List<u32>,}
record Caster {position:r.Point,cov:r.Matrix,alpha:f64,tag:u32,}
record Lamp {position:r.Point,reach:f64,power:f64,radius:f64,shadow:f64,clearance:f64,}
record Cache {contact:f64,first:f64,second:f64,}

fn uint(x:f64)->u32 {return u32_from_f64(x).fold(fn(v)=>v,fn(e)=>0);}
fn dim(length:f64,cell:f64)->u32 {
    return uint(r.max(4f64,r.min(256f64,4f64*ceil(length/cell/4f64))));
}
pub fn grid(low:r.Point,high:r.Point,cell:f64,dark:f64)->Grid {
    let step=if cell>0f64 {cell} else {0.07f64};
    let span=r.sub(high,low);
    return Grid{origin:low,nx:dim(span.x,step),ny:dim(span.y,step),nz:dim(span.z,step),cell:step,dark:dark};
}
fn cells(g:Grid)->u32 {return g.nx*g.ny*g.nz;}
fn cellSpace(g:Grid,p:r.Point)->r.Point {return r.scale(r.sub(p,g.origin),1f64/g.cell);}
fn inside(g:Grid,q:r.Point)->Bool {
    return q.x>=0f64 && q.y>=0f64 && q.z>=0f64 && q.x<=f64_from_u32(g.nx) &&
        q.y<=f64_from_u32(g.ny) && q.z<=f64_from_u32(g.nz);
}

// Zero skips a transparent or non-casting row. A value of two marks
// a bone-driven caster whose posed position belongs in the live layer.
pub fn casterKind(d:Caster)->u32 {
    let flags=wrapping_shr(d.tag,4);
    if d.alpha<1f64 || (flags & 3)!=0 || (d.tag & 131072)!=0 || d.position.y< -30f64 {return 0;}
    let kind=d.tag & 15;
    return if kind==12 || kind==13 {2} else {1};
}
fn shift(i:u32)->u32 {return (i & 3)*8;}
fn value(words:List<u32>,i:u32)->u32 {
    return wrapping_shr(words.at_or(wrapping_shr(i,2),0),shift(i)) & 255;
}
fn put(g:Grid,data:Buffer<u32>,q:r.Point)->Buffer<u32> {
    if !inside(g,q) {return data;}
    let x=uint(floor(q.x));
    let y=uint(floor(q.y));
    let z=uint(floor(q.z));
    if x>=g.nx || y>=g.ny || z>=g.nz {return data;}
    let i=x+g.nx*(y+g.ny*z);
    let slot=wrapping_shr(i,2);
    let bits=shift(i);
    let word=data.at_or(slot,0);
    let old=wrapping_shr(word,bits) & 255;
    let add=if old>159 {255-old} else {96};
    return data.set(slot,word+wrapping_shl(add,bits));
}

// The longest covariance column spreads broad splats across neighbouring
// cells. Ties are resolved Y before Z before X, as in Studio's deposit.
pub fn deposit(g:Grid,data:Buffer<u32>,p:r.Point,c:r.Matrix)->Buffer<u32> {
    let q=cellSpace(g,p);
    let one=put(g,data,q);
    let sx=sqrt(r.max(0f64,c.x.x));
    let sy=sqrt(r.max(0f64,c.y.y));
    let sz=sqrt(r.max(0f64,c.z.z));
    let radius=r.max(sx,r.max(sy,sz));
    if radius<=0.8f64*g.cell {return one;}
    let column=if sy>=sx && sy>=sz {c.y} else {if sz>=sx && sz>=sy {c.z} else {c.x}};
    let count=r.min(3f64,ceil(radius/g.cell));
    let dir=r.scale(r.unit(column),radius*1.2f64/g.cell);
    var next:Buffer<u32>=one;
    for i in 0..3 {
        let step=f64_from_u32(i+1);
        if step<=count {
            let offset=r.scale(dir,step/count);
            next=put(g,next,r.add(q,offset));
            next=put(g,next,r.sub(q,offset));
        }
    }
    return next;
}
pub fn empty(g:Grid)->Buffer<u32> {return buffer_fill(wrapping_shr(cells(g),2),0);}

// R8 volume texture emulation. A 2x2x2 reduction rounds to UNORM8 at
// both mip levels. Only levels zero and two are ever sampled. Four
// adjacent X cells occupy a little-endian word, X then Y then Z.
fn average8(words:List<u32>,i:u32,row:u32,plane:u32)->u32 {
    let a=value(words,i)+value(words,i+1)+value(words,i+row)+value(words,i+row+1);
    let j=i+plane;
    let b=value(words,j)+value(words,j+1)+value(words,j+row)+value(words,j+row+1);
    return wrapping_shr(a+b+4,3);
}
fn coarseCell(g:Grid,words:List<u32>,cell:u32)->u32 {
    let nx=wrapping_shr(g.nx,2);
    let ny=wrapping_shr(g.ny,2);
    let row=quot_or(cell,nx,0);
    let z=quot_or(row,ny,0);
    if z>=wrapping_shr(g.nz,2) {return 0;}
    let plane=g.nx*g.ny;
    let first=4*((cell-row*nx)+g.nx*(row-z*ny)+plane*z);
    var sum:u32=0;
    for i in 0..8 {
        let index=first+2*(i & 1)+g.nx*(i & 2)+plane*wrapping_shr(i & 4,1);
        sum=sum+average8(words,index,g.nx,plane);
    }
    return wrapping_shr(sum+4,3);
}
fn coarseWord(g:Grid,words:List<u32>,i:u32)->u32 {
    let a=coarseCell(g,words,4*i);
    let b=coarseCell(g,words,4*i+1);
    let c=coarseCell(g,words,4*i+2);
    let d=coarseCell(g,words,4*i+3);
    return a | wrapping_shl(b,8) | wrapping_shl(c,16) | wrapping_shl(d,24);
}
pub fn finish(g:Grid,fine:Buffer<u32>)->Field {
    let words=fine.freeze();
    let count=wrapping_shr(cells(g)+255,8);
    let mip=buffer_fill(count,0).freeze().map_indexed(fn(i)=>fn(v)=>coarseWord(g,words,i));
    return Field{grid:g,words:words.concat(mip)};
}
pub fn build(g:Grid,casters:List<Caster>)->Field {
    var data:Buffer<u32>=empty(g);
    for d in casters {
        if casterKind(d)!=0 {data=deposit(g,data,d.position,d.cov);}
    }
    return finish(g,data);
}

// LINEAR_MIPMAP_NEAREST samples texel centres at i+1/2. Coordinates on
// an outer face are clamped to its adjacent texel, positions beyond it
// are empty. A contact receiver itself must lie strictly inside the box.
record Axis {a:u32,b:u32,t:f64,}
fn axis(x:f64,n:u32)->Axis {
    let p=r.min(f64_from_u32(n-1),r.max(0f64,x-0.5f64));
    let i=uint(floor(p));
    return Axis{a:i,b:if i+1<n {i+1} else {i},t:p-floor(p)};
}
fn xSample(words:List<u32>,row:u32,x:Axis)->f64 {
    return r.mix(f64_from_u32(value(words,row+x.a)),f64_from_u32(value(words,row+x.b)),x.t);
}
fn planeSample(words:List<u32>,first:u32,width:u32,x:Axis,y:Axis)->f64 {
    return r.mix(xSample(words,first+width*y.a,x),xSample(words,first+width*y.b,x),y.t);
}
fn sampleCells(field:Field,q:r.Point,coarse:Bool)->f64 {
    let g=field.grid;
    let lod:u32=if coarse {2} else {0};
    let nx=wrapping_shr(g.nx,lod);
    let ny=wrapping_shr(g.ny,lod);
    let nz=wrapping_shr(g.nz,lod);
    let scale=if coarse {0.25f64} else {1f64};
    let offset=if coarse {cells(g)} else {0};
    let x=axis(q.x*scale,nx);
    let y=axis(q.y*scale,ny);
    let z=axis(q.z*scale,nz);
    let a=planeSample(field.words,offset+z.a*nx*ny,nx,x,y);
    let b=planeSample(field.words,offset+z.b*nx*ny,nx,x,y);
    return r.mix(a,b,z.t)/255f64;
}
pub fn sample(field:Field,p:r.Point,coarse:Bool)->f64 {
    let q=cellSpace(field.grid,p);
    return if inside(field.grid,q) {sampleCells(field,q,coarse)} else {0f64};
}
pub fn at(field:Field,p:r.Point)->f64 {return sample(field,p,false);}
fn offset(p:r.Point,n:r.Point,t:f64)->r.Point {return r.add(p,r.scale(n,t));}
fn transmit(density:f64,dark:f64)->f64 {
    return 1f64-r.smooth((density*dark-0.16f64)/0.34f64);
}
pub fn visible(field:Field,a:r.Point,b:r.Point,jitter:f64)->f64 {
    let delta=r.sub(b,a);
    let distance=r.magnitude(delta);
    if distance<1e-4f64 {return 1f64;}
    let dir=r.scale(delta,1f64/distance);
    let g=field.grid;
    var t:f64=g.cell*(0.6f64+jitter);
    var clear:f64=1f64;
    for i in 0..72 {
        if t<distance && clear>=0.04f64 {
            let q=cellSpace(g,offset(a,dir,t));
            if inside(g,q) && sampleCells(field,q,true)>0f64 {
                clear=clear*transmit(sampleCells(field,q,false),g.dark);
                t=t+g.cell;
            } else {t=t+2.5f64*g.cell;}
        }
    }
    return if clear<0.04f64 {0f64} else {clear};
}
fn contactPair(field:Field,p:r.Point,n:r.Point,t:r.Point,reach:f64)->f64 {
    let dir=r.unit(offset(t,n,0.55f64));
    let v=field.grid.cell;
    let a=at(field,offset(p,dir,r.max(1.9f64*v,reach*0.42f64)));
    let b=at(field,offset(p,dir,r.max(3f64*v,reach*0.9f64)));
    return 0.62f64*a+0.3f64*b;
}
pub fn contact(field:Field,p:r.Point,n:r.Point,reach:f64)->f64 {
    let basis=if r.max(n.y,-n.y)<0.9f64 {r.point(0f64,1f64,0f64)} else {r.point(1f64,0f64,0f64)};
    let tangent=r.unit(r.cross(n,basis));
    let bitangent=r.cross(n,tangent);
    let v=field.grid.cell;
    let first=r.max(1.7f64*v,reach*0.3f64);
    let a=0.8f64*at(field,offset(p,n,first));
    let b=0.4f64*at(field,offset(p,n,r.max(reach*0.7f64,first+v)));
    let c=contactPair(field,p,n,tangent,reach)+contactPair(field,p,n,r.scale(tangent,-1f64),reach);
    let d=contactPair(field,p,n,bitangent,reach)+contactPair(field,p,n,r.scale(bitangent,-1f64),reach);
    return r.sat((a+b+c+d)/2.4f64);
}
pub fn lampVisibility(field:Field,p:r.Point,n:r.Point,l:Lamp)->f64 {
    if l.shadow<=0f64 {return 1f64;}
    let start=offset(p,n,2.2f64*field.grid.cell);
    let dv=r.sub(l.position,start);
    let dist=r.magnitude(dv);
    if dist>=l.reach {return 1f64;}
    let axis=r.unit(r.point(1e-5f64-dv.z,0f64,dv.x));
    let side=r.scale(axis,0.7f64*l.radius);
    let keep=r.max(0f64,1f64-l.clearance/r.max(dist,1e-3f64));
    let a=visible(field,start,offset(start,r.add(dv,side),keep),0.25f64);
    let b=visible(field,start,offset(start,r.sub(dv,side),keep),0.75f64);
    return 0.5f64*(a+b);
}
pub fn unlit()->Lamp {
    return Lamp{position:r.zero(),reach:0f64,power:0f64,radius:0f64,shadow:0f64,clearance:0f64};
}
// Use zero reach to disable contact for this receiver. Passing unlit()
// for either of the two shadowed lamps leaves its visibility at one.
pub fn bake(field:Field,p:r.Point,n:r.Point,reach:f64,first:Lamp,second:Lamp)->Cache {
    let q=cellSpace(field.grid,p);
    let g=field.grid;
    let enabled=reach>0f64 && q.x>0f64 && q.y>0f64 && q.z>0f64 &&
        q.x<f64_from_u32(g.nx) && q.y<f64_from_u32(g.ny) && q.z<f64_from_u32(g.nz);
    let occlusion=if enabled {contact(field,p,n,reach)} else {0f64};
    return Cache{contact:occlusion,first:lampVisibility(field,p,n,first),second:lampVisibility(field,p,n,second)};
}
fn unorm(x:f64)->u32 {return uint(floor(0.5f64+255f64*r.sat(x)));}
pub fn cacheWord(c:Cache)->u32 {
    return unorm(c.contact) | wrapping_shl(unorm(c.first),8) | wrapping_shl(unorm(c.second),16) | 4278190080;
}
pub fn receives(index:u32,a:u32,b:u32,c:u32,d:u32)->Bool {
    return (index>=a && index<b) || (index>=c && index<d);
}

// Rebirth evaluates the distance and disc-facing terms per draw. Only
// visibility is cached. Later lamps receive a visibility of one.
fn disc(c:r.Matrix,delta:r.Point,d2:f64)->f64 {
    let pp=(c.x.x+c.y.y+c.z.z)/2.4253f64;
    if pp<=0f64 {return 0f64;}
    let v=r.sub(r.apply(c,delta),r.scale(delta,pp));
    return sqrt(r.sat(r.dot(delta,v)/(-0.5747f64*pp*r.max(d2,1e-4f64))));
}
pub fn lamp(p:r.Point,c:r.Matrix,l:Lamp,visibility:f64,strand:Bool)->f64 {
    let d=r.sub(l.position,p);
    let d2=r.dot(d,d);
    if l.reach<=0f64 || d2>=l.reach*l.reach {return 0f64;}
    let fade=1f64-sqrt(d2)/l.reach;
    let facing=if strand {0.6f64} else {disc(c,d,d2)};
    let shade=if l.shadow>0f64 {r.mix(1f64,visibility,l.shadow)} else {1f64};
    return fade*fade*l.power*(0.3f64+0.7f64*facing)*shade;
}
pub fn shadeSteps(cache:Cache,flags:u32,alpha:f64,strength:f64,steps:f64)->f64 {
    if cache.contact<=0.04f64 || (flags & 22)!=0 || alpha<1f64 {return 0f64;}
    return cache.contact*strength*steps;
}
pub fn bayer(x:u32,y:u32)->f64 {
    let low=2*((x ^ y) & 1)+(y & 1);
    let high=((x ^ y) & 2)+wrapping_shr(y & 2,1);
    return (f64_from_u32(low*4+high)+0.5f64)/16f64;
}

// Receiver ranges are half open. Prime all affected 512-wide rows on
// load, then distribute the next pass across refresh successive frames.
record Window {first:u32,end:u32,next:u32,}
pub fn refreshRows(count:u32,start:u32,end:u32,cursor:u32,fresh:Bool,refresh:u32)->Window {
    let rows=quot_or(count,512,0)+choose(rem_or(count,512,0)>0,1,0);
    let stop=if end<count {end} else {count};
    if start>=stop {return Window{first:0,end:0,next:0};}
    let low=wrapping_shr(start,9);
    let high=if stop==count {rows} else {wrapping_shr(stop-1,9)+1};
    let span=high-low;
    let rate=if refresh==0 {6} else {refresh};
    let width=if fresh {quot_or(span-1,rate,0)+1} else {span};
    let first=if fresh && cursor>=low && cursor<high {cursor} else {low};
    let last=if first+width>high {high} else {first+width};
    return Window{first:first,end:last,next:if last==high {low} else {last}};
}

fn fract(x:f64)->f64 {return x-floor(x);}
fn floored(p:r.Point)->r.Point {return r.point(floor(p.x),floor(p.y),floor(p.z));}
fn hash(p:r.Point,k:r.Point)->f64 {return fract(math.sin(r.dot(p,k))*43758.5453f64);}
pub fn airLamp(p:r.Point,l:Lamp)->f64 {
    let d=r.magnitude(r.sub(l.position,p));
    if d>=l.reach {return 0f64;}
    let fade=1f64-d/l.reach;
    return fade*fade*l.power;
}
// The returned number of palette hops is bounded by the three-stage ramp.
pub fn lighterSteps(p:r.Point,amount:f64,gain:f64,stationary:Bool)->u32 {
    if amount<=0f64 {return 0;}
    let noise=hash(floored(r.scale(p,1f64/0.22f64)),r.point(12.9898f64,78.233f64,37.719f64));
    let hops=floor(amount*gain+(noise-0.5f64)*0.5f64);
    return uint(r.max(0f64,r.min(if stationary {3f64} else {1f64},hops)));
}
record Light {sum:f64,lit:f64,steps:u32,}
pub fn evaluate(p:r.Point,c:r.Matrix,lights:List<Lamp>,cache:Cache,flags:u32,alpha:f64,
        strand:Bool,air:Bool,gain:f64,stationary:Bool)->Light {
    let solid=(flags & 22)==0 && alpha>=1f64;
    var sum:f64=0f64;
    var glow:f64=0f64;
    for i in 0..8 {
        if i<length(lights) {
            let l=lights.at_or(i,unlit());
            let vis=if i==0 {cache.first} else {if i==1 {cache.second} else {1f64}};
            if air {glow=glow+airLamp(p,l);}
            if solid {sum=sum+lamp(p,c,l,vis,strand);}
        }
    }
    let lit=if sum>0f64 {sum*1.8f64} else {glow*0.5f64};
    return Light{sum:sum,lit:r.sat(lit),steps:lighterSteps(p,sum,gain,stationary)};
}

// The host supplies view rays and palette decisions. These operations are
// independent of the projection, worksurface dimensions and palette size.
record Mist {center:r.Point,extent:r.Point,density:f64,grain:f64,}
record Scatter {rgb:r.Point,transmission:f64,}
fn noiseX(i:r.Point,t:f64)->f64 {
    let h=r.point(127.1f64,311.7f64,74.7f64);
    return r.mix(hash(i,h),hash(r.point(i.x+1f64,i.y,i.z),h),t);
}
fn noiseY(i:r.Point,x:f64,y:f64)->f64 {
    return r.mix(noiseX(i,x),noiseX(r.point(i.x,i.y+1f64,i.z),x),y);
}
fn mistNoise(p:r.Point)->f64 {
    let i=floored(p);
    let x=r.smooth(fract(p.x));
    let y=r.smooth(fract(p.y));
    return r.mix(noiseY(i,x,y),noiseY(r.point(i.x,i.y,i.z+1f64),x,y),r.smooth(fract(p.z)));
}
pub fn mistDensity(p:r.Point,m:Mist,time:f64)->f64 {
    let d=r.sub(p,m.center);
    let q=r.point(d.x/m.extent.x,d.y/m.extent.y,d.z/m.extent.z);
    let fade=1f64-r.dot(q,q);
    if fade<=0f64 {return 0f64;}
    let drift=r.point(0.11f64*time,-0.06f64*time,0.08f64*time);
    let noise=mistNoise(offset(drift,p,m.grain));
    return m.density*fade*fade*(0.45f64+1.1f64*noise);
}
pub fn mistLamp(p:r.Point,l:Lamp,color:r.Point,visibility:f64)->r.Point {
    let d=r.magnitude(r.sub(l.position,p));
    return r.scale(color,airLamp(p,l)*visibility/(0.35f64+0.65f64*d));
}
pub fn mistStep(a:Scatter,light:r.Point,density:f64,dt:f64,dim:f64)->Scatter {
    let amount=density*dt;
    return Scatter{rgb:offset(a.rgb,light,a.transmission*amount),
        transmission:a.transmission*math.exp(-amount*dim)};
}
pub fn mistColor(base:r.Point,a:Scatter,gain:f64,levels:f64,threshold:f64)->r.Point {
    let dim=r.scale(base,r.mix(1f64,a.transmission,0.8f64));
    let lum=r.dot(a.rgb,r.point(0.3f64,0.55f64,0.15f64));
    if lum<=0f64 {return dim;}
    let alpha=r.min(1.5f64,lum*gain);
    let q=if levels>0f64 {floor(alpha*levels+0.5f64+(threshold-0.5f64)*0.6f64)/levels} else {alpha};
    return offset(dim,a.rgb,q/lum);
}
pub fn airCoverage(alpha:f64,levels:f64,most:f64,threshold:f64,blend:Bool)->f64 {
    if alpha<=0.004f64 {return 0f64;}
    let al=r.min(alpha,most);
    let q=if levels>0f64 {floor(al*levels+0.5f64)/levels} else {al};
    return if blend {r.min(q,most)} else {if q>threshold {1f64} else {0f64}};
}

graphics {
    // Bind Field.words once. The shader uses the same R8 layout on
    // WGSL and WebGL2, including the CLAMP_TO_EDGE half-texel offsets.
    @group(0) @binding(30) storage volumeVoxels:Array<u32>;

    record VolumeField {origin:Vec3<f32>,dims:Vec3<u32>,cell:f32,dark:f32,}
    record VolumeLamp {
        position:Vec3<f32>,reach:f32,power:f32,radius:f32,shadow:f32,clearance:f32,
    }

    fn volumeCovariance(a:Vec3<f32>,b:Vec3<f32>)->Mat3<f32> {
        return Mat3<f32>(a,Vec3<f32>(a.y,b.x,b.y),Vec3<f32>(a.z,b.y,b.z));
    }
    fn volumeDabNormal(c:Mat3<f32>,toward:Vec3<f32>)->Vec3<f32> {
        var hint=Vec3<f32>(0.0,1.0,0.0);
        if dot(toward,toward)>1e-12 {hint=normalize(toward);}
        let t=c[0].x+c[1].y+c[2].z;
        let a=Mat3<f32>(Vec3<f32>(t,0.0,0.0),Vec3<f32>(0.0,t,0.0),Vec3<f32>(0.0,0.0,t))-c;
        let square=a*a;
        let n=square*(square*hint);
        let len=length(n);
        if len>1e-20 {return n/len;}
        return hint;
    }
    fn volumeNormal(c:Mat3<f32>,supplied:Vec3<f32>)->Vec3<f32> {
        if dot(supplied,supplied)>0.25 {return normalize(supplied);}
        return volumeDabNormal(c,Vec3<f32>(0.03,1.0,0.02));
    }
    fn volumeDecodeNormal(word:u32)->Vec3<f32> {
        let bytes=Vec3<f32>(f32(word&255u),f32((word>>8u)&255u),f32((word>>16u)&255u));
        return bytes/127.5-Vec3<f32>(1.0,1.0,1.0);
    }
    fn volumeInside(g:VolumeField,q:Vec3<f32>)->Bool {
        return all(q>=Vec3<f32>(0.0,0.0,0.0)) && all(q<=Vec3<f32>(g.dims));
    }
    fn volumeTexel(i:u32)->f32 {
        let word=volumeVoxels[i>>2u];
        return f32((word>>((i&3u)*8u))&255u)/255.0;
    }
    fn volumeRow(row:u32,a:u32,b:u32,x:f32)->f32 {
        return mix(volumeTexel(row+a),volumeTexel(row+b),x);
    }
    fn volumeCells(g:VolumeField,q:Vec3<f32>,coarse:Bool)->f32 {
        var dims=g.dims;
        var base=0u;
        var scale=1.0;
        if coarse {
            base=dims.x*dims.y*dims.z;
            dims=dims/4u;
            scale=0.25;
        }
        let last=dims-Vec3<u32>(1u,1u,1u);
        let t=clamp(q*scale-Vec3<f32>(0.5,0.5,0.5),Vec3<f32>(0.0,0.0,0.0),Vec3<f32>(last));
        let a=Vec3<u32>(t);
        let b=min(a+Vec3<u32>(1u,1u,1u),last);
        let k=fract(t);
        let low=base+dims.x*dims.y*a.z;
        let high=base+dims.x*dims.y*b.z;
        let y0=dims.x*a.y;
        let y1=dims.x*b.y;
        let z0=mix(volumeRow(low+y0,a.x,b.x,k.x),volumeRow(low+y1,a.x,b.x,k.x),k.y);
        let z1=mix(volumeRow(high+y0,a.x,b.x,k.x),volumeRow(high+y1,a.x,b.x,k.x),k.y);
        return mix(z0,z1,k.z);
    }
    fn volumeAt(g:VolumeField,p:Vec3<f32>)->f32 {
        let q=(p-g.origin)/g.cell;
        if !volumeInside(g,q) {return 0.0;}
        return volumeCells(g,q,false);
    }
    fn volumeVisible(g:VolumeField,a:Vec3<f32>,b:Vec3<f32>,jitter:f32)->f32 {
        let len=length(b-a);
        if len<0.0001 {return 1.0;}
        let dir=(b-a)/len;
        var t=g.cell*(0.6+jitter);
        var clear=1.0;
        for (var i=0u; i<72u; i=i+1u) {
            if t>=len || clear<0.04 {break;}
            let q=(a+dir*t-g.origin)/g.cell;
            if !volumeInside(g,q) || volumeCells(g,q,true)<=0.0 {
                t=t+2.5*g.cell;
            } else {
                clear=clear*(1.0-smoothstep(0.16,0.5,volumeCells(g,q,false)*g.dark));
                t=t+g.cell;
            }
        }
        if clear<0.04 {return 0.0;}
        return clear;
    }
    fn volumeContactPair(g:VolumeField,p:Vec3<f32>,n:Vec3<f32>,t:Vec3<f32>,reach:f32)->f32 {
        let dir=normalize(t+n*0.55);
        let a=volumeAt(g,p+dir*max(1.9*g.cell,reach*0.42));
        let b=volumeAt(g,p+dir*max(3.0*g.cell,reach*0.9));
        return 0.62*a+0.3*b;
    }
    fn volumeContact(g:VolumeField,p:Vec3<f32>,n:Vec3<f32>,reach:f32)->f32 {
        var basis=Vec3<f32>(0.0,1.0,0.0);
        if abs(n.y)>=0.9 {basis=Vec3<f32>(1.0,0.0,0.0);}
        let t=normalize(cross(n,basis));
        let v=cross(n,t);
        let first=max(1.7*g.cell,reach*0.3);
        let a=0.8*volumeAt(g,p+n*first);
        let b=0.4*volumeAt(g,p+n*max(first+g.cell,reach*0.7));
        let c=volumeContactPair(g,p,n,t,reach)+volumeContactPair(g,p,n,-t,reach);
        let d=volumeContactPair(g,p,n,v,reach)+volumeContactPair(g,p,n,-v,reach);
        return clamp((a+b+c+d)/2.4,0.0,1.0);
    }
    fn volumeLampVisibility(g:VolumeField,p:Vec3<f32>,n:Vec3<f32>,light:VolumeLamp)->f32 {
        if light.shadow<=0.0 {return 1.0;}
        let start=p+n*(2.2*g.cell);
        let dv=light.position-start;
        let dist=length(dv);
        if dist>=light.reach {return 1.0;}
        let axis=Vec3<f32>(1e-5-dv.z,0.0,dv.x);
        let side=axis*(0.7*light.radius/max(1e-20,length(axis)));
        let keep=max(0.0,1.0-light.clearance/max(0.001,dist));
        let a=volumeVisible(g,start,start+(dv+side)*keep,0.25);
        let b=volumeVisible(g,start,start+(dv-side)*keep,0.75);
        return 0.5*(a+b);
    }
    fn volumeBake(g:VolumeField,p:Vec3<f32>,n:Vec3<f32>,reach:f32,first:VolumeLamp,second:VolumeLamp)->Vec3<f32> {
        let q=(p-g.origin)/g.cell;
        var occ=0.0;
        if reach>0.0 && all(q>Vec3<f32>(0.0,0.0,0.0)) && all(q<Vec3<f32>(g.dims)) {
            occ=volumeContact(g,p,n,reach);
        }
        return Vec3<f32>(occ,volumeLampVisibility(g,p,n,first),volumeLampVisibility(g,p,n,second));
    }
    fn volumeLamp(p:Vec3<f32>,cov:Mat3<f32>,light:VolumeLamp,visibility:f32,strand:Bool)->f32 {
        let d=light.position-p;
        let d2=dot(d,d);
        if light.reach<=0.0 || d2>=light.reach*light.reach {return 0.0;}
        let fade=1.0-sqrt(d2)/light.reach;
        let pp=(cov[0].x+cov[1].y+cov[2].z)/2.4253;
        var facing=0.0;
        if strand {facing=0.6;}
        else if pp>0.0 {facing=sqrt(clamp(dot(d,cov*d-d*pp)/(-0.5747*pp*max(d2,0.0001)),0.0,1.0));}
        var shade=1.0;
        if light.shadow>0.0 {shade=mix(1.0,visibility,light.shadow);}
        return fade*fade*light.power*(0.3+0.7*facing)*shade;
    }
    fn volumeShadeSteps(cache:Vec3<f32>,flags:u32,alpha:f32,strength:f32,steps:f32)->f32 {
        if cache.x<=0.04 || (flags&22u)!=0u || alpha<1.0 {return 0.0;}
        return cache.x*strength*steps;
    }
    fn volumeBayer(x:u32,y:u32)->f32 {
        let low=2u*((x^y)&1u)+(y&1u);
        let high=((x^y)&2u)+((y&2u)>>1u);
        return (f32(4u*low+high)+0.5)/16.0;
    }
    fn volumeAirLamp(p:Vec3<f32>,light:VolumeLamp)->f32 {
        let d=length(light.position-p);
        if d>=light.reach {return 0.0;}
        let fade=1.0-d/light.reach;
        return fade*fade*light.power;
    }
    fn volumeLighterSteps(p:Vec3<f32>,amount:f32,gain:f32,stationary:Bool)->u32 {
        if amount<=0.0 {return 0u;}
        let noise=fract(sin(dot(floor(p/0.22),Vec3<f32>(12.9898,78.233,37.719)))*43758.5453);
        let count=clamp(floor(amount*gain+(noise-0.5)*0.5),0.0,3.0);
        if !stationary {return min(1u,u32(count));}
        return u32(count);
    }
    fn volumeMistHash(p:Vec3<f32>)->f32 {
        return fract(sin(dot(p,Vec3<f32>(127.1,311.7,74.7)))*43758.5453);
    }
    fn volumeMistPlane(p:Vec3<f32>,t:Vec2<f32>)->f32 {
        let a=mix(volumeMistHash(p),volumeMistHash(p+Vec3<f32>(1.0,0.0,0.0)),t.x);
        let b=mix(volumeMistHash(p+Vec3<f32>(0.0,1.0,0.0)),volumeMistHash(p+Vec3<f32>(1.0,1.0,0.0)),t.x);
        return mix(a,b,t.y);
    }
    fn volumeMistDensity(p:Vec3<f32>,center:Vec4<f32>,extent:Vec4<f32>,time:f32)->f32 {
        let q=(p-center.xyz)/extent.xyz;
        let fade=1.0-dot(q,q);
        if fade<=0.0 {return 0.0;}
        let pos=p*extent.w+Vec3<f32>(0.11,-0.06,0.08)*time;
        let i=floor(pos);
        let f=fract(pos);
        let t=f*f*(Vec3<f32>(3.0,3.0,3.0)-2.0*f);
        let noise=mix(volumeMistPlane(i,t.xy),volumeMistPlane(i+Vec3<f32>(0.0,0.0,1.0),t.xy),t.z);
        return center.w*fade*fade*(0.45+1.1*noise);
    }
    fn volumeMistLamp(p:Vec3<f32>,light:VolumeLamp,color:Vec3<f32>,visibility:f32)->Vec3<f32> {
        let d=length(light.position-p);
        return color*(volumeAirLamp(p,light)*visibility/(0.35+0.65*d));
    }
    // Start with (0,0,0,1). RGB accumulates scattering, W carries
    // transmittance to the next sample along a depth-clipped ray.
    fn volumeMistStep(a:Vec4<f32>,light:Vec3<f32>,density:f32,dt:f32,dim:f32)->Vec4<f32> {
        let amount=density*dt;
        return Vec4<f32>(a.xyz+light*(a.w*amount),a.w*exp(-amount*dim));
    }
    fn volumeMistColor(base:Vec3<f32>,a:Vec4<f32>,gain:f32,levels:f32,threshold:f32)->Vec3<f32> {
        let dim=base*mix(1.0,a.w,0.8);
        let lum=dot(a.xyz,Vec3<f32>(0.3,0.55,0.15));
        if lum<=0.0 {return dim;}
        var alpha=min(lum*gain,1.5);
        if levels>0.0 {alpha=floor(alpha*levels+0.5+(threshold-0.5)*0.6)/levels;}
        return dim+a.xyz*(alpha/lum);
    }
    fn volumeAirCoverage(alpha:f32,levels:f32,most:f32,threshold:f32,blend:Bool)->f32 {
        if alpha<=0.004 {return 0.0;}
        var q=min(alpha,most);
        if levels>0.0 {q=floor(q*levels+0.5)/levels;}
        if blend {return min(q,most);}
        if q>threshold {return 1.0;}
        return 0.0;
    }
}
