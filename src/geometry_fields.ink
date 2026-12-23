module StudioGeometryFields;
import "physics_terrain.ink" as terrain;
import "js_math.ink" as math;
import "js_number.ink" as number;

// Four independent derivatives travel with the value. Scalar and gradient
// evaluations follow the same operation order, including ties in min/max.
record Jet {value:f64,d:List<f64>,}
record FieldResult {jet:Jet,valid:Bool,}
record Step {op:String,inputs:List<u32>,args:List<f64>,axes:List<u32>,salt:u32,}
record Program {steps:List<Step>,tables:List<terrain.Lattice>,}
fn get(xs:List<f64>,i:u32)->f64 {return xs.at_or(i,0f64);}
fn unit(x:f64)->f64 {return math.max(0f64,math.min(1f64,x));}
fn tau()->f64 {return 6.283185307179586f64;}
fn zeros()->List<f64> {return [0f64,0f64,0f64,0f64];}
fn constant(value:f64)->Jet {return Jet{value:value,d:zeros()};}
fn success(j:Jet)->FieldResult {return FieldResult{jet:j,valid:true};}
fn transform(value:f64,j:Jet,slope:f64)->Jet {
    return Jet{value:value,d:j.d.map(fn(x)=>x*slope)};
}
fn combine(op:String,a:Jet,b:Jet)->Jet {
    if op=="add" {
        return Jet{value:a.value+b.value,d:a.d.map_indexed(fn(i)=>fn(x)=>x+get(b.d,i))};
    }
    if op=="multiply" {
        return Jet{value:a.value*b.value,d:a.d.map_indexed(fn(i)=>fn(x)=>a.value*get(b.d,i)+b.value*x)};
    }
    if (op=="max"&&b.value>a.value)||(op=="min"&&b.value<a.value) {return b;}
    return a;
}
fn remap(step:Step,j:Jet)->Jet {
    let a=get(step.args,0);
    let b=get(step.args,1);
    if step.op=="clamp" {
        let slope=if j.value>a&&j.value<b {1f64} else {0f64};
        return transform(math.max(a,math.min(b,j.value)),j,slope);
    }
    let width=get(step.args,2);
    let shifted=(j.value-b)/a;
    let band=floor(shifted);
    let f=shifted-band;
    let t=if width>0f64 {unit((f-0.5f64)/width+0.5f64)} else {if f>=0.5f64 {1f64} else {0f64}};
    let value=b+a*(band+t*t*(3f64-2f64*t));
    let slope=if width>0f64 {6f64*t*(1f64-t)/width} else {0f64};
    return transform(value,j,slope);
}
pub fn radial(p:List<f64>,center:List<f64>,flat:Bool,radius:f64,contact:f64)->Jet {
    let x=get(p,0)-get(center,0);
    let y=if flat {0f64} else {get(p,1)-get(center,1)};
    let z=get(p,2)-get(center,2);
    let d=if contact<0f64 {math.hypot_all([x,y,z])} else {contact};
    if d==0f64 {return constant(d-radius);}
    return Jet{value:d-radius,d:[x/d,y/d,z/d,0f64]};
}
fn has_noise(op:String)->Bool {return op=="simplex"||op=="loop"||op=="periodic";}
record Periods {scale:List<f64>,counts:List<f64>,valid:Bool,}
pub fn periods(axes:List<u32>,scale:List<f64>,window:List<f64>)->Periods {
    var adjusted:Buffer<f64>=buffer(scale);
    var counts:Buffer<f64>=Buffer.empty();
    var valid:Bool=true;
    for i in axes {
        let size=get(window,i);
        let n=if size==0f64 {0f64} else {math.max(1f64,number.round(size/get(scale,i)))};
        if n>1000000000f64 {valid=false;}
        if n>0f64 {adjusted=adjusted.set(i,size/n);}
        counts=counts.push(n);
    }
    return Periods{scale:adjusted.freeze(),counts:counts.freeze(),valid:valid};
}
// Repeated field samples use the same immutable gradient table per lattice.
pub fn prepare(steps:List<Step>)->Program {
    var tables:Buffer<terrain.Lattice>=Buffer.empty();
    for step in steps {
        if has_noise(step.op) {
            let n=if step.op=="loop" {4} else {length(step.axes)};
            if n>=2&&n<=4 {tables=tables.push(terrain.lattice(step.salt,n));}
        }
    }
    return Program{steps:steps,tables:tables.freeze()};
}
fn noise(step:Step,p:List<f64>,table:terrain.Lattice)->FieldResult {
    let q=step.axes.map(fn(i)=>get(p,i)/get(step.args,i));
    let ok=foldl(q,true,fn(x)=>fn(valid)=>valid&&is_finite(x)&&math.abs(x)<=1000000000000f64);
    if !ok {return FieldResult{jet:constant(0f64),valid:false};}
    let looping=step.op=="loop";
    let period=get(step.args,3);
    let radius=get(step.args,4);
    let t=get(p,3);
    let phase=if looping {tau()*number.remainder(number.remainder(t,period)+period,period)/period} else {0f64};
    let c=if looping {math.cos(phase)} else {0f64};
    let s=if looping {math.sin(phase)} else {0f64};
    let point=if looping {q.concat([radius*c,radius*s])} else {q};
    let hit=if step.op=="periodic" {terrain.periodic(table,point,step.args.drop(3))} else {terrain.simplex(table,point)};
    let dt=if looping {radius*tau()/period*(c*get(hit.gradient,3)-s*get(hit.gradient,2))} else {0f64};
    var d:Buffer<f64>=buffer([0f64,0f64,0f64,dt]);
    var j:u32=0;
    for i in step.axes {
        d=d.set(i,get(hit.gradient,j)/get(step.args,i));
        j=j+1;
    }
    return success(Jet{value:hit.value,d:d.freeze()});
}
fn axis_value(p:List<f64>,i:u32,scale:f64)->Jet {
    let d=zeros().map_indexed(fn(k)=>fn(v)=>if i==k {scale} else {v});
    return Jet{value:get(p,i)*scale,d:d};
}
fn compute(step:Step,p:List<f64>,args:List<Jet>,external:List<Jet>,table:terrain.Lattice)->FieldResult {
    if step.op=="input" {return success(external.at_or(step.inputs.at_or(0,0),constant(0f64)));}
    if step.op=="constant" {return success(constant(get(step.args,0)));}
    if step.op=="axis" {return success(axis_value(p,step.axes.at_or(0,0),get(step.args,0)));}
    if step.op=="distance" {return success(radial(p,step.args,get(step.args,4)>0f64,get(step.args,3),-1f64));}
    if has_noise(step.op) {return noise(step,p,table);}
    let first=args.at_or(0,constant(0f64));
    if step.op=="clamp"||step.op=="terrace" {return success(remap(step,first));}
    return success(foldl(args.drop(1),first,fn(b)=>fn(a)=>combine(step.op,a,b)));
}
// Programs are post-order. Values from chart, path and resampling operations
// enter through explicit slots. A pure expression crosses the ABI only once.
pub fn evaluate(program:Program,p:List<f64>,external:List<Jet>)->FieldResult {
    let empty=constant(0f64);
    var values:Buffer<Jet>=Buffer.empty();
    var last:Jet=empty;
    var table:u32=0;
    var valid:Bool=true;
    for step in program.steps {
        var inputs:Buffer<Jet>=Buffer.empty();
        for i in step.inputs {inputs=inputs.push(values.at_or(i,empty));}
        let lattice=program.tables.at_or(table,terrain.Lattice{salt:0,gradients:[]});
        let hit=compute(step,p,inputs.freeze(),external,lattice);
        valid=valid&&hit.valid;
        last=hit.jet;
        if has_noise(step.op) {table=table+1;}
        values=values.push(last);
    }
    return FieldResult{jet:last,valid:valid};
}

