module StudioNeuralCells;
import "js_math.ink" as m;
import "js_number.ink" as js;

fn indices(n:u32)->List<u32> {return buffer_fill(n,0).freeze().map_indexed(fn(i)=>fn(v)=>i);}
fn product(a:u32,b:u32)->u32 {
    return word_narrow_u64_to_u32(word_widen_u32_to_u64(a)*word_widen_u32_to_u64(b));
}
pub fn signature(units:List<u32>,seed:u32)->u32 {
    var h:u32=seed;
    for code in units {h=product(h ^ code,16777619);}
    return h;
}
fn chance(scope:u32,i:u32)->f64 {
    let bits=scope ^ product(i+1,2654435761);
    let a=product(bits ^ wrapping_shr(bits,16),2146121005);
    let b=product(a ^ wrapping_shr(a,15),2221713035);
    return f64_from_u32(b ^ wrapping_shr(b,16))/4294967296f64;
}

record Layer {bias:List<f64>,weights:List<f64>,}
record Tap {slot:u32,weight:f64,}
record Model {
    width:u32,height:u32,wrap:Bool,channels:u32,alpha:u32,threshold:f64,rate:f64,
    filters:List<List<Tap>>,hidden:Layer,delta:Layer,
}
record Plane {cells:List<List<f64>>,valid:Bool,}
record Cell {values:List<f64>,alive:Bool,valid:Bool,}
fn adjacent(i:u32,j:u32,model:Model)->u32 {
    let w=model.width;
    let h=model.height;
    let x=rem_or(i,w,0)+rem_or(j,3,0);
    let y=quot_or(i,w,0)+quot_or(j,3,0);
    if !model.wrap && (x==0 || y==0 || x>w || y>h) {return w*h;}
    return rem_or(y+h-1,h,0)*w+rem_or(x+w-1,w,0);
}
fn live(cells:List<List<f64>>,links:List<u32>,model:Model)->Bool {
    var found:Bool=false;
    for i in links {
        if cells.at_or(i,[]).at_or(model.alpha,0f64)>model.threshold {found=true;}
    }
    return found;
}
fn sense(cells:List<List<f64>>,links:List<u32>,model:Model)->List<f64> {
    var inputs:Buffer<f64>=Buffer.empty();
    for c in indices(model.channels) {
        for taps in model.filters {
            var sum:f64=0f64;
            for tap in taps {
                let from=links.at_or(tap.slot,0);
                if from<length(cells) {sum=sum+cells.at_or(from,[]).at_or(c,0f64)*tap.weight;}
            }
            inputs=inputs.push(m.fround(sum));
        }
    }
    return inputs.freeze();
}
fn dense(layer:Layer,inputs:List<f64>,relu:Bool)->List<f64> {
    var output:Buffer<f64>=Buffer.empty();
    var w:u32=0;
    for bias in layer.bias {
        var sum:f64=bias;
        for x in inputs {
            sum=sum+x*layer.weights.at_or(w,0f64);
            w=w+1;
        }
        output=output.push(m.fround(if relu {m.max(0f64,sum)} else {sum}));
    }
    return output.freeze();
}
fn predict(model:Model,current:List<List<f64>>,i:u32,links:List<u32>,scope:u32,zero:List<f64>)->Cell {
    if !live(current,links,model) {return Cell{values:zero,alive:false,valid:true};}
    let prior=current.at_or(i,zero);
    if model.rate<1f64 && chance(scope,i)>=model.rate {return Cell{values:prior,alive:true,valid:true};}
    let inputs=sense(current,links,model);
    let activated=dense(model.hidden,inputs,true);
    let delta=dense(model.delta,activated,false);
    var values:Buffer<f64>=Buffer.empty();
    var valid:Bool=true;
    for c in indices(model.channels) {
        let value=prior.at_or(c,0f64)+delta.at_or(c,0f64);
        if !is_finite(value) || m.abs(value)>64f64 {valid=false;}
        values=values.push(m.fround(value));
    }
    return Cell{values:values.freeze(),alive:true,valid:valid};
}
fn wave(model:Model,links:List<List<u32>>,current:Plane,scope:u32,zero:List<f64>)->Plane {
    let rows=links.map_indexed(fn(i)=>fn(row)=>predict(model,current.cells,i,row,scope,zero));
    var valid:Bool=true;
    for row in rows {if !row.valid {valid=false;}}
    if !valid {return Plane{cells:[],valid:false};}
    let proposed=rows.map(fn(row)=>row.values);
    let next=rows.map_indexed(fn(i)=>fn(row)=>if row.alive && live(proposed,links.at_or(i,[]),model) {row.values} else {zero});
    return Plane{cells:next,valid:true};
}
// One host call per requested batch, with two distinct synchronous masks per wave.
pub fn infer(model:Model,grid:List<f64>,scopes:List<u32>)->Plane {
    let ids=indices(model.width*model.height);
    let zero=buffer_fill(model.channels,0f64).freeze();
    let channels=indices(model.channels);
    let cells=ids.map(fn(i)=>channels.map(fn(c)=>grid.at_or(i*model.channels+c,0f64)));
    let slots=indices(9);
    let links=ids.map(fn(i)=>slots.map(fn(j)=>adjacent(i,j,model)));
    let initial=Plane{cells:cells,valid:true};
    return repeat_until(length(scopes),initial,fn(s)=>!s.valid,
        fn(i)=>fn(s)=>wave(model,links,s,scopes.at_or(i,0),zero));
}
pub fn pack(values:List<f64>)->List<f64> {return values.map(fn(x)=>m.fround(x));}
fn delta(x:f64,n:f64,periodic:Bool)->f64 {
    if !periodic {return x;}
    return js.remainder(js.remainder(x+n/2f64,n)+n,n)-n/2f64;
}
pub fn disk(w:u32,h:u32,periodic:Bool,x:f64,y:f64,radius:f64)->List<u32> {
    var hits:Buffer<u32>=Buffer.empty();
    for i in indices(w*h) {
        let dx=delta(f64_from_u32(rem_or(i,w,0))-x,f64_from_u32(w),periodic);
        let dy=delta(f64_from_u32(quot_or(i,w,0))-y,f64_from_u32(h),periodic);
        if m.abs(dy)<=radius && dx*dx+dy*dy<=radius*radius {hits=hits.push(i);}
    }
    return hits.freeze();
}
pub fn bilinear(a:f64,b:f64,c:f64,d:f64,x:f64,y:f64)->f64 {
    return (1f64-y)*((1f64-x)*a+x*b)+y*((1f64-x)*c+x*d);
}
