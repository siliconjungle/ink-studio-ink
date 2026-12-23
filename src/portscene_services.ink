module StudioSceneServices;
import "rig.ink" as r;
import "geometry_math.ink" as geo;
import "geometry_profile.ink" as profile;
import "js_math.ink" as math;
import "portscene_raised.ink" as generated;

fn mul(a:r.Point,b:r.Point)->r.Point {return r.point(a.x*b.x,a.y*b.y,a.z*b.z);}
fn div(a:r.Point,d:f64)->r.Point {return r.point(a.x/d,a.y/d,a.z/d);}
fn maxAbs(a:r.Point)->f64 {return math.max(math.abs(a.x),math.max(math.abs(a.y),math.abs(a.z)));}
pub fn scaled(m:r.Matrix,s:r.Point)->r.Matrix {return r.axes(mul(m.x,s),mul(m.y,s),mul(m.z,s));}
// Scene frames require exact normalization, including compensated summation
// of all four squared quaternion components before converting to row axes.
pub fn rotationLength(x:f64,y:f64,z:f64,w:f64)->f64 {return math.hypot_all([x,y,z,w]);}
pub fn rotationAxes(v:r.Point,scalar:f64,n:f64,s:r.Point)->r.Matrix {
    let x=v.x/n;
    let y=v.y/n;
    let z=v.z/n;
    let w=scalar/n;
    return scaled(r.axes(
        r.point(1f64-2f64*(y*y+z*z),2f64*(x*y-z*w),2f64*(x*z+y*w)),
        r.point(2f64*(x*y+z*w),1f64-2f64*(x*x+z*z),2f64*(y*z-x*w)),
        r.point(2f64*(x*z-y*w),2f64*(y*z+x*w),1f64-2f64*(x*x+y*y))),s);
}
pub fn invertible(m:r.Matrix)->Bool {
    let d=math.max(maxAbs(m.x),math.max(maxAbs(m.y),maxAbs(m.z)));
    return d>0f64 && math.abs(geo.det(r.axes(div(m.x,d),div(m.y,d),div(m.z,d))))>1e-12f64;
}
pub fn point(frame:r.Transform,p:r.Point)->r.Point {return r.place(frame,p);}
pub fn compose(a:r.Transform,b:r.Transform)->r.Transform {
    return r.Transform{axes:r.multiply(a.axes,b.axes),offset:r.place(a,b.offset)};
}
pub fn determinant(m:r.Matrix)->f64 {return geo.det(m);}
pub fn inverse(frame:r.Transform)->r.Transform {
    let m=geo.inv(frame.axes);
    return r.Transform{axes:m,offset:r.scale(r.apply(m,frame.offset),-1f64)};
}
pub fn rangeScale(m:r.Matrix)->f64 {
    let t=r.transpose(m);
    return math.max(geo.len(t.x),math.max(geo.len(t.y),geo.len(t.z)));
}
pub fn jointCenter(c:r.Point,lo:r.Point)->r.Point {return r.point(c.x,lo.y,c.z);}

