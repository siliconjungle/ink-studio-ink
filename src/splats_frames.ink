module StudioSplatFrames;
import "rig.ink" as r;
import "geometry_math.ink" as m;

pub fn pose(previous:r.Matrix,current:r.Matrix,alpha:f64)->r.Matrix {
    return r.Matrix{x:m.lerp(previous.x,current.x,alpha),y:m.lerp(previous.y,current.y,alpha),z:m.lerp(previous.z,current.z,alpha)};
}
pub fn symmetric(a:r.Point,b:r.Point)->r.Matrix {
    return r.Matrix{x:a,y:r.point(a.y,b.x,b.y),z:r.point(a.z,b.y,b.z)};
}
pub fn orbit(p:r.Point,c:f64,s:f64)->r.Point {
    return r.point(c*p.x+s*p.z,p.y,c*p.z-s*p.x);
}
fn phase(time:f64,ph:f64,sp:f64,rg:f64)->f64 {
    let tick=time*sp/rg+ph;
    return tick-floor(tick);
}
fn smooth(a:f64,b:f64,x:f64)->f64 {
    let u=r.max(0f64,r.min(1f64,(x-a)/(b-a)));
    return u*u*(3f64-2f64*u);
}
pub fn opacity(kind:f64,a:f64,time:f64,ph:f64,sp:f64,rg:f64)->f64 {
    if kind==1f64 { return a*(0.62f64+0.38f64*m.sin(time*sp+ph)); }
    if kind==7f64 { return a*(0.82f64+0.18f64*m.sin(time*sp+ph)); }
    if rg!=0f64&&(kind==2f64||kind==3f64||kind==15f64) {
        let u=phase(time,ph,sp,rg);
        if kind==2f64 { return a*(1f64-u*u); }
        if kind==3f64 { return a*((1f64-u)*smooth(0f64,0.1f64,u)); }
        return a*(smooth(0f64,0.05f64,u)*(1f64-smooth(0.92f64,1f64,u)));
    }
    return a;
}
pub fn variance(kind:f64,time:f64,ph:f64,sp:f64,rg:f64,ex:f64)->f64 {
    if rg!=0f64&&(kind==2f64||kind==3f64) {
        let base=if kind==3f64 {0.6f64} else {1f64};
        let scale=base+phase(time,ph,sp,rg)*ex;
        return scale*scale;
    }
    return 1f64;
}
pub fn position(kind:f64,p:r.Point,time:f64,ph:f64,sp:f64,rg:f64,ex:f64)->r.Point {
    let t=time*sp;
    if kind==5f64 { return orbit(p,m.cos(t),m.sin(t)); }
    if rg!=0f64&&(kind==2f64||kind==3f64||kind==15f64) {
        let u=phase(time,ph,sp,rg);
        if kind==3f64 { return r.point(p.x+m.sin(u*7f64+ph*50f64)*0.25f64*u,p.y+u*rg,p.z); }
        if kind==15f64 { return r.point(p.x+m.sin(u*11f64+ph*40f64)*ex,p.y-u*rg,p.z+m.cos(u*7f64+ph*23f64)*ex*0.6f64); }
        return r.point(p.x,p.y-u*rg,p.z);
    }
    if kind==6f64 { return r.point(p.x,p.y+m.sin(t+ph)*rg,p.z); }
    if kind==8f64 {
        let flap=0.2f64+0.8f64*m.abs(m.sin(t+ph));
        return r.point(rg+(p.x-rg)*flap,p.y+0.14f64*m.sin(t*0.31f64+ph),ex+(p.z-ex)*flap);
    }
    if kind==9f64 {
        let scale=1f64+rg*m.sin(t+ph-p.y*ex);
        return r.point(p.x*scale,p.y,p.z*scale);
    }
    if kind==10f64 {
        let d=m.len(r.point(p.x,p.z,0f64));
        return r.point(p.x,p.y+rg*r.min(1f64,d*0.22f64)*m.sin(t+d*ex),p.z);
    }
    if kind==11f64 {
        let x=p.x+rg*m.sin(t+p.y*1.3f64+p.z*0.9f64+ph);
        return r.point(x,p.y+rg*0.6f64*m.sin(t*1.3f64+x*1.1f64+ph),p.z);
    }
    if kind==14f64 {
        let spread=rg*r.max(0f64,p.y-ex);
        return r.point(p.x+spread*m.sin(t+ph),p.y,p.z+spread*0.6f64*m.sin(t*0.73f64+ph*1.7f64));
    }
    return p;
}
fn bone(a:r.Transform,p:r.Point)->r.Point { return r.add(r.apply(a.axes,p),a.offset); }
pub fn skin(kind:f64,p:r.Point,time:f64,a:r.Transform,b:r.Transform,w:f64)->r.Point {
    let first=r.scale(bone(a,p),1f64-w);
    let other=if w==0f64 { r.zero() } else { r.scale(bone(b,p),w) };
    let q=r.add(first,other);
    if kind==13f64 {
        let x=q.x+0.022f64*m.sin(time*1.9f64+q.y*1.3f64+q.z*0.9f64+1f64);
        return r.point(x,q.y+0.0132f64*m.sin(time*2.47f64+x*1.1f64+1f64),q.z);
    }
    return q;
}

