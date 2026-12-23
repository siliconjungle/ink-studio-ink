module StudioSceneSculpt;
import "rig.ink" as r;
import "geometry_math.ink" as g;
import "geometry_spatial.ink" as s;
import "geometry_profile.ink" as profile;
import "portscene_raised.ink" as gen;
import "js_math.ink" as m;

pub fn brushRadius(radius:f64,pixels:Bool,scale:f64)->f64 {return if pixels {radius*scale} else {radius};}
pub fn magnitude(p:r.Point)->f64 {return g.len(p);}
pub fn reflect(value:f64,at:f64)->f64 {return 2f64*at-value;}
pub fn mirrorRow(row:List<f64>,axis:u32)->List<f64> {
    return row.map_indexed(fn(i)=>fn(v)=>if i==axis {-v} else {v});
}
pub fn dragLimit(radius:f64)->f64 {return radius*0.45f64+1e-9f64;}
record Frame {valid:Bool,inverse:r.Matrix,bounds:s.Box,normalScale:f64,displacement:r.Point,}
pub fn frame(origin:r.Point,axes:r.Matrix,radius:f64,drag:r.Point)->Frame {
    let a=axes.x;
    let b=axes.y;
    let c=axes.z;
    let u=r.cross(b,c);
    let d=r.dot(a,u);
    let valid=m.abs(d)>=1e-7f64 && m.abs(d)>=1e-5f64*g.len(a)*g.len(b)*g.len(c);
    let k=if valid {1f64/d} else {1f64};
    let inv=r.axes(r.scale(u,k),r.scale(r.cross(c,a),k),r.scale(r.cross(a,b),k));
    let t=r.transpose(axes);
    let extent=r.scale(r.point(g.len(t.x),g.len(t.y),g.len(t.z)),radius);
    let delta=g.mad(g.mad(g.mad(r.zero(),a,drag.x),b,drag.y),c,drag.z);
    return Frame{valid:valid,inverse:inv,bounds:s.box(r.sub(origin,extent),r.add(origin,extent)),
        normalScale:1f64/g.len(inv.z),displacement:delta};
}
pub fn merge(a:s.Box,b:s.Box)->s.Box {return s.enclose([a,b]);}
record Region {bounds:s.Box,source:u32,}
record Regions {bounds:s.Box,rows:List<Region>,}
// Restart from the newest region after a merge, since a larger box may
// reach previously skipped stamps. Every restart removes one region.
fn insertRegion(rows:List<Region>,row:Region,none:u32)->List<Region> {
    var joined:Region=row;
    var active:List<Region>=rows;
    for pass in profile.indices(length(rows)) {
        var found:u32=none;
        var i:u32=0;
        for prior in active {
            if s.overlap(joined.bounds,prior.bounds) {found=i;}
            i=i+1;
        }
        if found!=none {
            joined=Region{bounds:merge(joined.bounds,active.at_or(found,row).bounds),source:none};
            let drop=found;
            let keep=active;
            active=profile.indices(length(keep)).filter(fn(j)=>j!=drop).map(fn(j)=>keep.at_or(j,row));
        }
    }
    return active.concat([joined]);
}
pub fn regions(bounds:List<s.Box>)->Regions {
    let entries=bounds.map_indexed(fn(i)=>fn(b)=>Region{bounds:b,source:i});
    let init:List<Region>=[];
    let rows=foldl(entries,init,fn(row)=>fn(acc)=>insertRegion(acc,row,length(bounds)));
    return Regions{rows:rows,bounds:s.enclose(rows.map(fn(row)=>row.bounds))};
}
record Stamp {origin:r.Point,inverse:r.Matrix,bounds:s.Box,radius:f64,normalScale:f64,shift:r.Point,}
record Influence {amount:f64,offset:r.Point,}
pub fn warp(mode:String)->Bool {return mode=="grab" || mode=="pinch";}
fn contribution(row:Stamp,q:r.Point,mode:String,depth:f64,base:f64)->r.Point {
    if mode=="grab" {return row.shift;}
    if mode=="pinch" {return r.scale(row.shift,-q.y*0.82f64);}
    let travel=m.min(if depth==0f64 {row.radius*0.22f64} else {depth},row.radius*0.4f64);
    let plane=(q.z+(if mode=="scrape" {travel} else {0f64}))*row.normalScale;
    let difference=gen.brushClamp(plane-base,row.radius*row.normalScale*0.45f64);
    let rail=m.max(0f64,1f64-m.abs(q.y)/(row.radius*0.29f64));
    let offset=if mode=="crease" {travel*row.normalScale*rail*rail} else {
        if mode=="scrape" {m.max(0f64,difference)} else {difference}
    };
    return r.point(offset,0f64,0f64);
}
pub fn influence(stamps:List<Stamp>,mode:String,strength:f64,depth:f64,p:r.Point,base:f64)->Influence {
    var sum:f64=0f64;
    var strongest:f64=0f64;
    var total:r.Point=r.zero();
    for row in stamps {
        if s.contains(row.bounds,p) {
            let q=r.apply(row.inverse,r.sub(p,row.origin));
            let remaining=1f64-r.dot(q,q)/(row.radius*row.radius);
            if remaining>0f64 {
                let weight=remaining*remaining;
                sum=sum+weight;
                strongest=m.max(strongest,weight);
                total=g.mad(total,contribution(row,q,mode,depth,base),weight);
            }
        }
    }
    let amount=strongest*strength;
    return Influence{amount:amount,offset:if amount==0f64 {r.zero()} else {r.scale(total,amount/sum)}};
}
pub fn pull(p:r.Point,hit:Influence)->r.Point {return r.sub(p,hit.offset);}
pub fn modified(hit:Influence,mode:String,base:f64,conservative:Bool)->f64 {
    let next=if warp(mode) {base} else {base+hit.offset.x};
    let slope=if mode=="crease" {2.8f64} else {1.1f64};
    return if conservative {next/(1f64+hit.amount*slope)} else {next};
}
pub fn reach(b:s.Box,center:r.Point,radius:f64)->f64 {
    return m.max(radius,g.dist(center,g.lerp(b.min,b.max,0.5f64))+g.dist(b.min,b.max)*0.5f64);
}
pub fn padding(distance:f64)->f64 {return m.max(0.04f64,distance);}
record Plane {origin:r.Point,a:r.Point,b:r.Point,radius:f64,nx:f64,ny:f64,count:f64,total:f64,}
pub fn tangent(origin:r.Point,a:r.Point,b:r.Point,radius:f64,res:f64,total:f64)->Plane {
    let step=m.max(res,radius/24f64);
    let nx=m.max(1f64,ceil(radius*g.len(a)/step));
    let ny=m.max(1f64,ceil(radius*g.len(b)/step));
    let count=(nx*2f64+1f64)*(ny*2f64+1f64);
    return Plane{origin:origin,a:a,b:b,radius:radius,nx:nx,ny:ny,count:count,total:total+count};
}
pub fn seeds(plan:Plane,start:u32,n:u32)->List<r.Point> {
    let width=2*g.unsigned(plan.nx)+1;
    var result:Buffer<r.Point>=Buffer.empty();
    for k in profile.indices(n) {
        let u=(f64_from_u32(rem_or(start+k,width,0))-plan.nx)/plan.nx;
        let v=(f64_from_u32(quot_or(start+k,width,0))-plan.ny)/plan.ny;
        if u*u+v*v<1f64 {result=result.push(g.mad(g.mad(plan.origin,plan.a,u*plan.radius),plan.b,v*plan.radius));}
    }
    return result.freeze();
}
