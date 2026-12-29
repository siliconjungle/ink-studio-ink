module Studio.GraphImagePlanar;
import "graph_images.ink" as g;
import "graph_images_transfer.ink" as curves;
import "portfield_shape.ink" as field;
import "geometry_profile.ink" as geom;
import "portimages_core.ink" as k;
import "js_math.ink" as m;

// Nested definitions use postfix order. Child geometry comes before the
// modifier or symbol that consumes it. This keeps editable shape recipes
// finite and lets the compiler account for the full child cost and depth.
record Rectangle {center:g.Pair,size:g.Pair,radius:f64,angle:f64,}
record Circle {center:g.Pair,radius:f64,}
record Regular {center:g.Pair,radius:f64,angle:f64,sides:u32,}
record Star {center:g.Pair,radius:f64,angle:f64,tips:u32,innerRadius:Option<f64>,}
record Stroke {points:List<g.Pair>,width:f64,closed:Bool,}
record Linear {from:g.Pair,to:g.Pair,address:String,}
record Radial {center:g.Pair,radius:f64,innerRadius:f64,address:String,}
record Spot {center:g.Pair,radius:f64,core:Option<f64>,falloff:String,}
record Bevel {width:f64,height:f64,profile:String,side:String,}
enum Node {
    Rectangle(Rectangle),Disc(Circle),Polygon(List<g.Pair>),Regular(Regular),Star(Star),Stroke(Stroke),
    Linear(Linear),Radial(Radial),ClippedRadial(Radial),Spot(Spot),Gradient(curves.Definition),
    Bevel(Bevel),Symbol(List<String>),
}
record Definition {nodes:List<Node>,}
record Part {op:String,shape:Definition,}
fn center()->g.Pair {return g.pair(0.5f64,0.5f64);}
pub fn rectangle()->Rectangle {return Rectangle{center:center(),size:g.pair(0.68f64,0.46f64),radius:0f64,angle:0f64};}
pub fn circle()->Circle {return Circle{center:center(),radius:0.32f64};}
pub fn regular()->Regular {return Regular{center:center(),radius:0.36f64,angle:0f64,sides:6};}
pub fn star()->Star {return Star{center:center(),radius:0.38f64,angle:0f64,tips:5,innerRadius:None};}
pub fn stroke()->Stroke {
    return Stroke{points:[g.pair(0.24f64,0.65f64),g.pair(0.5f64,0.35f64),g.pair(0.76f64,0.65f64)],
        width:0.075f64,closed:false};
}
pub fn line()->Linear {return Linear{from:g.pair(0.15f64,0.5f64),to:g.pair(0.85f64,0.5f64),address:"clamp"};}
pub fn ring()->Radial {return Radial{center:center(),radius:0.38f64,innerRadius:0f64,address:"clamp"};}
pub fn spot()->Spot {return Spot{center:center(),radius:0.36f64,core:None,falloff:"smooth"};}
pub fn bevelOptions()->Bevel {return Bevel{width:0.04f64,height:0.11f64,profile:"round",side:"inside"};}
pub fn leaf(node:Node)->Definition {return Definition{nodes:[node]};}
pub fn window()->Definition {return leaf(Node.Rectangle(Rectangle{..rectangle(),size:g.pair(1f64,1f64)}));}
pub fn disc(radius:f64)->Definition {return leaf(Node.Disc(Circle{center:center(),radius:radius}));}
fn modify(source:Definition,node:Node)->Definition {return Definition{nodes:source.nodes.concat([node])};}
pub fn linear(o:Linear,clip:Option<Definition>)->Definition {
    return modify(clip.fold(fn(v)=>v,fn(u)=>window()),Node.Linear(o));
}
pub fn radial(o:Radial,clip:Option<Definition>)->Definition {
    return clip.fold(fn(v)=>modify(v,Node.ClippedRadial(o)),fn(u)=>leaf(Node.Radial(o)));
}
pub fn gradient(source:Definition,curve:curves.Definition)->Definition {return modify(source,Node.Gradient(curve));}
pub fn bevel(source:Definition,o:Bevel)->Definition {return modify(source,Node.Bevel(o));}
pub fn part(op:String,shape:Definition)->Part {return Part{op:op,shape:shape};}
pub fn symbol(parts:List<Part>)->Definition {
    var nodes:Buffer<Node>=Buffer.empty();
    for child in parts {for node in child.shape.nodes {nodes=nodes.push(node);}}
    return Definition{nodes:nodes.push(Node.Symbol(parts.map(fn(child)=>child.op))).freeze()};
}