// Native world columns. Matrix buffers are 12 binary32 values per bone:
// three rows followed by translation. Missing channels are empty lists.
record Fragment {base:r.Point,rotation:r.Matrix,transpose:r.Matrix,}
record World {
    data:List<f32>,rest:List<f32>,base:List<f32>,pix:List<f32>,normals:List<f32>,surfaceData:List<f32>,
    bones:List<f32>,rig:List<f32>,bid:List<u32>,free:List<Bool>,fragments:List<Option<Fragment>>,
}
pub fn world(data:List<f32>)->World {
    return World{data:data,rest:[],base:[],pix:[],normals:[],surfaceData:[],
        bones:[],rig:[],bid:[],free:[],fragments:[]};
}
fn value(data:List<f32>,i:u32)->f64 {return f64_from_f32(data.at_or(i,0.0));}
fn triple(data:List<f32>,i:u32)->r.Point {
    return r.point(value(data,i),value(data,i+1),value(data,i+2));
}
fn transform(rows:List<f32>,id:u32)->r.Transform {
    let a=id*12;
    return r.Transform{axes:r.axes(triple(rows,a),triple(rows,a+3),triple(rows,a+6)),offset:triple(rows,a+9)};
}
fn normalSource(w:World,i:u32)->r.Point {
    if value(w.pix,i*8)!=0f64 {return triple(w.pix,i*8+3);}
    let n=triple(w.normals,i*3);
    if n!=r.zero() {return n;}
    if value(w.surfaceData,i*8)!=0f64 {return triple(w.surfaceData,i*8+1);}
    return r.zero();
}
fn packed(data:List<f32>,q:u32)->u32 {return m.unsigned(floor(value(data,q+11)+0.5f64));}
fn skinKind(tag:u32)->Bool {return (tag&15)==12 || (tag&15)==13;}
fn blendRows(a:r.Matrix,b:r.Matrix,weight:f64)->r.Matrix {
    if weight==0f64 {return a;}
    let t=pose(a,b,weight);
    return r.axes(m.f32Point(t.x),m.f32Point(t.y),m.f32Point(t.z));
}
record Basis {anchor:r.Matrix,covariance:Option<r.Matrix>,}
record Frame {
    position:r.Point,opacity:f64,rest:r.Point,normal:Option<r.Point>,covariance:r.Matrix,basis:Basis,
    covector:r.Matrix,worldNormal:r.Matrix,restNormal:r.Matrix,localDirection:r.Matrix,localOffset:r.Matrix,
}
record Binding {part:u32,skinned:Bool,a:u32,b:u32,weight:f64,}
fn binding(w:World,i:u32)->Binding {
    let q=i*16;
    let part=if w.free.at_or(i,false) {0} else {w.bid.at_or(i,0)};
    let tag=packed(w.data,q);
    let current=skinKind(tag);
    let skinned=length(w.bones)>0 && (current || ((tag&32768)==0 && skinKind(packed(w.rest,q))));
    let rows=if current {w.data} else {w.rest};
    let weight=if skinned {value(rows,q+14)} else {0f64};
    let a=if part!=0 {part} else {if skinned {m.unsigned(value(rows,q+12))} else {0}};
    let b=if weight!=0f64 {m.unsigned(value(rows,q+13))} else {0};
    return Binding{part:part,skinned:skinned,a:a,b:b,weight:weight};
}
fn restPoint(w:World,i:u32,b:Binding)->r.Point {
    let data=if !b.skinned && length(w.base)>0 {w.base} else {if length(w.rest)>0 {w.rest} else {w.data}};
    return w.fragments.at_or(i,None).fold(fn(f)=>f.base,fn(unit)=>triple(data,i*16));
}
// SplatFrames.create keeps the matrix cache local to one selection.
// A singular blend still permits the primary basis for localDirection.
record MatrixFrame {valid:Bool,basis:r.Matrix,inverse:r.Matrix,}
fn unposed()->MatrixFrame {return MatrixFrame{valid:false,basis:r.identity(),inverse:r.identity()};}
fn matrixFrame(w:World,b:Binding)->MatrixFrame {
    if b.part==0&&!b.skinned {return unposed();}
    let rows=if b.part!=0 {w.rig} else {w.bones};
    // Missing palette components make JS's determinant nonfinite.
    // Zero-filling the second matrix would instead produce a scaled pose.
    // matrix.slice reads only the basis, even for a final row without translation.
    let count=quot_or(length(rows)+3,12,0);
    if b.a>=count||(b.weight!=0f64&&b.b>=count) {return unposed();}
    let primary=transform(rows,b.a).axes;
    let mixed=blendRows(primary,transform(rows,b.b).axes,b.weight);
    if !(m.abs(m.det(mixed))>1e-8f64) {return unposed();}
    return MatrixFrame{valid:true,basis:mixed,inverse:m.inv(mixed)};
}
fn baseBinding(b:Binding)->Binding {return Binding{..b,b:0,weight:0f64};}
record Entry {binding:Binding,frame:MatrixFrame,}
record Lookup {cache:Map<u64,Entry>,frame:MatrixFrame,}
fn cached(w:World,b:Binding,cache:Map<u64,Entry>)->Lookup {
    if b.part==0&&!b.skinned {return Lookup{cache:cache,frame:unposed()};}
    // Check the complete binding on each hit. Hash collisions can evict
    // a previous frame but must never alias a rig with the bone palette.
    let pair=wrapping_shl(word_widen_u32_to_u64(b.a),32)|word_widen_u32_to_u64(b.b);
    let key=(pair*1099511628211)^f64_bits(b.weight)^word_widen_u32_to_u64(b.part);
    if cache.contains(key) {
        let e=cache.get_or(key,Entry{binding:b,frame:unposed()});
        if e.binding==b {return Lookup{cache:cache,frame:e.frame};}
    }
    let frame=matrixFrame(w,b);
    return Lookup{cache:cache.set(key,Entry{binding:b,frame:frame}),frame:frame};
}
record Directions {
    basis:Basis,covector:r.Matrix,world:r.Matrix,rest:r.Matrix,direction:r.Matrix,offset:r.Matrix,
}
// Inverse-transpose carries a covector. GPU skinning follows the primary
// bone for the shape axes but both bones for a local positional offset.
fn posedDirections(w:World,i:u32,frame:MatrixFrame,direction:r.Matrix,turn:r.Matrix,angle:f64)->Directions {
    let valid=frame.valid;
    let a=frame.basis;
    let inv=frame.inverse;
    let back=r.transpose(turn);
    let covector=r.multiply(turn,r.transpose(inv));
    let fragment=w.fragments.at_or(i,None);
    let anchor=fragment.fold(fn(f)=>f.rotation,fn(unit)=>r.multiply(turn,a));
    let shape:Option<r.Matrix>=if skinKind(packed(w.data,i*16)) {
        if valid {Some(a)} else {None}
    } else {if angle!=0f64 {Some(turn)} else {None}};
    let local=fragment.fold(fn(f)=>f.transpose,fn(unit)=>inv);
    let axis=fragment.fold(fn(f)=>f.transpose,fn(unit)=>direction);
    return Directions{basis:Basis{anchor:anchor,covariance:shape},covector:covector,
        world:fragment.fold(fn(f)=>f.rotation,fn(unit)=>covector),
        rest:fragment.fold(fn(f)=>f.transpose,fn(unit)=>r.identity()),
        direction:r.multiply(axis,back),offset:r.multiply(local,back)};
}
fn directions(w:World,i:u32,b:Binding,turn:r.Matrix,angle:f64)->Directions {
    let frame=matrixFrame(w,b);
    let axis=if b.skinned&&b.weight!=0f64 {matrixFrame(w,baseBinding(b)).inverse} else {frame.inverse};
    return posedDirections(w,i,frame,axis,turn,angle);
}
pub fn covariance(data:List<f32>,q:u32,a:r.Matrix)->r.Matrix {
    let c=symmetric(triple(data,q+4),triple(data,q+8));
    return r.multiply(r.multiply(a,c),r.transpose(a));
}
fn scaled(c:r.Matrix,k:f64)->r.Matrix {
    return r.axes(r.scale(c.x,k),r.scale(c.y,k),r.scale(c.z,k));
}
fn normal(p:r.Point)->Option<r.Point> {
    let n=m.len(p);
    return if n>1e-8f64 {Some(m.divide(p,n))} else {None};
}
fn posedSample(w:World,time:f64,i:u32,b:Binding,frame:MatrixFrame,axis:r.Matrix)->Frame {
    let q=i*16;
    let p=triple(w.data,q);
    let tag=packed(w.data,q);
    let kind=f64_from_u32(tag&15);
    let ph=value(w.data,q+12);
    let sp=value(w.data,q+13);
    let rg=value(w.data,q+14);
    let ex=value(w.data,q+15);
    let angle=if kind==5f64 {time*sp} else {0f64};
    let turn=if angle==0f64 {r.identity()} else {m.rot(r.identity().y,angle)};
    let d=posedDirections(w,i,frame,axis,turn,angle);
    let skinning=skinKind(tag) && length(w.bones)>0;
    let primary=if skinning {transform(w.bones,m.unsigned(ph))} else {r.Transform{axes:turn,offset:r.zero()}};
    let pos=if skinning {skin(kind,p,time,primary,transform(w.bones,m.unsigned(sp)),rg)}
        else {position(kind,p,time,ph,sp,rg,ex)};
    let tensor=covariance(w.data,q,primary.axes);
    return Frame{position:pos,opacity:opacity(kind,value(w.data,q+3),time,ph,sp,rg),
        rest:restPoint(w,i,b),normal:normal(r.apply(d.covector,normalSource(w,i))),
        covariance:scaled(tensor,variance(kind,time,ph,sp,rg,ex)),basis:d.basis,
        covector:d.covector,worldNormal:d.world,restNormal:d.rest,localDirection:d.direction,localOffset:d.offset};
}
pub fn sample(w:World,time:f64,i:u32)->Frame {
    let b=binding(w,i);
    let frame=matrixFrame(w,b);
    let axis=if b.skinned&&b.weight!=0f64 {matrixFrame(w,baseBinding(b)).inverse} else {frame.inverse};
    return posedSample(w,time,i,b,frame,axis);
}
// Materialise just the requested IDs, preserving selection order and duplicates.
pub fn create(w:World,time:f64,ids:List<u32>)->Result<List<Frame>,String> {
    let count=wrapping_shr(length(w.data),4);
    if (length(w.data)&15)!=0 || !foldl(ids,true,fn(i)=>fn(ok)=>ok && i<count) {
        return Err("Expected complete splat rows and in-range IDs");
    }
    var cache:Map<u64,Entry>=Map.empty();
    var samples:Buffer<Frame>=Buffer.empty();
    for i in ids {
        let b=binding(w,i);
        let blended=cached(w,b,cache);
        let frame=blended.frame;
        let primary=if b.skinned&&b.weight!=0f64 {cached(w,baseBinding(b),blended.cache)} else {blended};
        samples=samples.push(posedSample(w,time,i,b,frame,primary.frame.inverse));
        cache=primary.cache;
    }
    return Ok(samples.freeze());
}

