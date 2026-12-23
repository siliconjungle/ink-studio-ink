module StudioPortfieldBudget;
import "js_number.ink" as n;
import "js_math.ink" as m;
record Entry {priority:f64,top:u32,bottom:u32,index:u32,}
record Span {first:u32,last:u32,}
record Row {index:u32,drops:List<Span>,}
record Plan {phase:f64,used:List<u32>,counts:List<u32>,rows:List<Row>,}
pub fn tick(time:f64,fps:f64)->f64 {return floor(time*fps+1e-9f64);}
pub fn clamp(y:f64,height:f64)->f64 {return m.max(0f64,m.min(height,y));}
fn ids(size:u32)->List<u32> {return buffer_fill(size,0).freeze().map_indexed(fn(i)=>fn(v)=>i);}
fn order(entries:List<Entry>,phase:f64)->List<Entry> {
    var sorted:Buffer<Entry>=buffer_fill(length(entries),Entry{priority:0f64,top:0,bottom:0,index:0});
    for e in entries {
        var higher:u32=0;
        var size:u32=0;
        var rank:u32=0;
        for other in entries {
            if other.priority>e.priority {higher=higher+1;}
            if other.priority==e.priority {
                size=size+1;
                if other.index<e.index {rank=rank+1;}
            }
        }
        let count=f64_from_u32(size);
        let offset=n.uint32(n.remainder(n.remainder(phase,count)+count,count));
        sorted=sorted.set(higher+rem_or(rank+size-offset,size,0),e);
    }
    return sorted.freeze();
}
pub fn plan(entries:List<Entry>,height:u32,limit:u32,time:f64,hold:f64,rotate:Bool)->Plan {
    let phase=if rotate {floor(time/hold)} else {0f64};
    var used:Buffer<u32>=buffer_fill(height,0);
    var counts:Buffer<u32>=buffer_fill(height,0);
    var rows:Buffer<Row>=Buffer.empty();
    for e in order(entries,phase) {
        var drops:Buffer<Span>=Buffer.empty();
        var start:u32=height;
        for i in ids(e.bottom-e.top) {
            let y=e.top+i;
            let count=used.at_or(y,0);
            if count<limit {
                used=used.set(y,count+1);
                if start<height {drops=drops.push(Span{first:start,last:y});start=height;}
            } else {
                let dropped=counts.at_or(y,0);
                counts=counts.set(y,dropped+1);
                if start==height {start=y;}
            }
        }
        if start<height {drops=drops.push(Span{first:start,last:e.bottom});}
        rows=rows.push(Row{index:e.index,drops:drops.freeze()});
    }
    return Plan{phase:phase,used:used.freeze(),counts:counts.freeze(),rows:rows.freeze()};
}