// Sparse lattice indices can exceed 32 bits even for a single stored voxel.
pub fn unpack(index:f64,nx:f64,ny:f64)->List<f64> {
    let row=floor(index/nx);
    let layer=floor(index/(nx*ny));
    return [index-row*nx,row-floor(row/ny)*ny,layer];
}
pub fn linear(p:r.Point,nx:f64,ny:f64)->f64 {return p.x+nx*(p.y+ny*p.z);}
pub fn latticePoint(index:r.Point,o:r.Point,step:r.Point)->r.Point {
    return r.add(o,mul(r.add(index,r.point(0.5f64,0.5f64,0.5f64)),step));
}
record Bounds {min:r.Point,max:r.Point,}
pub fn latticeBounds(o:r.Point,step:r.Point,size:r.Point,halo:f64)->Bounds {
    let h=r.point(halo,halo,halo);
    return Bounds{min:r.sub(o,mul(h,step)),max:r.add(o,mul(r.add(size,h),step))};
}
pub fn volume(size:r.Point)->f64 {return size.x*size.y*size.z;}
pub fn combine(op:String,x:f64,y:f64,t:f64)->f64 {
    if op=="add" {return x+y;}
    if op=="multiply" {return x*y;}
    if op=="lerp" {return x*(1f64-t)+y*t;}
    if op=="subtract" {return math.max(x,-y);}
    if op=="min" || op=="union" {return math.min(x,y);}
    return math.max(x,y);
}
fn sampleAxis(x:f64,o:f64,h:f64)->f64 {
    let p=(x-o)/h-0.5f64;
    let low=floor(p);
    let nearby=if p-low>=0.5f64 {low+1f64} else {low};
    let error=8.881784197001252e-16f64*math.max(math.abs(x),math.abs(o))/h+1e-12f64;
    return if math.abs(p-nearby)<=error {nearby} else {p};
}
record Tap {index:r.Point,weight:f64,}
fn boxWeight(d:f64,t:f64)->f64 {return if d==1f64 {t} else {1f64-t};}
pub fn stencil(p:r.Point,o:r.Point,h:r.Point,size:r.Point,nearest:Bool)->List<Tap> {
    let x=sampleAxis(p.x,o.x,h.x);
    let y=sampleAxis(p.y,o.y,h.y);
    let z=sampleAxis(p.z,o.z,h.z);
    if x<= -1f64 || y<= -1f64 || z<= -1f64 || x>=size.x || y>=size.y || z>=size.z {return [];}
    if nearest {return [Tap{index:r.point(floor(x+0.5f64),floor(y+0.5f64),floor(z+0.5f64)),weight:1f64}];}
    let base=r.point(floor(x),floor(y),floor(z));
    let delta=r.sub(r.point(x,y,z),base);
    var taps:Buffer<Tap>=Buffer.empty();
    for i in 0..8 {
        let d=unpack(f64_from_u32(i),2f64,2f64);
        let offset=r.point(d.at_or(0,0f64),d.at_or(1,0f64),d.at_or(2,0f64));
        let w=boxWeight(offset.x,delta.x)*boxWeight(offset.y,delta.y)*boxWeight(offset.z,delta.z);
        if w!=0f64 {taps=taps.push(Tap{index:r.add(base,offset),weight:w});}
    }
    return taps.freeze();
}
record Value {point:r.Point,weight:f64,stored:Bool,}
pub fn interpolate(values:List<Value>,base:r.Point)->r.Point {
    let present=foldl(values,false,fn(v)=>fn(found)=>found||v.stored);
    if !present {return base;}
    return foldl(values,r.zero(),fn(v)=>fn(sum)=>r.add(sum,r.scale(v.point,v.weight)));
}
pub fn convert(n:f64)->f64 {return math.fround(n);}
pub fn gridLocation(p:r.Point,side:f64)->List<f64> {
    let a=r.point(floor(p.x/side),floor(p.y/side),floor(p.z/side));
    return [a.x,a.y,a.z,linear(r.sub(p,r.scale(a,side)),side,side)];
}
pub fn denseOffset(at:r.Point,side:f64,slot:f64,nx:f64,ny:f64,width:f64)->f64 {
    let q=unpack(slot,side,side);
    let p=r.point(q.at_or(0,0f64),q.at_or(1,0f64),q.at_or(2,0f64));
    return linear(r.add(p,r.scale(at,side)),nx,ny)*width;
}
pub fn combineRange(a:f64,b:f64,high:Bool)->f64 {return if high {math.max(a,b)} else {math.min(a,b)};}
pub fn keepFields(present:List<Bool>,selected:List<Bool>,n:u32)->List<u32> {
    var out:Buffer<u32>=Buffer.empty();
    for i in profile.indices(n) {
        if present.at_or(i,false) && selected.at_or(i,false) {out=out.push(i);}
    }
    return out.freeze();
}