// SplatFrames.interpolatePose. Visibility is evaluated at each endpoint
// using its packed float offset. Immutable inputs keep the prior tick safe.
record Endpoint {data:List<f32>,offset:u32,}
fn eligible(previous:List<f32>,current:List<f32>,q:u32)->Bool {
    return !(previous.at_or(q+3,0.0)<=0.0||current.at_or(q+3,0.0)<=0.0)&&
        previous.at_or(q+11,0.0)==current.at_or(q+11,0.0);
}
fn blendPose(data:Buffer<f32>,previous:List<f32>,current:List<f32>,q:u32,alpha:f64)->Buffer<f32> {
    var out:Buffer<f32>=data;
    let fields:List<u32>=[0,1,2,4,5,6,8,9,10];
    for k in fields {
        let a=value(previous,q+k);
        out=out.set(q+k,f32_from_f64(a+(value(current,q+k)-a)*alpha));
    }
    return out;
}
pub fn interpolateVisible(previous:List<f32>,current:List<f32>,alpha:f64,visible:fn(Endpoint)->Bool)->Result<List<f32>,String> {
    if (length(current)&15)!=0||length(previous)!=length(current)||!is_finite(alpha)||alpha<0f64||alpha>1f64 {
        return Err("Splat pose interpolation needs matching packed rows and an alpha from zero to one");
    }
    if alpha==1f64 {return Ok(current);}
    let rows=wrapping_shr(length(current),4);
    let out=repeat_until(rows,buffer(current),fn(data)=>false,fn(i)=>fn(data)=>
        if eligible(previous,current,16*i)&&visible(Endpoint{data:previous,offset:16*i})&&
            visible(Endpoint{data:current,offset:16*i}) {blendPose(data,previous,current,16*i,alpha)} else {data});
    return Ok(out.freeze());
}
pub fn interpolatePose(previous:List<f32>,current:List<f32>,alpha:f64)->Result<List<f32>,String> {
    return interpolateVisible(previous,current,alpha,fn(endpoint)=>true);
}

