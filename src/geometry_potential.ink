module StudioGeometryPotential;
import "geometry_laplace.ink" as lap;
import "geometry_constraints.ink" as c;
import "geometry_domain.ink" as d;
import "geometry_profile.ink" as p;
import "geometry_math.ink" as m;
import "js_math.ink" as math;

record Controls {tolerance:f64,maxIterations:u32,maxWork:u32,}
record Stats {converged:Bool,residual:f64,iterations:u32,components:u32,unanchored:u32,}
record Field {potential:List<f64>,gx:List<f64>,gz:List<f64>,stats:Stats,error:String,}
record Weighted {diag:f64,rhs:f64,}
fn index(slots:List<u32>,cell:u32)->u32 {return if cell==0 {0} else {slots.at_or(cell-1,0)};}
fn remap(n:lap.Stencil,slots:List<u32>)->lap.Stencil {
    return lap.Stencil{left:index(slots,n.left),right:index(slots,n.right),
        down:index(slots,n.down),up:index(slots,n.up)};
}
fn weighted(i:u32,links:lap.Stencil,rules:c.Constraints,x:f64,z:f64)->Weighted {
    var diag:f64=0f64;
    var rhs:f64=0f64;
    var k:u32=0;
    for j in c.sides(links) {
        let w=if k<2 {x} else {z};
        if j>0 {
            diag=diag+w;
            if index(rules.slots,j)==0 {rhs=rhs+w*lap.at(rules.values,j-1);}
        } else {
            let v=c.face(rules.faces,i,k);
            if !is_nan(v) {
                diag=diag+2f64*w;
                rhs=rhs+2f64*w*v;
            }
        }
        k=k+1;
    }
    return Weighted{diag:diag,rhs:rhs};
}
fn equations(layout:c.Layout,rules:c.Constraints,x:f64,z:f64)->List<lap.Row> {
    var rows:Buffer<lap.Row>=Buffer.empty();
    for i in rules.free {
        let adjacent=layout.links.at_or(i,lap.empty());
        let links=remap(adjacent,rules.slots);
        let w=weighted(i,adjacent,rules,x,z);
        let a=if links.left>0 {-x/rows.at_or(links.left-1,lap.blank()).root} else {0f64};
        let b=if links.down>0 {-z/rows.at_or(links.down-1,lap.blank()).root} else {0f64};
        let root=sqrt(math.max(w.diag*1e-12f64,w.diag-a*a-b*b));
        rows=rows.push(lap.Row{links:links,diag:w.diag,rhs:w.rhs,lowerX:a,lowerZ:b,root:root});
    }
    return rows.freeze();
}
fn system(layout:c.Layout,rules:c.Constraints,controls:Controls)->lap.System {
    let g=layout.domain.grid;
    let scale=math.min(g.dx,g.dz);
    let x=(scale/g.dx)*(scale/g.dx);
    let z=(scale/g.dz)*(scale/g.dz);
    let allowed=quot_or(controls.maxWork,length(rules.free),controls.maxWork);
    let limit=if allowed<controls.maxIterations {allowed} else {controls.maxIterations};
    return lap.System{rows:equations(layout,rules,x,z),x:x,z:z,tolerance:controls.tolerance,limit:limit};
}
fn difference(u:List<f64>,faces:List<f64>,i:u32,j:u32,k:u32)->f64 {
    if j>0 {return lap.at(u,j-1)-lap.at(u,i);}
    let side=c.face(faces,i,k);
    return if is_nan(side) {0f64} else {2f64*(side-lap.at(u,i))};
}
fn gradient(layout:c.Layout,u:List<f64>,faces:List<f64>,stats:Stats)->Field {
    let g=layout.domain.grid;
    var gx:Buffer<f64>=Buffer.empty();
    var gz:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    for row in layout.links {
        let x=difference(u,faces,i,row.right,1)-difference(u,faces,i,row.left,0);
        let z=difference(u,faces,i,row.up,3)-difference(u,faces,i,row.down,2);
        gx=gx.push(x/(2f64*g.dx));
        gz=gz.push(z/(2f64*g.dz));
        i=i+1;
    }
    return Field{potential:u,gx:gx.freeze(),gz:gz.freeze(),stats:stats,error:""};
}
fn assemble(u:List<f64>,slots:List<u32>,i:u32,v:f64)->f64 {
    let k=slots.at_or(i,0);
    return if k==0 {v} else {lap.at(u,k-1)};
}
pub fn solve(domain:c.Domain,conditions:c.Conditions,controls:Controls)->Field {
    let layout=c.layout(domain);
    let rules=c.prepare(layout,conditions);
    if rules.error!="" {
        let stats=Stats{converged:false,residual:0f64,iterations:0,components:0,unanchored:0};
        return Field{potential:[],gx:[],gz:[],stats:stats,error:rules.error};
    }
    let initial=rules.free.map(fn(i)=>lap.at(rules.values,i));
    let solution=lap.solve(system(layout,rules,controls),initial);
    let u=rules.values.map_indexed(fn(i)=>fn(v)=>assemble(solution.values,rules.slots,i,v));
    let stats=Stats{converged:solution.residual<=controls.tolerance,residual:solution.residual,iterations:solution.iterations,
        components:rules.components,unanchored:rules.unanchored};
    return gradient(layout,u,rules.faces,stats);
}

