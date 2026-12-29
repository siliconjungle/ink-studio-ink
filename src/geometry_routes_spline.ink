module Studio.GeometryRoutesSpline;
import "geometry_routes.ink" as r;
import "geometry_routes_hull.ink" as hull;
import "geometry_math.ink" as m;
import "portcurve_bands.ink" as bezier;
import "js_math.ink" as js;
import "rig.ink" as v;

// A sampled quadratic is accepted only if every chord clears the
// terrain. The final chain is checked again, including both pin leads.
record Options {radius:f64,spacing:f64,minClearance:f64,maxDeviation:f64,maxSlope:f64,attempts:u32,maxTests:u32,}
record Surface {ground:Option<f64>,clearance:f64,keepOut:Bool,}
record Control {lead:v.Point,corner:v.Point,tail:v.Point,}
record Work {tests:u32,rounded:u32,retained:u32,}
record ResultPath {status:String,work:Work,route:Option<r.Route>,quadratics:List<Control>,}
pub fn defaults()->Options {
    return Options{radius:0.5f64,spacing:0.1f64,minClearance:0f64,maxDeviation:js.infinity(),
        maxSlope:js.infinity(),attempts:8,maxTests:1500000};
}
pub fn open()->Surface {return Surface{ground:None,clearance:js.infinity(),keepOut:false};}
fn positive(x:f64)->Bool {return is_finite(x)&&x>1e-9f64;}
fn valid(points:List<v.Point>,o:Options)->Bool {
    return length(points)>=2 && length(points)<=4097 && foldl(points,true,fn(q)=>fn(ok)=>ok && hull.point(q)) &&
        positive(o.radius) && positive(o.spacing) && is_finite(o.minClearance) && o.minClearance>=0f64 &&
        o.maxDeviation>=0f64 && o.maxSlope>=0f64 && o.attempts>=1 && o.attempts<=32 && o.maxTests>=1 && o.maxTests<=6000000;
}
fn allowed(o:Options,pt:v.Point,at:Surface)->Bool {
    let ground=at.ground.fold(fn(y)=>is_finite(y) && m.abs(pt.y-y)<=o.maxDeviation,fn(u)=>true);
    return ground && at.clearance>=o.minClearance && !at.keepOut;
}
fn row(points:List<v.Point>,i:u32)->v.Point {return points.at_or(i,v.zero());}
fn coords(q:v.Point)->List<f64> {return [q.x,q.y,q.z];}
fn point(q:List<f64>)->v.Point {return v.point(q.at_or(0,0f64),q.at_or(1,0f64),q.at_or(2,0f64));}
fn chords(c:Control,n:u32)->List<v.Point> {
    return bezier.corner(coords(c.lead),coords(c.corner),coords(c.tail),n).map(fn(q)=>point(q));
}
fn controls(a:v.Point,b:v.Point,c:v.Point,radius:f64)->Option<Control> {
    let u=m.dist(a,b);
    let w=m.dist(b,c);
    if u<=1e-9f64 || w<=1e-9f64 {return None;}
    let turn=m.dot(m.unit(v.sub(b,a)),m.unit(v.sub(c,b)));
    if turn<= -1f64+1e-9f64 || turn>=1f64-1e-9f64 {return None;}
    let lead=m.lerp(b,a,js.min(u*0.45f64,radius)/u);
    let tail=m.lerp(b,c,js.min(w*0.45f64,radius)/w);
    return Some(Control{lead:lead,corner:b,tail:tail});
}

