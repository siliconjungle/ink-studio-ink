module Studio.SandOwners;

import "sand_grid.ink" as g;
import "geometry_profile.ink" as seq;
import "rig.ink" as r;

// KIT.sandbox.attach (kq-sandbox.js). Only the original count participates
// in ownership. Padding and the simulation start on opposite sides of row0.
record Layout {start:u32,slots:u32,row0:u32,count:u32,}
record Opacity {index:u32,alpha:f32,}
record State {ownAt:List<u32>,ownList:List<u32>,hidden:Buffer<Opacity>,}
record Delta {state:State,writes:List<Opacity>,rows:List<u32>,}

pub fn layout(count:u32,n:g.Size,slots:u32)->Layout {
    let x=f64_from_u32(n.x);
    let y=f64_from_u32(n.y);
    let z=f64_from_u32(n.z);
    let cells=x*z*2f64+x*y+y*z;
    let wanted=if slots==0 {r.max(24000f64,cells*1.6f64)} else {f64_from_u32(slots)};
    let blocks=u32_from_f64(ceil(r.min(wanted,400000f64)/512f64)).fold(fn(k)=>k,fn(e)=>0);
    let row0=wrapping_shr(count+511,9);
    return Layout{start:row0*512,slots:blocks*512,row0:row0,count:(row0+blocks)*512};
}

// Extend the caller's packed buffer directly. Preserve unused lanes when
// W.data already contains padding beyond the live prefix.
fn inactive(data:Buffer<f32>,i:u32)->Buffer<f32> {
    let end=(i+1)*16;
    var out:Buffer<f32>=data;
    for j in 0..16 {
        if out.len()<end {out=out.push(0.0);}
    }
    return out.set(i*16+1,-100.0).set(i*16+3,0.0);
}
pub fn initialize(data:Buffer<f32>,count:u32,block:Layout)->Buffer<f32> {
    return repeat_until(block.count-count,data,fn(d)=>false,fn(k)=>fn(d)=>inactive(d,count+k));
}

pub fn create()->State {
    return State{ownAt:[],ownList:[],hidden:Buffer.empty()};
}
fn coord(x:f64)->u32 {return u32_from_f64(floor(x)).fold(fn(i)=>i,fn(e)=>0);}
fn nearest(field:g.Grid,p:r.Point)->u32 {
    let d=field.n;
    let none=g.volume(d);
    let f=g.toCell(field,p);
    if !(f.x>=0f64 && f.y>=0f64 && f.z>=0f64 && f.x<f64_from_u32(d.x) &&
        f.y<f64_from_u32(d.y) && f.z<f64_from_u32(d.z)) {return none;}
    let x=coord(f.x);
    let y=coord(f.y);
    let z=coord(f.z);
    var best:u32=none;
    var limit2:f64=1.3f64*1.3f64;
    // dy, dz, dx order resolves exact ties in favour of the earlier cell.
    for j in 0..27 {
        let a=x+rem_or(j,3,0);
        let b=z+rem_or(quot_or(j,3,0),3,0);
        let h=y+quot_or(j,9,0);
        if a>0 && a<=d.x && b>0 && b<=d.z && h>0 && h<=d.y {
            let c=g.index(d,a-1,h-1,b-1);
            if field.baked.at_or(c,0)!=0 {
                let dx=f64_from_u32(a)-0.5f64-f.x;
                let dy=f64_from_u32(h)-0.5f64-f.y;
                let dz=f64_from_u32(b)-0.5f64-f.z;
                let dist=dx*dx+dy*dy+dz*dz;
                if dist<limit2 {best=c;limit2=dist;}
            }
        }
    }
    return best;
}
// Build the reverse index once. Shift the insertion cursors by one so
// that after filling they are exactly the final half-open end offsets.
fn grouped(counts:List<u32>,assignments:List<u32>)->State {
    var at:Buffer<u32>=Buffer.empty();
    var total:u32=0;
    at=at.push(0);
    for n in counts {at=at.push(total);total=total+n;}
    var list:Buffer<u32>=buffer_fill(total,0);
    var i:u32=0;
    for c in assignments {
        if c<length(counts) {
            let cursor=at.at_or(c+1,0);
            list=list.set(cursor,i);
            at=at.set(c+1,cursor+1);
        }
        i=i+1;
    }
    return State{ownAt:at.freeze(),ownList:list.freeze(),hidden:Buffer.empty()};
}
pub fn owners(field:g.Grid,data:List<f32>,count:u32)->State {
    let cells=g.volume(field.n);
    var counts:Buffer<u32>=buffer_fill(cells,0);
    var assignments:Buffer<u32>=Buffer.empty();
    for i in seq.indices(count) {
        let j=i*16;
        var c:u32=cells;
        if data.at_or(j+3,0.0)!=0.0 {
            let p=r.point(f64_from_f32(data.at_or(j,0.0)),f64_from_f32(data.at_or(j+1,0.0)),
                f64_from_f32(data.at_or(j+2,0.0)));
            c=nearest(field,p);
        }
        assignments=assignments.push(c);
        if c<cells {let old=counts.at_or(c,0);counts=counts.set(c,old+1);}
    }
    return grouped(counts.freeze(),assignments.freeze());
}

fn delta(s:State,writes:List<Opacity>)->Delta {
    var dirty:Buffer<u32>=Buffer.empty();
    var seen:Map<u32,Bool>=Map.empty();
    for w in writes {
        let row=wrapping_shr(w.index,9);
        if !seen.get_or(row,false) {seen=seen.set(row,true);dirty=dirty.push(row);}
    }
    return Delta{state:s,writes:writes,rows:dirty.freeze()};
}
// Apply the returned writes to D and st.base before the next handover.
// A repeated cell in one batch sees the first write immediately.
pub fn handOver(s:State,field:g.Grid,data:List<f32>,count:u32,unc:List<u32>)->Delta {
    if length(unc)==0 || length(field.baked)==0 {return delta(s,[]);}
    let table=if length(s.ownAt)==0 {owners(field,data,count)} else {s};
    var hidden:Buffer<Opacity>=table.hidden;
    var writes:Buffer<Opacity>=Buffer.empty();
    var seen:Map<u32,Bool>=Map.empty();
    for c in unc {
        if c<length(table.ownAt)-1 && !seen.get_or(c,false) {
            seen=seen.set(c,true);
            let start=table.ownAt.at_or(c,0);
            let end=table.ownAt.at_or(c+1,0);
            for j in seq.indices(end-start) {
                let i=table.ownList.at_or(start+j,0);
                let a=data.at_or(16*i+3,0.0);
                if a!=0.0 {
                    hidden=hidden.push(Opacity{index:i,alpha:a});
                    writes=writes.push(Opacity{index:i,alpha:0.0});
                }
            }
        }
    }
    return delta(State{..table,hidden:hidden},writes.freeze());
}
pub fn dispose(s:State)->Delta {
    return delta(State{..s,hidden:Buffer.empty()},s.hidden.freeze());
}
pub fn apply(data:Buffer<f32>,writes:List<Opacity>)->Buffer<f32> {
    var out:Buffer<f32>=data;
    for w in writes {out=out.set(w.index*16+3,w.alpha);}
    return out;
}