record Box {center:g.Pair,hx:f64,hy:f64,radius:f64,c:f64,s:f64,}
record Path {edges:List<geom.Edge>,width:f64,}
enum Command {Box(Box),Circle(Circle),Path(Path),Join(List<u32>),}
record Axis {start:g.Pair,dx:f64,dy:f64,squared:f64,mode:u32,}
record Disk {circle:Circle,inner:f64,mode:u32,}
enum Profile {Flat,Line(Axis),Radial(Disk),Spot(Disk),}
record Relief {width:f64,height:f64,mode:u32,side:u32,}
record Shape {
    kind:String,steps:List<Command>,cost:u32,depth:u32,profile:Profile,
    ramps:List<curves.Sampler>,relief:Option<Relief>,
}
fn base(name:String,steps:List<Command>,cost:u32)->Shape {
    return Shape{kind:name,steps:steps,cost:cost,depth:0,profile:Profile.Flat,ramps:[],relief:None};
}
fn blank()->Shape {return base("",[],0);}
fn coord(n:f64)->Bool {return is_finite(n) && m.abs(n)<=1e6f64;}
fn point(q:g.Pair)->Bool {return coord(q.x) && coord(q.y);}
fn positive(n:f64)->Bool {return n>=1e-8f64 && n<=1e6f64;}
fn validCircle(o:Circle)->Bool {return point(o.center) && positive(o.radius);}
fn box(o:Rectangle)->Result<Shape,String> {
    if !point(o.center) || !positive(o.size.x) || !positive(o.size.y) || !is_finite(o.angle) ||
        !is_finite(o.radius) || o.radius<0f64 || o.radius>m.min(o.size.x,o.size.y)/2f64 {
        return Err("Rectangle needs a center, positive size, bounded corner radius and angle");
    }
    let theta=field.angle(o.angle);
    let data=Box{center:o.center,hx:o.size.x/2f64-o.radius,hy:o.size.y/2f64-o.radius,radius:o.radius,
        c:m.cos(theta),s:m.sin(theta)};
    return Ok(base("rectangle",[Command.Box(data)],1));
}
fn disk(o:Circle)->Result<Shape,String> {
    if !validCircle(o) {return Err("Circular shape needs a center and positive radius");}
    return Ok(base("disc",[Command.Circle(o)],1));
}
fn boundary(kind:String,points:List<geom.UV>,closed:Bool,width:f64)->Result<Shape,String> {
    let trace=kind=="stroke";
    let edges=field.edges(points,closed,trace);
    if trace && length(edges)==0 {return Err("Stroke points must have distinct adjacent positions");}
    if !trace && length(edges)<3 {return Err("A profile needs at least three nonzero edges");}
    let cost=if trace {length(edges)} else {length(points)};
    return Ok(base(kind,[Command.Path(Path{edges:edges,width:width})],cost));
}
fn polygon(o:Regular)->Result<Shape,String> {
    if !point(o.center) || !positive(o.radius) || !is_finite(o.angle) || o.sides<3 || o.sides>64 {
        return Err("Invalid regular polygon sides, radius, center or angle");
    }
    return boundary("polygon",field.vertices(o.center.x,o.center.y,o.sides,o.radius,o.angle,o.radius),true,0f64);
}
fn pointed(o:Star)->Result<Shape,String> {
    let inner=o.innerRadius.fold(fn(n)=>n,fn(u)=>o.radius*0.5f64);
    if !point(o.center) || o.tips<3 || o.tips>32 || !positive(o.radius) || !positive(inner) ||
        inner>=o.radius || !is_finite(o.angle) {
        return Err("Star needs 3–32 tips and an inner radius below the outer radius");
    }
    return boundary("star",field.vertices(o.center.x,o.center.y,o.tips*2,o.radius,o.angle,inner),true,0f64);
}
fn path(points:List<g.Pair>,closed:Bool,width:f64)->Result<Shape,String> {
    if length(points)<(if closed {3} else {2}) || length(points)>128 || length(points.filter(fn(q)=>!point(q)))>0 {
        return Err(if closed {"Shape needs 3 to 128 planar points"} else {"Shape needs 2 to 128 planar points"});
    }
    let coords=points.map(fn(q)=>geom.uv(q.x,q.y));
    return boundary(if width==0f64 {"polygon"} else {"stroke"},coords,closed,width);
}
fn trace(o:Stroke)->Result<Shape,String> {
    if !positive(o.width) {return Err("Stroke needs a positive width and a closed flag");}
    return path(o.points,o.closed,o.width);
}