pub fn centroid(points:List<r.Point>,n:f64)->r.Point {
    return div(foldl(points,r.zero(),fn(p)=>fn(sum)=>r.add(sum,p)),n);
}
pub fn sectionArea(points:List<profile.UV>,n:u32)->f64 {
    let zero=profile.UV{x:0f64,y:0f64};
    let o=points.at_or(0,zero);
    var sum:f64=0f64;
    for i in profile.indices(n) {
        let p=points.at_or(i,o);
        let q=points.at_or(i+1,o);
        sum=sum+(p.x-o.x)*(q.y-o.y)-(p.y-o.y)*(q.x-o.x);
    }
    return sum;
}
pub fn columns(sizes:List<u32>)->List<f64> {
    var bits:Buffer<u64>=Buffer.empty();
    for n in sizes {
        for i in profile.indices(n) {
            bits=bits.push(f64_bits(f64_from_u32(i)/f64_from_u32(n)));
        }
    }
    var last:f64= -1f64;
    var out:Buffer<f64>=Buffer.empty();
    for b in bits.freeze().sort() {
        let value=f64_from_bits(b);
        if value!=last {out=out.push(value);}
        last=value;
    }
    return out.freeze();
}
record Segment { first:u32,second:u32,t:f64,weights:List<f64>, }
pub fn segment(columns:List<f64>,n:u32,u:f64)->Segment {
    var index:u32=0;
    for i in profile.indices(n) {
        if columns.at_or(i,0f64)<=u {index=i;}
    }
    let x=columns.at_or(index,0f64);
    let t=(u-x)/(columns.at_or(index+1,1f64)-x);
    return Segment{first:index,second:rem_or(index+1,n,0),t:t,weights:[1f64-t,t]};
}
pub fn mix(a:f64,b:f64,t:f64)->f64 {return generated.sectionMix(a,b,t);}
pub fn loftPoint(points:List<profile.UV>,n:u32,u:f64,y:f64,center:List<f64>,scale:f64,roll:f64)->List<f64> {
    let at=u*f64_from_u32(n);
    let idx=math.min(f64_from_u32(n-1),floor(at+1e-10f64));
    let i=u32_from_f64(idx).fold(fn(v)=>v,fn(unit)=>0);
    let p=points.at_or(i,profile.UV{x:0f64,y:0f64});
    let q=points.at_or(rem_or(i+1,n,0),p);
    let t=math.max(0f64,at-idx);
    return generated.loftPoint([mix(p.x,q.x,t),mix(p.y,q.y,t)],y,center,scale,roll);
}
pub fn sweepRing(p:r.Point,right:r.Point,up:r.Point,roll:f64,outline:List<profile.UV>)->List<r.Point> {
    let a=geo.norm(right,r.zero());
    let b=geo.norm(r.sub(up,r.scale(a,r.dot(a,up))),r.point(0f64,1f64,0f64));
    let c=math.cos(roll);
    let s=math.sin(roll);
    return outline.map(fn(q)=>r.add(p,r.add(r.scale(a,q.x*c+q.y*s),r.scale(b,-q.x*s+q.y*c))));
}
pub fn cap(t:f64,u:f64)->List<f64> {
    return [u+math.cos(t*r.tau())*0.18f64,0.855f64+math.sin(t*r.tau())*0.105f64];
}
pub fn revision(units:List<u32>,seed:u32)->u32 {
    return foldl(units,seed,fn(unit)=>fn(h)=>(h^unit)*16777619);
}
pub fn arc(t:f64)->f64 {return r.tau()*t;}
pub fn roll(twist:f64,t:f64)->f64 {return twist*r.tau()*t;}
pub fn sectionU(u:f64)->f64 {return 0.035f64+0.93f64*u;}
pub fn within(v:f64,lo:f64,hi:f64)->Bool {return v>=lo && v<=hi;}
pub fn into(v:f64,a:f64,b:f64)->f64 {return a+v*(b-a);}
pub fn inset(a:f64)->f64 {return 1f64-a;}
pub fn correspondence(p:List<f64>,w:List<f64>,total:f64)->f64 {
    var sum:f64=0f64;
    for i in 0..3 {sum=sum+p.at_or(i,0f64)*w.at_or(i,0f64)/total;}
    return r.sat(sum);
}
pub fn total(weights:List<f64>)->f64 {return foldl(weights,0f64,fn(v)=>fn(sum)=>sum+v);}
pub fn scalar(mode:String,old:f64,value:f64,amount:f64,lo:f64,hi:f64)->f64 {
    if mode=="add" {return math.max(lo,math.min(hi,old+value*amount));}
    return old*(1f64-amount)+value*amount;
}
pub fn stampBlend(next:f64,prior:f64,a:f64,retained:f64,coverage:f64)->f64 {
    return generated.stampBlend(next,prior,a,retained,coverage);
}
pub fn retained(coverage:f64,a:f64)->f64 {return coverage*(1f64-a);}
pub fn light(i:f64,n:f64)->f64 {return 0.45f64+0.55f64*i/math.max(1f64,n-1f64);}
pub fn clamp(v:f64,lo:f64,hi:f64)->f64 {return math.max(lo,math.min(hi,v));}
pub fn stain(v:f64,paint:f64,light:f64,coverage:f64,wear:f64,heat:f64,grime:f64,scar:f64,wet:f64,k:u32)->f64 {
    let ink=coverage*(1f64-wear);
    let tint=clamp((heat-20f64)/350f64,0f64,0.45f64);
    let worn=mix(v,180f64,wear*0.23f64);
    let marked=mix(worn,paint*255f64*light,ink);
    let warm=[255f64,105f64,39f64];
    let absorb=[0.36f64,0.28f64,0.2f64];
    return mix(marked,warm.at_or(k,0f64),tint)*(1f64-0.55f64*grime)*(1f64-0.4f64*scar)*(1f64-wet*absorb.at_or(k,0f64));
}
pub fn uvPosition(v:f64,a:f64,b:f64)->f64 {return (v-a)/(b-a);}
pub fn bitmap(v:f64,n:f64,flip:Bool)->f64 {
    let t=if flip {1f64-v} else {v};
    return math.min(n-1f64,floor(t*n));
}
pub fn chartSize(u:r.Point,v:r.Point)->List<f64> {return [sqrt(r.dot(u,u)),sqrt(r.dot(v,v))];}
record Projection { distance:f64,facing:f64,uv:List<f64>,valid:Bool, }
pub fn project(p:r.Point,normal:r.Point,o:r.Point,u:r.Point,v:r.Point,n:r.Point,depth:f64,two:Bool,threshold:f64,eligible:Bool)->Projection {
    let delta=r.sub(p,o);
    let distance=math.abs(r.dot(delta,n));
    let facing=r.dot(n,normal);
    let bad=eligible && (distance>depth || (if two {math.abs(facing)} else {facing})<threshold || (!two && facing<=0f64));
    let a=r.dot(delta,u);
    let b=r.dot(delta,v);
    let cross=r.cross(u,v);
    let det=r.dot(cross,cross);
    let uv=r.dot(u,v);
    let x=(r.dot(v,v)*a-uv*b)/det;
    let y=(r.dot(u,u)*b-uv*a)/det;
    return Projection{distance:distance,facing:facing,uv:[r.sat(x),r.sat(y)],valid:!bad && within(x,-1e-6f64,1.000001f64) && within(y,-1e-6f64,1.000001f64)};
}

