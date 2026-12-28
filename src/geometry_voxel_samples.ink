module StudioGeometryVoxelSamples;
import "geometry_voxels.ink" as v;
import "geometry_profile.ink" as p;
import "geometry_math.ink" as m;
import "rig.ink" as r;
import "js_number.ink" as number;
import "js_math.ink" as math;

record Face {owner:u32,direction:u32,axis:u32,fixed:f64,loU:f64,loV:f64,du:f64,dv:f64,nu:u32,nv:u32,}
record Side {neighbor:u32,face:Face,}
record Cursor {face:u32,i:u32,j:u32,seed:u32,}
record Sample {point:r.Point,next:Cursor,}
record Page {items:Buffer<Sample>,cursor:Cursor,}
fn component(q:r.Point,i:u32)->f64 {return if i==0 {q.x} else {if i==1 {q.y} else {q.z}};}
fn assemble(axis:u32,w:f64,u:f64,h:f64)->r.Point {
    if axis==0 {return r.point(w,u,h);}
    return if axis==1 {r.point(h,w,u)} else {r.point(u,h,w)};
}
fn cell(size:v.Size,i:u32)->r.Point {
    let row=quot_or(i,size.nz,0);
    return r.point(f64_from_u32(quot_or(row,size.ny,0)),f64_from_u32(rem_or(row,size.ny,0)),
        f64_from_u32(rem_or(i,size.nz,0)));
}
fn face(model:v.Model,i:u32,lo:r.Point,axis:u32,sign:f64,res:f64)->Face {
    let u=rem_or(axis+1,3,0);
    let vAxis=rem_or(axis+2,3,0);
    let du=component(model.cell,u);
    let dv=component(model.cell,vAxis);
    let offset=if sign>0f64 {component(model.cell,axis)+model.rounding} else {-model.rounding};
    let direction=if sign>0f64 {axis*2} else {axis*2+1};
    return Face{owner:i,direction:direction,axis:axis,fixed:component(lo,axis)+offset,
        loU:component(lo,u),loV:component(lo,vAxis),du:du,dv:dv,
        nu:m.unsigned(math.max(1f64,ceil(du/res))),nv:m.unsigned(math.max(1f64,ceil(dv/res)))};
}
// A model exposed through parse() has a writable byte grid. Surface
// callbacks may edit it, so read each live neighbor only at dispatch.
pub fn sides(s:v.Model,i:u32,res:f64)->List<Side> {
    let q=cell(s.size,i);
    let lo=r.sub(r.point(q.x*s.cell.x,q.y*s.cell.y,q.z*s.cell.z),s.half);
    var out:Buffer<Side>=Buffer.empty();
    for axis in 0..3 {
        for sign in [1f64,-1f64] {
            let next=r.add(q,assemble(axis,sign,0f64,0f64));
            let k=v.address(s.size,next.x,next.y,next.z);
            out=out.push(Side{neighbor:k,face:face(s,i,lo,axis,sign,res)});
        }
    }
    return out.freeze();
}
pub fn faces(body:v.Body,id:u32,res:f64,first:u32,n:u32)->List<Face> {
    var out:Buffer<Face>=Buffer.empty();
    for i in p.indices(n) {
        let k=first+i;
        if body.grid.at_or(k,0)==id {
            for side in sides(body.model,k,res) {
                if body.grid.at_or(side.neighbor,0)==0 {out=out.push(side.face);}
            }
        }
    }
    return out.freeze();
}

// Studio's scatter sequence uses a binary64 product before masking to
// 31 bits. Integer multiplication would change the second draw onward.
fn advance(seed:u32)->u32 {
    return number.uint32(f64_from_u32(seed)*1103515245f64+12345f64)&2147483647;
}
fn jitter(seed:u32,hard:Bool)->f64 {
    return if hard {0.5f64} else {0.15f64+0.7f64*f64_from_u32(seed)/2147483647f64};
}
fn next(face:Face,c:Cursor,seed:u32)->Cursor {
    if c.j+1<face.nv {return Cursor{..c,j:c.j+1,seed:seed};}
    if c.i+1<face.nu {return Cursor{..c,i:c.i+1,j:0,seed:seed};}
    return Cursor{face:c.face+1,i:0,j:0,seed:seed};
}
fn emit(face:Face,hard:Bool,page:Page)->Page {
    let c=page.cursor;
    let a=if hard {c.seed} else {advance(c.seed)};
    let b=if hard {a} else {advance(a)};
    let u=face.loU+(f64_from_u32(c.i)+jitter(a,hard))/f64_from_u32(face.nu)*face.du;
    let vCoord=face.loV+(f64_from_u32(c.j)+jitter(b,hard))/f64_from_u32(face.nv)*face.dv;
    let cursor=next(face,c,b);
    let sample=Sample{point:assemble(face.axis,face.fixed,u,vCoord),next:cursor};
    return Page{items:page.items.push(sample),cursor:cursor};
}
pub fn samples(faces:List<Face>,cursor:Cursor,hard:Bool)->List<Sample> {
    let blank=Face{owner:0,direction:0,axis:0,fixed:0f64,loU:0f64,loV:0f64,du:0f64,dv:0f64,nu:1,nv:1};
    let first=Page{items:Buffer.empty(),cursor:cursor};
    let end=repeat_until(512,first,fn(page)=>page.cursor.face>=length(faces),
        fn(i)=>fn(s)=>emit(faces.at_or(s.cursor.face,blank),hard,s));
    return end.items.freeze();
}

// The voxel sampler shares one random stream across all occupied letters.
// The stored seed for each letter permits an independent replay of its pass.
pub fn after(body:v.Body,id:u32,res:f64,seed:u32)->u32 {
    if body.model.hard {return seed;}
    let rows=faces(body,id,res,0,length(body.grid));
    let zero:u32=0;
    let count=foldl(rows,zero,fn(f)=>fn(n)=>n+f.nu*f.nv);
    return repeat_until(count,seed,fn(s)=>false,fn(i)=>fn(s)=>advance(advance(s)));
}
record Draw {points:List<r.Point>,seed:u32,}
pub fn points(body:v.Body,id:u32,res:f64,seed:u32)->List<r.Point> {
    return draw(body,id,res,seed).points;
}
pub fn draw(body:v.Body,id:u32,res:f64,seed:u32)->Draw {
    let rows=faces(body,id,res,0,length(body.grid));
    var output:Buffer<r.Point>=Buffer.empty();
    var cursor:Cursor=Cursor{face:0,i:0,j:0,seed:seed};
    let zero:u32=0;
    let count=foldl(rows,zero,fn(f)=>fn(n)=>n+f.nu*f.nv);
    for i in p.indices(quot_or(count+511,512,0)) {
        let part=samples(rows,cursor,body.model.hard);
        for row in part {output=output.push(row.point);cursor=row.next;}
    }
    return Draw{points:output.freeze(),seed:cursor.seed};
}