fn address(name:String)->Result<u32,String> {
    if name=="clamp" {return Ok(0);}
    if name=="repeat" {return Ok(1);}
    if name=="mirror" {return Ok(2);}
    return Err("Profile addressing must be clamp, repeat or mirror");
}
fn linearShape(o:Linear,clip:Shape)->Result<Shape,String> {
    if !point(o.from) || !point(o.to) {return Err("Linear profile needs two planar endpoints");}
    let x=o.to.x-o.from.x;
    let y=o.to.y-o.from.y;
    let length2=x*x+y*y;
    if length2<1e-16f64 {return Err("Linear profile endpoints must be distinct");}
    let mode=address(o.address)?;
    let axis=Axis{start:o.from,dx:x,dy:y,squared:length2,mode:mode};
    return Ok(Shape{..base("linear",clip.steps,clip.cost+1),depth:clip.depth+1,profile:Profile.Line(axis)});
}
fn radialShape(o:Radial,clip:Option<Shape>)->Result<Shape,String> {
    let circle=Circle{center:o.center,radius:o.radius};
    let primitive=disk(circle)?;
    if !is_finite(o.innerRadius) || o.innerRadius<0f64 || o.innerRadius>o.radius-1e-8f64 {
        return Err("Radial profile needs ordered inner and outer radii");
    }
    let mode=address(o.address)?;
    let disk=Disk{circle:circle,inner:o.innerRadius,mode:mode};
    let source=clip.fold(fn(v)=>v,fn(u)=>primitive);
    let depth=if clip==None {0} else {source.depth+1};
    return Ok(Shape{..base("radial",source.steps,source.cost+1),depth:depth,profile:Profile.Radial(disk)});
}
fn spotShape(o:Spot)->Result<Shape,String> {
    let core=o.core.fold(fn(v)=>v,fn(u)=>o.radius*0.18f64);
    if !is_finite(core) || core<0f64 || core>o.radius-1e-8f64 || (o.falloff!="linear" && o.falloff!="smooth") {
        return Err("Spot needs a core below the radius and linear or smooth falloff");
    }
    let c=Circle{center:o.center,radius:o.radius};
    let circle=disk(c)?;
    let disk=Disk{circle:c,inner:core,mode:if o.falloff=="smooth" {1} else {0}};
    return Ok(Shape{..circle,kind:"spot",cost:2,profile:Profile.Spot(disk)});
}
fn gradientShape(o:curves.Definition,source:Shape)->Result<Shape,String> {
    if source.profile==Profile.Flat {return Err("Gradient needs a linear, radial or spot profile");}
    let valid=curves.validate(o,false)?;
    let ramp=curves.sampler(o,"none","none")?;
    if length(ramp.stops.filter(fn(v)=>!g.unit(v.value)))>0 {return Err("RGB curve outputs must be in [0, 1]");}
    return Ok(Shape{..source,kind:"gradient",cost:source.cost+8,depth:source.depth+1,
        relief:None,ramps:source.ramps.concat([ramp])});
}
fn bevelShape(o:Bevel,source:Shape)->Result<Shape,String> {
    let valid=o.profile=="linear" || o.profile=="round" || o.profile=="smooth";
    if !positive(o.width) || !coord(o.height) || !valid || (o.side!="inside" && o.side!="outside" && o.side!="both") {
        return Err("Invalid shape bevel width, height, profile or side");
    }
    let mode:u32=if o.profile=="linear" {0} else {if o.profile=="round" {1} else {2}};
    let side:u32=if o.side=="inside" {0} else {if o.side=="outside" {1} else {2}};
    let relief=Relief{width:o.width,height:o.height,mode:mode,side:side};
    return Ok(Shape{..source,kind:"bevel",depth:source.depth+1,relief:Some(relief)});
}
fn combine(ops:List<String>,stack:List<Shape>)->Result<Shape,String> {
    let n=length(ops);
    if n==0 || n>32 {return Err("Symbol needs 1–32 signed parts");}
    let invalid=ops.filter(fn(op)=>op!="union" && op!="subtract" && op!="intersect");
    if ops.at_or(0,"")!="union" || length(invalid)>0 {
        return Err("Symbol starts with a union part, then supports union, subtract and intersect");
    }
    let kinds:List<u32>=ops.map(fn(op)=>if op=="union" {0} else {if op=="subtract" {1} else {2}});
    let start=length(stack)-n;
    var steps:Buffer<Command>=Buffer.empty();
    var depth:u32=0;
    var cost:u32=0;
    for i in k.seq(n) {
        let child=stack.at_or(start+i,blank());
        for step in child.steps {steps=steps.push(step);}
        if child.depth+1>depth {depth=child.depth+1;}
        cost=cost+child.cost;
    }
    let commands=steps.push(Command.Join(kinds)).freeze();
    return Ok(Shape{..base("symbol",commands,cost),depth:depth});
}
fn arity(node:Node)->u32 {
    return match node {
        Node.Rectangle(o)=>0,Node.Disc(o)=>0,Node.Polygon(v)=>0,Node.Regular(o)=>0,Node.Star(o)=>0,Node.Stroke(o)=>0,
        Node.Linear(o)=>1,Node.Radial(o)=>0,Node.ClippedRadial(o)=>1,Node.Spot(o)=>0,
        Node.Gradient(d)=>1,Node.Bevel(o)=>1,Node.Symbol(parts)=>length(parts),
    };
}
fn build(node:Node,stack:List<Shape>,previous:Shape)->Result<Shape,String> {
    return match node {
        Node.Rectangle(o)=>box(o),Node.Disc(o)=>disk(o),Node.Polygon(v)=>path(v,true,0f64),
        Node.Regular(o)=>polygon(o),Node.Star(o)=>pointed(o),Node.Stroke(o)=>trace(o),
        Node.Linear(o)=>linearShape(o,previous),Node.Radial(o)=>radialShape(o,None),
        Node.ClippedRadial(o)=>radialShape(o,Some(previous)),Node.Spot(o)=>spotShape(o),
        Node.Gradient(d)=>gradientShape(d,previous),Node.Bevel(o)=>bevelShape(o,previous),
        Node.Symbol(ops)=>combine(ops,stack),
    };
}
fn applyNode(stack:List<Shape>,node:Node)->Result<List<Shape>,String> {
    let size=length(stack);
    let need=arity(node);
    if need>size {return Err("Shape definition is missing a child");}
    let previous=if need==0 {blank()} else {stack.at_or(size-1,blank())};
    let result=build(node,stack,previous)?;
    if result.depth>8 {return Err("Shape definition exceeds its nesting or part budget");}
    let rest=k.seq(size-need).map(fn(i)=>stack.at_or(i,blank()));
    return Ok(rest.concat([result]));
}
fn compile(def:Definition)->Result<Shape,String> {
    if length(def.nodes)>256 {return Err("Shape definition exceeds its nesting or part budget");}
    var stack:List<Shape>=[];
    var issue:String="";
    for node in def.nodes {
        if issue=="" {
            let after=applyNode(stack,node);
            issue=after.fold(fn(v)=>"",fn(e)=>e);
            stack=after.fold(fn(v)=>v,fn(e)=>[]);
        }
    }
    if issue!="" {return Err(issue);}
    if length(stack)!=1 {return Err("Expected one complete signed shape definition");}
    return Ok(stack.at_or(0,blank()));
}

