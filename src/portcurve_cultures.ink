module StudioCultures;
import "portcurve_paths.ink" as paths;
import "portcurve_reaction.ink" as reaction;
import "portcurve_neural.ink" as hashes;
import "js_number.ink" as js;
import "js_math.ink" as m;
import "rig.ink" as r;

pub fn signature(units:List<u32>)->u32 {return hashes.signature(units,0);}
pub fn solve(field:reaction.Field,edges:List<reaction.Link>,params:reaction.Controls,steps:u32)->reaction.Field {
    return reaction.solve(field,edges,params,steps);
}
fn vec(a:List<f64>)->r.Point {return r.point(a.at_or(0,0f64),a.at_or(1,0f64),a.at_or(2,0f64));}
pub fn difference(hi:List<f64>,lo:List<f64>,d:f64)->List<f64> {
    let v=r.scale(r.sub(vec(hi),vec(lo)),1f64/(2f64*d));
    return [v.x,v.y,v.z];
}
pub fn project(horizontal:List<f64>,vertical:List<f64>,velocity:List<f64>)->List<f64> {
    let du=vec(horizontal);
    let dv=vec(vertical);
    let a=r.dot(du,du);
    let b=r.dot(du,dv);
    let c=r.dot(dv,dv);
    let u=r.dot(du,vec(velocity));
    let w=r.dot(dv,vec(velocity));
    let det=a*c-b*b;
    if det<=0.0000000001f64*a*c || det<=0.000000000000000000000001f64 {return [0f64,0f64];}
    return [(c*u-b*w)/det,(a*w-b*u)/det];
}
record Velocity {x:f64,y:f64,width:f64,height:f64,}
record Flow {left:u32,top:u32,horizontal:f64,vertical:f64,}
record Plan {rows:List<Flow>,steps:f64,}
fn flow(i:u32,v:Velocity,mates:List<f64>,dt:f64)->Flow {
    let a=mates.at_or(i*4+(if v.x>=0f64 {0} else {1}),-1f64);
    let b=mates.at_or(i*4+(if v.y>=0f64 {2} else {3}),-1f64);
    let dx=if a<0f64 {0f64} else {m.abs(v.x)*v.width*dt};
    let dy=if b<0f64 {0f64} else {m.abs(v.y)*v.height*dt};
    return Flow{left:js.uint32(a),top:js.uint32(b),horizontal:dx,vertical:dy};
}
pub fn plan(velocities:List<Velocity>,mates:List<f64>,dt:f64)->Plan {
    let rows=velocities.map_indexed(fn(i)=>fn(v)=>flow(i,v,mates,dt));
    var greatest:f64=0f64;
    for row in rows {greatest=m.max(greatest,row.horizontal+row.vertical);}
    return Plan{rows:rows,steps:ceil(greatest/0.9f64)};
}
fn advect(values:List<f64>,i:u32,row:Flow,steps:f64)->f64 {
    let c=values.at_or(i,0f64);
    let dx=row.horizontal/steps;
    let dy=row.vertical/steps;
    let du=if dx!=0f64 {(values.at_or(row.left,c)-c)*dx} else {0f64};
    let dv=if dy!=0f64 {(values.at_or(row.top,c)-c)*dy} else {0f64};
    return c+du+dv;
}
fn step(values:List<f64>,config:Plan)->List<f64> {
    return config.rows.map_indexed(fn(i)=>fn(row)=>advect(values,i,row,config.steps));
}
pub fn transport(field:reaction.Field,config:Plan)->reaction.Field {
    return repeat_until(js.uint32(config.steps),field,fn(s)=>false,fn(i)=>fn(s)=>reaction.Field{u:step(s.u,config),v:step(s.v,config)});
}
record Brush {i:u32,strength:f64,}
pub fn brush(n:u32,edges:List<paths.Edge>,first:u32,radius:f64,flat:Bool)->List<Brush> {
    let graph=paths.adjacency(n,edges);
    let run=paths.shortest(graph,length(edges),first,n,length(edges)*2);
    var hits:Buffer<Brush>=Buffer.empty();
    var i:u32=0;
    for path in run.paths {
        if path.cost<=radius {
            let t=1f64-path.cost/radius;
            let strength=if flat {1f64} else {t*t*(3f64-2f64*t)};
            if strength>0f64 {hits=hits.push(Brush{i:i,strength:strength});}
        }
        i=i+1;
    }
    return hits.freeze();
}
pub fn paint(data:List<f64>,hits:List<Brush>,value:f64,replace:Bool)->List<f64> {
    var out:Buffer<f64>=Buffer.empty();
    for v in data {out=out.push(v);}
    for hit in hits {
        let prior=data.at_or(hit.i,0f64);
        let delta=if replace {value-prior} else {value};
        let result=m.max(0f64,m.min(1f64,prior+hit.strength*delta));
        out=out.set(hit.i,result);
    }
    return out.freeze();
}
pub fn bilinear(tx:f64,ty:f64,a:f64,b:f64,c:f64,d:f64)->f64 {
    return (1f64-ty)*((1f64-tx)*a+tx*b)+ty*((1f64-tx)*c+tx*d);
}
