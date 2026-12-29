module Studio.GeometryAdaptive;
import "rig.ink" as v;
import "geometry_path.ink" as p;
import "geometry_math.ink" as m;
import "js_math.ink" as math;
import "geometry_spatial.ink" as space;
import "portcurve_sampling.ink" as k;

record Budget {tolerance:f64,angle:f64,minSegments:u32,maxSegments:u32,maxDepth:u32,maxSegmentLength:f64,}
pub fn defaults()->Budget {
    return Budget{tolerance:0.005f64,angle:0.15f64,minSegments:8,maxSegments:4096,maxDepth:18,maxSegmentLength:math.infinity()};
}
record Sampling {mode:String,segments:u32,evaluations:u32,tolerance:f64,angle:f64,maxError:f64,maxAngle:f64,limited:Bool,}
record Curve {path:p.Path,breaks:List<f64>,sampling:Sampling,}
record Sample {u:f64,point:v.Point,}
fn valid(b:Budget)->Bool {
    return b.tolerance>0f64 && b.tolerance<=1e6f64 && b.angle>0f64 && b.angle<=3.141592653589793f64 &&
        b.minSegments>=1 && b.minSegments<=b.maxSegments && b.maxSegments<=4096 &&
        b.maxDepth<=24 && b.maxSegmentLength>0f64;
}
fn unique(values:List<f64>)->List<f64> {
    let order=space.order(values.map_indexed(fn(i)=>fn(a)=>space.SortKey{slot:i,value:a,rank:f64_from_u32(i)}));
    var last:f64= -1f64;
    var out:Buffer<f64>=Buffer.empty();
    for i in order {
        let u=values.at_or(i,0f64);
        if last!=u {out=out.push(u);last=u;}
    }
    return out.freeze();
}
// Interpolation knots and family breaks are already ordered. Merge with
// the regular grid in one pass, sorting only unsorted author input.
fn seedUnion(n:u32,breaks:List<f64>)->List<f64> {
    if length(breaks)==0 {return k.uniform(n,[]);}
    let segments=f64_from_u32(n);
    var prior:f64= -1f64;
    var ordered:Bool=true;
    for u in breaks {
        if u<prior {ordered=false;}
        prior=u;
    }
    let knots=if ordered {breaks} else {unique(breaks)};
    var out:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    var last:f64= -1f64;
    for u in knots.concat([1f64]) {
        while i<=n && f64_from_u32(i)/segments<=u limit 4097 {
            last=f64_from_u32(i)/segments;
            out=out.push(last);
            i=i+1;
        }
        if u>last {last=u;out=out.push(u);}
    }
    return out.freeze();
}
// Count distinct evaluator inputs directly, treating signed zeros as one
// key as in JS Map.
fn evaluations(values:List<f64>)->u32 {
    var seen:Map<u64,Bool>=Map.empty();
    var count:u32=0;
    for u in values {
        let key=if u==0f64 {0} else {f64_bits(u)};
        if !seen.get_or(key,false) {seen=seen.set(key,true);count=count+1;}
    }
    return count;
}
fn retained(rows:List<Sample>,priorRaw:Bool)->List<Sample> {
    var out:Buffer<Sample>=Buffer.empty();
    var previous:v.Point=v.zero();
    for s in rows {
        let keep=out.len()==0 || m.dist(s.point,previous)>1e-12f64;
        if keep {out=out.push(s);}
        if priorRaw || keep {previous=s.point;}
    }
    return out.freeze();
}
fn attach(path:p.Path,kept:List<Sample>,breaks:List<f64>,report:Sampling,error:String)->Result<Curve,String> {
    if length(path.rail.points)!=length(kept) {return Err(error);}
    let rail=p.Path{..path,parameters:kept.map(fn(s)=>s.u)};
    return Ok(Curve{path:rail,breaks:breaks,sampling:Sampling{..report,segments:length(kept)-1}});
}
fn build(kept:List<Sample>,closed:Bool,up:v.Point,breaks:List<f64>,report:Sampling,error:String)->Result<Curve,String> {
    return p.path(kept.map(fn(s)=>s.point),p.Options{closed:Some(closed),up:up}).fold(
        fn(path)=>attach(path,kept,breaks,report,error),fn(e)=>Err(e));
}
fn uniform(mode:String)->Sampling {
    return Sampling{mode:mode,segments:0,evaluations:0,tolerance:0f64,angle:0f64,maxError:0f64,maxAngle:0f64,limited:false};
}
// Iterative left-first refinement. Pass endpoint and midpoint samples
// to the children. Quarter-point rounding can differ from midpoint
// rounding, so compare their actual parameters before reuse.
record Span {a:Sample,b:Sample,mid:Sample,depth:u32,}
record Work {stack:List<Span>,seed:u32,leaves:u32,report:Sampling,error:String,}
record Trial {a:Sample,b:Sample,m:Sample,l:Sample,r:Sample,score:k.Refinement,depth:u32,}
fn assess(t:Span,mid:Sample,left:Sample,right:Sample)->Trial {
    let score=k.assess(k.asList(t.a.point),k.asList(left.point),k.asList(mid.point),k.asList(right.point),k.asList(t.b.point));
    return Trial{a:t.a,b:t.b,m:mid,l:left,r:right,score:score,depth:t.depth};
}
fn refine(w:Work,t:Trial,b:Budget)->Work {
    if !p.valid(t.a.point)|| !p.valid(t.b.point)|| !p.valid(t.m.point)|| !p.valid(t.l.point)|| !p.valid(t.r.point) {
        return Work{..w,error:"Curve analysis: evaluator must return bounded finite XYZ points"};
    }
    let score=t.score;
    let split=score.error>b.tolerance || score.turn>b.angle || score.span>b.maxSegmentLength;
    let rest=w.stack.drop(1);
    if split && t.depth<b.maxDepth && w.leaves<b.maxSegments {
        let first=Span{a:t.a,b:t.m,mid:t.l,depth:t.depth+1};
        let second=Span{a:t.m,b:t.b,mid:t.r,depth:t.depth+1};
        return Work{..w,stack:[first,second].concat(rest),leaves:w.leaves+1};
    }
    let prior=w.report;
    let report=Sampling{..prior,limited:prior.limited || split,maxError:v.max(prior.maxError,score.error),maxAngle:v.max(prior.maxAngle,score.turn)};
    return Work{..w,stack:rest,report:report};
}
record Run {w:Work,out:Buffer<Sample>,visited:Buffer<f64>,}
fn begin(seeds:List<f64>,b:Budget,first:v.Point)->Run {
    let report=Sampling{..uniform("adaptive"),tolerance:b.tolerance,angle:b.angle};
    let w=Work{stack:[],seed:1,leaves:length(seeds)-1,report:report,error:""};
    let out:Buffer<Sample>=Buffer.empty();
    return Run{w:w,out:out.push(Sample{u:0f64,point:first}),visited:Buffer.empty()};
}
fn blankSample()->Sample {return Sample{point:v.zero(),u: -1f64};}
fn start(run:Run,u:f64,point:v.Point)->Run {
    let a=run.out.at_or(run.out.len()-1,blankSample());
    let task=Span{a:a,b:Sample{u:u,point:point},mid:blankSample(),depth:0};
    return Run{..run,w:Work{..run.w,stack:[task],seed:run.w.seed+1}};
}
fn current(w:Work)->Span {
    let blank=blankSample();
    return w.stack.at_or(0,Span{a:blank,b:blank,mid:blank,depth:0});
}
fn commit(run:Run,trial:Trial,b:Budget)->Run {
    let next=refine(run.w,trial,b);
    let visited=run.visited.push(trial.l.u).push(trial.m.u).push(trial.r.u);
    let out=if next.leaves==run.w.leaves {run.out.push(trial.b)} else {run.out};
    return Run{w:next,out:out,visited:visited};
}
fn request(w:Work,seeds:List<f64>)->List<f64> {
    if length(w.stack)==0 {return [seeds.at_or(w.seed,1f64)];}
    let t=current(w);
    let half=(t.a.u+t.b.u)/2f64;
    let left=t.a.u+(t.b.u-t.a.u)*0.25f64;
    let right=t.a.u+(t.b.u-t.a.u)*0.75f64;
    return if t.mid.u==half {[left,right]} else {[left,right,half]};
}
fn respond(run:Run,rows:List<Sample>,b:Budget)->Run {
    let first=rows.at_or(0,blankSample());
    if length(rows)==1 {return start(run,first.u,first.point);}
    let t=current(run.w);
    let trial=assess(t,rows.at_or(2,t.mid),first,rows.at_or(1,first));
    return commit(run,trial,b);
}
fn running(w:Work,seeds:List<f64>)->Bool {
    return w.error=="" && (length(w.stack)>0 || w.seed<length(seeds));
}
fn subdivide(seeds:List<f64>,evaluate:fn(f64)->v.Point,b:Budget)->Run {
    var run:Run=begin(seeds,b,evaluate(0f64));
    while running(run.w,seeds) limit 12288 {
        let rows=request(run.w,seeds).map(fn(u)=>Sample{u:u,point:evaluate(u)});
        run=respond(run,rows,b);
    }
    return run;
}
fn sampledKnots(raw:Buffer<Sample>,w:Work,closed:Bool)->Result<List<Sample>,String> {
    let blank=blankSample();
    var out:Buffer<Sample>=raw;
    if w.error!="" {return Err(w.error);}
    if closed {
        let first=out.at_or(0,blank);
        let last=out.at_or(out.len()-1,blank);
        if m.dist(first.point,last.point)>v.max(1e-8f64,w.report.tolerance) {return Err("Curve analysis: closed evaluator endpoints must meet");}
        let index=out.len()-1;out=out.set(index,Sample{..last,point:first.point});
    }
    let kept=retained(out.freeze(),true);
    if length(kept)<2 {return Err("Curve analysis: adaptive curve collapsed");}
    return Ok(kept);
}
// Sections share the full adaptive sampler. Their caller joins the
// knots before transporting frames and only needs the budget flag.
record Section {knots:List<Sample>,limited:Bool,}
fn openSection(evaluate:fn(f64)->v.Point,b:Budget)->Result<Section,String> {
    if !valid(b) {return Err("Curve analysis: invalid adaptive budget or tolerance");}
    let run=subdivide(k.uniform(b.minSegments,[]),evaluate,b);
    let w=run.w;
    let kept=sampledKnots(run.out,w,false)?;
    return Ok(Section{knots:kept,limited:w.report.limited});
}
pub fn adaptive(evaluate:fn(f64)->v.Point,b:Budget,closed:Bool,up:v.Point,breaks:List<f64>)->Result<Curve,String> {
    if !valid(b) {return Err("Curve analysis: invalid adaptive budget or tolerance");}
    if length(breaks)>4097 || !foldl(breaks,true,fn(u)=>fn(ok)=>ok && u>=0f64 && u<=1f64) {
        return Err("Curve analysis: invalid mandatory parameters");
    }
    let seeds=seedUnion(b.minSegments,breaks);
    if length(seeds)-1>b.maxSegments {return Err("Curve analysis: mandatory samples exceed adaptive budget");}
    let run=subdivide(seeds,evaluate,b);
    let w=run.w;
    let visited=run.visited.freeze();
    let kept=sampledKnots(run.out,w,closed)?;
    let final=Sampling{..w.report,evaluations:evaluations(seeds.concat(visited))};
    return build(kept,closed,up,seeds,final,"Curve analysis: closed curve needs distinct interior samples");
}
pub fn evaluateAt(evaluate:fn(f64)->v.Point,u:f64)->Result<v.Point,String> {
    if !is_finite(u) {return Err("Curve analysis: parameter must be finite");}
    return Ok(evaluate(v.sat(u)));
}