// Hierarchy traversal uses integer slots so arbitrary authored keys stay in the host.
record Parent {index:u32,parent:u32,missing:Bool,missingSocket:Bool,}
record Order {order:Buffer<u32>,depth:Map<u32,u32>,seen:Map<u32,u32>,error:u32,id:u32,}
record Walk {next:u32,seen:Map<u32,u32>,pending:List<u32>,error:u32,}
fn walkStep(w:Walk,rows:List<Parent>,first:Parent,depth:u32,n:u32)->Walk {
    if w.error!=0 || w.next==n {return w;}
    if depth>128 {return Walk{..w,error:1};}
    let previous=w.seen.get_or(w.next,n);
    if previous==first.index {return Walk{..w,error:2};}
    if previous!=n {return Walk{..w,next:n};}
    let row=rows.at_or(w.next,first);
    if row.missing {return Walk{..w,error:3};}
    if row.missingSocket {return Walk{..w,error:4};}
    return Walk{next:row.parent,seen:w.seen.set(w.next,first.index),pending:[w.next].concat(w.pending),error:0};
}
fn visit(state:Order,rows:List<Parent>,first:Parent,n:u32)->Order {
    if state.error!=0 || state.seen.get_or(first.index,n)!=n {return state;}
    let initial=Walk{next:first.index,seen:state.seen,pending:[],error:0};
    let w=repeat_until(130,initial,fn(row)=>row.error!=0||row.next==n,
        fn(depth)=>fn(row)=>walkStep(row,rows,first,depth,n));
    var levels:Map<u32,u32>=state.depth;
    var sorted:Buffer<u32>=state.order;
    var error:u32=w.error;
    for i in w.pending {
        let parent=rows.at_or(i,first).parent;
        let depth=if parent==n {0} else {levels.get_or(parent,0)+1};
        if depth>128 && error==0 {error=1;}
        levels=levels.set(i,depth);
        sorted=sorted.push(i);
    }
    return Order{order:sorted,depth:levels,seen:w.seen,error:error,id:w.next};
}
record Traversal {order:List<u32>,error:u32,id:u32,}
pub fn hierarchy(rows:List<Parent>,n:u32)->Traversal {
    let initial=Order{order:Buffer.empty(),depth:Map.empty(),seen:Map.empty(),error:0,id:0};
    let result=foldl(rows,initial,fn(row)=>fn(s)=>visit(s,rows,row,n));
    return Traversal{order:result.order.freeze(),error:result.error,id:result.id};
}
pub fn descendants(parents:List<u32>,root:u32)->List<u32> {
    var active:Map<u32,Bool>=Map.empty();
    var out:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for parent in parents {
        if root==i || active.get_or(parent,false) {
            active=active.set(i,true);
            out=out.push(i);
        }
        i=i+1;
    }
    return out.freeze();
}
pub fn validId(chars:List<u32>)->Bool {
    var first:Bool=true;
    var ok:Bool=true;
    for c in chars {
        let alpha=(c>=65 && c<=90)||(c>=97 && c<=122);
        let suffix=!first && (c==46||c==58||c==45);
        ok=ok && (alpha || (c>=48 && c<=57) || c==95 || suffix);
        first=false;
    }
    return ok && !first;
}