record Chord {a:v.Point,b:v.Point,count:f64,blocked:Bool,}
record Pass {points:List<v.Point>,segment:u32,chord:Chord,tick:u32,at:v.Point,}
fn inspect(points:List<v.Point>,segment:u32,o:Options)->Pass {
    let a=row(points,segment-1);
    let b=row(points,segment);
    let run=js.hypot(b.x-a.x,b.z-a.z);
    let blocked=m.abs(b.y-a.y)>(if run==0f64 {1e-9f64} else {run})*o.maxSlope+1e-9f64;
    let chord=Chord{a:a,b:b,count:js.max(2f64,ceil(m.dist(a,b)/o.spacing)),blocked:blocked};
    return Pass{points:points,segment:segment,chord:chord,tick:0,at:a};
}
record Path {points:List<v.Point>,quadratics:List<Control>,index:u32,attempt:u32,radius:f64,}
record Run {path:Path,work:Work,pass:Pass,control:Control,phase:String,status:String,}
fn initial(points:List<v.Point>,o:Options)->Run {
    let a=row(points,0);
    let path=Path{points:[a],quadratics:[],index:1,attempt:0,radius:o.radius};
    return Run{path:path,work:Work{tests:0,rounded:0,retained:0},pass:inspect(points,1,o),
        control:Control{lead:a,corner:a,tail:a},phase:"input",status:""};
}
fn append(w:Run,rounded:Bool,points:List<v.Point>,o:Options)->Run {
    let work=if rounded {Work{..w.work,rounded:w.work.rounded+1}} else {Work{..w.work,retained:w.work.retained+1}};
    let controls0=if rounded {w.path.quadratics.concat([w.control])} else {w.path.quadratics};
    let path=Path{points:w.path.points.concat(points),quadratics:controls0,index:w.path.index+1,attempt:0,radius:o.radius};
    let status=if length(path.points)>=4097 {"budget"} else {""};
    return Run{..w,path:path,work:work,phase:"corner",status:status};
}
fn fit(points:List<v.Point>,o:Options,w:Run)->Run {
    let i=w.path.index;
    let b=row(points,i);
    if i+1==length(points) {
        let full=w.path.points.concat([b]);
        return Run{..w,pass:inspect(full,1,o),phase:"output"};
    }
    let control=controls(row(points,i-1),b,row(points,i+1),w.path.radius);
    if control==None || w.path.attempt>=o.attempts || w.path.radius<=1e-9f64 {return append(w,false,[b],o);}
    let c=control.fold(fn(q)=>q,fn(u)=>w.control);
    let n=js.max(3f64,ceil((m.dist(c.lead,b)+m.dist(b,c.tail))/o.spacing));
    if n>4096f64 {return Run{..w,status:"budget"};}
    return Run{..w,pass:inspect(chords(c,m.unsigned(n)),1,o),control:c,phase:"trial"};
}
fn reject(w:Run)->Run {
    if w.phase!="trial" {return Run{..w,status:"blocked"};}
    let path=Path{..w.path,attempt:w.path.attempt+1,radius:w.path.radius*0.5f64};
    return Run{..w,path:path,phase:"corner"};
}
fn accept(w:Run,o:Options)->Run {
    let scan=w.pass;
    let tick=scan.tick+1;
    if f64_from_u32(tick)<=scan.chord.count {
        let t=f64_from_u32(tick)/scan.chord.count;
        let at=if t==1f64 {scan.chord.b} else {m.lerp(scan.chord.a,scan.chord.b,t)};
        return Run{..w,pass:Pass{..scan,tick:tick,at:at}};
    }
    if scan.segment+1<length(scan.points) {return Run{..w,pass:inspect(scan.points,scan.segment+1,o)};}
    if w.phase=="input" {return Run{..w,phase:"corner"};}
    if w.phase=="trial" {return append(w,true,scan.points,o);}
    return Run{..w,status:"ok"};
}
fn observe(w:Run,o:Options,at:Surface)->Run {
    let state=Run{..w,work:Work{..w.work,tests:w.work.tests+1}};
    if !allowed(o,w.pass.at,at) {return reject(state);}
    return accept(state,o);
}
fn step(points:List<v.Point>,o:Options,w:Run,surface:fn(v.Point)->Surface)->Run {
    if w.phase=="corner" {return fit(points,o,w);}
    if w.pass.chord.blocked {return reject(w);}
    if w.work.tests==o.maxTests {return Run{..w,status:"budget"};}
    return observe(w,o,surface(w.pass.at));
}
fn finish(w:Run)->Result<ResultPath,String> {
    if w.status!="ok" {return Ok(ResultPath{status:w.status,work:w.work,route:None,quadratics:[]});}
    let route=r.polyline(w.pass.points,r.upward());
    if route.error!=0 {return Err("Route segments need distinct points and finite length");}
    return Ok(ResultPath{status:"ok",work:w.work,route:Some(route),quadratics:w.path.quadratics});
}
pub fn spline(route:r.Route,o:Options,surface:fn(v.Point)->Surface)->Result<ResultPath,String> {
    let input=route.vertices;
    if !valid(input,o) {return Err("Route splines need a polyline, sample and clearance controls, and a work budget");}
    // An unsuccessful slope test can consume no sample. Allow one such
    // rejection and one new trial per attempt in addition to the probes.
    let limit0=o.maxTests+(2*o.attempts+2)*length(input)+2;
    let result=repeat_until(limit0,initial(input,o),fn(w)=>w.status!="",fn(i)=>fn(w)=>step(input,o,w,surface));
    return finish(result);
}
