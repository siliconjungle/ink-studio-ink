module Studio.DioramaMarks;
import "std:json" as j;
import "rig.ink" as r;
import "portauthor_document.ink" as d;
import "portauthor_references.ink" as refs;
import "portauthor_assets.ink" as assets;
import "geometry_math.ink" as geom;
import "diorama_frames.ink" as frames;
import "diorama_values.ink" as val;

fn points(raw:j.Json,n:u32)->Bool {
    return refs.array(raw)&&foldl(refs.items(raw),true,fn(p)=>fn(ok)=>ok&&val.vector(p,n));
}
fn bounded(raw:j.Json,n:u32,high:f64)->Bool {
    return val.vector(raw,n)&&foldl(assets.numbers(raw),true,fn(a)=>fn(ok)=>ok&&a>=0f64&&a<=high);
}
fn defaults(s:j.Json,key:String,v:f64)->f64 {
    return if d.get(s,key)==j.null() {v} else {d.number(d.get(s,key))};
}
fn frameValid(v:j.Json)->Bool {
    let x=frames.pointValue(d.get(v,"u")).fold(fn(p)=>p,fn(u)=>r.identity().x);
    let y=frames.pointValue(d.get(v,"v")).fold(fn(p)=>p,fn(u)=>r.identity().y);
    let valid=foldl(["origin","u","v"],true,fn(k)=>fn(ok)=>ok&&(!d.has(v,k)||val.vector(d.get(v,k),3)));
    return valid&&geom.len(r.cross(x,y))>=1e-8f64;
}
fn orientation(s:j.Json,stroke:Bool,surface:Bool)->String {
    if d.has(s,"turn") {return "Use a drawing depth axis or fill frame for orientation";}
    if surface&&!d.object(d.get(s,"surface")) {return "A drawing surface must be an object";}
    if (stroke&&d.has(s,"frame"))||(!stroke&&d.has(s,"axis")) {return "A depth axis applies to strokes and a frame applies to fills";}
    if surface&&(d.has(s,"axis")||d.has(s,"frame")) {return "A surface drawing takes its orientation from the carrier";}
    if !surface&&d.has(s,"offset") {return "Offset requires a drawing surface";}
    if d.has(s,"frame")&&!d.object(d.get(s,"frame")) {return "A drawing frame must be an object";}
    if surface {
        let carrier=d.get(s,"surface");
        let k=d.text(carrier,"kind");
        if k!="plane"&&k!="cylinder" {return "A drawing surface needs kind plane or cylinder";}
        if k=="cylinder"&&d.has(carrier,"radii") {
            let radii=assets.numbers(d.get(carrier,"radii"));
            if radii.at_or(0,0f64)!=radii.at_or(1,0f64) {return "Drawing on a cylinder needs a circular radius";}
        }
    } else {
        let axis=d.get(s,"axis");
        if stroke&&axis!=j.null()&&!frames.pointValue(axis).fold(fn(p)=>geom.len(p)>=1e-8f64,fn(u)=>false) {
            return "Stroke depth axis needs a nonzero 3D vector";
        }
        if !stroke&&!frameValid(d.get(s,"frame")) {return "A drawing frame needs a finite origin and independent u and v axes";}
    }
    return "";
}
fn drawing(s:j.Json)->String {
    let stroke=d.text(s,"kind")=="stroke";
    let surface=d.has(s,"surface");
    let w=defaults(s,"width",0.2f64);
    let h=defaults(s,"depth",if stroke {w} else {0.08f64});
    if (stroke&&(!is_finite(w)||w<=0f64))||!is_finite(h)||h<=0f64||!is_finite(defaults(s,"offset",0f64)) {
        return "Drawings need positive width and depth and a finite offset";
    }
    let err=orientation(s,stroke,surface);
    if err!="" {return err;}
    if stroke {
        if !is_finite(h/w)||h/w<=0f64 {return "Brush depth divided by width must be finite and positive";}
        let raw=d.get(s,"points");
        let n=length(refs.items(raw));
        if n==0||!points(raw,if surface {2} else {3}) {return "A stroke needs finite points in its drawing space";}
        let pressure=d.get(s,"pressure");
        let taper=d.get(s,"taper");
        if (pressure!=j.null()&&!bounded(pressure,n,1f64))||(taper!=j.null()&&!bounded(taper,2,1f64)) {
            return "Pressure needs one value per point and taper needs two values, all from 0 to 1";
        }
    } else {
        let rings=refs.items(d.get(s,"rings"));
        if length(rings)==0||length(rings.filter(fn(ring)=>!points(ring,2)))!=0 {
            return "A fill needs an exterior ring and optional holes with finite 2D points";
        }
    }
    return "";
}
fn sweepVector(v:j.Json,n:u32)->Bool {
    return val.vector(v,n)&&foldl(assets.numbers(v),true,fn(a)=>fn(ok)=>ok&&a>= -10000f64&&a<=10000f64);
}
fn pose(row:j.Json)->Bool {
    let pressure=assets.num(row,"pressure",1f64);
    return refs.only(row,["point","rotation","pressure"])&&sweepVector(d.get(row,"point"),3)&&
        (!d.has(row,"rotation")||sweepVector(d.get(row,"rotation"),4))&&pressure>=0f64&&pressure<=4f64;
}
fn response(v:j.Json)->Bool {
    return d.object(v)&&refs.only(v,["width","opacity"])&&(!d.has(v,"width")||bounded(d.get(v,"width"),2,4f64))&&
        (!d.has(v,"opacity")||bounded(d.get(v,"opacity"),2,1f64));
}
fn guide(s:j.Json)->String {
    let poses=refs.items(d.get(s,"poses"));
    let n=length(poses);
    if n==0||n>1024 {return "A sweep needs 1–1024 poses";}
    let path=d.text(s,"path");
    if d.has(s,"path")&&path!="free"&&path!="ruled" {return "A sweep path must be free or ruled";}
    var index:u32=n;
    var i:u32=0;
    for p in poses {
        if index==n&&!pose(p) {index=i;}
        i=i+1;
    }
    if index<n {return val.cat(["Sweep pose ",d.token(f64_from_u32(index))," needs a finite point, optional quaternion and pressure from 0 to 4"]);}
    if path=="ruled" {
        let a=frames.pointValue(d.get(poses.at_or(0,j.null()),"point")).fold(fn(v)=>v,fn(u)=>r.zero());
        let b=frames.pointValue(d.get(poses.at_or(n-1,j.null()),"point")).fold(fn(v)=>v,fn(u)=>r.zero());
        if geom.dist(a,b)<1e-8f64 {return "A ruled stroke needs distinct first and last points";}
    }
    return "";
}
fn sweep(s:j.Json)->String {
    if d.has(s,"turn") {return "Use transform to rotate a complete sweep";}
    let blend=assets.num(s,"blendRadius",0f64);
    let step=assets.num(s,"step",1f64);
    if !(blend>=0f64&&blend<=10000f64&&step>=0.0001f64&&step<=1f64) {
        return "A sweep needs a nonnegative blend radius and an optional step from .0001 to 1";
    }
    if d.has(s,"pressureResponse")&&!response(d.get(s,"pressureResponse")) {
        return "Pressure response needs [at zero, at one] ranges for width (0–4) or opacity (0–1)";
    }
    return guide(s);
}
