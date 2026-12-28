module StudioColorDitherTile;
import "js_math.ink" as m;

import "js_number.ink" as n;

// Toroidal void-and-cluster ranking. Validate the grid before multiplying dimensions or allocating taps.
fn product(a:u32,b:u32)->u32 {return word_narrow_u64_to_u32(word_widen_u32_to_u64(a)*word_widen_u32_to_u64(b));}
pub fn plus(a:u32,b:u32)->u32 {return word_narrow_u64_to_u32(word_widen_u32_to_u64(a)+word_widen_u32_to_u64(b));}
fn seed_value(seed:u32)->u32 {
    let label:List<u32>=[118,111,105,100,45,97,110,100,45,99,108,117,115,116,101,114];
    return seeded(seed,label);
}
pub fn seeded(seed:u32,label:List<u32>)->u32 {
    var h:u32=seed;
    for c in label {h=product(h^c,16777619);}
    return if h==0 {1} else {h};
}
pub fn dice(a:u32)->f64 {
    let t=product(a^wrapping_shr(a,15),1|a);
    let v=plus(t,product(t^wrapping_shr(t,7),61|t))^t;
    return f64_from_u32(v^wrapping_shr(v,14))/4294967296f64;
}
fn integer(x:f64)->u32 {return u32_from_f64(x).fold(fn(y)=>y,fn(unit)=>0);}
fn indices(count:u32)->List<u32> {
    return buffer_fill(count,0).freeze().map_indexed(fn(i)=>fn(x)=>i);
}
fn shuffle(seed:u32,size:u32)->List<u32> {
    var order:Buffer<u32>=buffer(indices(size));
    var state:u32=seed_value(seed);
    for i in indices(size-1) {
        state=plus(state,0x6d2b79f5);
        let j=i+integer(floor(dice(state)*f64_from_u32(size-i)));
        let a=order.at_or(i,0);let b=order.at_or(j,0);
        order=order.set(i,b);
        order=order.set(j,a);
    }
    return order.freeze();
}
record Tap {dx:u32,dy:u32,weight:f64,}
record Grid {width:u32,height:u32,size:u32,half:u32,first:u32,cells:List<u32>,taps:List<Tap>,}
fn kernel(w:f64,h:f64,sigma:f64)->List<Tap> {
    let radius=ceil(3f64*sigma);
    let left=m.min(radius,floor(w/2f64));let top=m.min(radius,floor(h/2f64));
    let xs=indices(integer(left+m.min(radius,floor((w-1f64)/2f64))+1f64));
    let ys=indices(integer(top+m.min(radius,floor((h-1f64)/2f64))+1f64));
    var taps:Buffer<Tap>=Buffer.empty();
    for j in ys {
        for i in xs {
            let x=f64_from_u32(i)-left;let y=f64_from_u32(j)-top;
            let d=x*x+y*y;
            if d<=radius*radius {
                taps=taps.push(Tap{dx:integer(w+x),dy:integer(h+y),weight:m.exp(-d/(2f64*sigma*sigma))});
            }
        }
    }
    return taps.freeze();
}
fn wrap(x:u32,span:u32)->u32 {
    return if x>=span+span {x-span-span} else {if x>=span {x-span} else {x}};
}
record Field {heat:Buffer<f64>,on:Buffer<Bool>,}
fn blank(size:u32)->Field {return Field{heat:buffer_fill(size,0f64),on:buffer_fill(size,false)};}
fn toggle(state:Field,g:Grid,at:u32,enable:Bool)->Field {
    let y=integer(floor(f64_from_u32(at)/f64_from_u32(g.width)));
    let x=at-y*g.width;
    var heat:Buffer<f64>=state.heat;
    for t in g.taps {
        let p=wrap(y+t.dy,g.height)*g.width+wrap(x+t.dx,g.width);
        let old=heat.at_or(p,0f64);
        heat=heat.set(p,if enable {old+t.weight} else {old-t.weight});
    }
    return Field{heat:heat,on:state.on.set(at,enable)};
}
record Choice {field:Field,at:u32,}
fn extreme(state:Field,priority:List<u32>,cluster:Bool,g:Grid)->Choice {
    var selected:u32=0;var best:f64= -1e12f64;
    for i in g.cells {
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
record Relax {field:Field,done:Bool,steps:u32,}
fn relax(r:Relax,g:Grid,priority:List<u32>)->Relax {
    let a=extreme(r.field,priority,true,g);
    let removed=toggle(a.field,g,a.at,false);
    let b=extreme(removed,priority,false,g);
    let stop=a.at==b.at||b.field.heat.at_or(a.at,0f64)-b.field.heat.at_or(b.at,0f64)<1e-11f64;
    return Relax{done:stop,steps:r.steps+1,field:toggle(b.field,g,if stop {a.at} else {b.at},true)};
}
fn rebuild(bits:List<Bool>,g:Grid,invert:Bool)->Field {
    var field:Field=blank(g.size);
    for i in g.cells {
        if bits.at_or(i,false)!=invert {field=toggle(field,g,i,true);}
    }
    return field;
}
fn priority_order(order:List<u32>,g:Grid)->List<u32> {
    var priority:Buffer<u32>=buffer_fill(g.size,0);
    for i in g.cells {priority=priority.set(order.at_or(i,0),i);}
    return priority.freeze();
}
fn initial(order:List<u32>,g:Grid,tie:List<u32>,limit:u32)->Relax {
    var field:Field=blank(g.size);
    for i in indices(g.first) {field=toggle(field,g,order.at_or(i,0),true);}
    let start=Relax{field:field,done:false,steps:0};
    return repeat_until(50000,start,fn(r)=>r.done||r.steps>=limit,fn(i)=>fn(r)=>relax(r,g,tie));
}
record Ranked {field:Field,out:Buffer<u32>,}
fn bottom(start:Field,g:Grid,tie:List<u32>)->Ranked {
    var bits:Buffer<Bool>=Buffer.empty();
    for i in g.cells {bits=bits.push(start.on.at_or(i,false));}
    var lower:Field=start;
    var out:Buffer<u32>=buffer_fill(g.size,0);
    for i in indices(g.first) {
        let a=extreme(lower,tie,true,g);
        out=out.set(a.at,g.first-1-i);
        lower=toggle(a.field,g,a.at,false);
    }
    return Ranked{field:rebuild(bits.freeze(),g,false),out:out};
}
fn center(state:Ranked,g:Grid,tie:List<u32>)->Ranked {
    var middle:Field=state.field;
    var out:Buffer<u32>=state.out;
    for k in indices(g.half-g.first) {
        let i=k+g.first;
        let a=extreme(middle,tie,false,g);
        out=out.set(a.at,i);
        middle=toggle(a.field,g,a.at,true);
    }
    return Ranked{field:rebuild(middle.on.freeze(),g,true),out:out};
}
fn top(state:Ranked,g:Grid,tie:List<u32>)->List<u32> {
    var high:Field=state.field;
    var out:Buffer<u32>=state.out;
    for k in indices(g.size-g.half) {
        let i=k+g.half;
        let a=extreme(high,tie,true,g);
        out=out.set(a.at,i);
        high=toggle(a.field,g,a.at,false);
    }
    return out.freeze();
}

record Tile {width:u32,height:u32,ranks:List<u32>,swaps:u32,converged:Bool,comparisons:u32,}
fn rank(g:Grid,seed:u32,limit:u32,mandatory:u32)->Tile {
    let order=shuffle(seed,g.size);let tie=priority_order(order,g);
    let result=initial(order,g,tie,limit);
    let lower=bottom(result.field,g,tie);
    let values=top(center(lower,g,tie),g,tie);
    let swaps=if result.done {result.steps-1} else {result.steps};
    let comparisons=mandatory+result.steps*2*(g.size+length(g.taps));
    return Tile{width:g.width,height:g.height,ranks:values,swaps:swaps,converged:result.done,comparisons:comparisons};
}
// KIT.procedural.materials.blueNoise (p73). Keep the signed safe
// integer until the procedural hash's unsigned conversion.
pub fn blueNoise(w:u32,h:u32,sigma:f64,density:f64,attempts:u32,seed:f64,budget:u32)->Result<Tile,String> {
    if !(w>=4 && w<=96 && h>=4 && h<=96 && sigma>=0.35f64 && sigma<=8f64 &&
        density>0f64 && density<0.5f64 && attempts<=50000 && budget>=1 && budget<=220000000 &&
        m.abs(seed)<=9007199254740991f64 && floor(seed)==seed) {
        return Err("Blue-noise ranks need a bounded periodic grid, Gaussian width and seed");
    }
    let size=w*h;let half=wrapping_shr(size,1);
    let first=integer(m.min(f64_from_u32(half-1),m.max(1f64,n.round(f64_from_u32(size)*density))));
    let taps=kernel(f64_from_u32(w),f64_from_u32(h),sigma);
    let mandatory=size*size+(first*2+size+size-half)*length(taps);
    if mandatory>budget {return Err("Blue-noise ranks exceed their work budget");}
    let extra=floor(f64_from_u32(budget-mandatory)/f64_from_u32(2*(size+length(taps))));
    let limit=integer(m.min(f64_from_u32(attempts),extra));
    let g=Grid{width:w,height:h,size:size,half:half,first:first,cells:indices(size),taps:taps};
    return Ok(rank(g,n.uint32(seed),limit,mandatory));
}
// The packed renderer uses an empty tile to signal a rejected request.
pub fn tile(w:u32,h:u32,sigma:f64,density:f64,attempts:u32,seed:u32,budget:u32)->Tile {
    return blueNoise(w,h,sigma,density,attempts,f64_from_u32(seed),budget).fold(fn(t)=>t,
        fn(issue)=>Tile{width:0,height:0,ranks:[],swaps:0,converged:false,comparisons:0});
}
pub fn ranks(seed:u32)->List<u32> {return tile(32,32,1.4f64,0.13f64,2048,seed,105000000).ranks;}
fn modulo(x:f64,d:f64)->f64 {return n.remainder(n.remainder(floor(x),d)+d,d);}
pub fn pixel(x:f64,y:f64,w:f64,h:f64)->f64 {return modulo(y,h)*w+modulo(x,w);}
pub fn threshold(value:f64,w:f64,h:f64)->f64 {return (value+0.5f64)/(w*h);}
// p73 samples at the center of each rank. Wrap in double precision
// before narrowing the row-major address, including negative fractions.
pub fn sample(t:Tile,x:f64,y:f64)->Result<f64,String> {
    if !(m.abs(x)<=9007199254740991f64 && m.abs(y)<=9007199254740991f64) {
        return Err("Blue-noise coordinates must be finite");
    }
    if t.width<4 || t.width>96 || t.height<4 || t.height>96 || length(t.ranks)!=t.width*t.height {
        return Err("Invalid blue-noise tile");
    }
    let w=f64_from_u32(t.width);
    let h=f64_from_u32(t.height);
    let value=t.ranks.at_or(integer(pixel(x,y,w,h)),0);
    return Ok(threshold(f64_from_u32(value),w,h));
}
pub fn attempts(w:f64,h:f64)->f64 {return w*h*2f64;}
