module Studio.ShadeDash;

import "rig.ink" as r;
import "geometry_math.ink" as geom;
import "js_math.ink" as math;
import "js_number.ink" as number;
import "shade_pbr.ink" as pbr;

// Only surface-anchored dash coverage participates in shadow maps.
// Screen dashes and pigment-only grain/dither leave geometry untouched.
record Dash {
    anchor:String,spacing:f64,phase:f64,duty:f64,axis:String,offOpacity:f64,
    periodicU:Bool,periodicV:Bool,twistedU:Bool,
}
record Pattern {
    dash:Dash,axis:r.Point,center:r.Point,half:f64,reverse:Bool,normal:r.Point,across:r.Point,
    hasSide:Bool,low:f64,high:f64,end:f64,u0:f64,v0:f64,u1:f64,v1:f64,offsetU:f64,offsetV:f64,
}
record Path {rows:List<f64>,programs:List<Option<Dash>>,}
fn empty()->Path {return Path{rows:[],programs:[]};}
fn item(row:List<f64>,i:u32)->f64 {return row.at_or(i,0f64);}
fn pattern(row:List<f64>,dash:Dash,basis:r.Matrix,axis:r.Point,center:r.Point,half:f64)->Option<Pattern> {
    if dash.anchor=="screen" || dash.duty>=1f64 || dash.offOpacity>=1f64 {return None;}
    let authored=r.apply(basis,pbr.point(row.drop(8)));
    let side=r.apply(basis,pbr.point(row.drop(11)));
    let size=geom.len(side);
    let chart=dash.anchor=="chart" && size>0f64;
    let across=if chart {geom.divide(side,size*size)} else {r.zero()};
    let normal=if chart {r.cross(axis,geom.divide(side,size))} else {r.zero()};
    return Some(Pattern{dash:dash,axis:axis,center:center,half:half,reverse:r.dot(axis,authored)<0f64,
        normal:normal,across:across,hasSide:chart,low:item(row,1),high:item(row,2),end:item(row,3),u0:item(row,4),
        v0:item(row,5),u1:item(row,6),v1:item(row,7),offsetU:item(row,14),offsetV:item(row,15)});
}
fn attach(path:Path,index:u32,basis:r.Matrix,axis:r.Point,center:r.Point,half:f64)->Option<Pattern> {
    let first=index*16;
    let id=geom.unsigned(item(path.rows,first));
    if id==0 {return None;}
    let dash=path.programs.at_or(id-1,None);
    return dash.fold(fn(d)=>pattern(path.rows.drop(first).take(16),d,basis,axis,center,half),fn(e)=>None);
}
fn chartAxis(u:f64,v:f64,d:Dash)->f64 {
    let lap=floor(u+1e-9f64);
    let x=if d.periodicU {r.max(0f64,u-lap)} else {u};
    let flip=d.periodicU && d.twistedU && math.abs(number.remainder(lap,2f64))==1f64;
    let rotated=if !flip {v} else {if d.periodicV {-v} else {1f64-v}};
    let y=if d.periodicV {r.max(0f64,rotated-floor(rotated+1e-9f64))} else {rotated};
    return if d.axis=="u" {x} else {y};
}
fn station(p:Pattern,t:f64,facing:f64,along:f64)->f64 {
    let u=(t*facing-along+p.half)/(2f64*p.half);
    let a=if p.reverse {1f64-u} else {u};
    return r.max(0f64,r.min(p.end,p.low+a*(p.high-p.low)));
}
fn coordinate(p:Pattern,origin:r.Point,ray:r.Point,distance:f64)->f64 {
    let start=r.sub(p.center,origin);
    let facing=r.dot(p.axis,ray);
    let perpendicular=1f64-facing*facing;
    let along=r.dot(start,p.axis);
    let t=if perpendicular>1e-5f64 {(r.dot(start,ray)-along*facing)/perpendicular} else {distance};
    if p.dash.anchor=="arc" {return station(p,t,facing,along);}
    let slope=r.dot(p.normal,ray);
    let crossing=if math.abs(slope)>0.06f64 {r.dot(p.normal,start)/slope} else {distance};
    let depth=if p.hasSide {if crossing>0f64 {crossing} else {distance}} else {t};
    let fraction=(station(p,depth,facing,along)-p.low)/(p.high-p.low);
    let shift=depth*r.dot(p.across,ray)-r.dot(p.across,start);
    let u=r.mix(p.u0,p.u1,fraction)+shift*p.offsetU;
    let v=r.mix(p.v0,p.v1,fraction)+shift*p.offsetV;
    return chartAxis(u,v,p.dash);
}
fn gain(p:Pattern,origin:r.Point,ray:r.Point,distance:f64)->f64 {
    let value=coordinate(p,origin,ray,distance);
    let stable=(value+p.dash.phase)/p.dash.spacing+1e-8f64;
    return if stable-floor(stable)<p.dash.duty {1f64} else {p.dash.offOpacity};
}
