module StudioMusicMotif;
import "js_math.ink" as m;
import "js_number.ink" as number;
import "noise.ink" as noise;
import "portmusic_clock.ink" as clock;
import "portmusic_expression.ink" as expression;

pub fn valid_ratio(n:f64,d:f64)->Bool {return clock.valid_ratio(n,d);}
record Note {beat:f64,duration:f64,degree:f64,velocity:f64,}
fn blank()->Note {return Note{beat:0f64,duration:0f64,degree:1f64,velocity:0f64};}
fn index(x:f64)->u32 {return u32_from_f64(floor(x)).fold(fn(i)=>i,fn(unit)=>0);}
pub fn valid_point(t:f64,value:f64,prior:f64,low:f64,high:f64)->Bool {
    return expression.valid_point(t,value,prior,low,high);
}
pub fn valid(n:Note,span:f64,midi:f64)->Bool {
    return n.beat>=0f64 && n.beat<=span && n.duration>=1e-5f64 && n.duration<=span &&
        n.beat+n.duration<=span+1e-9f64 && n.degree>=-35f64 && n.degree<=36f64 &&
        n.degree==floor(n.degree) && n.velocity>=0f64 && n.velocity<=1f64 &&
        midi>=0f64 && midi<=127f64 && floor(midi)==midi;
}
pub fn sequential(rows:List<Note>)->Bool {
    var end:f64=0f64;
    var ok:Bool=true;
    for n in rows {ok=ok && n.beat>=end-1e-9f64;end=n.beat+n.duration;}
    return ok;
}
record Stats {count:u32,density:f64,occupied:f64,contour:List<f64>,accents:List<f64>,offbeats:List<f64>,}
pub fn inspect(rows:List<Note>,span:f64)->Stats {
    var last:f64=0f64;
    var seen:Bool=false;
    var occupied:f64=0f64;
    var contour:Buffer<f64>=Buffer.empty();
    var accents:Buffer<f64>=Buffer.empty();
    var offbeats:Buffer<f64>=Buffer.empty();
    for n in rows {
        if seen {contour=contour.push(m.sign(n.degree-last));}
        if n.velocity>=0.78f64 {accents=accents.push(n.beat);}
        if m.abs(n.beat-number.round(n.beat))>1e-7f64 {offbeats=offbeats.push(n.beat);}
        occupied=occupied+n.duration;
        last=n.degree;
        seen=true;
    }
    return Stats{count:length(rows),density:f64_from_u32(length(rows))/span,occupied:occupied/span,
        contour:contour.freeze(),accents:accents.freeze(),offbeats:offbeats.freeze()};
}
pub fn seed(codes:List<u32>)->u32 {
    let start:u32=2166136261;
    let h=foldl(codes,start,fn(c)=>fn(old)=>(old^c)*16777619);
    return if h==0 {1} else {h};
}
fn draw(key:u32,i:u32)->f64 {return noise.fraction(noise.random_word(key,i));}
fn pick(values:List<f64>,key:u32,i:u32)->f64 {
    return values.at_or(index(draw(key,i)*f64_from_u32(length(values))),0f64);
}
record Change {source:u32,beat:f64,degree:f64,velocity:f64,}
fn changed(i:u32,n:Note,beat:f64)->Change {return Change{source:i,beat:beat,degree:n.degree,velocity:n.velocity};}
pub fn repeated(rows:List<Note>,span:f64,copy:u32)->List<Change> {
    return rows.map_indexed(fn(i)=>fn(n)=>changed(i,n,n.beat+f64_from_u32(copy)*span));
}
pub fn edit(rows:List<Note>,kind:String,amount:f64,span:f64,key:u32)->List<Change> {
    let pivot=rows.at_or(0,blank()).degree;
    var out:Buffer<Change>=Buffer.empty();
    var i:u32=0;
    for n in rows {
        if kind=="answer" || kind=="transpose" {
            let d=if kind=="answer" {2f64*pivot-n.degree+amount} else {n.degree+amount};
            out=out.push(Change{source:i,beat:n.beat,degree:d,velocity:n.velocity});
        }
        if kind=="accentShift" {
            let count=f64_from_u32(length(rows));
            let slot=number.remainder(number.remainder(f64_from_u32(i)-amount,count)+count,count);
            out=out.push(Change{source:i,beat:n.beat,degree:n.degree,velocity:rows.at_or(index(slot),n).velocity});
        }
        if kind=="reverse" {out=out.push(changed(i,n,span-n.beat-n.duration));}
        if kind=="thin" && (i==0 || draw(key,i-1)<amount) {out=out.push(changed(i,n,n.beat));}
        i=i+1;
    }
    return out.freeze();
}
record Sync {low:f64,cursor:u32,out:Buffer<Change>,}
fn shift(rows:List<Note>,span:f64,amount:f64,chance:f64,key:u32,i:u32,s:Sync)->Sync {
    let n=rows.at_or(i,blank());
    let stop=if i+1<length(rows) {rows.at_or(i+1,n).beat} else {span};
    let high=m.max(s.low,stop-n.duration);
    let move=draw(key,s.cursor)<chance;
    let direction=if draw(key,s.cursor+1)<0.5f64 {-1f64} else {1f64};
    let delta=if move {amount*direction} else {0f64};
    let beat=m.max(s.low,m.min(high,n.beat+delta));
    return Sync{low:beat+n.duration,cursor:s.cursor+(if move {2} else {1}),out:s.out.push(changed(i,n,beat))};
}
pub fn syncopate(rows:List<Note>,span:f64,amount:f64,chance:f64,key:u32)->List<Change> {
    let start=Sync{low:0f64,cursor:0,out:Buffer.empty()};
    return repeat_until(length(rows),start,fn(s)=>false,fn(i)=>fn(s)=>shift(rows,span,amount,chance,key,i,s)).out.freeze();
}

