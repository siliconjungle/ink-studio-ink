module StudioMouthCels;
import "js_math.ink" as m;

fn indices(n:u32)->List<u32> {return buffer_fill(n,0).freeze().map_indexed(fn(i)=>fn(unused)=>i);}
record Search {lo:u32,hi:u32,}
fn narrow(ends:List<u32>,point:f64,s:Search)->Search {
    let mid=quot_or(s.lo+s.hi,2,0);
    if f64_from_u32(ends.at_or(mid,0))<=point {return Search{lo:mid+1,hi:s.hi};}
    return Search{lo:s.lo,hi:mid};
}
pub fn lookup(ends:List<u32>,point:f64)->u32 {
    if point<0f64 {return length(ends);}
    let initial=Search{lo:0,hi:length(ends)};
    return repeat_until(32,initial,fn(s)=>s.lo>=s.hi,fn(i)=>fn(s)=>narrow(ends,point,s)).lo;
}
record Pose {start:f64,end:f64,pose:String,emphasis:Bool,}
pub fn pose(origin:f64,hop:f64,start:f64,end:f64,limit:f64,rest:String,override:String,binding:String,
    fallback:String,pause:Bool,acoustic:String,stress:String,db:f64,accentDb:f64,stretch:f64)->Pose {
    let general=if binding!="" {binding} else {fallback};
    let selected=if override!="" {override} else {general};
    let emphasis= !pause&&acoustic=="vowel"&&(stress=="primary"||db>=accentDb||(stretch>=1.58f64&&db>= -7f64));
    return Pose{start:origin+start*hop,end:m.min(limit,origin+end*hop),pose:if pause {rest} else {selected},emphasis:emphasis};
}
record Phone {fromSample:f64,toSample:f64,pose:String,shape:String,emphasis:Bool,}
record Span {start:u32,end:u32,}
record Schedule {winner:List<u32>,counts:List<u32>,}
fn phone(rows:List<Phone>,i:u32)->Phone {
    return rows.at_or(i,Phone{fromSample:0f64,toSample:0f64,pose:"",shape:"",emphasis:false});
}
fn consonant(row:Phone)->Bool {return row.shape=="seal"||row.shape=="teeth"||row.shape=="tongue";}
fn overlap(row:Phone,a:f64,b:f64)->f64 {return m.min(b,row.toSample)-m.max(a,row.fromSample);}
fn time(edges:List<u32>,i:u32)->f64 {return f64_from_u32(edges.at_or(i,0));}
fn span(edges:List<u32>,row:Phone)->Span {
    return Span{start:lookup(edges,row.fromSample)-1,end:lookup(edges,row.toSample-1f64)};
}
fn winner(rows:List<Phone>,rest:String,first:u32,last:u32,a:f64,b:f64)->u32 {
    var covered:f64=0f64;
    var best:f64=0f64;
    var selected:u32=length(rows);
    for j in indices(last-first) {
        let row=phone(rows,first+j);
        if row.pose!=rest {
            let duration=overlap(row,a,b);
            let weight=if consonant(row) {1.35f64} else {if row.emphasis {1.2f64} else {1f64}};
            covered=covered+duration;
            if weight*duration>best {best=weight*duration;selected=first+j;}
        }
    }
    if best>=m.max((b-a-covered)*0.76f64,(b-a)*0.21f64) {return selected;}
    return length(rows);
}
fn chooseFrames(rows:List<Phone>,edges:List<u32>,rest:String)->Schedule {
    let n=length(rows);
    var choices:Buffer<u32>=Buffer.empty();
    var counts:Buffer<u32>=buffer_fill(n+1,0);
    var first:u32=0;
    for frame in indices(length(edges)-1) {
        let a=time(edges,frame);
        let b=time(edges,frame+1);
        first=repeat_until(n-first,first,fn(i)=>i>=n||phone(rows,i).toSample>a,fn(j)=>fn(i)=>i+1);
        let last=repeat_until(n-first,first,fn(i)=>i>=n||phone(rows,i).fromSample>=b,fn(j)=>fn(i)=>i+1);
        let pick=winner(rows,rest,first,last,a,b);
        choices=choices.push(pick);
        let count=counts.at_or(pick,0);
        counts=counts.set(pick,count+1);
    }
    return Schedule{winner:choices.freeze(),counts:counts.freeze()};
}

record Selection {frame:u32,choices:Buffer<u32>,counts:Buffer<u32>,}
fn available(row:Phone,edges:List<u32>,n:u32,choices:Buffer<u32>,counts:Buffer<u32>)->Selection {
    let range=span(edges,row);
    var chosen:u32=length(edges);
    var best:f64=0f64;
    for j in indices(range.end-range.start) {
        let frame=range.start+j;
        let current=choices.at_or(frame,n);
        let a=time(edges,frame);
        let b=time(edges,frame+1);
        let portion=overlap(row,a,b)/(b-a);
        if current<n&&counts.at_or(current,0)>1&&portion>=0.3f64&&portion>=best {chosen=frame;best=portion;}
    }
    return Selection{frame:chosen,choices:choices,counts:counts};
}
fn preserve(rows:List<Phone>,edges:List<u32>,rest:String,initial:Schedule,priority:Bool)->Schedule {
    let n=length(rows);
    var counts:Buffer<u32>=buffer(initial.counts);
    var choices:Buffer<u32>=buffer(initial.winner);
    var i:u32=0;
    for row in rows {
        if (row.emphasis||consonant(row))==priority&&counts.at_or(i,0)==0&&row.pose!=rest {
            let selected=available(row,edges,n,choices,counts);
            choices=selected.choices;
            counts=selected.counts;
            let chosen=selected.frame;
            if chosen<length(edges) {
                let prior=choices.at_or(chosen,n);
                let remaining=counts.at_or(prior,1)-1;
                counts=counts.set(prior,remaining).set(i,1);
                choices=choices.set(chosen,i);
            }
        }
        i=i+1;
    }
    return Schedule{winner:choices.freeze(),counts:counts.freeze()};
}
record Hold {from:u32,to:u32,pose:String,phones:List<u32>,}
record Sheet {holds:List<Hold>,exposed:List<Bool>,}
fn group(rows:List<Phone>,choices:List<u32>,rest:String)->Sheet {
    var holds:Buffer<Hold>=Buffer.empty();
    var seen:Buffer<Bool>=buffer_fill(length(rows),false);
    var phones:Buffer<u32>=Buffer.empty();
    var start:u32=0;
    var current:String="";
    var frame:u32=0;
    for i in choices {
        let next=if i==length(rows) {rest} else {phone(rows,i).pose};
        if next!=current {
            if frame>0 {holds=holds.push(Hold{from:start,to:frame,pose:current,phones:phones.freeze()});}
            phones=Buffer.empty();
            start=frame;
            current=next;
        }
        if !seen.at_or(i,true) {
            phones=phones.push(i);
            seen=seen.set(i,true);
        }
        frame=frame+1;
    }
    holds=holds.push(Hold{from:start,to:frame,pose:current,phones:phones.freeze()});
    return Sheet{holds:holds.freeze(),exposed:seen.freeze()};
}
pub fn expose(rows:List<Phone>,edges:List<u32>,rest:String)->Sheet {
    let initial=chooseFrames(rows,edges,rest);
    let priority=preserve(rows,edges,rest,initial,true);
    return group(rows,preserve(rows,edges,rest,priority,false).winner,rest);
}
