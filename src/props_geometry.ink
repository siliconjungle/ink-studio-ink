module Studio.PropsGeometry;
import "props_starter.ink" as maker;
import "props_natural.ink" as natural;
import "sculpt.ink" as sculpt;
import "geometry_sdf.ink" as sdf;
import "geometry_profile.ink" as poly;
import "rig.ink" as r;
import "js_math.ink" as m;

// Expand a Built prop into independent solids once. Native shapes keep
// their ordinary sculpt models. A curved lathe, faceted rock or bumped
// lobe keeps the authored field and can be sampled without any painting.
enum Curve {Profile(maker.Profile),Barrel(f64),}
record Lathe {height:f64,curve:Curve,}
enum Geometry {Native(sculpt.Model),Rock(natural.Rock),Leaf(natural.Lobe),Lathe(Lathe),}
record Solid {center:r.Point,bound:f64,res:f64,reach:f64,mat:String,geometry:Geometry,}

pub fn native(model:sculpt.Model,mat:String,res:f64)->Solid {
    return Solid{center:model.center,bound:model.bound,res:res,reach:0f64,mat:mat,geometry:Geometry.Native(model)};
}
fn tapered(at:r.Point,t:maker.Tube)->sculpt.Model {
    let path=sdf.path([at,t.end]);
    return sdf.tube(path,[t.base,t.base+(t.tip-t.base)],r.max(t.base,t.tip));
}
fn extent(v:r.Point)->f64 {return r.max(v.x,r.max(v.y,v.z));}
fn stone(row:maker.Part,facet:maker.Facet,px:f64)->Solid {
    let br=extent(facet.size)*1.2f64;
    return Solid{center:row.at,bound:br,res:row.res,reach:br*0.3f64,mat:row.mat,geometry:Geometry.Rock(natural.rock(facet,px))};
}
fn leaf(lobe:natural.Lobe,mat:String,res:f64)->Solid {
    return Solid{center:lobe.center,bound:extent(lobe.radii)+lobe.amp*2f64,res:res,reach:lobe.amp*3f64,
        mat:mat,geometry:Geometry.Leaf(lobe)};
}
pub fn radius(curve:Curve,t:f64)->f64 {
    return match curve {
        Curve.Profile(c)=>maker.radius(c,t),
        Curve.Barrel(base)=>base*(0.86f64+0.14f64*m.sin(r.pi()*t)),
    };
}
fn turn(at:r.Point,h:f64,curve:Curve,maximum:f64,mat:String,res:f64)->Solid {
    let c=r.Point{..at,y:at.y+h/2f64};
    let shape=Lathe{height:h,curve:curve};
    return Solid{center:c,bound:m.hypot(maximum,h/2f64),res:res,reach:0f64,mat:mat,geometry:Geometry.Lathe(shape)};
}
fn lathe(row:maker.Part,shape:maker.Lathe)->Solid {
    let curve=Curve.Profile(shape.profile);
    let high=shape.maxRadius.fold(fn(v)=>v,fn(u)=>0f64);
    var widest:f64=high;
    for i in 0..17 {widest=r.max(widest,radius(curve,f64_from_u32(i)/16f64));}
    return turn(row.at,shape.h,curve,widest,row.mat,row.res);
}
fn cylinder(center:r.Point,h:f64,radius:f64,mat:String,px:f64)->Solid {
    return native(sdf.lathe(center,None,h,radius,radius,radius),mat,px*0.6f64);
}
fn band(at:r.Point,b:maker.Barrel,f:f64,px:f64)->Solid {
    let rim=b.radius*(0.88f64+0.14f64*m.sin(r.pi()*f))+px*0.5f64;
    let base=r.Point{..at,y:at.y+b.h*f-px};
    return cylinder(base,2f64*px,rim,b.hoop,px);
}
fn barrel(row:maker.Part,b:maker.Barrel,px:f64)->List<Solid> {
    let body=turn(row.at,b.h,Curve.Barrel(b.radius),b.radius,row.mat,px*0.7f64);
    let lid=r.Point{..row.at,y:row.at.y+b.h-px*0.5f64};
    return [body,band(row.at,b,0.18f64,px),band(row.at,b,0.82f64,px),cylinder(lid,px,b.radius*0.8f64,row.mat,px)];
}
fn board(c:r.Point,half:r.Point,mat:String,res:f64)->Solid {
    return native(sdf.box(c,None,half,0f64),mat,res);
}
fn crate(row:maker.Part,b:maker.Crate,px:f64)->List<Solid> {
    let h=b.size;
    let c=r.Point{..row.at,y:row.at.y+h.y};
    let e=px*1.4f64;
    let a=e/2f64;
    let res=px*0.7f64;
    let core=board(c,r.point(h.x-e*0.3f64,h.y-e*0.3f64,h.z-e*0.3f64),row.mat,res);
    var pieces:Buffer<Solid>=buffer([core]);
    for x in [-1f64,1f64] {
        for z in [-1f64,1f64] {
            let at=r.point(c.x+x*(h.x-a),c.y,c.z+z*(h.z-a));
            pieces=pieces.push(board(at,r.point(a,h.y,a),b.edge,res));
        }
    }
    for side in [0f64,1f64] {
        let y=row.at.y+side*(2f64*h.y-e)+a;
        let across=r.point(h.x,a,a);
        let along=r.point(a,a,h.z);
        pieces=pieces.push(board(r.point(c.x,y,c.z+h.z-a),across,b.edge,res));
        pieces=pieces.push(board(r.point(c.x,y,c.z-h.z+a),across,b.edge,res));
        pieces=pieces.push(board(r.point(c.x+h.x-a,y,c.z),along,b.edge,res));
        pieces=pieces.push(board(r.point(c.x-h.x+a,y,c.z),along,b.edge,res));
    }
    return pieces.freeze();
}
pub fn expand(row:maker.Part,px:f64)->List<Solid> {
    return match row.shape {
        maker.Shape.Facet(a)=>[stone(row,a,px)],
        maker.Shape.Canopy(a)=>natural.lobes(a,row.at,px).map(fn(v)=>leaf(v,row.mat,px*0.9f64)),
        maker.Shape.Tube(a)=>[native(tapered(row.at,a),row.mat,row.res)],
        maker.Shape.Ball(a)=>[native(sdf.ball(row.at,None,a),row.mat,row.res)],
        maker.Shape.Lathe(a)=>[lathe(row,a)],
        maker.Shape.Barrel(a)=>barrel(row,a,px),
        maker.Shape.Crate(a)=>crate(row,a,px),
    };
}
pub fn solids(items:List<maker.Built>)->List<Solid> {
    var shapes:Buffer<Solid>=Buffer.empty();
    for item in items {
        for row in item.parts {
            for shape in expand(row,item.px) {shapes=shapes.push(shape);}
        }
    }
    return shapes.freeze();
}
fn turned(a:Lathe,local:r.Point)->f64 {
    let t=r.sat(local.y/a.height+0.5f64);
    return sculpt.lathe_distance(a.height,radius(a.curve,t),local);
}
pub fn distance(s:Solid,point:r.Point)->f64 {
    return match s.geometry {
        Geometry.Native(a)=>sculpt.solid_distance(a,point),
        Geometry.Rock(a)=>poly.convex(a.planes,point,s.center,0f64),
        Geometry.Leaf(a)=>natural.distance(a,point),
        Geometry.Lathe(a)=>turned(a,r.sub(point,s.center)),
    };
}
pub fn surface(items:List<Solid>,point:r.Point)->f64 {
    return foldl(items,1e9f64,fn(s)=>fn(best)=>r.min(best,distance(s,point)));
}
