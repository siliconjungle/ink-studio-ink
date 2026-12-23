module StudioGeometryGround;
import "rig.ink" as r;
import "geometry_profile.ink" as p;
import "js_math.ink" as math;
import "js_number.ink" as number;

// Rectangular patches share a world lattice. Discs instead accumulate the
// step from their local left edge, which has different rounding at seams.
record Patch {x0:f64,z0:f64,x1:f64,z1:f64,res:f64,}
record Disc {cx:f64,cz:f64,radius:f64,squash:f64,edge:f64,res:f64,}
record Cursor {row:f64,col:f64,z:f64,offset:f64,done:Bool,}
record Probe {point:p.UV,radius:f64,noise:r.Point,}
record Ground {state:Cursor,points:List<Probe>,}
record Terrain {state:Cursor,points:List<p.UV>,}
record DiscPage {state:Cursor,points:Buffer<Probe>,}
record PatchPage {state:Cursor,points:Buffer<p.UV>,}
pub fn distance(y:f64,height:f64,variable:Bool)->f64 {
    return if variable {(y-height)*0.7f64} else {y-height};
}
fn row(s:Patch,j:f64)->Cursor {
    let dz=s.res*0.87f64;
    let z=j*dz;
    let offset=number.remainder(number.remainder(j,2f64)+2f64,2f64)*s.res*0.5f64;
    return Cursor{row:j,col:ceil((s.x0-offset)/s.res),z:z,offset:offset,done:!(z<s.z1)||!(s.x0<s.x1)||!(s.res>0f64)};
}
pub fn terrainStart(s:Patch)->Cursor {return row(s,ceil(s.z0/(s.res*0.87f64)));}
fn patchStep(s:Patch,batch:PatchPage)->PatchPage {
    let t=batch.state;
    let x=t.col*s.res+t.offset;
    if x<s.x1 {
        let next=Cursor{..t,col:t.col+1f64,done:t.col+1f64==t.col};
        return PatchPage{state:next,points:batch.points.push(p.uv(x,t.z))};
    }
    let next=if t.row+1f64==t.row {Cursor{..t,done:true}} else {row(s,t.row+1f64)};
    return PatchPage{..batch,state:next};
}
pub fn terrain(s:Patch,state:Cursor)->Terrain {
    let initial=PatchPage{state:state,points:Buffer.empty()};
    let end=repeat_until(1024,initial,fn(v)=>v.state.done,fn(i)=>fn(v)=>patchStep(s,v));
    return Terrain{state:end.state,points:end.points.freeze()};
}
pub fn groundStart(s:Disc)->Cursor {
    let z= -s.radius/s.squash;
    return Cursor{row:0f64,col: -s.radius,z:z,offset:0f64,done:!(z<=s.radius/s.squash)||!(s.res>0f64)};
}
fn probe(s:Disc,x:f64,z:f64)->Probe {
    let a=math.atan2(z,x);
    let noise=r.point(math.cos(a)*1.6f64+5f64+s.cx,math.sin(a)*1.6f64+5f64,3.3f64+s.cz);
    return Probe{point:p.uv(s.cx+x,s.cz+z),radius:math.hypot(x,z*s.squash),noise:noise};
}
fn discStep(s:Disc,batch:DiscPage)->DiscPage {
    let t=batch.state;
    if t.col<=s.radius {
        let next=Cursor{..t,col:t.col+s.res,done:t.col+s.res==t.col};
        return DiscPage{state:next,points:batch.points.push(probe(s,t.col,t.z))};
    }
    let z=t.z+s.res*0.87f64;
    let j=t.row+1f64;
    let x= -s.radius+number.remainder(j,2f64)*s.res*0.5f64;
    let next=Cursor{..t,row:j,col:x,z:z,done:!(z<=s.radius/s.squash)||z==t.z};
    return DiscPage{..batch,state:next};
}
pub fn ground(s:Disc,state:Cursor)->Ground {
    let initial=DiscPage{state:state,points:Buffer.empty()};
    let end=repeat_until(1024,initial,fn(v)=>v.state.done,fn(i)=>fn(v)=>discStep(s,v));
    return Ground{state:end.state,points:end.points.freeze()};
}
pub fn keep(radius:f64,edge:f64,dist:f64,noise:f64)->Bool {
    return !(dist>radius*(1f64-edge*2f64+edge*2f64*noise));
}