record Fractal {kind:String,octaves:u32,gain:f64,lacunarity:f64,offset:f64,feedback:f64,}
pub fn locations(config:Fractal,p:List<f64>)->List<List<f64>> {
    var out:Buffer<List<f64>>=Buffer.empty();
    var frequency:f64=1f64;
    for i in 0..12 {
        if i<config.octaves {
            let k=f64_from_u32(i);
            out=out.push([get(p,0)*frequency+15.43f64*k,get(p,1)*frequency-21.17f64*k,
                get(p,2)*frequency+9.37f64*k,get(p,3)]);
            frequency=frequency*config.lacunarity;
        }
    }
    return out.freeze();
}
fn octave(config:Fractal,j:Jet,frequency:f64)->Jet {
    let v=j.value;
    let ridge=math.max(0f64,config.offset-math.abs(v));
    let signal=if config.kind=="billow" {2f64*math.abs(v)-1f64} else {
        if config.kind=="ridge" {ridge*ridge} else {v}
    };
    let slope=if config.kind=="billow" {2f64*math.sign(v)} else {
        if config.kind=="ridge" {(-2f64)*ridge*math.sign(v)} else {1f64}
    };
    return Jet{value:signal,d:j.d.map_indexed(fn(i)=>fn(x)=>if i<3 {x*frequency*slope} else {x*slope})};
}
pub fn fractal(config:Fractal,samples:List<Jet>,derive:Bool)->Jet {
    var total:f64=0f64;
    var feed:Jet=constant(1f64);
    var amp:f64=1f64;
    var freq:f64=1f64;
    var sum:Jet=constant(0f64);
    for sample in samples {
        let raw=octave(config,sample,freq);
        let contribution=if config.kind=="ridge" {combine("multiply",feed,raw)} else {raw};
        // The scalar API applies amplitude before feedback. The derivative
        // API uses the product rule and scales the resulting jet afterward.
        let value=if derive {amp*contribution.value} else {amp*raw.value*feed.value};
        let a=amp;
        sum=combine("add",sum,Jet{value:value,d:contribution.d.map(fn(x)=>x*a)});
        if config.kind=="ridge" {
            let next=raw.value*config.feedback;
            feed=transform(unit(next),raw,if next>0f64&&next<1f64 {config.feedback} else {0f64});
        }
        total=total+amp;
        amp=amp*config.gain;
        freq=freq*config.lacunarity;
    }
    let scale=total;
    return Jet{value:sum.value/scale,d:sum.d.map(fn(x)=>x/scale)};
}

