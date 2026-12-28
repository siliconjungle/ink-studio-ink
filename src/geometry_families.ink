module Studio.GeometryFamilies;
import "rig.ink" as v;
import "geometry_math.ink" as m;
import "geometry_path.ink" as p;
import "geometry_adaptive.ink" as a;
import "portcurve_sampling.ink" as k;

// p01-curve-families.js. The family tag selects the legal dimensions.
// A recipe is also the serializable snapshot of a compiled curve.
record Spiral {startRadius:f64,endRadius:f64,turns:f64,phase:f64,height:f64,}
record Wheel {radius:f64,penRadius:Option<f64>,turns:f64,phase:f64,}
record Gears {fixedRadius:f64,fixedTeeth:u32,rollingTeeth:u32,pen:f64,phase:f64,penPhase:f64,}
record Knot {p:f64,q:f64,majorRadius:f64,minorRadius:f64,phase:f64,}
record Oscillation {amplitude:v.Point,frequency:v.Point,phase:v.Point,}
record Ellipse {x:f64,y:f64,exponent:f64,phase:f64,}
record Petals {petals:u32,radius:f64,depth:f64,height:f64,phase:f64,}
record Section {length:f64,curvature:f64,}
record Cornu {heading:f64,startCurvature:f64,sections:List<Section>,}
enum Family {
    Archimedean(Spiral),Fermat(Spiral),Log(Spiral),Cycloid(Wheel),Epitrochoid(Gears),Hypotrochoid(Gears),
    TorusKnot(Knot),Lissajous(Oscillation),Superellipse(Ellipse),Flower(Petals),Clothoid(Cornu),
}
record Options {origin:v.Point,axis:v.Point,right:Option<v.Point>,scale:f64,segments:Option<u32>,adaptive:Option<a.Budget>,}
record Recipe {family:Family,options:Options,}
pub fn defaults()->Options {
    return Options{origin:v.zero(),axis:p.defaults().up,right:None,scale:1f64,segments:None,adaptive:None};
}
pub fn spiral()->Spiral {return Spiral{startRadius:0f64,endRadius:2f64,turns:2.5f64,phase:0f64,height:0f64};}
pub fn logarithmic()->Spiral {return Spiral{..spiral(),startRadius:0.12f64};}
pub fn wheel()->Wheel {return Wheel{radius:0.55f64,penRadius:None,turns:3f64,phase:0f64};}
pub fn gears()->Gears {return Gears{fixedRadius:1.8f64,fixedTeeth:7,rollingTeeth:3,pen:0.8f64,phase:0f64,penPhase:0f64};}
pub fn knot()->Knot {return Knot{p:2f64,q:3f64,majorRadius:1.6f64,minorRadius:0.55f64,phase:0f64};}
pub fn oscillation()->Oscillation {
    return Oscillation{amplitude:v.point(1.6f64,1.2f64,0.7f64),frequency:v.point(3f64,2f64,1f64),phase:v.point(1.5707963267948966f64,0f64,0f64)};
}
pub fn ellipse()->Ellipse {return Ellipse{x:1.8f64,y:1.2f64,exponent:4f64,phase:0f64};}
pub fn petals()->Petals {return Petals{petals:7,radius:1.5f64,depth:0.38f64,height:0.22f64,phase:0f64};}
pub fn cornu()->Cornu {return Cornu{heading:0f64,startCurvature:0f64,sections:[Section{length:5f64,curvature:0.6f64}]};}
record Arc {start:f64,length:f64,k:f64,rate:f64,angle:f64,position:v.Point,}
record Properties {arcLength:f64,headingStart:f64,headingEnd:f64,startCurvature:f64,endCurvature:f64,}
record Model {
    closed:Bool,minimum:u32,segments:u32,breaks:List<f64>,cusps:Bool,
    divisor:f64,arcs:List<Arc>,properties:Option<Properties>,
}
record Curve {recipe:Recipe,model:Model,basis:k.Basis,route:a.Curve,properties:Option<Properties>,}
fn tau()->f64 {return 6.283185307179586f64;}
fn range(x:f64,low:f64,high:f64)->Bool {return x>=low && x<=high;}
fn phase(x:f64)->Bool {return m.abs(x)<=tau()*100f64;}
fn turns(x:f64)->Bool {return m.abs(x)<=32f64 && x!=0f64;}
fn size(x:f64)->Bool {return range(x,1e-6f64,1e6f64);}
fn whole(x:f64)->Bool {return range(x,1f64,32f64) && x==floor(x);}
fn gcd(x:u32,y:u32)->u32 {
    var i:u32=x;
    var j:u32=y;
    while j>0 limit 16 {let r=rem_or(i,j,0);i=j;j=r;}
    return i;
}
fn base(closed:Bool,min:u32,n:u32)->Model {
    return Model{closed:closed,minimum:min,segments:n,breaks:[0f64,1f64],cusps:false,divisor:1f64,arcs:[],properties:None};
}
fn density(closed:Bool,n:f64)->Model {
    return base(closed,m.unsigned(v.max(8f64,ceil(m.abs(n)*8f64))),m.unsigned(v.max(8f64,ceil(m.abs(n)*64f64))));
}
fn cusps(initial:f64,turns:f64)->List<f64> {
    let start=initial/tau();
    let end=start+turns;
    var n:f64=ceil(v.min(start,end));
    var values:Buffer<f64>=Buffer.empty();
    while n<=floor(v.max(start,end)) limit 33 {
        let t=(n-start)/turns;
        if t>1e-12f64 && t<1f64-1e-12f64 {values=values.push(t);}
        n=n+1f64;
    }
    return a.unique(values.push(0f64).push(1f64).freeze());
}
fn spiralModel(s:Spiral,log:Bool)->Result<Model,String> {
    let common=turns(s.turns) && phase(s.phase) && m.abs(s.height)<=1e6f64;
    if log {
        if !common || !size(s.startRadius) || !size(s.endRadius) {return Err("Curve: invalid logarithmic spiral dimensions");}
    } else {
        if !common || !range(s.startRadius,0f64,1e6f64) || !range(s.endRadius,0f64,1e6f64) || s.startRadius==s.endRadius {
            return Err("Curve: invalid spiral dimensions");
        }
    }
    return Ok(density(false,s.turns));
}
fn pen(w:Wheel)->f64 {return w.penRadius.fold(fn(r)=>r,fn(e)=>w.radius);}
fn wheelModel(w:Wheel)->Result<Model,String> {
    if !size(w.radius) || !range(pen(w),0f64,1e6f64) || !turns(w.turns) || !phase(w.phase) {
        return Err("Curve: invalid cycloid radius, pen radius, turns or phase");
    }
    let model=density(false,w.turns);
    if pen(w)!=w.radius {return Ok(model);}
    return Ok(Model{..model,cusps:true,breaks:cusps(w.phase,w.turns)});
}
fn gearModel(g:Gears,side:f64)->Result<Model,String> {
    let x=g.fixedTeeth;
    let y=g.rollingTeeth;
    if x<1 || x>32 || y<1 || y>32 || (side<0f64 && y>=x) {return Err("Curve: gears need 1–32 teeth and an inside gear must fit the fixed circle");}
    if !size(g.fixedRadius) || !range(g.pen,0f64,4f64) || !phase(g.phase) || !phase(g.penPhase) {
        return Err("Curve: invalid spirograph radius, pen offset or phase");
    }
    let divisor=f64_from_u32(gcd(x,y));
    let fixed=f64_from_u32(x)/divisor;
    let rolling=f64_from_u32(y)/divisor;
    let n=if g.pen==0f64 {1f64} else {v.max(rolling,m.abs(rolling+side*fixed))};
    let model=Model{..density(true,n),divisor:divisor};
    if g.pen!=1f64 {return Ok(model);}
    return Ok(Model{..model,cusps:true,breaks:cusps(g.penPhase,side*fixed)});
}
fn knotModel(t:Knot)->Result<Model,String> {
    let x=m.abs(t.p);
    let y=m.abs(t.q);
    if !whole(x) || !whole(y) || gcd(m.unsigned(x),m.unsigned(y))!=1 {
        return Err("Curve: torus knot p/q must be nonzero coprime integers up to 32");
    }
    if !size(t.majorRadius) || !size(t.minorRadius) || t.minorRadius>=t.majorRadius || !phase(t.phase) {
        return Err("Curve: invalid torus radii or phase");
    }
    let n=v.max(x,y);
    return Ok(base(true,m.unsigned(v.max(12f64,n*8f64)),m.unsigned(n*64f64)));
}
fn waveModel(o:Oscillation)->Result<Model,String> {
    let amp=k.asList(o.amplitude);
    let freq=k.asList(o.frequency);
    var divisor:u32=0;
    var highest:f64=0f64;
    var ok:Bool=true;
    for i in 0..3 {
        let x=amp.at_or(i,0f64);
        let f=freq.at_or(i,0f64);
        ok=ok && range(x,0f64,1e9f64) && whole(f) && phase(k.asList(o.phase).at_or(i,0f64));
        if x>0f64 {divisor=gcd(divisor,m.unsigned(f));highest=v.max(highest,f);}
    }
    if !ok || divisor==0 {return Err("Curve: invalid Lissajous amplitudes, frequencies or phases");}
    let n=highest/f64_from_u32(divisor);
    return Ok(Model{..base(true,m.unsigned(v.max(12f64,n*8f64)),m.unsigned(n*64f64)),divisor:f64_from_u32(divisor)});
}
fn ovalModel(e:Ellipse)->Result<Model,String> {
    if !size(e.x) || !size(e.y) || !range(e.exponent,0.25f64,16f64) || !phase(e.phase) {return Err("Curve: invalid superellipse dimensions");}
    return Ok(base(true,16,192));
}
fn flowerModel(f:Petals)->Result<Model,String> {
    if f.petals<1 || f.petals>32 || !size(f.radius) || !range(f.depth,0f64,0.95f64) || !(m.abs(f.height)<=1e6f64) || !phase(f.phase) {
        return Err("Curve: invalid flower dimensions");
    }
    return Ok(base(true,if f.petals==1 {16} else {f.petals*8},f.petals*32));
}

