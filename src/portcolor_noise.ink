module StudioColorDitherTile;
import "js_math.ink" as m;

// Private specialization of p73-blue-noise.js. Dither fitting passes only
// a seed. Studio's defaults give a 32x32 torus, 133 initial points and
// radius 5. The default work budget admits all 2048 relaxation attempts.
fn product(a:u32,b:u32)->u32 {return word_narrow_u64_to_u32(word_widen_u32_to_u64(a)*word_widen_u32_to_u64(b));}
fn plus(a:u32,b:u32)->u32 {return word_narrow_u64_to_u32(word_widen_u32_to_u64(a)+word_widen_u32_to_u64(b));}
fn seed_value(seed:u32)->u32 {
    var h:u32=seed;
    let label:List<u32>=[118,111,105,100,45,97,110,100,45,99,108,117,115,116,101,114];
    for c in label {h=product(h^c,16777619);}
    return if h==0 {1} else {h};
}
fn dice(a:u32)->f64 {
    let t=product(a^wrapping_shr(a,15),1|a);
    let v=plus(t,product(t^wrapping_shr(t,7),61|t))^t;
    return f64_from_u32(v^wrapping_shr(v,14))/4294967296f64;
}
fn shuffle(seed:u32)->List<u32> {
    var order:Buffer<u32>=Buffer.empty();
    for i in 0..1024 {order=order.push(i);}
    var state:u32=seed_value(seed);
    for i in 0..1023 {
        state=plus(state,0x6d2b79f5);
        let j=i+u32_from_f64(floor(dice(state)*f64_from_u32(1024-i))).fold(fn(x)=>x,fn(unit)=>0);
        let a=order.at_or(i,0);let b=order.at_or(j,0);
        order=order.set(i,b);
        order=order.set(j,a);
    }
    return order.freeze();
}
record Tap {dx:u32,dy:u32,weight:f64,}
fn kernel()->List<Tap> {
    var taps:Buffer<Tap>=Buffer.empty();
    for j in 0..11 {
        for i in 0..11 {
            let x=f64_from_u32(i)-5f64;let y=f64_from_u32(j)-5f64;
            let d=x*x+y*y;
            if d<=25f64 {
                taps=taps.push(Tap{dx:i+27,dy:j+27,weight:m.exp(-d/(2f64*1.4f64*1.4f64))});
            }
        }
    }
    return taps.freeze();
}
record Field {heat:Buffer<f64>,on:Buffer<Bool>,}
fn blank()->Field {return Field{heat:buffer_fill(1024,0f64),on:buffer_fill(1024,false)};}
fn toggle(state:Field,taps:List<Tap>,at:u32,enable:Bool)->Field {
    let x=at&31;let y=wrapping_shr(at,5);
    var heat:Buffer<f64>=state.heat;
    for t in taps {
        let p=((y+t.dy)&31)*32+((x+t.dx)&31);
        let old=heat.at_or(p,0f64);
        heat=heat.set(p,if enable {old+t.weight} else {old-t.weight});
    }
    return Field{heat:heat,on:state.on.set(at,enable)};
}
record Choice {field:Field,at:u32,}
fn extreme(state:Field,priority:List<u32>,cluster:Bool)->Choice {
    var selected:u32=0;var best:f64= -1e12f64;
    for i in 0..1024 {
        if state.on.at_or(i,false)==cluster {
            let v=state.heat.at_or(i,0f64);
            let value=if cluster {v} else {-v};
            if value>best+1e-11f64||(m.abs(value-best)<=1e-11f64&&priority.at_or(i,0)<priority.at_or(selected,0)) {
                best=value;selected=i;
            }
        }
    }
    return Choice{field:state,at:selected};
}
record Relax {field:Field,done:Bool,}
fn relax(r:Relax,taps:List<Tap>,priority:List<u32>)->Relax {
    let a=extreme(r.field,priority,true);
    let removed=toggle(a.field,taps,a.at,false);
    let b=extreme(removed,priority,false);
    let stop=a.at==b.at||b.field.heat.at_or(a.at,0f64)-b.field.heat.at_or(b.at,0f64)<1e-11f64;
    return Relax{done:stop,field:toggle(b.field,taps,if stop {a.at} else {b.at},true)};
}
fn rebuild(bits:List<Bool>,taps:List<Tap>,invert:Bool)->Field {
    var field:Field=blank();
    for i in 0..1024 {
        if bits.at_or(i,false)!=invert {field=toggle(field,taps,i,true);}
    }
    return field;
}
fn priority_order(order:List<u32>)->List<u32> {
    var priority:Buffer<u32>=buffer_fill(1024,0);
    for i in 0..1024 {priority=priority.set(order.at_or(i,0),i);}
    return priority.freeze();
}
fn initial(order:List<u32>,taps:List<Tap>,tie:List<u32>)->Field {
    var field:Field=blank();
    for i in 0..133 {field=toggle(field,taps,order.at_or(i,0),true);}
    let result=repeat_until(2048,Relax{field:field,done:false},fn(r)=>r.done,fn(i)=>fn(r)=>relax(r,taps,tie));
    return result.field;
}
record Ranked {field:Field,out:Buffer<u32>,}
fn bottom(start:Field,taps:List<Tap>,tie:List<u32>)->Ranked {
    var bits:Buffer<Bool>=Buffer.empty();
    for i in 0..1024 {bits=bits.push(start.on.at_or(i,false));}
    var lower:Field=start;
    var out:Buffer<u32>=buffer_fill(1024,0);
    for i in 0..133 {
        let a=extreme(lower,tie,true);
        out=out.set(a.at,132-i);
        lower=toggle(a.field,taps,a.at,false);
    }
    return Ranked{field:rebuild(bits.freeze(),taps,false),out:out};
}
fn center(state:Ranked,taps:List<Tap>,tie:List<u32>)->Ranked {
    var middle:Field=state.field;
    var out:Buffer<u32>=state.out;
    for i in 133..512 {
        let a=extreme(middle,tie,false);
        out=out.set(a.at,i);
        middle=toggle(a.field,taps,a.at,true);
    }
    return Ranked{field:rebuild(middle.on.freeze(),taps,true),out:out};
}
fn top(state:Ranked,taps:List<Tap>,tie:List<u32>)->List<u32> {
    var high:Field=state.field;
    var out:Buffer<u32>=state.out;
    for i in 512..1024 {
        let a=extreme(high,tie,true);
        out=out.set(a.at,i);
        high=toggle(a.field,taps,a.at,false);
    }
    return out.freeze();
}

pub fn ranks(seed:u32)->List<u32> {
    let order=shuffle(seed);let taps=kernel();let tie=priority_order(order);
    let field=initial(order,taps,tie);
    let lower=bottom(field,taps,tie);
    return top(center(lower,taps,tie),taps,tie);
}
