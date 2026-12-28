module Studio.RenderVolumeLighting;

import "rig.ink" as r;
import "portsky_order.ink" as sort;
import "js_math.ink" as math;
import "js_number.ink" as number;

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
// Metadata is assigned to a Uint8Array even when an authored channel
// is out of range. A missing direction uses Studio's neutral sentinel.
fn encode(x:f64)->u32 {return number.uint32(127.5f64+127.5f64*x)&255;}
pub fn normalWord(n:r.Point)->u32 {
    if !number.truthy(n.x) && !number.truthy(n.y) && !number.truthy(n.z) {return 0x808080;}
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
record Region {lo:r.Point,hi:r.Point,}
fn entire(g:Grid)->Region {
    return Region{lo:r.zero(),hi:r.point(f64_from_u32(g.nx),f64_from_u32(g.ny),f64_from_u32(g.nz))};
}
fn put(g:Grid,data:Buffer<u32>,q:r.Point,box:Region)->Buffer<u32> {
    if q.x<box.lo.x || q.y<box.lo.y || q.z<box.lo.z || q.x>=box.hi.x || q.y>=box.hi.y || q.z>=box.hi.z {return data;}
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
    return depositWithin(g,data,p,c,entire(g));
}
fn depositWithin(g:Grid,data:Buffer<u32>,p:r.Point,c:r.Matrix,box:Region)->Buffer<u32> {
    let q=cellSpace(g,p);
    let one=put(g,data,q,box);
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
            next=put(g,next,r.add(q,offset),box);
            next=put(g,next,r.sub(q,offset),box);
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
    // Air is depth tested against the resolved solids, then blended
    // far-to-near with ONE, ONE_MINUS_SRC_ALPHA on both attachments.
    fn volumeAirAlpha(alpha:f32,g:f32,depth:f32,solidDepth:f32)->f32 {
        let a=select(min(0.99,g),0.99*smoothstep(0.38,0.62,g),alpha>=1.0);
        if a<0.004 || depth>solidDepth+0.0004 {return 0.0;}
        return a;
    }
    fn volumeAirLit(aux:Vec4<f32>,cutoff:f32,threshold:f32)->Bool {
        return aux.z/max(aux.w,0.0001)>cutoff+(threshold-0.5)*0.3;
    }
    fn volumeMistInterval(origin:Vec3<f32>,dir:Vec3<f32>,bounds:Vec4<f32>,limit:f32)->Vec2<f32> {
        let delta=origin-bounds.xyz;
        let b=dot(delta,dir);
        let disc=b*b-dot(delta,delta)+bounds.w*bounds.w;
        if disc<=0.0 {return Vec2<f32>(0.0);}
        let span=sqrt(disc);
        return Vec2<f32>(max(-b-span,0.0),min(-b+span,limit));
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

// Retained volumeLighting.create. Identity tokens stand for the world
// and its light object; zero light means no lighting. Receiver and caster
// runs are half open, in authored splat order.
record Run {first:u32,end:u32,}
record Binding {a:u32,b:u32,weight:f64,}
record Scene {world:u64,light:u64,dabs:List<Caster>,bindings:List<Binding>,bones:List<r.Transform>,normals:List<r.Point>,}
record Options {
    grid:Option<Grid>,cast:List<Run>,skip:List<Run>,contact:List<Run>,shadow:List<Run>,air:List<Run>,
    sway:f64,every:u32,refresh:u32,reach:f64,strength:f64,steps:f64,
}
record Disabled {contact:Bool,shadows:Bool,air:Bool,mist:Bool,}
record Units {volume:u32,normal:u32,air:u32,}
pub fn setup()->Units {return Units{volume:17,normal:18,air:19};}
record Lighting {
    world:u64,light:u64,options:Options,base:List<u32>,volume:Option<Field>,moving:List<u32>,box:Region,
    receivers:Run,band:Window,tick:u32,airIds:List<u32>,normals:List<u32>,width:u32,height:u32,released:Bool,
    units:Units,rows:List<List<u32>>,
}
pub fn enabled()->Disabled {return Disabled{contact:false,shadows:false,air:false,mist:false};}
pub fn defaults(count:u32)->Options {
    let all=[Run{first:0,end:count}];
    return Options{grid:None,cast:all,skip:[],contact:[],shadow:all,air:[],sway:0.5f64,every:6,refresh:6,
        reach:0.36f64,strength:0.48f64,steps:3f64};
}
fn noBand()->Window {return Window{first:0,end:0,next:0};}
fn noBox()->Region {return Region{lo:r.zero(),hi:r.zero()};}
// KIT.rendering.volumeLighting.create
pub fn create()->Lighting {return createWith(setup());}
pub fn createWith(units:Units)->Lighting {
    return Lighting{world:0,light:0,options:defaults(0),base:[],volume:None,moving:[],box:noBox(),
        receivers:Run{first:0,end:0},band:noBand(),tick:0,airIds:[],normals:[],width:0,height:0,released:false,
        units:units,rows:[]};
}
pub fn active(s:Lighting,w:Scene)->Bool {return !s.released && w.light!=0 && s.world==w.world;}
pub fn dispose(s:Lighting)->Lighting {return Lighting{..createWith(s.units),released:true};}
pub fn input(s:Lighting,width:u32,height:u32)->Lighting {
    if s.released || (s.width==width && s.height==height) {return s;}
    return Lighting{..s,width:width,height:height};
}
fn inRuns(runs:List<Run>,i:u32)->Bool {
    return foldl(runs,false,fn(run)=>fn(found)=>found || (i>=run.first && i<run.end));
}
fn receiverSpan(n:u32,o:Options,off:Disabled)->Run {
    let contactRuns:List<Run>=if off.contact {[]} else {o.contact};
    let shadowRuns:List<Run>=if off.shadows {[]} else {o.shadow};
    var a:u32=n;
    var b:u32=0;
    for run in contactRuns.concat(shadowRuns) {
        if run.first<a {a=run.first;}
        if run.end>b {b=run.end;}
    }
    return Run{first:a,end:b};
}
fn ids(runs:List<Run>)->List<u32> {
    var out:Buffer<u32>=Buffer.empty();
    for run in runs {
        if run.end>run.first {
            out=repeat_until(run.end-run.first,out,fn(v)=>false,fn(i)=>fn(v)=>v.push(run.first+i));
        }
    }
    return out.freeze();
}
fn blankCaster()->Caster {return Caster{position:r.zero(),cov:r.identity(),alpha:0f64,tag:0};}
fn lower(a:r.Point,b:r.Point)->r.Point {return r.point(r.min(a.x,b.x),r.min(a.y,b.y),r.min(a.z,b.z));}
fn upper(a:r.Point,b:r.Point)->r.Point {return r.point(r.max(a.x,b.x),r.max(a.y,b.y),r.max(a.z,b.z));}
fn movingBox(g:Grid,dabs:List<Caster>,moving:List<u32>,sway:f64)->Region {
    if length(moving)==0 {return noBox();}
    let big=r.point(1e9f64,1e9f64,1e9f64);
    var lo:r.Point=big;
    var hi:r.Point=r.scale(big,-1f64);
    for i in moving {
        let d=r.sub(dabs.at_or(i,blankCaster()).position,g.origin);
        let q=r.point(d.x/g.cell,d.y/g.cell,d.z/g.cell);
        lo=lower(lo,q);
        hi=upper(hi,q);
    }
    let pad=ceil(choose(sway==0f64,0.5f64,sway)/g.cell);
    let start=r.sub(floored(lo),r.point(pad,pad,pad));
    let end=r.add(r.point(ceil(hi.x),ceil(hi.y),ceil(hi.z)),r.point(pad+1f64,pad+1f64,pad+1f64));
    return Region{lo:upper(r.zero(),start),hi:lower(end,entire(g).hi)};
}
fn posed(w:Scene,i:u32,p:r.Point)->r.Point {
    if length(w.bones)==0 {return p;}
    let binding=w.bindings.at_or(i,Binding{a:0,b:0,weight:0f64});
    let identity=r.Transform{axes:r.identity(),offset:r.zero()};
    let a=r.place(w.bones.at_or(binding.a,identity),p);
    if binding.weight<=0f64 {return a;}
    let b=r.place(w.bones.at_or(binding.b,identity),p);
    return offset(a,r.sub(b,a),binding.weight);
}
// Only the padded subvolume is uploaded in the source. Clip all moving
// deposits to that box, retaining the original covariance at the new center.
fn live(s:Lighting,w:Scene,g:Grid)->Field {
    var data:Buffer<u32>=Buffer.empty();
    for word in s.base {data=data.push(word);}
    for i in s.moving {
        let d=w.dabs.at_or(i,blankCaster());
        data=depositWithin(g,data,posed(w,i,d.position),d.cov,s.box);
    }
    return finish(g,data);
}
fn loadField(s:Lighting,w:Scene,g:Grid,off:Disabled)->Lighting {
    let o=s.options;
    var moving:Buffer<u32>=Buffer.empty();
    var data:Buffer<u32>=empty(g);
    var i:u32=0;
    for d in w.dabs {
        let kind=casterKind(d);
        if kind!=0 && inRuns(o.cast,i) && !inRuns(o.skip,i) {
            if kind==2 {moving=moving.push(i);}
            else {data=deposit(g,data,d.position,d.cov);}
        }
        i=i+1;
    }
    let slots=moving.freeze();
    let receivers=receiverSpan(length(w.dabs),o,off);
    let ready=Lighting{..s,receivers:receivers,rows:blankRows(length(w.dabs),receivers)};
    if length(slots)==0 {return Lighting{..ready,volume:Some(finish(g,data))};}
    let next=Lighting{..ready,base:data.freeze(),moving:slots,box:movingBox(g,w.dabs,slots,o.sway)};
    return Lighting{..next,volume:Some(live(next,w,g))};
}
pub fn load(s:Lighting,w:Scene,o:Options,off:Disabled)->Lighting {
    if s.released {return s;}
    let fresh=Lighting{..createWith(s.units),world:w.world,light:w.light,width:s.width,height:s.height};
    if w.light==0 {return fresh;}
    let count=length(w.dabs);
    let normals:List<u32>=if length(w.normals)>=count {w.normals.take(count).map(fn(n)=>normalWord(n))} else {[]};
    let ready=Lighting{..fresh,options:o,airIds:ids(o.air),normals:normals};
    return o.grid.fold(fn(g)=>loadField(ready,w,g,off),fn(u)=>ready);
}
fn advance(s:Lighting,w:Scene,field:Field,loaded:Bool)->Lighting {
    let every=choose(s.options.every==0,6,s.options.every);
    let move= !loaded && length(s.moving)>0 && length(w.bones)>0 && rem_or(s.tick,every,0)==0;
    let band=refreshRows(length(w.dabs),s.receivers.first,s.receivers.end,s.band.next,s.tick>0,s.options.refresh);
    let next=if move {live(s,w,field.grid)} else {field};
    return Lighting{..s,tick:s.tick+1,volume:Some(next),band:band};
}
pub fn prepare(s:Lighting,w:Scene,o:Options,off:Disabled)->Lighting {
    return prepareWith(s,w,o,off,[]);
}
pub fn prepareWith(s:Lighting,w:Scene,o:Options,off:Disabled,lamps:List<Lamp>)->Lighting {
    if s.released {return s;}
    let loaded=s.world!=w.world || s.light!=w.light;
    let ready=if loaded {load(s,w,o,off)} else {if w.light!=0 {Lighting{..s,options:o}} else {s}};
    let next=ready.volume.fold(fn(field)=>advance(ready,w,field,loaded),fn(u)=>ready);
    if next.band.end<=next.band.first {return next;}
    return refreshBand(next,w,receiverPass(next,w,off,lamps,[]));
}

record AirPass {next:Lighting,draw:Bool,order:List<u32>,}
fn airOn(s:Lighting,off:Disabled)->Bool {return !off.air && length(s.airIds)>0;}
pub fn wants(s:Lighting,w:Scene,off:Disabled,mists:List<Mist>)->Bool {
    return active(s,w) && (airOn(s,off) || (!off.mist && length(mists)>0));
}
// Off-screen rows keep their authored positions in ids but are not drawn.
// Depth is narrowed before sorting; equal keys retain run order.
pub fn drawAir(s:Lighting,w:Scene,off:Disabled,viewZ:r.Point,translation:f64,width:u32,height:u32)->AirPass {
    if !active(s,w) || !airOn(s,off) {return AirPass{next:s,draw:false,order:[]};}
    var depth:Buffer<f64>=Buffer.empty();
    var visibleIds:Buffer<u32>=Buffer.empty();
    for id in s.airIds {
        let d=w.dabs.at_or(id,blankCaster());
        if d.alpha>0f64 && d.position.y>= -30f64 {
            visibleIds=visibleIds.push(id);
            depth=depth.push(math.fround(r.dot(viewZ,d.position)+translation));
        }
    }
    let kept=visibleIds.freeze();
    let sorted=sort.sortedIndices(depth.freeze(),kept.map_indexed(fn(i)=>fn(v)=>i));
    return AirPass{next:input(s,width,height),draw:true,order:sorted.map(fn(i)=>kept.at_or(i,0))};
}
fn swatch(w:u32)->r.Point {
    return r.point(f64_from_u32(wrapping_shr(w,16)&255)/255f64,f64_from_u32(wrapping_shr(w,8)&255)/255f64,
        f64_from_u32(w&255)/255f64);
}
fn familyHue(c:r.Point)->f64 {
    let hi=r.max(c.x,r.max(c.y,c.z));
    let d=hi-r.min(c.x,r.min(c.y,c.z));
    if d<0.04f64 {return -1f64;}
    if hi==c.x {
        let h=(c.y-c.z)/d+6f64;
        return (h-6f64*floor(h/6f64))*60f64;
    }
    return if hi==c.y {((c.z-c.x)/d+2f64)*60f64} else {((c.x-c.y)/d+4f64)*60f64};
}
record Tone {hue:f64,lum:f64,}
fn tone(c:r.Point)->Tone {return Tone{hue:familyHue(c),lum:r.dot(c,r.point(0.299f64,0.587f64,0.114f64))};}
fn distanceHue(a:f64,b:f64)->f64 {
    if a<0f64 || b<0f64 {return choose(a<0f64 && b<0f64,0f64,99f64);}
    let h=b-a+540f64;
    return math.abs(h-floor(h/360f64)*360f64-180f64);
}
fn darkerIndex(colors:List<Tone>,i:u32)->u32 {
    if i>=length(colors) {return i;}
    let c=colors.at_or(i,Tone{hue:0f64,lum:0f64});
    var score:f64=1e9f64;
    var best:u32=i;
    var j:u32=0;
    for q in colors {
        let delta=c.lum-q.lum;
        let h=distanceHue(c.hue,q.hue);
        let value=delta+h/300f64;
        if j!=0 && delta>=0.03f64 && h<=40f64 && value<score {score=value;best=j;}
        j=j+1;
    }
    return best;
}
pub fn darker(palette:List<u32>)->List<u32> {
    let colors=palette.take(64).map(fn(w)=>tone(swatch(w)));
    return buffer_fill(64,0).freeze().map_indexed(fn(i)=>fn(v)=>darkerIndex(colors,i));
}
pub fn lampSource(position:r.Point,reach:f64,power:f64)->Lamp {
    return Lamp{position:position,reach:reach,power:power,radius:0.2f64,shadow:1f64,clearance:0.3f64};
}
// An explicitly empty dynamic list also overrides animation lamps.
// Mist uses the unmodified animation list, independently of this choice.
pub fn lampsOf(dynamic:Option<List<Lamp>>,animation:List<Lamp>)->List<Lamp> {
    return dynamic.fold(fn(v)=>v,fn(u)=>animation).take(8);
}
record Pass {cache:Bool,reach:f64,strength:f64,steps:f64,contact:List<Run>,shadow:List<Run>,lamps:List<Lamp>,fdn:List<u32>,}
pub fn begin(s:Lighting,w:Scene,off:Disabled,lamps:List<Lamp>,palette:List<u32>)->Pass {
    let on=active(s,w) && w.light==s.light;
    return receiverPass(s,w,off,lamps,if on {darker(palette)} else {[]});
}
fn receiverPass(s:Lighting,w:Scene,off:Disabled,lamps:List<Lamp>,fdn:List<u32>)->Pass {
    let cache=active(s,w) && w.light==s.light && s.receivers.first<s.receivers.end;
    let o=s.options;
    let contactOn=cache && !off.contact && length(o.contact)>0;
    let lights=lamps.take(8).map(fn(l)=>if off.shadows || length(o.shadow)==0 {Lamp{..l,shadow:0f64}} else {l});
    return Pass{cache:cache,reach:if contactOn {choose(o.reach==0f64,0.36f64,o.reach)} else {0f64},
        strength:choose(contactOn,o.strength,0f64),steps:if contactOn {choose(o.steps==0f64,3f64,o.steps)} else {0f64},
        contact:o.contact.take(2),shadow:o.shadow.take(2),lamps:lights,fdn:fdn};
}
fn bakeReceiver(field:Field,d:Caster,n:r.Point,i:u32,pass:Pass)->u32 {
    let reach=choose(inRuns(pass.contact,i),pass.reach,0f64);
    let shadow=inRuns(pass.shadow,i);
    if reach==0f64 && (!shadow || length(pass.lamps)==0) {return 0xffffff00;}
    let a=if shadow {pass.lamps.at_or(0,unlit())} else {unlit()};
    let b=if shadow {pass.lamps.at_or(1,unlit())} else {unlit()};
    return cacheWord(bake(field,d.position,normal(d.cov,n),reach,a,b));
}
// Only rewrite the scissored band. Outside it the previous RGBA8 value
// survives until that row's turn in the refresh cycle.
pub fn refresh(s:Lighting,w:Scene,pass:Pass,i:u32,previous:u32)->u32 {
    let row=wrapping_shr(i,9);
    if !pass.cache || row<s.band.first || row>=s.band.end {return previous;}
    if i>=length(w.dabs) {return 0xffffff00;}
    let n=if i<length(s.normals) {decodeNormal(s.normals.at_or(i,0))} else {r.zero()};
    return s.volume.fold(fn(field)=>bakeReceiver(field,w.dabs.at_or(i,blankCaster()),n,i,pass),fn(u)=>previous);
}

// The receiver texture is 512 columns wide even for a partial last row.
// Keep each row immutable so a scissor update shares every untouched row.
fn blankRows(count:u32,receivers:Run)->List<List<u32>> {
    if receivers.first>=receivers.end || count==0 {return [];}
    let blank:Buffer<u32>=buffer_fill(512,0xffffff00);
    return buffer_fill(wrapping_shr(count-1,9)+1,blank.freeze()).freeze();
}
fn clipped(runs:List<Run>,start:u32,stop:u32)->List<u32> {
    return ids(runs.map(fn(v)=>Run{first:if v.first>start {v.first} else {start},end:if v.end<stop {v.end} else {stop}}));
}
fn receiverRow(s:Lighting,w:Scene,pass:Pass,y:u32)->List<u32> {
    let start=wrapping_shl(y,9);
    var row:Buffer<u32>=buffer_fill(512,0xffffff00);
    if start>=length(w.dabs) {return row.freeze();}
    let stop=if length(w.dabs)-start>512 {start+512} else {length(w.dabs)};
    // Materialize only the intersections with the two receive channels.
    // All unlit gaps and padded texels are reset by the neutral fill.
    let contacts:List<Run>=if pass.reach>0f64 {pass.contact} else {[]};
    let shadow=pass.lamps.at_or(0,unlit()).shadow>0f64 || pass.lamps.at_or(1,unlit()).shadow>0f64;
    let lights:List<u32>=if shadow {clipped(pass.shadow,start,stop).filter(fn(i)=>!inRuns(contacts,i))} else {[]};
    for i in clipped(contacts,start,stop).concat(lights) {
        row=row.set(i-start,refresh(s,w,pass,i,0xffffff00));
    }
    return row.freeze();
}
fn refreshBand(s:Lighting,w:Scene,pass:Pass)->Lighting {
    let band=s.band;
    let affected=s.rows.drop(band.first).take(band.end-band.first);
    let changed=affected.map_indexed(fn(i)=>fn(row)=>receiverRow(s,w,pass,band.first+i));
    let rows=s.rows.take(band.first).concat(changed).concat(s.rows.drop(band.end));
    return Lighting{..s,rows:rows};
}
pub fn cacheAt(s:Lighting,i:u32)->Cache {
    let word=s.rows.at_or(wrapping_shr(i,9),[]).at_or(i&511,0xffffff00);
    return Cache{contact:f64_from_u32(word&255)/255f64,first:f64_from_u32(wrapping_shr(word,8)&255)/255f64,
        second:f64_from_u32(wrapping_shr(word,16)&255)/255f64};
}

// Composite inputs. Mist lights come from the animation list, independent
// of the dynamic lamps used by the cache. A missing tint is warm white;
// an explicit None suppresses the corresponding lamp.
record Fog {volumes:List<Mist>,colors:List<Option<r.Point>>,steps:u32,levels:f64,dim:f64,gain:f64,reach:f64,lampGain:f64,}
record Glow {light:Lamp,color:r.Point,}
record Clouds {mists:List<Mist>,lamps:List<Glow>,center:r.Point,radius:f64,steps:u32,levels:f64,dim:f64,gain:f64,}
record Camera {eye:r.Point,view:r.Matrix,ortho:Bool,x:f64,y:f64,near:f64,far:f64,}
record Ray {origin:r.Point,dir:r.Point,first:f64,end:f64,}
record Air {levels:f64,most:f64,lit:f64,blend:Bool,palette:List<r.Point>,grade:List<r.Point>,bright:List<r.Point>,}
record Pixel {x:u32,y:u32,depth:f64,base:r.Point,air:r.Point,alpha:f64,auxBlue:f64,auxAlpha:f64,}
pub fn mist(center:r.Point,extent:r.Point)->Mist {
    return Mist{center:center,extent:extent,density:0.3f64,grain:0.7f64};
}
pub fn fog(volumes:List<Mist>)->Fog {
    return Fog{volumes:volumes,colors:[],steps:14,levels:5f64,dim:0.25f64,gain:1f64,reach:1f64,lampGain:1f64};
}
fn uniform(p:r.Point)->r.Point {return r.point(math.fround(p.x),math.fround(p.y),math.fround(p.z));}
fn glow(l:Lamp,tint:r.Point,m:Fog)->Glow {
    let reach=l.reach*choose(m.reach==0f64,1f64,m.reach);
    let lamp=Lamp{..l,position:uniform(l.position),reach:math.fround(reach),power:1f64};
    return Glow{light:lamp,color:uniform(r.scale(tint,l.power*m.lampGain))};
}
fn lampsForFog(m:Fog,lights:List<Lamp>)->List<Glow> {
    var rows:Buffer<Glow>=Buffer.empty();
    var i:u32=0;
    var count:u32=0;
    let warm=r.point(1f64,0.62f64,0.25f64);
    for l in lights {
        let c=m.colors.at_or(i,Some(warm));
        if count<4 && c.fold(fn(v)=>true,fn(u)=>false) {
            rows=rows.push(glow(l,c.fold(fn(v)=>v,fn(u)=>warm),m));
            count=count+1;
        }
        i=i+1;
    }
    return rows.freeze();
}
fn mistUniform(v:Mist)->Mist {
    return Mist{center:uniform(v.center),extent:uniform(v.extent),density:math.fround(v.density),grain:math.fround(v.grain)};
}
pub fn clouds(m:Fog,lights:List<Lamp>)->Clouds {
    let volumes=m.volumes.take(4);
    let big=r.point(1e9f64,1e9f64,1e9f64);
    let lo=foldl(volumes,big,fn(v)=>fn(p)=>lower(p,r.sub(v.center,v.extent)));
    let hi=foldl(volumes,r.scale(big,-1f64),fn(v)=>fn(p)=>upper(p,r.add(v.center,v.extent)));
    let steps=if m.steps==0 {14} else {choose(m.steps<4,4,choose(m.steps>32,32,m.steps))};
    let radius=if length(volumes)==0 {0f64} else {0.5f64*r.magnitude(r.sub(hi,lo))};
    return Clouds{mists:volumes.map(fn(v)=>mistUniform(v)),lamps:lampsForFog(m,lights),
        center:r.scale(r.add(lo,hi),0.5f64),radius:radius,steps:steps,levels:m.levels,dim:m.dim,gain:m.gain};
}
pub fn mistRay(c:Camera,m:Clouds,u:f64,v:f64,depth:f64)->Ray {
    let x=(2f64*u-1f64)*c.x;
    let y=(2f64*v-1f64)*c.y;
    let rv=if c.ortho {r.point(0f64,0f64,-1f64)} else {r.unit(r.point(x,y,-1f64))};
    let view=r.transpose(c.view);
    let dir=r.apply(view,rv);
    let eye=if c.ortho {r.add(c.eye,r.apply(view,r.point(x,y,0f64)))} else {c.eye};
    let stop=if depth>=0.999f64 {1e4f64} else {(c.near+depth*(c.far-c.near))/r.max(-rv.z,0.05f64)};
    let oc=r.sub(eye,m.center);
    let b=r.dot(oc,dir);
    let disc=b*b-r.dot(oc,oc)+m.radius*m.radius;
    if disc<=0f64 {return Ray{origin:eye,dir:dir,first:0f64,end:0f64};}
    return Ray{origin:eye,dir:dir,first:r.max(-b-sqrt(disc),0f64),end:r.min(-b+sqrt(disc),stop)};
}
fn shine(field:Option<Field>,p:r.Point,l:Glow,th:f64)->r.Point {
    if r.magnitude(r.sub(l.light.position,p))>=l.light.reach {return r.zero();}
    let vis=field.fold(fn(f)=>visible(f,p,l.light.position,th),fn(u)=>1f64);
    return mistLamp(p,l.light,l.color,vis);
}
fn scatterAt(field:Option<Field>,m:Clouds,a:Scatter,p:r.Point,dt:f64,time:f64,th:f64)->Scatter {
    let density=foldl(m.mists,0f64,fn(v)=>fn(d)=>d+mistDensity(p,v,time));
    if density<=0f64 {return a;}
    let light=foldl(m.lamps,r.zero(),fn(l)=>fn(sum)=>r.add(sum,shine(field,p,l,th)));
    return mistStep(a,light,density,dt,m.dim);
}
pub fn march(field:Option<Field>,ray:Ray,m:Clouds,time:f64,th:f64,base:r.Point)->r.Point {
    if length(m.mists)==0 || length(m.lamps)==0 || ray.end<=ray.first {return base;}
    let dt=(ray.end-ray.first)/f64_from_u32(m.steps);
    var a:Scatter=Scatter{rgb:r.zero(),transmission:1f64};
    for i in 0..32 {
        if i<m.steps {
            let p=offset(ray.origin,ray.dir,ray.first+(f64_from_u32(i)+th)*dt);
            a=scatterAt(field,m,a,p,dt,time,th);
        }
    }
    return mistColor(base,a,m.gain,m.levels,th);
}
pub fn air(palette:List<u32>,grade:List<r.Point>,lit:List<r.Point>)->Air {
    let colors=palette.take(64).map(fn(w)=>uniform(swatch(w)));
    return Air{levels:6f64,most:0.9f64,lit:0.3f64,blend:false,palette:colors,grade:grade,bright:lit};
}
fn closest(colors:List<r.Point>,p:r.Point)->u32 {
    var distance:f64=1e9f64;
    var best:u32=0;
    var i:u32=0;
    for c in colors {
        let d=r.sub(c,p);
        let score=0.30f64*d.x*d.x+0.55f64*d.y*d.y+0.15f64*d.z*d.z;
        if score<distance {distance=score;best=i;}
        i=i+1;
    }
    return best;
}
// Fragment input is the dab's opacity and its sampled Gaussian value.
// As in the renderer, a solid ember has a smooth but narrow edge.
pub fn airAlpha(alpha:f64,g:f64,depth:f64,solidDepth:f64)->f64 {
    let a=if alpha>=1f64 {0.99f64*r.smooth((g-0.38f64)/0.24f64)} else {r.min(0.99f64,g)};
    return choose(a<0.004f64 || depth>solidDepth+0.0004f64,0f64,a);
}
fn rgba8(x:f64)->f64 {return f64_from_u32(unorm(x))/255f64;}
pub fn airOver(p:Pixel,color:r.Point,lit:f64,a:f64)->Pixel {
    if a<=0f64 {return p;}
    let c=r.add(r.scale(color,a),r.scale(p.air,1f64-a));
    return Pixel{..p,air:r.point(rgba8(c.x),rgba8(c.y),rgba8(c.z)),alpha:rgba8(a+(1f64-a)*p.alpha),
        auxBlue:rgba8(lit*a+(1f64-a)*p.auxBlue),auxAlpha:rgba8(a+(1f64-a)*p.auxAlpha)};
}
pub fn compositeAir(a:Air,p:Pixel,base:r.Point,th:f64)->r.Point {
    let amount=airCoverage(p.alpha,a.levels,a.most,th,a.blend);
    if amount<=0f64 {return base;}
    let i=closest(a.palette,r.scale(p.air,1f64/p.alpha));
    let lit=p.auxBlue/r.max(p.auxAlpha,0.0001f64)>a.lit+(th-0.5f64)*0.3f64;
    let colors=if length(a.grade)==0 {a.palette} else {if lit && length(a.bright)>0 {a.bright} else {a.grade}};
    let color=colors.at_or(i,r.zero());
    return if amount==1f64 {color} else {offset(base,r.sub(color,base),amount)};
}
// finish(grid, fine) finalizes R8 data. This is the separate final pass
// over the completed picture, with air in front of the lit mist.
pub fn composite(s:Lighting,off:Disabled,cam:Camera,m:Clouds,a:Air,time:f64,p:Pixel)->r.Point {
    if s.light==0 || p.x>=s.width || p.y>=s.height {return p.base;}
    let th=bayer(p.x,p.y);
    var base:r.Point=p.base;
    if !off.mist && length(m.mists)>0 && length(m.lamps)>0 {
        let u=(f64_from_u32(p.x)+0.5f64)/f64_from_u32(s.width);
        let v=(f64_from_u32(p.y)+0.5f64)/f64_from_u32(s.height);
        base=march(s.volume,mistRay(cam,m,u,v,p.depth),m,time,th,p.base);
    }
    return if airOn(s,off) {compositeAir(a,p,base,th)} else {base};
}

// Inputs that may change between pictures without rebuilding the static
// volume. An explicitly empty override replaces the entire authored list.
// A missing slot inside a shape list uses the standard lamp dimensions.
record Shape {radius:f64,shadow:f64,clearance:f64,}
record Strands {sun:r.Point,shade:Bool,}
record Sources {
    lamps:List<Lamp>,dynamic:Option<List<Lamp>>,shapes:List<Option<Shape>>,animatedShapes:Option<List<Option<Shape>>>,
    mist:Option<Fog>,animatedMist:Option<Fog>,scatter:Option<r.Point>,strands:Option<Strands>,
}
record Picture {
    next:Lighting,pass:Pass,cacheUnit:u32,shapes:List<Shape>,scatter:r.Point,strands:Strands,clouds:Clouds,wants:Bool,
}
pub fn sources()->Sources {
    return Sources{lamps:[],dynamic:None,shapes:[],animatedShapes:None,mist:None,animatedMist:None,scatter:None,strands:None};
}
pub fn shape(radius:f64,shadow:f64)->Shape {return Shape{radius:radius,shadow:shadow,clearance:0.3f64};}
pub fn strands()->Strands {return Strands{sun:r.point(-0.4f64,0.8f64,0.4f64),shade:true};}
fn lampShapes(f:Sources,shadows:Bool)->List<Shape> {
    let slots=f.animatedShapes.fold(fn(v)=>v,fn(u)=>f.shapes);
    let standard=shape(0.2f64,1f64);
    var out:Buffer<Shape>=Buffer.empty();
    for i in 0..8 {
        let sh=slots.at_or(i,None).fold(fn(v)=>v,fn(u)=>standard);
        out=out.push(Shape{radius:math.fround(sh.radius),shadow:if shadows {math.fround(sh.shadow)} else {0f64},
            clearance:math.fround(sh.clearance)});
    }
    return out.freeze();
}
fn shaped(l:Lamp,s:Shape)->Lamp {
    return Lamp{position:uniform(l.position),reach:math.fround(l.reach),power:math.fround(l.power),
        radius:s.radius,shadow:s.shadow,clearance:s.clearance};
}
fn frameMist(f:Sources,allowed:Bool)->Clouds {
    let m=f.animatedMist.fold(fn(v)=>v,fn(u)=>f.mist.fold(fn(v)=>v,fn(n)=>fog([])));
    if !allowed || length(m.volumes)==0 {return clouds(fog([]),[]);}
    // Fog samples the animation's lamps even with dynamic lamps present.
    return clouds(m,f.lamps);
}
// Prepare the rolling receiver cache, then build the corresponding splat
// and composite inputs. The dormant cache shares the dummy air sampler.
// A view can use input or drawAir on next before compositing its pixels.
pub fn picture(s:Lighting,w:Scene,o:Options,off:Disabled,f:Sources,palette:List<u32>)->Picture {
    let shapes=lampShapes(f,!off.shadows && length(o.shadow)>0);
    let lamps=lampsOf(f.dynamic,f.lamps).map_indexed(fn(i)=>fn(l)=>shaped(l,shapes.at_or(i,shape(0.2f64,1f64))));
    let next=prepareWith(s,w,o,off,lamps);
    let pass=begin(next,w,off,lamps,palette);
    let haze=frameMist(f,active(next,w) && !off.mist);
    let sun=strands();
    let shade=if active(next,w) {f.strands.fold(fn(v)=>v,fn(u)=>Strands{..sun,shade:false})} else {Strands{..sun,shade:false}};
    return Picture{next:next,pass:pass,cacheUnit:if pass.cache {next.units.normal} else {next.units.air},
        scatter:f.scatter.fold(fn(v)=>v,fn(u)=>r.zero()),strands:shade,shapes:shapes,clouds:haze,
        wants:wants(next,w,off,haze.mists)};
}

// Apply the current receive ranges at draw time as well. A cache row can
// contain an older trace while it awaits its turn in the refresh cycle.
pub fn receiver(view:Picture,i:u32)->Cache {
    let p=view.pass;
    let cached=cacheAt(view.next,i);
    let shadow=p.cache && inRuns(p.shadow,i);
    return Cache{contact:if p.cache && p.reach>0f64 && inRuns(p.contact,i) {cached.contact} else {0f64},
        first:if shadow && p.lamps.at_or(0,unlit()).shadow>0f64 {cached.first} else {1f64},
        second:if shadow && p.lamps.at_or(1,unlit()).shadow>0f64 {cached.second} else {1f64}};
}
record Shading {light:Light,darken:f64,}
pub fn shade(view:Picture,i:u32,d:Caster,strand:Bool,gain:f64,stationary:Bool)->Shading {
    let flags=wrapping_shr(d.tag,4);
    let c=receiver(view,i);
    let light=evaluate(d.position,d.cov,view.pass.lamps,c,flags,d.alpha,strand,(d.tag&131072)!=0,gain,stationary);
    return Shading{light:light,darken:shadeSteps(c,flags,d.alpha,view.pass.strength,view.pass.steps)};
}