// Downsample an ordered visible list without aliasing a periodic
// material (Slate's bright flecks occur every eighth source row).
// Use the midpoint rule within each material and retain source order.
fn subset(rows:List<u32>,keep:u32)->List<u32> {
    let n=length(rows);
    if keep>=n {return rows;}
    if keep==0 {return [];}
    var out:Buffer<u32>=Buffer.empty();
    var error:u32=quot_or(n-1,2,0);
    for i in rows {
        if error>=n-keep {
            out=out.push(i);
            error=error-(n-keep);
        } else {error=error+keep;}
    }
    return out.freeze();
}
pub fn visibleSamples(rows:List<u32>,keep:u32,period:u32)->List<u32> {
    let n=length(rows);
    if keep>=n {return rows;}
    if keep==0 {return [];}
    if period<=1 {return subset(rows,keep);}
    var accents:Buffer<u32>=Buffer.empty();
    var rest:Buffer<u32>=Buffer.empty();
    for i in rows {
        if rem_or(i,period,0)==0 {accents=accents.push(i);} else {rest=rest.push(i);}
    }
    let ratio=f64_from_u32(accents.len())*f64_from_u32(keep)/f64_from_u32(n);
    let bright=u32_from_f64(floor(ratio+0.5f64)).fold(fn(x)=>x,fn(unit)=>0);
    return subset(accents.freeze(),bright).concat(subset(rest.freeze(),keep-bright)).sort();
}
