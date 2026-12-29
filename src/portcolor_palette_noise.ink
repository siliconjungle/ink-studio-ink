module Studio.PaletteNoise;
import "portcolor_noise.ink" as blue;
import "js_math.ink" as m;
import "js_number.ink" as n;

// PixelLook always requests the canonical 32x32 tile. Keep mutable buffers
// for the field and tie priorities so scanning every cell after each change
// does not carry an immutable 1024-element list through each iteration.
record Search {field:blue.Field,tie:Buffer<u32>,at:u32,done:Bool,}
fn extreme(s:Search,cluster:Bool)->Search {
    var at:u32=0;
    var best:f64= -1e12f64;
    for i in 0..1024 {
        if s.field.on.at_or(i,false)==cluster {
            let heat=s.field.heat.at_or(i,0f64);
            let value=if cluster {heat} else {-heat};
            if value>best+1e-11f64 || (m.abs(value-best)<=1e-11f64 && s.tie.at_or(i,0)<s.tie.at_or(at,0)) {
                best=value;
                at=i;
            }
        }
    }
    return Search{field:s.field,tie:s.tie,at:at,done:false};
}
fn relax(s:Search,g:blue.Grid)->Search {
    let from=extreme(s,true);
    let reduced=blue.toggle(from.field,g,from.at,false);
    let to=extreme(Search{field:reduced,tie:from.tie,at:0,done:false},false);
    let stop=from.at==to.at || to.field.heat.at_or(from.at,0f64)-to.field.heat.at_or(to.at,0f64)<1e-11f64;
    let next=blue.toggle(to.field,g,if stop {from.at} else {to.at},true);
    return Search{field:next,tie:to.tie,at:0,done:stop};
}
record Ranked {s:Search,out:Buffer<u32>,}
fn step(r:Ranked,g:blue.Grid,i:u32,remove:Bool)->Ranked {
    let peak=extreme(r.s,remove);
    let next=blue.toggle(peak.field,g,peak.at,!remove);
    return Ranked{s:Search{field:next,tie:peak.tie,at:0,done:false},out:r.out.set(peak.at,i)};
}
fn restore(out:Buffer<u32>,tie:Buffer<u32>,g:blue.Grid,bits:List<Bool>,invert:Bool)->Ranked {
    var field:blue.Field=blue.blank(1024);
    var i:u32=0;
    for bit in bits {
        if bit!=invert {field=blue.toggle(field,g,i,true);}
        i=i+1;
    }
    return Ranked{s:Search{field:field,tie:tie,at:0,done:false},out:out};
}
pub fn ranks(seed:f64)->List<u32> {
    let g=blue.Grid{width:32,height:32,size:1024,half:512,first:133,cells:[],
        taps:blue.kernel(32f64,32f64,1.4f64)};
    let order=blue.shuffle(n.uint32(seed),g.size);
    var tie:Buffer<u32>=buffer_fill(g.size,0);
    var first:blue.Field=blue.blank(g.size);
    var pos:u32=0;
    for at in order {
        tie=tie.set(at,pos);
        if pos<g.first {first=blue.toggle(first,g,at,true);}
        pos=pos+1;
    }
    let start=Search{field:first,tie:tie,at:0,done:false};
    let proto=repeat_until(2048,start,fn(s)=>s.done,fn(i)=>fn(s)=>relax(s,g));
    var bits:Buffer<Bool>=Buffer.empty();
    for i in 0..1024 {bits=bits.push(proto.field.on.at_or(i,false));}
    let init=Ranked{s:proto,out:buffer_fill(g.size,0)};
    let low=repeat_until(g.first,init,fn(r)=>false,fn(i)=>fn(r)=>step(r,g,g.first-1-i,true));
    let reset=restore(low.out,low.s.tie,g,bits.freeze(),false);
    let mid=repeat_until(g.half-g.first,reset,fn(r)=>false,fn(i)=>fn(r)=>step(r,g,g.first+i,false));
    let inverse=mid.s.field.on.freeze();
    let rest=restore(mid.out,mid.s.tie,g,inverse,true);
    let high=repeat_until(g.size-g.half,rest,fn(r)=>false,fn(i)=>fn(r)=>step(r,g,g.half+i,true));
    return high.out.freeze();
}