record Trace {at:v.Point,length:f64,angle:f64,curvature:f64,budget:f64,error:String,}
fn arc(t:Trace,s:Section)->Arc {
    return Arc{start:t.length,length:s.length,k:t.curvature,rate:(s.curvature-t.curvature)/s.length,angle:t.angle,position:t.at};
}
fn advance(row:Arc,s:f64)->v.Point {
    return v.add(row.position,k.vec(k.integrate(row.k,row.rate,row.angle,s)));
}
fn extend(t:Trace,s:Section)->Trace {
    if !size(s.length) || !(m.abs(s.curvature)<=1e6f64) {return Trace{..t,error:"Curve: invalid clothoid section"};}
    let budget=t.budget+s.length*v.max(m.abs(t.curvature),m.abs(s.curvature));
    if budget>tau()*256f64 {return Trace{..t,error:"Curve: clothoid turn budget exceeded"};}
    return Trace{at:advance(arc(t,s),s.length),length:t.length+s.length,angle:t.angle+(t.curvature+s.curvature)*s.length/2f64,
        curvature:s.curvature,budget:budget,error:""};
}
fn cornuModel(c:Cornu)->Result<Model,String> {
    if !phase(c.heading) || !(m.abs(c.startCurvature)<=1e6f64) {return Err("Curve: invalid heading or curvature");}
    if length(c.sections)<1 || length(c.sections)>128 {return Err("Curve: clothoid needs 1–128 sections");}
    var t:Trace=Trace{at:v.zero(),length:0f64,angle:c.heading,curvature:c.startCurvature,budget:0f64,error:""};
    var arcs:Buffer<Arc>=Buffer.empty();
    for s in c.sections {
        if t.error=="" {
            let next=extend(t,s);
            if next.error=="" {arcs=arcs.push(arc(t,s));}
            t=next;
        }
    }
    if t.error!="" {return Err(t.error);}
    let rows=arcs.freeze();
    let total=t.length;
    let props=Properties{arcLength:total,headingStart:c.heading,headingEnd:t.angle,startCurvature:c.startCurvature,endCurvature:t.curvature};
    let breaks=[0f64].concat(rows.map(fn(row)=>(row.start+row.length)/total));
    return Ok(Model{..base(false,8,m.unsigned(v.max(96f64,ceil(t.budget*16f64)))),breaks:breaks,arcs:rows,properties:Some(props)});
}
fn model(f:Family)->Result<Model,String> {
    return match f {
        Family.Archimedean(s)=>spiralModel(s,false),
        Family.Fermat(s)=>spiralModel(s,false),
        Family.Log(s)=>spiralModel(s,true),
        Family.Cycloid(w)=>wheelModel(w),
        Family.Epitrochoid(g)=>gearModel(g,1f64),
        Family.Hypotrochoid(g)=>gearModel(g,-1f64),
        Family.TorusKnot(t)=>knotModel(t),
        Family.Lissajous(o)=>waveModel(o),
        Family.Superellipse(e)=>ovalModel(e),
        Family.Flower(s)=>flowerModel(s),
        Family.Clothoid(c)=>cornuModel(c),
    };
}
// Family adaptive sampling defaults to the frequency floor, not the
// generic eight-segment minimum. An explicit lower value is an error.
pub fn adaptiveDefaults(f:Family)->Result<a.Budget,String> {
    return model(f).fold(fn(b)=>Ok(a.Budget{..a.defaults(),minSegments:b.minimum}),fn(e)=>Err(e));
}
fn gear(g:Gears,t:f64,side:f64,d:f64)->List<f64> {
    let fixed=f64_from_u32(g.fixedTeeth)/d;
    let rolling=f64_from_u32(g.rollingTeeth)/d;
    let r=g.fixedRadius*rolling/fixed;
    let baseTurns=if g.pen==0f64 {1f64} else {rolling};
    return k.gearSample(t,g.phase,g.penPhase,baseTurns,rolling+side*fixed,g.fixedRadius+side*r,-side*g.pen*r);
}
fn clothoidPoint(model:Model,t:f64)->List<f64> {
    let empty=Arc{start:0f64,length:0f64,k:0f64,rate:0f64,angle:0f64,position:v.zero()};
    let last=model.arcs.at_or(length(model.arcs)-1,empty);
    let distance=t*(last.start+last.length);
    var row:Arc=last;
    var found:Bool=false;
    for s in model.arcs {
        if !found && distance<=s.start+s.length {row=s;found=true;}
    }
    return k.asList(advance(row,m.clamp(distance-row.start,0f64,row.length)));
}
fn local(f:Family,b:Model,t:f64)->List<f64> {
    return match f {
        Family.Archimedean(s)=>k.spiralSample(t,s.startRadius,s.endRadius,s.turns,s.phase,s.height,false),
        Family.Fermat(s)=>k.spiralSample(t,s.startRadius,s.endRadius,s.turns,s.phase,s.height,true),
        Family.Log(s)=>k.logSample(t,s.startRadius,s.endRadius,s.turns,s.phase,s.height),
        Family.Cycloid(w)=>k.cycloidSample(t,w.radius,pen(w),w.turns,w.phase),
        Family.Epitrochoid(g)=>gear(g,t,1f64,b.divisor),
        Family.Hypotrochoid(g)=>gear(g,t,-1f64,b.divisor),
        Family.TorusKnot(x)=>k.torusSample(t,x.p,x.q,x.majorRadius,x.minorRadius,x.phase),
        Family.Lissajous(o)=>k.lissajousSample(t,k.asList(o.amplitude),k.asList(o.frequency),k.asList(o.phase),b.divisor),
        Family.Superellipse(e)=>k.ellipseSample(t,[e.x,e.y],e.exponent,e.phase),
        Family.Flower(s)=>k.flowerSample(t,s.radius,s.depth,f64_from_u32(s.petals),s.phase,s.height),
        Family.Clothoid(c)=>clothoidPoint(b,t),
    };
}
fn basis(o:Options)->Result<k.Basis,String> {
    if !p.valid(o.origin) || !p.valid(o.axis) || m.len(o.axis)<=1e-9f64 || !size(o.scale) {return Err("Curve: invalid origin, axis or scale");}
    let z=m.unit(o.axis);
    let right=o.right.fold(fn(x)=>x,fn(e)=>if m.abs(z.x)<0.9f64 {v.point(1f64,0f64,0f64)} else {v.point(0f64,0f64,1f64)});
    if !p.valid(right) {return Err("Curve: invalid in-plane right axis");}
    let u=v.sub(right,v.scale(z,v.dot(right,z)));
    if m.len(u)<=1e-9f64 {return Err("Curve: right axis must not be parallel to the curve axis");}
    let x=m.unit(u);
    return Ok(k.Basis{origin:k.asList(o.origin),scale:o.scale,x:k.asList(x),y:k.asList(v.cross(z,x)),z:k.asList(z)});
}
fn site(f:Family,b:Model,frame:k.Basis,t:f64)->v.Point {
    return k.vec(k.world(frame,local(f,b,k.seamParameter(t,b.closed))));
}
fn uniform(f:Family,b:Model,frame:k.Basis,n:u32)->Result<a.Curve,String> {
    let params=k.uniform(n,if b.cusps {b.breaks} else {[]});
    let rows=params.map(fn(u)=>a.Sample{u:u,point:site(f,b,frame,u)});
    if !foldl(rows,true,fn(s)=>fn(ok)=>ok && p.valid(s.point)) {return Err("Curve: curve coordinates exceed the finite world range");}
    let kept=a.retained(rows,false);
    let error="Curve: sampling parameters must match retained points";
    return p.path(rows.map(fn(s)=>s.point),p.Options{..p.defaults(),closed:Some(b.closed)}).fold(
        fn(path)=>a.attach(path,kept,b.breaks,a.uniform("uniform"),error),fn(e)=>Err(e));
}
fn adaptive(f:Family,b:Model,frame:k.Basis,budget:a.Budget)->Result<a.Curve,String> {
    if budget.minSegments<b.minimum {return Err("Curve: adaptive minimum is below family frequency floor");}
    return a.adaptive(fn(t)=>site(f,b,frame,t),budget,b.closed,p.defaults().up,b.breaks);
}
fn decimal(n:u32)->String {
    var result:String="";
    var i:u32=n;
    while i>0 limit 10 {
        let d=rem_or(i,10,0);
        result=string_concat(string_slice("0123456789",d,d+1).fold(fn(s)=>s,fn(e)=>""),result);
        i=quot_or(i,10,0);
    }
    return result;
}
fn compiled(d:Recipe,b:Model,frame:k.Basis,route:a.Curve)->Curve {
    let scale=d.options.scale;
    let props:Option<Properties>=b.properties.fold(fn(t)=>Some(Properties{..t,arcLength:t.arcLength*scale,
        startCurvature:t.startCurvature/scale,endCurvature:t.endCurvature/scale}),fn(e)=>None);
    let params=route.path.parameters;
    let closed=if b.closed {params.take(length(params)-1).concat([1f64])} else {params};
    let path=p.Path{..route.path,parameters:closed};
    return Curve{recipe:d,model:b,basis:frame,route:a.Curve{..route,path:path,breaks:b.breaks},properties:props};
}
fn sample(d:Recipe,b:Model,frame:k.Basis)->Result<Curve,String> {
    let n=d.options.segments.fold(fn(s)=>s,fn(e)=>if b.segments>4096 {4096} else {b.segments});
    if n<b.minimum || n>4096 {return Err(string_concat("Curve: segments must be ",string_concat(decimal(b.minimum),"–4096 for this family")));}
    let route=d.options.adaptive.fold(fn(budget)=>adaptive(d.family,b,frame,budget),fn(e)=>uniform(d.family,b,frame,n));
    return route.fold(fn(s)=>Ok(compiled(d,b,frame,s)),fn(e)=>Err(e));
}
pub fn create(d:Recipe)->Result<Curve,String> {
    return model(d.family).fold(fn(b)=>basis(d.options).fold(fn(frame)=>sample(d,b,frame),fn(e)=>Err(e)),fn(e)=>Err(e));
}
pub fn evaluate(c:Curve,u:f64)->Result<v.Point,String> {
    if !is_finite(u) {return Err("Curve: parameter must be finite");}
    return Ok(site(c.recipe.family,c.model,c.basis,v.sat(u)));
}
pub fn curvature(c:Curve,d:f64,h:f64)->Result<p.Bend,String> {
    return p.parametricCurvature(c.route.path,d,h,fn(t)=>site(c.recipe.family,c.model,c.basis,t));
}
fn points(f:Family,o:Options)->Result<List<v.Point>,String> {
    return create(Recipe{family:f,options:o}).fold(fn(c)=>Ok(c.route.path.rail.points),fn(e)=>Err(e));
}
pub fn archimedeanSpiral(s:Spiral,o:Options)->Result<List<v.Point>,String> {return points(Family.Archimedean(s),o);}
pub fn fermatSpiral(s:Spiral,o:Options)->Result<List<v.Point>,String> {return points(Family.Fermat(s),o);}
pub fn logSpiral(s:Spiral,o:Options)->Result<List<v.Point>,String> {return points(Family.Log(s),o);}
pub fn cycloid(w:Wheel,o:Options)->Result<List<v.Point>,String> {return points(Family.Cycloid(w),o);}
pub fn epitrochoid(g:Gears,o:Options)->Result<List<v.Point>,String> {return points(Family.Epitrochoid(g),o);}
pub fn hypotrochoid(g:Gears,o:Options)->Result<List<v.Point>,String> {return points(Family.Hypotrochoid(g),o);}
pub fn torusKnot(t:Knot,o:Options)->Result<List<v.Point>,String> {return points(Family.TorusKnot(t),o);}
pub fn lissajous(w:Oscillation,o:Options)->Result<List<v.Point>,String> {return points(Family.Lissajous(w),o);}
pub fn superellipse(e:Ellipse,o:Options)->Result<List<v.Point>,String> {return points(Family.Superellipse(e),o);}
pub fn flower(f:Petals,o:Options)->Result<List<v.Point>,String> {return points(Family.Flower(f),o);}
pub fn clothoid(c:Cornu,o:Options)->Result<List<v.Point>,String> {return points(Family.Clothoid(c),o);}
