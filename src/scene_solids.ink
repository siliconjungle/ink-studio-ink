module Studio.SceneSolids;
import "geometry_field.ink" as field;
import "geometry_mesh.ink" as geo;
import "geometry_look.ink" as look;
import "geometry_math.ink" as g;
import "geometry_profile.ink" as p;
import "scene_mesh.ink" as m;
import "portscene_core.ink" as c;
import "noise.ink" as noise;
import "rig.ink" as r;

// kb-mesh.field, .look and .solid feeding the default makeSculpt bakeBand.
// Field ownership uses one-based face indices, while triHue starts at zero.
record Solid {grid:field.Grid,volume:field.Field,ball:look.Ball,view:look.Palette,
    seeds:List<r.Point>,res:f64,id:String,material:String,emissive:Bool,}
record Light {sun:r.Point,ambient:f64,sky:f64,strength:f64,tables:noise.Noise,}
record Hit {d:f64,owner:u32,face:u32,}
record Gradient {normal:r.Point,gm:f64,}
record Probe {at:r.Point,hit:Hit,}
record Mark {at:r.Point,normal:r.Point,res:f64,slot:u32,face:u32,id:String,material:String,emissive:Bool,}
pub fn points(data:List<f64>)->List<r.Point> {
    return p.indices(quot_or(length(data),3,0)).map(fn(i)=>m.point(data,i));
}
pub fn area(q:m.Mesh)->f64 {
    return foldl(field.triangles(points(q.pos),q.tri),0f64,fn(f)=>fn(total)=>c.addArea(total,g.len(r.cross(f.u,f.v))));
}
pub fn view(q:m.Mesh,bg:u32)->look.Palette {
    let vertex=length(q.vcol)>0;
    let mats=q.mats.map(fn(v)=>v.rgb);
    let colors=if vertex {points(q.vcol)} else {q.tmat.map(fn(i)=>mats.at_or(i,r.zero()))};
    return look.look(points(q.pos),q.tri,colors,vertex,8,5,false,[],bg);
}
fn bytes(v:u32)->r.Point {return r.scale(look.rgb(v),255f64);}
fn slot(rgb:r.Point,colors:List<r.Point>)->u32 {
    var best:f64=1e9f64;
    var index:u32=1;
    var i:u32=1;
    for color in colors {
        let d=c.colorDistance(rgb,color);
        if d<best {index=i;best=d;}
        i=i+1;
    }
    return index;
}
fn remap(v:look.Palette,pal:List<u32>)->look.Palette {
    let colors=pal.drop(1).map(fn(h)=>bytes(h));
    let ramps=v.ramps.map(fn(row)=>row.map(fn(i)=>slot(bytes(v.pal.at_or(i,0)),colors)));
    return look.Palette{..v,pal:pal,ramps:ramps};
}
pub fn solid(q:m.Mesh,v:look.Palette,pal:List<u32>,res:f64,cells:u32,thickness:Option<f64>,id:String,material:String,emissive:Bool)->Solid {
    let ps=points(q.pos);
    let grid=field.grid(ps,f64_from_u32(cells));
    let volume=field.field(grid,ps,q.tri,thickness!=None,thickness.fold(fn(v)=>v,fn(u)=>0f64));
    let seeds=look.samples(ps,q.tri,res,if volume.open {volume.thick} else {0f64});
    return Solid{grid:grid,volume:volume,ball:look.bound(ps,volume.thick),view:remap(v,pal),
        seeds:seeds,res:res,id:id,material:material,emissive:emissive};
}
fn testPoint(s:Solid,at:r.Point,i:u32,best:Hit)->Hit {
    let reach=s.ball.radius+best.d;
    if reach<=0f64||c.colorDistance(at,s.ball.center)>reach*reach {return best;}
    let v=geo.voxel(at,s.grid.lo,s.grid.n,s.grid.h);
    let d=geo.sample(v.indices.map(fn(j)=>s.volume.distances.at_or(j,1f64)),v.weight,v.outside);
    if d>=best.d {return best;}
    let face=s.volume.near.at_or(v.near,0);
    return Hit{d:d,owner:i,face:if face==0 {0} else {face-1}};
}
pub fn sample(scene:List<Solid>,at:r.Point)->Hit {
    var best:Hit=Hit{d:1f64,owner:length(scene),face:0};
    var i:u32=0;
    for obj in scene {best=testPoint(obj,at,i,best);i=i+1;}
    return best;
}
fn probe(scene:List<Solid>,at:r.Point)->Probe {return Probe{at:at,hit:sample(scene,at)};}
fn gradient(scene:List<Solid>,q:Probe)->Gradient {
    let a=q.at;
    let e=0.012f64;
    let x=sample(scene,r.point(a.x+e,a.y,a.z)).d-q.hit.d;
    let y=sample(scene,r.point(a.x,a.y+e,a.z)).d-q.hit.d;
    let z=sample(scene,r.point(a.x,a.y,a.z+e)).d-q.hit.d;
    let v=r.point(x,y,z);
    let size=g.len(v);
    let l=if size==0f64 {1f64} else {size};
    return Gradient{normal:g.divide(v,l),gm:r.max(0.6f64,l/e)};
}
fn project(scene:List<Solid>,q:Probe)->Probe {
    let grad=gradient(scene,q);
    return probe(scene,g.mad(q.at,grad.normal,-q.hit.d/grad.gm));
}
record March {t:f64,sh:f64,}
fn step(scene:List<Solid>,at:r.Point,sun:r.Point,v:March)->March {
    let d=sample(scene,g.mad(at,sun,v.t)).d;
    return March{sh:if d<0.004f64 {0f64} else {r.min(v.sh,9f64*d/v.t)},t:v.t+g.clamp(d,0.05f64,0.9f64)};
}
fn lighting(scene:List<Solid>,l:Light,at:r.Point,n:r.Point)->f64 {
    var occ:f64=0f64;
    var w:f64=1f64;
    for j in 1..4 {
        let h=0.14f64*f64_from_u32(j);
        let d=sample(scene,g.mad(at,n,h)).d;
        occ=occ+r.max(0f64,h-d)*w/h;
        w=w*0.6f64;
    }
    let ao=r.sat(1f64-1.5f64*occ/1.96f64);
    let dot=r.max(0f64,r.dot(n,l.sun));
    let origin=g.mad(at,n,0.05f64);
    let shadow=if dot>0f64&&l.strength>0f64 {
        repeat_until(20,March{t:0.07f64,sh:1f64},fn(v)=>v.sh==0f64||v.t>=16f64,fn(i)=>fn(v)=>step(scene,origin,l.sun,v)).sh
    } else {1f64};
    let wob=noise.noise3(l.tables,at.x*3.1f64+7f64,at.y*3.1f64,at.z*3.1f64);
    return ao*(l.ambient+l.sky*(0.5f64+0.5f64*n.y))+l.strength*(dot*shadow)+0.05f64*(wob-0.5f64);
}
fn shade(scene:List<Solid>,light:Light,source:Solid,q:Probe)->Mark {
    let owner=scene.at_or(q.hit.owner,source);
    let n=gradient(scene,q).normal;
    let t=if owner.emissive {1f64} else {lighting(scene,light,q.at,n)};
    let hue=owner.view.triHue.at_or(q.hit.face,0);
    let ramp=owner.view.ramps.at_or(hue,[]);
    return Mark{at:q.at,normal:n,res:source.res,slot:ramp.at_or(look.shadeIndex(t,length(ramp)),1),
        face:q.hit.face,id:owner.id,material:owner.material,emissive:owner.emissive};
}
fn visit(scene:List<Solid>,l:Light,source:Solid,at:r.Point,out:Buffer<Mark>)->Buffer<Mark> {
    let first=probe(scene,at);
    if g.abs(first.hit.d)>source.res*0.7f64 {return out;}
    let q=repeat_until(7,first,fn(v)=>g.abs(v.hit.d)<=0.004f64,fn(i)=>fn(v)=>project(scene,v));
    if g.abs(q.hit.d)>source.res*0.5f64||q.hit.owner>=length(scene) {return out;}
    return out.push(shade(scene,l,source,q));
}
pub fn bake(scene:List<Solid>,l:Light)->List<Mark> {
    var rows:Buffer<Mark>=Buffer.empty();
    for obj in scene {
        for at in obj.seeds {rows=visit(scene,l,obj,at,rows);}
    }
    return rows.freeze();
}
