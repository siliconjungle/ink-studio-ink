module StudioMediaEvolution;
import "portmedia_core.ink" as core;
import "js_math.ink" as m;
import "js_number.ink" as n;
fn limit(x:f64)->f64 {return m.min(1f64,m.max(0f64,x));}
pub fn rounded(x:f64)->f64 {return core.decimal(x,1e9f64);}
record Interval {a:f64,b:f64,}
record Layout {fades:List<Interval>,stages:List<Interval>,knots:List<f64>,ok:Bool,}
pub fn markers(start:f64,end:f64,attack:f64,tail:f64)->List<f64> {
    let span=end-start;
    return [m.max(start+ceil(0.12f64*span),m.min(start+floor(0.3f64*span),attack)),
        m.max(start+ceil(0.54f64*span),m.min(start+floor(0.85f64*span),tail))];
}
pub fn layout(start:f64,end:f64,body:f64,decay:f64,overlap:List<f64>)->Layout {
    let a=(body-start)/(end-start);
    let b=(decay-start)/(end-start);
    let half_a=overlap.at_or(0,m.min(0.13f64,m.min(a*0.9f64,(b-a)*0.8f64)))*0.5f64;
    let half_b=overlap.at_or(1,m.min(0.2f64,m.min((1f64-b)*0.9f64,(b-a)*0.8f64)))*0.5f64;
    let first=Interval{a:a-half_a,b:a+half_a};
    let last=Interval{a:b-half_b,b:b+half_b};
    let stages=[Interval{a:0f64,b:first.b},Interval{a:first.a,b:last.b},Interval{a:last.a,b:1f64}];
    var knots:Buffer<f64>=Buffer.empty();
    for i in core.indices(12) {knots=knots.push(f64_from_u32(i)/11f64);}
    for row in [first,last] {
        for i in core.indices(9) {knots=knots.push(row.a+(row.b-row.a)*f64_from_u32(i)/8f64);}
    }
    return Layout{fades:[first,last],stages:stages,knots:knots.freeze(),ok:first.a>=0f64 && last.b<=1f64 && first.b<=last.a};
}
fn interval(rows:List<Interval>,i:u32)->Interval {return rows.at_or(i,Interval{a:0f64,b:0f64});}
fn parameters(layout:Layout,index:u32)->List<f64> {
    let stage=interval(layout.stages,index);
    let next=interval(layout.fades,index);
    let span=stage.b-stage.a;
    var raw:Buffer<f64>=Buffer.empty();
    raw=raw.push(0f64);
    raw=raw.push(1f64);
    for t in layout.knots {
        if t>stage.a && t<stage.b {raw=raw.push(rounded(limit((t-stage.a)/span)));}
    }
    if index<2 && next.a==next.b {
        let x=stage.b-m.min(0.002f64,span*0.05f64);
        raw=raw.push(rounded(limit((x-stage.a)/span)));
    }
    let xs=raw.freeze();
    let order=core.timbre_order(xs,core.indices(length(xs)));
    var unique:Buffer<f64>=Buffer.empty();
    var last:f64=-1f64;
    for i in order {
        let x=xs.at_or(i,0f64);
        if x!=last {unique=unique.push(x);last=x;}
    }
    return unique.freeze();
}
record Knot {t:f64,y:f64,}
fn at(rows:List<Knot>,i:u32)->Knot {return rows.at_or(i,Knot{t:0f64,y:0f64});}
fn interpolate(rows:List<Knot>,t:f64,gap:f64)->f64 {
    let size=length(rows);
    let i=repeat_until(size,size,fn(pos)=>pos<size,fn(k)=>fn(pos)=>if at(rows,k).t>=t {k} else {size});
    if i==0 {return at(rows,0).y;}
    let a=at(rows,i-1);
    if i==size {return a.y;}
    let b=at(rows,i);
    if b.t==t {return b.y;}
    let span=b.t-a.t;
    return if gap>0f64 && span>gap {a.y} else {a.y+(b.y-a.y)*(t-a.t)/span};
}
record Model {start:f64,end:f64,rate:f64,scale:f64,peak:f64,pitch:List<Knot>,level:List<Knot>,rough:List<Knot>,}
fn adjacent(a:core.Contour,b:core.Contour,rate:f64)->Bool {
    return m.abs(a.sample-b.sample)<=rate*0.055f64 && m.abs(a.midi-b.midi)<=4f64;
}
pub fn model(gesture:core.Signature,rate:f64,scale:f64,pitch:List<core.Contour>,texture:List<core.Texture>)->Model {
    var keep:Buffer<Knot>=Buffer.empty();
    var i:u32=0;
    for row in pitch {
        let left=i>0 && adjacent(row,pitch.at_or(if i>0 {i-1} else {0},row),rate);
        let right=i+1<length(pitch) && adjacent(row,pitch.at_or(i+1,row),rate);
        if left || right {keep=keep.push(Knot{t:row.sample,y:row.midi});}
        i=i+1;
    }
    return Model{start:gesture.start,end:gesture.end,rate:rate,scale:scale,peak:gesture.peak,pitch:keep.freeze(),
        level:gesture.timeline.map(fn(r)=>Knot{t:(r.fromSample+r.toSample)*0.5f64,y:r.rms}),
        rough:texture.map(fn(r)=>Knot{t:r.sample,y:r.roughness})};
}
pub fn tonic(model:Model)->f64 {return if length(model.pitch)==0 {60f64} else {m.min(127f64,n.round(at(model.pitch,0).y))};}
fn sample(model:Model,phase:f64)->f64 {return m.min(model.end-1f64,model.start+phase*(model.end-model.start));}
fn pitch_at(model:Model,phase:f64)->f64 {
    if length(model.pitch)==0 {return 0f64;}
    return (interpolate(model.pitch,sample(model,phase),model.rate*0.14f64)-at(model.pitch,0).y)*model.scale;
}
fn fade(edge:Interval,rising:Bool,linear:Bool,phase:f64)->f64 {
    if edge.a==edge.b {return if rising || phase<edge.a-1e-8f64 {1f64} else {0f64};}
    let raw=limit((phase-edge.a)/(edge.b-edge.a));
    let x=if rising {raw} else {1f64-raw};
    return if x==0f64 || x==1f64 || linear {x} else {m.sin(3.141592653589793f64*0.5f64*x)};
}
record Route {pitch:f64,roughness:f64,envelope:f64,entry:Bool,transpose:f64,linear:Bool,}
fn amplitude(model:Model,l:Layout,r:Route,i:u32,t:f64)->f64 {
    let incoming=if i==0 {1f64} else {fade(interval(l.fades,i-1),true,r.linear,t)};
    let outgoing=if i==2 {1f64} else {fade(interval(l.fades,i),false,r.linear,t)};
    let level=limit(interpolate(model.level,sample(model,t),0f64)/model.peak);
    let scale=if r.envelope>0f64 {m.pow(level,r.envelope)} else {1f64};
    return core.six(incoming*outgoing*scale);
}
record PitchCurve {midi:f64,clipped:Bool,bends:List<List<f64>>,}
fn pitch_curve(raw:List<f64>,positions:List<f64>)->PitchCurve {
    var low:f64=127f64;
    var high:f64=0f64;
    var clipped:Bool=false;
    for x in raw {
        let y=m.max(0f64,m.min(127f64,x));
        low=m.min(low,y);
        high=m.max(high,y);
        if x!=y {clipped=true;}
    }
    let midi=n.round((low+high)*0.5f64);
    let distance=m.max(m.abs(midi-low),m.abs(midi-high));
    let bends=raw.map_indexed(fn(i)=>fn(x)=>[positions.at_or(i,0f64),
        core.decimal(m.max(-1200f64,m.min(1200f64,(m.max(0f64,m.min(127f64,x))-midi)*100f64)),10000f64)]);
    return PitchCurve{midi:midi,clipped:clipped || distance>12f64+1e-8f64,bends:if distance>1e-8f64 {bends} else {[]}};
}
record Automation {pitch:PitchCurve,amplitude:List<List<f64>>,roughness:List<List<f64>>,}
pub fn automate(model:Model,l:Layout,r:Route,i:u32,key:f64,transpose:f64)->Automation {
    let stage=interval(l.stages,i);
    let xs=parameters(l,i);
    let ts=xs.map(fn(x)=>stage.a+(stage.b-stage.a)*x);
    let entry=if r.entry {pitch_at(model,stage.a)} else {0f64};
    let targets=ts.map(fn(t)=>key+transpose+r.transpose+entry+(pitch_at(model,t)-entry)*r.pitch);
    let gains=ts.map_indexed(fn(k)=>fn(t)=>[xs.at_or(k,0f64),amplitude(model,l,r,i,t)]);
    let rough=ts.map_indexed(fn(k)=>fn(t)=>[xs.at_or(k,0f64),core.six(r.roughness*limit(interpolate(model.rough,sample(model,t),0f64)))]);
    return Automation{pitch:pitch_curve(targets,xs),amplitude:gains,roughness:rough};
}
pub fn time(start:f64,end:f64,phase:f64)->f64 {return start+(end-start)*phase;}
pub fn key(units:List<f64>)->f64 {
    var value:f64=2166136261f64;
    for x in units {value=m.imul(n.bit_xor(value,x),16777619f64);}
    return n.unsigned_right(value,0f64);
}
