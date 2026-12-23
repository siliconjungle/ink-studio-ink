module StudioMediaLocked;
import "portmedia_core.ink" as core;
import "js_math.ink" as m;
import "js_number.ink" as n;
record Window {first:f64,last:f64,start:f64,end:f64,}
record Span {index:u32,left:f64,right:f64,start:f64,end:f64,edge:f64,active:Bool,}
record Plan {rows:List<Span>,changed:f64,preserved:f64,}
pub fn plan(windows:List<Window>,first:f64,last:f64,start:f64,end:f64,frames:f64,fade:f64,rate:f64)->Plan {
    var out:Buffer<Span>=Buffer.empty();
    var changed:f64=0f64;
    var index:u32=0;
    for row in windows {
        if row.last>first && row.first<last {
            let left=m.max(first,row.first);
            let right=m.min(last,row.last);
            let a=m.max(start,row.start);
            let b=m.min(end,row.end);
            let active=right>left && b>a;
            let edge=m.min(n.round(fade*rate),floor((row.last-row.first-1f64)/2f64));
            out=out.push(Span{index:index,left:left,right:right,start:a,end:b,edge:edge,active:active});
            if active {changed=changed+right-left;}
        }
        index=index+1;
    }
    return Plan{rows:out.freeze(),changed:changed,preserved:frames-changed};
}
record Slice {i:f64,j:f64,size:f64,weights:List<f64>,}
pub fn block(row:Span,window:Window,first:f64,offset:f64,at:f64)->Slice {
    let size=m.min(8192f64,row.right-at);
    var out:Buffer<f64>=Buffer.empty();
    for index in core.indices(core.idx(size)) {
        let frame=at+f64_from_u32(index);
        let weight=if row.edge==0f64 {1f64} else {m.min(1f64,m.min((frame-window.first)/row.edge,(window.last-1f64-frame)/row.edge))};
        out=out.push(weight);
    }
    return Slice{i:(at-first)*2f64,j:(at-offset)*2f64,size:size,weights:out.freeze()};
}
pub fn blend(a:List<f64>,b:List<f64>,weights:List<f64>)->List<f64> {
    return a.map_indexed(fn(i)=>fn(x)=>x+(b.at_or(i,0f64)-x)*weights.at_or(wrapping_shr(i,1),0f64));
}
pub fn clipped(samples:List<f64>)->u32 {
    var count:u32=0;
    for i in core.indices(wrapping_shr(length(samples),1)) {
        if m.max(m.abs(samples.at_or(i*2,0f64)),m.abs(samples.at_or(i*2+1,0f64)))>1f64 {count=count+1;}
    }
    return count;
}