// Gather only four samples across the ABI, even on a 220,000-cell field.
// A diagonal neighbour is valid when either of the two possible two-edge
// walks reaches it through open cells.
record Corner {cell:u32,index:u32,h:u32,t:u32,weight:f64,}
record Value {u:f64,x:f64,z:f64,open:Bool,h:Bool,t:Bool,}
pub fn stencil(g:d.Grid,x:f64,z:f64)->List<Corner> {
    let q=d.coordinates(g,x,z);
    let base=d.cell(g,q);
    let i=d.slot(g,base.x,base.y);
    let a=floor(q.x-0.5f64);
    let b=floor(q.y-0.5f64);
    let fx=q.x-0.5f64-a;
    let fz=q.y-0.5f64-b;
    var out:Buffer<Corner>=Buffer.empty();
    for v in 0..2 {
        for u in 0..2 {
            let col=m.clamp(a+f64_from_u32(u),0f64,d.width(g)-1f64);
            let row=m.clamp(b+f64_from_u32(v),0f64,d.height(g)-1f64);
            let w=(if u==1 {fx} else {1f64-fx})*(if v==1 {fz} else {1f64-fz});
            out=out.push(Corner{cell:i,index:d.slot(g,col,row),h:d.slot(g,col,base.y),t:d.slot(g,base.x,row),weight:w});
        }
    }
    return out.freeze();
}
pub fn interpolate(channel:String,rows:List<Corner>,values:List<Value>)->p.UV {
    let empty=Value{u:0f64,x:0f64,z:0f64,open:false,h:false,t:false};
    let scalar=channel=="potential";
    var i:u32=0;
    var total:f64=0f64;
    var a:f64=0f64;
    var b:f64=0f64;
    for row in rows {
        let q=values.at_or(i,empty);
        if q.open&&(row.index==row.cell||(row.h!=row.cell&&q.h)||(row.t!=row.cell&&q.t)) {
            total=total+row.weight;
            a=a+(if scalar {q.u} else {q.x})*row.weight;
            if !scalar {b=b+q.z*row.weight;}
        }
        i=i+1;
    }
    if scalar {return p.uv(a/total,0f64);}
    if channel=="magnitude" {return p.uv(math.hypot(a,b)/total,0f64);}
    let sign=if channel=="flow" {-1f64} else {1f64};
    return p.uv(sign*a/total,sign*b/total);
}
pub fn pack(channel:String,open:List<u32>,gx:List<f64>,gz:List<f64>)->List<f64> {
    let sign=if channel=="flow" {-1f64} else {1f64};
    var out:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    for x in gx {
        let z=lap.at(gz,i);
        if channel=="magnitude" {out=out.push(math.hypot(x,z));}
        else {
            let active=c.active(open,i);
            out=out.push(if active {sign*x} else {0f64});
            out=out.push(if active {sign*z} else {0f64});
        }
        i=i+1;
    }
    return out.freeze();
}