// Pack weight then slot so equal random words retain their original order.
fn ranked(key:u32,i:u32)->u64 {
    return wrapping_shl(word_widen_u32_to_u64(noise.random_word(key,i)),32) | word_widen_u32_to_u64(i+1);
}
fn slots(key:u32,n:u32,count:u32)->List<u32> {
    let empty:Buffer<u64>=Buffer.empty();
    let ranks=repeat_until(n-1,empty,fn(old)=>false,fn(i)=>fn(old)=>old.push(ranked(key,i))).freeze().sort();
    let start:Buffer<u32>=Buffer.empty();
    return repeat_until(count-1,start.push(0),fn(old)=>false,
        fn(i)=>fn(old)=>old.push(word_narrow_u64_to_u32(ranks.at_or(i,0)))).freeze().sort();
}
pub fn slot_count(span:f64,grid:f64)->f64 {return floor(span/grid+1e-9f64);}
record Plan {degrees:List<f64>,first:f64,last:f64,count:u32,grid:f64,gate:f64,key:u32,}
record Draft {prior:f64,cursor:u32,notes:Buffer<Note>,}
fn generate_at(p:Plan,times:List<u32>,i:u32,s:Draft)->Draft {
    let near=p.degrees.filter(fn(d)=>m.abs(d-s.prior)<=3f64);
    let final=i+1==p.count && p.last<=36f64;
    let degree=if i==0 && p.first<=36f64 {p.first} else {
        if final {p.last} else {if i==0 {s.prior} else {pick(near,p.key,s.cursor)}}
    };
    let cursor=if i==0 || final {s.cursor} else {s.cursor+1};
    let beat=f64_from_u32(times.at_or(i,0))*p.grid;
    let strong=number.remainder(beat,1f64)<1e-9f64;
    let v=if strong {0.89f64} else {0.66f64+0.18f64*draw(p.key,cursor)};
    let note=Note{beat:beat,duration:p.grid*p.gate,degree:degree,velocity:v};
    return Draft{prior:degree,cursor:if strong {cursor} else {cursor+1},notes:s.notes.push(note)};
}
pub fn generate(p:Plan,n:u32)->List<Note> {
    let times=slots(p.key,n,p.count);
    let start=Draft{prior:if p.first<=36f64 {p.first} else {pick(p.degrees,p.key,n-1)},
        cursor:if p.first<=36f64 {n-1} else {n},notes:Buffer.empty()};
    return repeat_until(p.count,start,fn(s)=>false,fn(i)=>fn(s)=>generate_at(p,times,i,s)).notes.freeze();
}

fn event(meter:f64,bar:f64,beat:f64,gate:f64,d:f64,v:f64)->Note {
    return Note{beat:meter*(bar+beat/16f64),duration:meter*gate/16f64,degree:d,velocity:v};
}
record Figure {turn:f64,crest:f64,step:f64,}
fn figure(degrees:List<f64>,start:f64,end:f64,key:u32)->Figure {
    let turn=pick(degrees.filter(fn(d)=>d!=start),key,0);
    var crest:f64=turn;
    var step:f64=256f64;
    for d in degrees {
        if m.abs(d-start)>m.abs(crest-start) {crest=d;}
        if d!=end && m.abs(d-end)<m.abs(step-end) {step=d;}
    }
    return Figure{turn:turn,crest:crest,step:step};
}
fn call_notes(meter:f64,bar:f64,sync:Bool,start:f64,f:Figure,key:u32)->List<Note> {
    let k=index(draw(key,1)*3f64);
    let pickups:List<f64>=if sync {[1f64,0f64,2f64]} else {[0f64,0f64,1f64]};
    let lifts:List<f64>=if sync {[5f64,3f64,5f64]} else {[4f64,5f64,5f64]};
    let turns:List<f64>=if sync {[9f64,10f64,11f64]} else {[10f64,10f64,9f64]};
    let a=event(meter,bar,pickups.at_or(k,0f64),2f64,start,0.79f64);
    let b=event(meter,bar,lifts.at_or(k,0f64),if sync {1.3f64} else {2.7f64},f.turn,0.69f64);
    let c=if bar==0f64 {event(meter,bar,turns.at_or(k,0f64),2.8f64,f.crest,0.94f64)}
        else {event(meter,bar,11f64,2.4f64,f.crest,0.98f64)};
    return [a,b,c];
}
pub fn phrase(meter:f64,bars:f64,sync:Bool,degrees:List<f64>,start:f64,end:f64,key:u32)->List<Note> {
    let f=figure(degrees,start,end,key);
    let call=call_notes(meter,0f64,sync,start,f,key);
    let times:List<f64>=if sync {[3f64,5f64,7f64]} else {[2f64,3.5f64,5f64]};
    let a=event(meter,bars-1f64,pick(times,key,2),2.7f64,f.step,0.72f64);
    let b=event(meter,bars-1f64,if sync {10f64} else {8f64},if sync {3.4f64} else {4.7f64},end,0.85f64);
    if bars==2f64 {return call.concat([a,b]);}
    let middle=[event(meter,1f64,5f64,3.2f64,f.turn,0.64f64),event(meter,1f64,11f64,1.8f64,f.step,0.74f64)];
    return call.concat(middle).concat(call_notes(meter,2f64,sync,start,f,key)).concat([a,b]);
}
