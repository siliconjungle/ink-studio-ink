module StudioPortfieldContour;
import "geometry_profile.ink" as g;
import "portfield_vector.ink" as v;
import "portfield_affine.ink" as a;
import "js_math.ink" as m;
import "js_number.ink" as n;

record Path {points:List<g.UV>,closed:Bool,}
record Config {matrix:List<f64>,tolerance:f64,limit:u32,minimum:u32,}
record Pen {points:Buffer<g.UV>,size:u32,total:u32,error:u32,}
record Drawing {pen:Pen,paths:Buffer<Path>,p:g.UV,start:g.UV,closed:Bool,}
record Contours {paths:List<Path>,error:u32,}
record Command {kind:u32,values:List<f64>,}
fn origin()->g.UV {return g.uv(0f64,0f64);}
fn same(p:g.UV,q:g.UV)->Bool {return p.x==q.x && p.y==q.y;}
fn xy(row:List<f64>,i:u32)->g.UV {return g.uv(row.at_or(i,0f64),row.at_or(i+1,0f64));}
fn project(c:Config,p:g.UV)->g.UV {
    if length(c.matrix)==0 {return p;}
    return xy(a.point(c.matrix,[p.x,p.y]),0);
}
fn valid(p:g.UV)->Bool {return m.abs(p.x)<=1e12f64 && m.abs(p.y)<=1e12f64;}
fn append(s:Pen,p:g.UV,c:Config)->Pen {
    if s.error!=0 {return s;}
    if !valid(p) {return Pen{..s,error:1};}
    if s.size>0 && same(s.points.at_or(s.size-1,origin()),p) {return s;}
    if s.total>=c.limit {return Pen{..s,error:2};}
    return Pen{points:s.points.push(p),size:s.size+1,total:s.total+1,error:0};
}
record Curve {points:List<g.UV>,depth:u32,}
record Stack {pen:Pen,rows:Buffer<Curve>,size:u32,}
fn advance(s:Stack,c:Config)->Stack {
    let row=s.rows.at_or(s.size-1,Curve{points:[],depth:0});
    let p=row.points;
    let end=p.at_or(length(p)-1,origin());
    let halves=v.subdivide(p.at_or(0,end),p.at_or(1,end),p.at_or(length(p)-2,end),end,length(p)==4,c.tolerance);
    if halves.flat {return Stack{..s,size:s.size-1,pen:append(s.pen,end,c)};}
    if row.depth==20 {return Stack{..s,pen:Pen{..s.pen,error:3}};}
    let right=Curve{points:halves.right,depth:row.depth+1};
    let left=Curve{points:halves.left,depth:row.depth+1};
    return Stack{..s,size:s.size+1,rows:s.rows.set(s.size-1,right).set(s.size,left)};
}
fn curve(s:Pen,c:Config,p:g.UV,values:List<f64>)->Pen {
    let start=project(c,p);
    var points:Buffer<g.UV>=Buffer.empty();
    points=points.push(start);
    var ok:Bool=valid(start);
    for i in g.indices(quot_or(length(values),2,0)) {
        let q=project(c,xy(values,i*2));
        ok=ok && valid(q);
        points=points.push(q);
    }
    if !ok {return Pen{..s,error:1};}
    let row=Curve{points:points.freeze(),depth:0};
    let init=Stack{pen:s,rows:buffer_fill(21,row),size:1};
    let end=repeat_until(4194304,init,fn(q)=>q.size==0 || q.pen.error!=0,fn(i)=>fn(q)=>advance(q,c));
    return end.pen;
}
fn endpoint(c:Config,p:g.UV,q:g.UV)->g.UV {return project(c,g.uv(p.x+q.x,p.y+q.y));}
fn ellipse(s:Pen,c:Config,p:g.UV,end:g.UV,row:List<f64>)->Pen {
    let w=row.at_or(0,0f64);
    let h=row.at_or(1,0f64);
    if same(p,end) || w==0f64 || h==0f64 {return append(s,project(c,end),c);}
    let e=v.arc(p.x,p.y,w,h,row.at_or(2,0f64),row.at_or(3,0f64),row.at_or(4,0f64),end.x,end.y);
    let base=project(c,e.center);
    let x=endpoint(c,e.center,e.u);
    let y=endpoint(c,e.center,e.v);
    if !valid(base) || !valid(x) || !valid(y) {return Pen{..s,error:1};}
    let steps=v.steps(e.delta,c.tolerance,base.x,base.y,x.x,x.y,y.x,y.y);
    if !is_finite(steps) || steps+f64_from_u32(s.total)>f64_from_u32(c.limit) {return Pen{..s,error:4};}
    var pen:Pen=s;
    for i in g.indices(n.uint32(steps)-1) {
        let point=xy(v.arcPoint(e,f64_from_u32(i+1),steps),0);
        pen=append(pen,project(c,point),c);
    }
    return append(pen,project(c,end),c);
}
fn empty(total:u32,error:u32)->Pen {return Pen{points:Buffer.empty(),total:total,error:error,size:0};}
fn finish(q:Drawing,c:Config,closed:Bool)->Drawing {
    let p=q.pen;
    let repeated=closed && p.size>1 && same(p.points.at_or(0,origin()),p.points.at_or(p.size-1,origin()));
    let size=if repeated {p.size-1} else {p.size};
    let points=p.points.freeze();
    let path=Path{closed:closed,points:if repeated {g.indices(size).map(fn(i)=>points.at_or(i,origin()))} else {points}};
    return Drawing{..q,closed:closed,pen:empty(p.total,p.error),paths:if size>=c.minimum {q.paths.push(path)} else {q.paths}};
}
fn draw(q:Drawing,c:Config,row:Command)->Drawing {
    if q.pen.error!=0 {return q;}
    if row.kind==5 {return finish(Drawing{..q,p:q.start},c,true);}
    let end=xy(row.values,length(row.values)-2);
    if row.kind==0 {
        let f=finish(q,c,false);
        return Drawing{..f,p:end,start:end,pen:append(f.pen,project(c,end),c)};
    }
    let pen=if q.closed {append(q.pen,project(c,q.p),c)} else {q.pen};
    if pen.error!=0 {return Drawing{..q,pen:pen};}
    if row.kind==2 || row.kind==3 {return Drawing{..q,closed:false,p:end,pen:curve(pen,c,q.p,row.values)};}
    if row.kind==4 {return Drawing{..q,closed:false,p:end,pen:ellipse(pen,c,q.p,end,row.values)};}
    return Drawing{..q,closed:false,p:end,pen:append(pen,project(c,end),c)};
}
pub fn flatten(commands:List<Command>,c:Config)->Contours {
    let start=Drawing{paths:Buffer.empty(),pen:empty(0,0),p:origin(),start:origin(),closed:false};
    let end=finish(foldl(commands,start,fn(row)=>fn(q)=>draw(q,c,row)),c,false);
    return Contours{paths:end.paths.freeze(),error:end.pen.error};
}

