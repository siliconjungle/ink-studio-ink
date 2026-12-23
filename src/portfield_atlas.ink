module StudioPortfieldAtlas;
import "js_math.ink" as m;
import "js_number.ink" as n;

record Position {x:u32,y:u32,}
// Each candidate spans a suffix and a prefix of width-sized blocks.
// Sweep backwards to resolve equal heights in favor of the leftmost column.
pub fn placement(rows:List<u32>,width:u32)->Position {
    let count=length(rows);
    var prefix:Buffer<u32>=Buffer.empty();
    var highest:u32=0;
    var i:u32=0;
    for h in rows {
        if rem_or(i,width,0)==0 || h>highest {highest=h;}
        prefix=prefix.push(highest);
        i=i+1;
    }
    var best:Position=Position{x:0,y:4294967295};
    var suffix:u32=0;
    for unused in rows {
        i=i-1;
        let h=rows.at_or(i,0);
        if rem_or(i+1,width,0)==0 || h>suffix {suffix=h;}
        if i+width<=count {
            let end=prefix.at_or(i+width-1,0);
            let y=if suffix>end {suffix} else {end};
            if y<=best.y {best=Position{x:i,y:y};}
        }
    }
    return best;
}
pub fn bytes(w:f64,h:f64,planes:f64)->f64 {return m.min(16e6f64,w*h*planes)*4f64;}
pub fn inset(x:f64,step:f64,w:f64)->f64 {return x+m.min(w-1f64,m.max(0f64,step));}
pub fn valid(index:f64,count:f64)->Bool {return index>=0f64 && index<count;}
pub fn frame(time:f64,fps:f64,start:f64,end:f64,loop:Bool)->f64 {
    let tick=m.max(0f64,floor(time*fps+1e-8f64));
    let size=end-start;
    return start+(if loop {n.remainder(tick,size)} else {m.min(size-1f64,tick)});
}
pub fn alpha(x:f64,k:f64)->f64 {return n.round(x*k)/255f64;}
pub fn blend(x:f64,y:f64,a:f64)->f64 {return y*a+x*(1f64-a);}
pub fn straight(x:f64,a:f64)->f64 {return n.round(x/a);}
pub fn opacity(a:f64)->f64 {return n.round(a*255f64);}
