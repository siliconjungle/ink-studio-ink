module StudioAnimationGrid;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "js_math.ink" as math;
import "js_number.ink" as number;

record Row {at:r.Point,density:f64,}
record Box {lo:r.Point,hi:r.Point,}
record Grid {lo:r.Point,dim:r.Point,cell:f64,}
record Span {lo:r.Point,size:r.Point,count:f64,}
record Hit {found:Bool,index:u32,t:f64,p:r.Point,}
record Neighbor {inside:Bool,distance:f64,}

fn down(x:f64)->f64 {return floor(x);}
fn ceiling(x:f64)->f64 {return 0f64-down(0f64-x);}
fn signed_min(a:f64,b:f64)->f64 {return if b<a {b} else {a};}
fn signed_max(a:f64,b:f64)->f64 {return if b>a {b} else {a};}
fn visible(row:Row)->Bool {return !(row.density<=0f64||row.at.y< -50f64);}
pub fn initial()->Box {
    let lo=r.point(1e9f64,1e9f64,1e9f64);
    return Box{lo:lo,hi:r.scale(lo,-1f64)};
}
pub fn include(box:Box,rows:List<Row>)->Box {
    var lo:r.Point=box.lo;
    var hi:r.Point=box.hi;
    for row in rows {
        if visible(row) {
            let p=row.at;
            lo=r.point(signed_min(lo.x,p.x),signed_min(lo.y,p.y),signed_min(lo.z,p.z));
            hi=r.point(signed_max(hi.x,p.x),signed_max(hi.y,p.y),signed_max(hi.z,p.z));
        }
    }
    return Box{lo:lo,hi:hi};
}
fn dimension(lo:f64,hi:f64,width:f64)->f64 {
    return math.max(1f64,ceiling((hi-lo+0.001f64)/width));
}
pub fn create(box:Box,cell:f64)->Grid {
    let dim=r.point(dimension(box.lo.x,box.hi.x,cell),dimension(box.lo.y,box.hi.y,cell),
        dimension(box.lo.z,box.hi.z,cell));
    return Grid{lo:box.lo,dim:dim,cell:cell};
}
fn volume(p:r.Point)->f64 {return p.x*p.y*p.z;}
pub fn cell_count(g:Grid)->f64 {return volume(g.dim);}
fn coordinate(g:Grid,p:r.Point)->r.Point {
    return r.point(down((p.x-g.lo.x)/g.cell),down((p.y-g.lo.y)/g.cell),down((p.z-g.lo.z)/g.cell));
}
fn flat(g:Grid,q:r.Point)->f64 {return (q.x*g.dim.y+q.y)*g.dim.z+q.z;}
pub fn cell(g:Grid,p:r.Point)->f64 {
    let q=coordinate(g,p);
    if q.x<0f64||q.y<0f64||q.z<0f64||q.x>=g.dim.x||q.y>=g.dim.y||q.z>=g.dim.z {return -1f64;}
    return flat(g,q);
}
pub fn indices(g:Grid,rows:List<Row>)->List<f64> {
    return rows.map(fn(row)=>if visible(row) {cell(g,row.at)} else {-1f64});
}
fn width(dim:f64,lo:f64,hi:f64)->f64 {return math.max(0f64,math.min(dim-1f64,hi)-lo+1f64);}
pub fn span(g:Grid,p:r.Point,radius:f64)->Span {
    let padding=r.point(radius,radius,radius);
    let low=coordinate(g,r.sub(p,padding));
    let high=coordinate(g,r.add(p,padding));
    let lo=r.point(math.max(0f64,low.x),math.max(0f64,low.y),math.max(0f64,low.z));
    let n=r.point(width(g.dim.x,lo.x,high.x),width(g.dim.y,lo.y,high.y),width(g.dim.z,lo.z,high.z));
    return Span{lo:lo,size:n,count:volume(n)};
}
// Walk the clamped cell range with Z changing fastest. This preserves
// rest-space callback order even when a search crosses transfer pages.
fn address(g:Grid,window:Span,id:f64)->f64 {
    let yz=down(id/window.size.z);
    let x=down(yz/window.size.y);
    let offset=r.point(x,yz-x*window.size.y,id-yz*window.size.z);
    return flat(g,r.add(window.lo,offset));
}
pub fn walk(g:Grid,window:Span,start:f64,count:u32)->List<f64> {
    let rows:Buffer<f64>=Buffer.empty();
    let out=repeat_until(count,rows,fn(q)=>false,fn(i)=>fn(q)=>q.push(address(g,window,start+f64_from_u32(i))));
    return out.freeze();
}
pub fn neighbor(q:r.Point,p:r.Point,radius:f64)->Neighbor {
    let distance=m.dist(q,p);
    return Neighbor{inside:distance<=radius,distance:distance};
}
pub fn no_hit()->Hit {return Hit{found:false,index:0,t:1e9f64,p:r.zero()};}
fn candidate(row:Row,origin:r.Point,direction:r.Point,reach:f64,prior:Hit,id:u32)->Hit {
    if row.density<1f64||row.at.y< -50f64 {return prior;}
    let delta=r.sub(row.at,origin);
    let t=r.dot(delta,direction);
    if t<=0f64||t>prior.t+0.3f64 {return prior;}
    let edge=r.sub(delta,r.scale(direction,t));
    if r.dot(edge,edge)<reach*reach&&t<prior.t {
        return Hit{found:true,index:id,t:t,p:m.mad(origin,direction,t)};
    }
    return prior;
}
pub fn pick(rows:List<Row>,start:u32,origin:r.Point,direction:r.Point,reach:f64,previous:Hit)->Hit {
    var best:Hit=previous;
    var index:u32=start;
    for row in rows {
        best=candidate(row,origin,direction,reach,best,index);
        index=index+1;
    }
    return best;
}

// Intersect the current interleaved world without rebuilding Row objects
// for spare, transparent or parked splats. A tie keeps the first slot.
// The reported point lies on the supplied ray.
record Target {index:u32,t:f64,p:r.Point,part:u32,}
// KIT.pick
pub fn pickPacked(data:List<f32>,count:u32,parts:List<u32>,origin:r.Point,direction:r.Point,reach:f64)->Option<Target> {
    let radius=if number.truthy(reach) {reach} else {0.16f64};
    let capacity=wrapping_shr(length(data),4);
    let total=if count<capacity {count} else {capacity};
    var best:Hit=no_hit();
    var i:u32=0;
    while i<total limit 4096 {
        var k:u32=0;
        while i<total && k<65536 limit 65536 {
            let q=i*16;
            let density=f64_from_f32(data.at_or(q+3,0.0));
            if !(density<1f64) {
                let p=r.point(f64_from_f32(data.at_or(q,0.0)),f64_from_f32(data.at_or(q+1,0.0)),f64_from_f32(data.at_or(q+2,0.0)));
                best=candidate(Row{at:p,density:density},origin,direction,radius,best,i);
            }
            i=i+1;
            k=k+1;
        }
    }
    if !best.found {return None;}
    return Some(Target{index:best.index,t:best.t,p:best.p,part:parts.at_or(best.index,0)});
}
