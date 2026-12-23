module StudioPortPixelStairs;
import "pixel_mask.ink" as m;
record Image { w:u32,h:u32,colors:List<i32>,light:List<f64>,bg:List<u32>,owners:List<u32>,craft:Bool, }
record Axis { rows:u32,cols:u32,across:Bool,positive:Bool, }
record Run { first:u32,last:u32,row:u32,color:i32, }
record Lines { runs:List<Run>,starts:List<u32>,ends:List<u32>, }
record Tally { steps:u32,jagged:u32,mask:Buffer<u32>, }
record Output { steps:u32,jagged:u32,mask:List<u32>, }
fn index(a:Axis,row:u32,col:u32)->u32 { return if a.across { row*a.cols+col } else { col*a.rows+row }; }
fn edge(s:Image,a:Axis,row:u32,col:u32)->Bool {
    if col>=a.cols { return false; }
    let i=index(a,row,col);
    if s.bg.at_or(i,1)!=0 { return false; }
    if (a.positive && row+1==a.rows) || (!a.positive && row==0) { return true; }
    let j=index(a,if a.positive { row+1 } else { row-1 },col);
    return (s.craft && s.bg.at_or(j,1)!=0) || s.colors.at_or(i,0)!=s.colors.at_or(j,0);
}
fn lines(s:Image,a:Axis)->Lines {
    var runs:Buffer<Run>=Buffer.empty();
    var starts:Buffer<u32>=buffer_fill(length(s.bg),4294967295);
    var ends:Buffer<u32>=buffer_fill(length(s.bg),4294967295);
    var first:u32=a.cols;
    var pos:u32=0;
    for tick in s.bg {
        let row=quot_or(pos,a.cols,0);
        let col=rem_or(pos,a.cols,0);
        if edge(s,a,row,col) {
            if first==a.cols { first=col; }
            let color=s.colors.at_or(index(a,row,first),0);
            if !edge(s,a,row,col+1) || (s.craft && color!=s.colors.at_or(index(a,row,col+1),0)) {
                starts=starts.set(row*a.cols+first,runs.len());
                ends=ends.set(pos,runs.len());
                runs=runs.push(Run{first:first,last:col,row:row,color:color});
                first=a.cols;
            }
        }
        pos=pos+1;
    }
    return Lines{runs:runs.freeze(),starts:starts.freeze(),ends:ends.freeze()};
}
fn link(lines0:Lines,a:Axis,r:Run)->u32 {
    let base=(r.row+1)*a.cols;
    let size=length(lines0.runs);
    let left=if r.first>0 { lines0.ends.at_or(base+r.first-1,size) } else { size };
    if left<size && lines0.runs.at_or(left,r).color==r.color { return left; }
    let right=if r.last+1<a.cols { lines0.starts.at_or(base+r.last+1,size) } else { size };
    return if right<size && lines0.runs.at_or(right,r).color==r.color { right } else { size };
}
fn mark(a:Axis,r:Run,data:Buffer<u32>)->Buffer<u32> {
    return repeat_until(r.last-r.first+1,data,fn(out)=>false,fn(i)=>fn(out)=>out.set(index(a,r.row,r.first+i),1));
}
fn fallback()->Run { return Run{first:0,last:0,row:0,color:0}; }
fn walk(a:Axis,runs:List<Run>,next:List<u32>,i:u32,t:Tally)->Tally {
    let j=next.at_or(i,length(runs));
    if j>=length(runs) || next.at_or(j,length(runs))>=length(runs) { return t; }
    let r0=runs.at_or(i,fallback());
    let r1=runs.at_or(j,fallback());
    let diff=m.difference(r0.last-r0.first,r1.last-r1.first);
    if diff<2 { return Tally{..t,steps:t.steps+1}; }
    return Tally{steps:t.steps+1,jagged:t.jagged+1,mask:mark(a,r1,t.mask)};
}
record Chain { pos:u32,tally:Tally, }
fn assess(a:Axis,runs:List<Run>,next:List<u32>,prev:List<Bool>,t:Tally)->Tally {
    var out:Tally=t;
    var i:u32=0;
    for j in next {
        if !prev.at_or(i,true) && j<length(runs) {
            let seed=Chain{pos:j,tally:out};
            let chain=repeat_until(a.rows,seed,fn(c)=>c.pos>=length(runs),fn(k)=>fn(c)=>
                Chain{pos:next.at_or(c.pos,length(runs)),tally:walk(a,runs,next,c.pos,c.tally)});
            out=chain.tally;
        }
        i=i+1;
    }
    return out;
}
fn pass(s:Image,across:Bool,positive:Bool,t:Tally)->Tally {
    let a=Axis{rows:if across { s.h } else { s.w },cols:if across { s.w } else { s.h },across:across,positive:positive};
    let rows=lines(s,a);
    let count=length(rows.runs);
    var next:Buffer<u32>=Buffer.empty();
    var prev:Buffer<Bool>=buffer_fill(count,false);
    let ticks:Buffer<u32>=buffer_fill(count,0);
    var i:u32=0;
    for tick in ticks.freeze() {
        let j=link(rows,a,rows.runs.at_or(i,fallback()));
        if j<count { prev=prev.set(j,true); }
        next=next.push(j);
        i=i+1;
    }
    return assess(a,rows.runs,next.freeze(),prev.freeze(),t);
}
pub fn stairs(s:Image)->Output {
    let initial=Tally{steps:0,jagged:0,mask:buffer_fill(length(s.bg),0)};
    let a=pass(s,true,true,initial);
    let b=pass(s,true,false,a);
    let c=pass(s,false,true,b);
    let d=pass(s,false,false,c);
    return Output{steps:d.steps,jagged:d.jagged,mask:d.mask.freeze()};
}