fn move(x:f64,y:f64)->Command {return Command{kind:0,values:[x,y]};}
fn line(x:f64,y:f64)->Command {return Command{kind:1,values:[x,y]};}
fn corner(w:f64,h:f64,x:f64,y:f64)->Command {return Command{kind:4,values:[w,h,0f64,0f64,1f64,x,y]};}
fn close()->Command {return Command{kind:5,values:[]};}
pub fn polygon(coords:List<f64>,closed:Bool)->List<Command> {
    var out:Buffer<Command>=Buffer.empty();
    for i in g.indices(quot_or(length(coords),2,0)) {
        let p=xy(coords,i*2);
        out=out.push(if i==0 {move(p.x,p.y)} else {line(p.x,p.y)});
    }
    if closed && length(coords)>0 {out=out.push(close());}
    return out.freeze();
}
pub fn oval(x:f64,y:f64,w:f64,h:f64)->List<Command> {
    if !(w>0f64 && h>0f64) {return [];}
    return [move(x+w,y),Command{kind:4,values:[w,h,0f64,1f64,0f64,x-w,y]},
        Command{kind:4,values:[w,h,0f64,1f64,0f64,x+w,y]},close()];
}
pub fn rectangle(x:f64,y:f64,w:f64,h:f64,rx:f64,ry:f64)->List<Command> {
    if !(w>0f64 && h>0f64) {return [];}
    let u=m.min(w/2f64,rx);
    let b=m.min(h/2f64,ry);
    if u==0f64 || b==0f64 {return [move(x,y),line(x+w,y),line(x+w,y+h),line(x,y+h),close()];}
    return [move(x+u,y),line(x+w-u,y),corner(u,b,x+w,y+b),line(x+w,y+h-b),corner(u,b,x+w-u,y+h),
        line(x+u,y+h),corner(u,b,x,y+h-b),line(x,y+b),corner(u,b,x+u,y),close()];
}

record Layer {parent:u32,hidden:Bool,}
record Lineage {path:List<u32>,hidden:Bool,}
pub fn parents(layers:List<Layer>,index:u32)->Lineage {
    var path:Buffer<u32>=Buffer.empty();
    var current:u32=index;
    var hidden:Bool=false;
    for i in g.indices(256) {
        if current<length(layers) {
            let layer=layers.at_or(current,Layer{parent:length(layers),hidden:false});
            hidden=hidden || (current!=index && layer.hidden);
            path=path.push(current);
            current=layer.parent;
        }
    }
    let ids=path.freeze();
    return Lineage{path:g.indices(length(ids)).map(fn(i)=>ids.at_or(length(ids)-i-1,0)),hidden:hidden};
}
record Transform {matrix:List<f64>,nested:List<f64>,rule:String,}
record Context {elementTransform:List<f64>,transform:List<f64>,rule:String,}
pub fn context(root:List<f64>,window:List<f64>,layers:List<Transform>)->Context {
    var rule:String="nonzero";
    var element:List<f64>=[1f64,0f64,0f64,1f64,0f64,0f64];
    for layer in layers {
        if layer.rule=="evenodd" {rule="evenodd";}
        if layer.rule=="initial" || layer.rule=="revert" || layer.rule=="nonzero" {rule="nonzero";}
        if length(layer.matrix)>0 {element=a.multiply(element,layer.matrix);}
        if length(layer.nested)>0 {element=a.multiply(element,layer.nested);}
    }
    return Context{rule:rule,elementTransform:element,transform:a.multiply(root,a.multiply(window,element))};
}