record Warp {point:List<f64>,jacobian:List<List<f64>>,amplitude:f64,}
pub fn warp_start(p:List<f64>,strength:f64)->Warp {
    return Warp{point:p,amplitude:strength,jacobian:[
        [1f64,0f64,0f64,0f64],[0f64,1f64,0f64,0f64],[0f64,0f64,1f64,0f64],[0f64,0f64,0f64,1f64]]};
}
fn warp_element(v:f64,w:Warp,field:Jet,column:u32)->f64 {
    var sum:f64=v;
    for m in 0..4 {
        sum=sum+w.amplitude*get(field.d,m)*get(w.jacobian.at_or(m,[]),column);
    }
    return sum;
}
pub fn warp_step(w:Warp,fields:List<Jet>,decay:f64)->Warp {
    let p=fields.map_indexed(fn(i)=>fn(f)=>get(w.point,i)+w.amplitude*f.value);
    let matrix=w.jacobian.map_indexed(fn(i)=>fn(row)=>if i==3 {row} else {
        row.map_indexed(fn(k)=>fn(v)=>warp_element(v,w,fields.at_or(i,constant(0f64)),k))
    });
    return Warp{point:p.concat([get(w.point,3)]),jacobian:matrix,amplitude:w.amplitude*decay};
}
fn output_element(j:Jet,w:Warp,column:u32)->f64 {
    var sum:f64=0f64;
    for m in 0..4 {sum=sum+get(j.d,m)*get(w.jacobian.at_or(m,[]),column);}
    return sum;
}
pub fn warp_finish(w:Warp,j:Jet)->Jet {
    return Jet{value:j.value,d:j.d.map_indexed(fn(i)=>fn(v)=>output_element(j,w,i))};
}
pub fn mapped(j:Jet,jacobian:List<f64>,velocity:List<f64>)->Jet {
    let x=get(j.d,0);
    let y=get(j.d,1);
    let z=get(j.d,2);
    let dt=get(j.d,3)+(x*get(velocity,0)+y*get(velocity,1)+z*get(velocity,2));
    let axes:List<u32>=[0,1,2];
    let xyz=axes.map(fn(i)=>x*get(jacobian,i)+y*get(jacobian,3+i)+z*get(jacobian,6+i));
    return Jet{value:j.value,d:xyz.concat([dt])};
}
