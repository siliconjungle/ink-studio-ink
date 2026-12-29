module Studio.GeometryRoutesSampler;
import "geometry_math.ink" as m;
import "js_math.ink" as js;
import "rig.ink" as v;

// p32-terrain-routes. The authored callbacks provide a height in XZ and
// the clearance, exclusion and extra cost at a world-space sample.
record Surface {clearance:f64,keepOut:Bool,cost:f64,}
record Limits {sampleStep:f64,minClearance:f64,maxSlope:f64,slopeCost:f64,maxDeviation:f64,maxSamples:u32,}
record Sampler {limits:Limits,samples:u32,issue:String,}
record Evaluation {sampler:Sampler,cost:f64,}
pub fn open()->Surface {return Surface{clearance:js.infinity(),keepOut:false,cost:0f64};}
pub fn defaults(step:f64)->Limits {
    return Limits{sampleStep:step,minClearance:0f64,maxSlope:js.infinity(),slopeCost:0f64,maxDeviation:js.infinity(),maxSamples:4294967295};
}
fn valid(o:Limits)->Bool {
    return o.sampleStep>1e-8f64 && is_finite(o.sampleStep) && o.minClearance>=0f64 && is_finite(o.minClearance) &&
        o.maxSlope>=0f64 && o.slopeCost>=0f64 && is_finite(o.slopeCost) && o.maxDeviation>=0f64 && o.maxSamples>0;
}
pub fn terrainSampler(o:Limits)->Sampler {
    return Sampler{limits:o,samples:0,issue:if valid(o) {""} else {"Invalid terrain route sampling controls"}};
}
fn horizontal(a:v.Point,b:v.Point)->f64 {return js.hypot(b.x-a.x,b.z-a.z);}
fn invalidCost()->String {return "Terrain route cost must be nonnegative";}
fn point(s:Sampler,y:f64,ground:f64,at:Surface)->Evaluation {
    if s.issue!="" {return Evaluation{sampler:s,cost:js.infinity()};}
    if s.samples>=s.limits.maxSamples {return Evaluation{sampler:Sampler{..s,issue:"samples"},cost:js.infinity()};}
    let next=Sampler{..s,samples:s.samples+1};
    if !is_finite(y) || !is_finite(ground) || m.abs(y-ground)>s.limits.maxDeviation+1e-8f64 ||
        at.keepOut || !(at.clearance>=s.limits.minClearance) {return Evaluation{sampler:next,cost:js.infinity()};}
    if !(at.cost>=0f64) {return Evaluation{sampler:Sampler{..next,issue:invalidCost()},cost:js.infinity()};}
    return Evaluation{sampler:next,cost:at.cost};
}
pub fn pin(s:Sampler,p:v.Point,height:fn(f64,f64)->f64,field:fn(v.Point)->Surface)->Evaluation {
    return point(s,p.y,height(p.x,p.z),field(p));
}
record Line {start:v.Point,end:v.Point,run:f64,count:f64,}
record Integral {sampler:Sampler,cost:f64,incline:f64,previous:f64,blocked:Bool,}
fn between(line:Line,i:u32)->v.Point {
    let tick=f64_from_u32(i);
    if tick==line.count {return line.end;}
    return m.mad(line.start,v.sub(line.end,line.start),tick/line.count);
}
fn advance(line:Line,i:u32,w:Integral,y:f64,ground:f64,at:Surface)->Integral {
    let step=point(w.sampler,y,ground,at);
    let slope=if i==0 {0f64} else {m.abs(ground-w.previous)/(line.run/line.count)};
    let weight=if i==0 || f64_from_u32(i)==line.count {0.5f64} else {1f64};
    return Integral{sampler:step.sampler,cost:w.cost+step.cost*weight,incline:w.incline+slope,previous:ground,
        blocked: !is_finite(step.cost) || slope>w.sampler.limits.maxSlope+1e-8f64};
}
record Query {line:Line,steps:u32,initial:Integral,}
fn plan(s:Sampler,a:v.Point,b:v.Point)->Query {
    let run=horizontal(a,b);
    let rise=m.abs(b.y-a.y);
    let swap=a.x>b.x || (a.x==b.x && a.z>b.z);
    let n=js.max(2f64,ceil(run/s.limits.sampleStep));
    let line=Line{start:if swap {b} else {a},end:if swap {a} else {b},run:run,count:n};
    let blocked=s.issue!="" || (if run<=1e-8f64 {rise>1e-8f64} else {rise/run>s.limits.maxSlope+1e-8f64});
    let initial=Integral{sampler:s,cost:0f64,incline:0f64,previous:0f64,blocked:blocked};
    let steps=if blocked || run<=1e-8f64 {0} else {m.unsigned(js.min(4294967295f64,n+1f64))};
    return Query{line:line,steps:steps,initial:initial};
}
fn finish(query:Query,w:Integral)->Evaluation {
    if w.blocked {return Evaluation{sampler:w.sampler,cost:js.infinity()};}
    if query.steps==0 {return Evaluation{sampler:w.sampler,cost:0f64};}
    if f64_from_u32(query.steps)<=query.line.count {
        return Evaluation{sampler:Sampler{..w.sampler,issue:"samples"},cost:js.infinity()};
    }
    let cost=query.line.run*(1f64+(w.cost+w.sampler.limits.slopeCost*w.incline)/query.line.count);
    return Evaluation{sampler:w.sampler,cost:cost};
}
fn probe(line:Line,i:u32,w:Integral,p:v.Point,height:fn(f64,f64)->f64,field:fn(v.Point)->Surface)->Integral {
    return advance(line,i,w,p.y,height(p.x,p.z),field(p));
}
pub fn edge(s:Sampler,a:v.Point,b:v.Point,height:fn(f64,f64)->f64,field:fn(v.Point)->Surface)->Evaluation {
    let q=plan(s,a,b);
    let w=repeat_until(q.steps,q.initial,fn(row)=>row.blocked,fn(i)=>fn(row)=>probe(q.line,i,row,between(q.line,i),height,field));
    return finish(q,w);
}
