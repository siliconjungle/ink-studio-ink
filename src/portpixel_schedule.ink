module StudioPortPixelSchedule;
import "portpixel_address.ink" as a;
import "portpixel_indexed.ink" as p;
import "js_number.ink" as n;
record Cycle { indices:List<u32>,period:f64,direction:String,phase:f64, }
record Write { slot:u32,color:List<u32>, }
record Edit { row:u32,writes:List<Write>, }
pub fn cycle(base:List<List<u32>>,cycles:List<Cycle>,time:f64)->List<List<u32>> {
    var result:Buffer<List<u32>>=buffer(base);
    for group in cycles {
        let count=f64_from_u32(length(group.indices));
        let shift=p.offset(time,group.period,group.phase,count,group.direction=="forward");
        var i:f64=0f64;
        for slot in group.indices {
            let donor=group.indices.at_or(n.uint32(p.donor(i,shift,count)),0);
            result=result.set(slot,base.at_or(donor,[]));
            i=i+1f64;
        }
    }
    return result.freeze();
}
pub fn banks(base:List<List<u32>>,changes:List<Edit>,height:u32)->List<List<List<u32>>> {
    let ticks:Buffer<u32>=buffer_fill(height,0);
    var y:u32=0;
    var index:u32=0;
    var active:List<List<u32>>=base;
    var result:Buffer<List<List<u32>>>=Buffer.empty();
    for tick in ticks.freeze() {
        let edit=changes.at_or(index,Edit{row:height,writes:[]});
        if edit.row==y {
            if length(edit.writes)>0 {
                let initial=buffer(active);
                active=foldl(edit.writes,initial,fn(w)=>fn(out)=>out.set(w.slot,w.color)).freeze();
            }
            index=index+1;
        }
        result=result.push(active);
        y=y+1;
    }
    return result.freeze();
}
record Format { width:f64,height:f64,w:f64,h:f64,wrap:Bool, }
fn location(s:Format,row:a.Row,x:f64,sy:f64)->f64 {
    let u=floor(x/row.sx)*row.sx+row.x;
    let sx=if s.wrap { n.remainder(n.remainder(u,s.width)+s.width,s.width) } else { u };
    if sx<0f64 || sx>=s.width || sy<0f64 || sy>=s.height { return -1f64; }
    return floor((sy+0.5f64)*s.h/s.height)*s.w+floor((sx+0.5f64)*s.w/s.width);
}
pub fn addresses(s:Format,row:a.Row,y:f64)->List<f64> {
    let v=row.anchor+floor((y-row.anchor)/row.sy)*row.sy+row.y;
    let sy=if s.wrap { n.remainder(n.remainder(v,s.height)+s.height,s.height) } else { v };
    let ticks:Buffer<u32>=buffer_fill(n.uint32(s.width),0);
    return ticks.freeze().map_indexed(fn(i)=>fn(tick)=>location(s,row,f64_from_u32(i),sy));
}
pub fn resolve(indices:List<i32>,coverage:List<u32>,palette:List<List<u32>>)->List<u32> {
    var data:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for slot in indices {
        let color=palette.at_or(n.uint32(f64_from_i32(slot)),[]);
        let alpha=if slot<0 { 0 } else {
            n.uint32(n.round(f64_from_u32(color.at_or(3,255))*f64_from_u32(coverage.at_or(i,255))/255f64)) };
        data=data.push(if alpha==0 { 0 } else { color.at_or(0,0) });
        data=data.push(if alpha==0 { 0 } else { color.at_or(1,0) });
        data=data.push(if alpha==0 { 0 } else { color.at_or(2,0) }).push(alpha);
        i=i+1;
    }
    return data.freeze();
}