// p03-curve-analysis.interpolate. Author knots are separate from the
// retained sample parameters. The latter determine distance queries.
record Settings {path:p.Options,alpha:f64,tension:f64,segmentsPerSpan:u32,adaptive:Option<Budget>,}
pub fn interpolation()->Settings {
    return Settings{path:p.defaults(),alpha:0.5f64,tension:0f64,segmentsPerSpan:12,adaptive:None};
}
record Recipe {points:List<v.Point>,options:Settings,}
record Knots {points:List<v.Point>,derivatives:List<v.Point>,lengths:List<f64>,breaks:List<f64>,closed:Bool,}
record Interpolated {curve:Curve,knots:Knots,recipe:Recipe,}
fn derivative(points:List<v.Point>,spans:List<f64>,i:u32,tension:f64,closed:Bool)->v.Point {
    let n=length(points);
    let before=if i==0 {n-1} else {i-1};
    let prev=points.at_or(before,v.zero());
    let here=points.at_or(i,v.zero());
    let next=points.at_or(rem_or(i+1,n,0),v.zero());
    let a=if !closed && i==0 {0f64} else {spans.at_or(before,0f64)};
    let b=spans.at_or(i,0f64);
    return k.vec(k.knotDerivative(k.asList(prev),k.asList(here),k.asList(next),a,b,tension));
}
fn knots(path:p.Path,o:Settings)->Knots {
    let pts=path.rail.points;
    let count=length(pts)-1;
    let points=if path.closed {pts.take(count)} else {pts};
    let spans=k.ids(count).map(fn(i)=>k.power(m.dist(p.point(path,i),p.point(path,i+1)),o.alpha));
    var lengths:Buffer<f64>=Buffer.empty();
    lengths=lengths.push(0f64);
    var sum:f64=0f64;
    for d in spans {sum=sum+d;lengths=lengths.push(sum);}
    let total=sum;
    let ds=points.map_indexed(fn(i)=>fn(x)=>derivative(points,spans,i,o.tension,path.closed));
    return Knots{points:points,derivatives:ds,lengths:spans,breaks:lengths.freeze().map(fn(x)=>x/total),closed:path.closed};
}
fn value(a:Knots,u:f64)->v.Point {
    if a.closed && u==1f64 {return a.points.at_or(0,v.zero());}
    let s=p.locate(a.breaks,u);
    let j=rem_or(s.hi,length(a.points),0);
    let length0=a.lengths.at_or(s.lo,0f64);
    let da=v.scale(a.derivatives.at_or(s.lo,v.zero()),length0);
    let db=v.scale(a.derivatives.at_or(j,v.zero()),length0);
    return k.vec(k.hermiteSample(v.sat(s.t),k.asList(a.points.at_or(s.lo,v.zero())),k.asList(a.points.at_or(j,v.zero())),k.asList(da),k.asList(db)));
}
pub fn evaluate(a:Interpolated,u:f64)->Result<v.Point,String> {
    return evaluateAt(fn(t)=>value(a.knots,t),u);
}
pub fn curvature(a:Interpolated,d:f64,h:f64)->Result<p.Bend,String> {
    return p.parametricCurvature(a.curve.path,d,h,fn(t)=>value(a.knots,t));
}
fn spanSamples(a:Knots,n:u32)->List<Sample> {
    var out:Buffer<Sample>=Buffer.empty();
    for i in k.ids(length(a.lengths)) {
        let lo=a.breaks.at_or(i,0f64);
        let hi=a.breaks.at_or(i+1,1f64);
        for j in k.ids(n) {
            let t=lo+(hi-lo)*f64_from_u32(j)/f64_from_u32(n);
            out=out.push(Sample{u:t,point:value(a,t)});
        }
    }
    return out.push(Sample{u:1f64,point:value(a,1f64)}).freeze();
}
fn fixed(a:Knots,n:u32,up:v.Point)->Result<Curve,String> {
    let kept=retained(spanSamples(a,n),false);
    return build(kept,a.closed,up,a.breaks,uniform("uniform-span"),"Curve analysis: interpolation samples collapsed at closed seam");
}
fn refineKnots(a:Knots,b:Budget,up:v.Point)->Result<Curve,String> {
    return adaptive(fn(t)=>value(a,t),b,a.closed,up,a.breaks);
}
fn interpolatePath(path:p.Path,o:Settings)->Result<Interpolated,String> {
    let n=o.segmentsPerSpan;
    if !(o.alpha>=0f64 && o.alpha<=1f64 && o.tension>=0f64 && o.tension<=1f64) ||
        n<1 || n>4096 || (o.adaptive==None && n*(length(path.rail.points)-1)>4096) {
        return Err("Curve analysis: invalid interpolation parameters or segment budget");
    }
    let a=knots(path,o);
    let recipe=Recipe{points:a.points,options:Settings{..o,path:p.Options{closed:Some(path.closed),up:path.up}}};
    let result=o.adaptive.fold(fn(b)=>refineKnots(a,b,path.up),fn(e)=>fixed(a,n,path.up));
    return result.fold(fn(curve)=>Ok(Interpolated{curve:curve,knots:a,recipe:recipe}),fn(e)=>Err(e));
}
pub fn interpolate(points:List<v.Point>,o:Settings)->Result<Interpolated,String> {
    return p.path(points,o.path).fold(fn(path)=>interpolatePath(path,o),fn(e)=>Err(e));
}
