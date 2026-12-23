module StudioPixelBlocks;
import "portpixel_raised.ink" as k;
import "js_number.ink" as n;
record Plan { dst:u32,src:u32,rows:u32,cols:u32,visits:u32,bytes:Bool, }
pub fn place(rect:List<f64>,from:List<f64>,width:f64,height:f64,dw:f64,dh:f64,visits:u32,bytes:Bool,donor:Bool)->Plan {
    let bounds=k.clipBlock(rect.at_or(0,0f64),rect.at_or(1,0f64),rect.at_or(2,0f64),rect.at_or(3,0f64),
        from.at_or(0,0f64),from.at_or(1,0f64),width,height,dw,dh);
    let x=bounds.at_or(2,0f64);
    let y=bounds.at_or(4,0f64);
    let w=bounds.at_or(3,0f64)-x;
    let h=bounds.at_or(5,0f64)-y;
    if w<=0f64 || h<=0f64 { return Plan{dst:0,src:0,rows:0,cols:0,visits:visits,bytes:bytes}; }
    return Plan{dst:n.uint32(y*width+x),src:n.uint32((y+bounds.at_or(1,0f64))*dw+x+bounds.at_or(0,0f64)),
        rows:n.uint32(h),cols:n.uint32(w),visits:visits+n.uint32(w*h),bytes:bytes && donor};
}
record Row { dst:u32,src:u32,cols:u32, }
pub fn rows(p:Plan,width:u32,dw:u32)->List<Row> {
    let ticks:Buffer<u32>=buffer_fill(p.rows,0);
    return ticks.freeze().map_indexed(fn(i)=>fn(v)=>Row{dst:p.dst+i*width,src:p.src+i*dw,cols:p.cols});
}
record Span { a:u32,b:u32,dst:u32,start:u32,end:u32, }
fn span(row:Row,c:u32,i:u32,j:u32)->Span {
    return Span{a:(row.src+i)*c,b:(row.src+j)*c,dst:(row.dst+i)*c,start:row.dst+i,end:row.dst+j};
}
pub fn spans(row:Row,c:u32,gate:List<f64>,threshold:f64)->List<Span> {
    if length(gate)==0 { return [span(row,c,0,row.cols)]; }
    var start:u32=0;
    var i:u32=0;
    var output:Buffer<Span>=Buffer.empty();
    for v in gate {
        if v<threshold {
            if start<i { output=output.push(span(row,c,start,i)); }
            start=i+1;
        }
        i=i+1;
    }
    if start<i { output=output.push(span(row,c,start,i)); }
    return output.freeze();
}
