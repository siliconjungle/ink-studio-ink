module StudioSceneBricks;
import "rig.ink" as r;
import "geometry_math.ink" as g;
import "geometry_profile.ink" as profile;
import "js_math.ink" as m;

record Box {min:r.Point,max:r.Point,}
fn snap(n:f64,cell:f64)->f64 {
    let q=n/cell;
    let integer=floor(q);
    let nearest=if q-integer>=0.5f64 {integer+1f64} else {integer};
    return if m.abs(q-nearest)<=8.881784197001252e-16f64*m.max(1f64,m.abs(q)) {nearest} else {q};
}
fn index(p:r.Point,cell:f64,upper:Bool)->r.Point {
    let x=snap(p.x,cell);
    let y=snap(p.y,cell);
    let z=snap(p.z,cell);
    return if upper {r.point(ceil(x),ceil(y),ceil(z))} else {r.point(floor(x),floor(y),floor(z))};
}
fn volume(v:r.Point)->f64 {return v.x*v.y*v.z;}
fn uniform(t:f64)->r.Point {return r.point(t,t,t);}
record Plan {extent:Box,bricks:f64,cells:f64,valid:Bool,}
fn valid(p:r.Point)->Bool {
    return m.abs(p.x)<=274877906944f64 && m.abs(p.y)<=274877906944f64 && m.abs(p.z)<=274877906944f64;
}
// Padded cells summed across the regular 3D product factor into the
// product of three 1D sums. Avoid allocating chunks until the budget fits.
fn extentSum(lo:f64,hi:f64,first:f64,count:f64,side:f64)->f64 {
    var size:f64=0f64;
    for i in profile.indices(g.unsigned(count)) {
        let p=first+f64_from_u32(i);
        size=size+m.min(hi,(p+1f64)*side+2f64)-m.max(lo,p*side-2f64);
    }
    return size;
}
pub fn partition(b:Box,cell:f64,side:f64,maxBricks:f64)->Plan {
    let lo=index(b.min,cell,false);
    let hi=index(b.max,cell,true);
    let extent=Box{min:r.scale(lo,cell),max:r.scale(hi,cell)};
    let first=index(lo,side,false);
    let end=index(hi,side,true);
    let dims=r.sub(end,first);
    let count=volume(dims);
    let ok=valid(lo)&&valid(hi);
    let cells=if ok && count<=maxBricks && count>0f64 {
        extentSum(lo.x,hi.x,first.x,dims.x,side)*extentSum(lo.y,hi.y,first.y,dims.y,side)*extentSum(lo.z,hi.z,first.z,dims.z,side)
    } else {0f64};
    return Plan{extent:extent,bricks:count,cells:cells,valid:ok};
}
record Work {bricks:u32,triangles:u32,ok:Bool,}
pub fn charge(n:u32,t:u32,bricks:u32,triangles:u32)->Work {
    let count=n+bricks;
    let faces=t+triangles;
    return Work{bricks:count,triangles:faces,ok:count<=1024 && faces<=500000};
}
record Slot {row:u32,index:u32,}
pub fn layers(counts:List<u32>)->List<Slot> {
    var result:Buffer<Slot>=Buffer.empty();
    var row:u32=0;
    for count in counts {
        for i in profile.indices(count) {result=result.push(Slot{row:row,index:i});}
        row=row+1;
    }
    return result.freeze();
}
pub fn visible(keep:List<Bool>)->List<u32> {
    return profile.indices(length(keep)).filter(fn(i)=>keep.at_or(i,false));
}
pub fn radius(b:Box)->f64 {return m.max(1f64,g.len(r.sub(b.max,b.min)));}
pub fn select(sculpt:Bool,hidden:Bool,provenance:Bool)->Bool {return sculpt && (hidden||provenance);}

record Probe {origin:r.Point,size:r.Point,steps:r.Point,tested:f64,}
pub fn probe(b:Box,spacing:f64)->Probe {
    let size=r.sub(b.max,b.min);
    let steps=r.point(ceil(size.x/spacing),ceil(size.y/spacing),ceil(size.z/spacing));
    return Probe{origin:b.min,size:size,steps:steps,tested:volume(r.add(steps,uniform(1f64)))};
}
fn at(v:f64,size:f64,i:u32,n:f64)->f64 {return v+(if n==0f64 {0f64} else {size*f64_from_u32(i)/n});}
fn site(plan:Probe,slot:u32)->r.Point {
    let ny=g.unsigned(plan.steps.y)+1;
    let nz=g.unsigned(plan.steps.z)+1;
    let x=quot_or(slot,ny*nz,0);
    let y=rem_or(quot_or(slot,nz,0),ny,0);
    let z=rem_or(slot,nz,0);
    return r.point(at(plan.origin.x,plan.size.x,x,plan.steps.x),at(plan.origin.y,plan.size.y,y,plan.steps.y),
        at(plan.origin.z,plan.size.z,z,plan.steps.z));
}
pub fn sites(plan:Probe,start:u32,count:u32)->List<r.Point> {
    return profile.indices(count).map(fn(i)=>site(plan,start+i));
}
pub fn contact(distance:f64,padding:f64,best:f64)->Bool {return distance<padding && distance<best;}