// Sparse run starts are sorted, non-overlapping and bounded by 16^3 cells.
record Run {start:u32,end:u32,}
record Address {found:Bool,index:u32,offset:u32,}
pub fn runAddress(runs:List<Run>,n:u32,slot:u32,width:u32)->Address {
    var first:u32=0;
    var end:u32=n;
    var result:Address=Address{found:false,index:0,offset:0};
    for i in 0..13 {
        if first < end && !result.found {
            let mid=quot_or(first+end,2,0);
            let run=runs.at_or(mid,Run{start:0,end:0});
            if slot < run.start {end=mid;}
            else {
                if slot>=run.end {first=mid+1;}
                else {result=Address{found:true,index:mid,offset:(slot-run.start)*width};}
            }
        }
    }
    return result;
}
pub fn activeSlots(runs:List<Run>)->List<u32> {
    var used:Map<u32,Bool>=Map.empty();
    var out:Buffer<u32>=Buffer.empty();
    for row in runs {
        for i in profile.indices(row.end-row.start) {
            let slot=row.start+i;
            if !used.get_or(slot,false) {
                out=out.push(slot);
                used=used.set(slot,true);
            }
        }
    }
    return out.freeze().sort();
}
pub fn fieldOrder(positions:List<r.Point>)->List<u32> {
    var index:Map<u64,u32>=Map.empty();
    var keys:Buffer<u64>=Buffer.empty();
    var i:u32=0;
    for p in positions {
        let key=f64_bits(linear(p,100001f64,100001f64));
        keys=keys.push(key);
        index=index.set(key,i);
        i=i+1;
    }
    let sorted=keys.freeze().sort();
    var out:Buffer<u32>=Buffer.empty();
    for k in sorted {out=out.push(index.get_or(k,0));}
    return out.freeze();
}
pub fn background(base:List<f64>,width:u32,n:u32)->List<f64> {
    return profile.indices(n*width).map(fn(i)=>base.at_or(rem_or(i,width,0),0f64));
}
pub fn writeAction(value:r.Point,base:r.Point,slot:f64,last:f64,length:f64,width:f64)->u32 {
    if value.x==base.x && value.y==base.y && value.z==base.z {return 0;}
    return if last>=0f64 && last+length/width==slot {1} else {2};
}
pub fn valueRange(values:List<f64>,width:u32,channel:u32,n:u32)->List<f64> {
    var low:f64=values.at_or(channel,0f64);
    var high:f64=low;
    for i in profile.indices(n) {
        let v=values.at_or(i*width+channel,0f64);
        low=math.min(low,v);
        high=math.max(high,v);
    }
    return [low,high];
}
pub fn indexBounds(at:r.Point,side:f64,slot:f64,n:u32)->Bounds {
    let origin=r.scale(at,side);
    var lo:r.Point=r.point(side,side,side);
    var hi:r.Point=r.zero();
    for i in profile.indices(n) {
        let q=unpack(slot+f64_from_u32(i),side,side);
        let p=r.point(q.at_or(0,0f64),q.at_or(1,0f64),q.at_or(2,0f64));
        lo=r.point(math.min(lo.x,p.x),math.min(lo.y,p.y),math.min(lo.z,p.z));
        hi=r.point(math.max(hi.x,p.x),math.max(hi.y,p.y),math.max(hi.z,p.z));
    }
    return Bounds{min:r.add(lo,origin),max:r.add(hi,origin)};
}