fn boxDistance(rect:Box,x:f64,y:f64)->f64 {
    let u=x-rect.center.x;
    let v=y-rect.center.y;
    let a=m.abs(rect.c*u+rect.s*v)-rect.hx;
    let b=m.abs(rect.c*v-rect.s*u)-rect.hy;
    return m.hypot(m.max(0f64,a),m.max(0f64,b))+m.min(0f64,m.max(a,b))-rect.radius;
}
fn circleDistance(o:Circle,x:f64,y:f64)->f64 {return field.circle(x,y,o.center.x,o.center.y,o.radius);}
fn lineDistance(path:Path,x:f64,y:f64)->f64 {
    if path.width==0f64 {return field.polygon(path.edges,x,y);}
    return field.stroke(path.edges,x,y,path.width);
}
fn contour(op:Command,x:f64,y:f64)->f64 {
    return match op {
        Command.Box(rect)=>boxDistance(rect,x,y),Command.Circle(c)=>circleDistance(c,x,y),
        Command.Path(path)=>lineDistance(path,x,y),Command.Join(ops)=>m.infinity(),
    };
}
fn joined(op:Command)->List<u32> {
    return match op {Command.Box(b)=>[],Command.Circle(c)=>[],Command.Path(q)=>[],Command.Join(ops)=>ops,};
}
fn distance(steps:List<Command>,x:f64,y:f64)->f64 {
    if length(steps)==1 {return contour(steps.at_or(0,Command.Join([])),x,y);}
    var data:Buffer<f64>=buffer_fill(length(steps),0f64);
    var size:u32=0;
    for op in steps {
        let ops=joined(op);
        if length(ops)==0 {
            data=data.set(size,contour(op,x,y));
            size=size+1;
        } else {
            let begin=size-length(ops);
            var i:u32=begin;
            var d:f64=m.infinity();
            for kind in ops {
                let next=data.at_or(i,0f64);
                d=if kind==0 {m.min(d,next)} else {m.max(d,if kind==1 {-next} else {next})};
                i=i+1;
            }
            data=data.set(begin,d);
            size=begin+1;
        }
    }
    return data.at_or(0,m.infinity());
}
fn profileAt(profile:Profile,x:f64,y:f64)->f64 {
    return match profile {
        Profile.Flat=>1f64,
        Profile.Line(q)=>field.linear(x,y,q.start.x,q.start.y,q.dx,q.dy,q.squared,q.mode),
        Profile.Radial(q)=>field.radial(circleDistance(q.circle,x,y),q.circle.radius,q.inner,q.mode),
        Profile.Spot(q)=>field.spot(circleDistance(q.circle,x,y),q.circle.radius,q.inner,q.mode==1),
    };
}
fn scalar(source:Shape,x:f64,y:f64)->f64 {
    var value:f64=profileAt(source.profile,x,y);
    for ramp in source.ramps {value=curves.evaluate(ramp,value);}
    return value;
}
fn elevation(relief:Option<Relief>,d:f64)->f64 {
    return relief.fold(fn(o)=>field.bevel(d,o.width,o.height,o.mode,o.side),fn(u)=>0f64);
}
