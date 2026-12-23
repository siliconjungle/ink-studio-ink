module StudioTilePaint;
import "js_number.ink" as n;
import "js_math.ink" as m;
import "portpixel_rows.ink" as rows;
record Grid { w:u32,h:u32,tw:u32,th:u32,cols:u32,rows:u32, }
pub fn grid(w:u32,h:u32,tw:u32,th:u32)->Grid {
    return Grid{w:w,h:h,tw:tw,th:th,cols:quot_or(w+tw-1,tw,0),rows:quot_or(h+th-1,th,0)};
}
pub fn index(g:Grid,x:u32,y:u32)->u32 { return y*g.cols+x; }
pub fn cells(g:Grid,ids:List<u32>)->List<List<u32>> {
    return ids.sort().map(fn(i)=>[rem_or(i,g.cols,0),quot_or(i,g.cols,0)]);
}
pub fn palette(colors:List<List<f64>>)->List<List<u32>> {
    return colors.map(fn(rgb)=>rgb.map(fn(v)=>rows.byte(v*255f64)).concat([255]));
}
fn ticks(count:u32)->List<u32> { let zero:u32=0; return buffer_fill(count,zero).freeze(); }
record Area { x:f64,y:f64,w:f64,h:f64,threshold:f64, }
fn covered(a:Area,samples:List<f64>,x:u32,y:u32,w:u32,h:u32)->Bool {
    if length(samples)==0 { return true; }
    let start=n.uint32((f64_from_u32(y)-a.y)*a.w+f64_from_u32(x)-a.x);
    return repeat_until(w*h,false,fn(hit)=>hit,fn(i)=>fn(hit)=>
        samples.at_or(start+quot_or(i,w,0)*n.uint32(a.w)+rem_or(i,w,0),0f64)>=a.threshold);
}
fn low(a:u32,b:u32)->u32 { return if a<b { a } else { b }; }
fn high(a:u32,b:u32)->u32 { return if a>b { a } else { b }; }
pub fn hit(g:Grid,a:Area,samples:List<f64>)->List<u32> {
    if a.x>=f64_from_u32(g.w) || a.y>=f64_from_u32(g.h) || a.x+a.w<=0f64 || a.y+a.h<=0f64 { return []; }
    let l=n.uint32(m.max(0f64,a.x));
    let t=n.uint32(m.max(0f64,a.y));
    let r=n.uint32(m.min(f64_from_u32(g.w),a.x+a.w));
    let b=n.uint32(m.min(f64_from_u32(g.h),a.y+a.h));
    let left=quot_or(l,g.tw,0);
    let top=quot_or(t,g.th,0);
    let cols=quot_or(r-1,g.tw,0)+1-left;
    let count=cols*(quot_or(b-1,g.th,0)+1-top);
    var out:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for tick in ticks(count) {
        let col=left+rem_or(i,cols,0);
        let row=top+quot_or(i,cols,0);
        let x=high(l,col*g.tw);
        let y=high(t,row*g.th);
        if covered(a,samples,x,y,low(r,(col+1)*g.tw)-x,low(b,(row+1)*g.th)-y) { out=out.push(index(g,col,row)); }
        i=i+1;
    }
    return out.freeze();
}
record Paint { ink:u32,paper:u32,priority:f64, }
record Cell { id:u32,paint:Paint, }
record Write { ids:List<u32>,paint:Paint, }
record Winners { indices:List<u32>,inks:List<u32>,papers:List<u32>, }
fn mix(a:Paint,b:Paint)->Paint {
    return Paint{ink:if b.ink==0 { a.ink } else { b.ink },paper:if b.paper==0 { a.paper } else { b.paper },priority:b.priority};
}
pub fn resolve(g:Grid,base:Paint,map:List<Cell>,writes:List<Write>)->Winners {
    let count=g.cols*g.rows;
    var painted:Buffer<Paint>=buffer_fill(count,base);
    for cell in map { painted=painted.set(cell.id,cell.paint); }
    let source=painted.freeze();
    var current:Buffer<Paint>=buffer(source);
    var winners:Buffer<u32>=buffer_fill(count,0);
    var i:u32=1;
    for write in writes {
        for id in write.ids {
            if write.paint.priority>=current.at_or(id,base).priority {
                current=current.set(id,mix(source.at_or(id,base),write.paint));
                winners=winners.set(id,i);
            }
        }
        i=i+1;
    }
    let result=current.freeze();
    return Winners{indices:winners.freeze(),inks:result.map(fn(a)=>a.ink),papers:result.map(fn(a)=>a.paper)};
}
pub fn render(g:Grid,start:u32,data:List<u32>,inks:List<u32>,papers:List<u32>,colors:List<List<u32>>)->List<u32> {
    var out:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for bit in data {
        let col=quot_or(rem_or(i,g.w,0),g.tw,0);
        let row=quot_or(start+quot_or(i,g.w,0),g.th,0)-quot_or(start,g.th,0);
        let id=index(g,col,row);
        let slot=if bit==1 { inks.at_or(id,0) } else { papers.at_or(id,0) };
        let value=colors.at_or(slot,[]);
        for c in 0..4 { out=out.push(value.at_or(c,0)); }
        i=i+1;
    }
    return out.freeze();
}