record Brush {paint:Bool,changedHeat:Bool,grime:Bool,scar:Bool,wear:Bool,wetness:f64,}
pub fn active(b:Brush)->Bool {
    return b.paint || b.changedHeat || b.grime || b.scar || b.wear || b.wetness>0f64;
}
pub fn normalizedNormal(p:r.Point)->r.Point {return geo.unit(p);}
pub fn tangentNormal(normal:r.Point,axis:r.Point,across:r.Point,value:r.Point,coverage:f64)->r.Point {
    let n=geo.unit(normal);
    let u=geo.norm(geo.mad(axis,n,-r.dot(axis,n)),geo.perp(n));
    let cross=r.cross(n,u);
    let v=if r.dot(cross,across)<0f64 {r.scale(cross,-1f64)} else {cross};
    let mapped=geo.norm(geo.mad(geo.mad(r.scale(n,value.z),u,value.x),v,value.y),n);
    return geo.norm(geo.mad(n,r.sub(mapped,n),coverage),n);
}
record Chart {origin:r.Point,u:r.Point,v:r.Point,n:r.Point,depth:f64,two:Bool,threshold:f64,}
record Located {slot:u32,hit:Projection,}
pub fn locate(charts:List<Chart>,point:r.Point,normal:r.Point)->Located {
    var best:Projection=Projection{distance:0f64,facing:0f64,uv:[],valid:false};
    var slot:u32=0;
    var i:u32=0;
    for row in charts {
        let hit=project(point,normal,row.origin,row.u,row.v,row.n,row.depth,row.two,row.threshold,true);
        if hit.valid && (!best.valid || hit.distance<best.distance) {
            best=hit;
            slot=i;
        }
        i=i+1;
    }
    return Located{slot:slot,hit:best};
}
record Schema {low:f64,high:f64,initial:f64,}
pub fn inkChannel(i:u32)->Schema {
    return if i==0 {Schema{low:-1f64,high:1f64,initial:0f64}} else {Schema{low:0f64,high:1f64,initial:1f64}};
}
pub fn controls(values:List<f64>)->List<f64> {
    return values.map_indexed(fn(i)=>fn(value)=>if i==0 {value} else {1f64-value});
}
pub fn scaleChannel(value:f64,up:Bool)->f64 {return if up {value*255f64} else {value/255f64};}
pub fn volumeDensity(at:List<r.Point>,side:f64,o:r.Point,h:r.Point,size:r.Point)->Bounds {
    var lo:r.Point=size;
    var hi:r.Point=r.zero();
    for cell in at {
        let p=r.scale(cell,side);
        lo=r.point(math.min(lo.x,p.x),math.min(lo.y,p.y),math.min(lo.z,p.z));
        hi=r.point(math.max(hi.x,math.min(size.x,p.x+side)),math.max(hi.y,math.min(size.y,p.y+side)),
            math.max(hi.z,math.min(size.z,p.z+side)));
    }
    let half=r.point(0.5f64,0.5f64,0.5f64);
    return Bounds{min:r.add(o,mul(r.sub(lo,half),h)),max:r.add(o,mul(r.add(hi,half),h))};
}
