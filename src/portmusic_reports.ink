module StudioMusicReports;
import "portmusic_form.ink" as form;
import "portmusic_recall.ink" as recall;
import "js_math.ink" as m;

record Window {startTime:f64,endTime:f64,}
record Attack {time:f64,midi:f64,duration:f64,index:u32,}
record Summary {onsets:u32,first:u32,pitched:Bool,low:f64,high:f64,}
pub fn active(velocities:List<f64>)->List<u32> {
    return velocities.map_indexed(fn(i)=>fn(v)=>if v>0f64 {i+1} else {0}).filter(fn(i)=>i>0).map(fn(i)=>i-1);
}
fn summary(events:List<Attack>,percussion:Bool,w:Window)->Summary {
    var onsets:u32=0;
    var first:u32=0;
    var low:f64=0f64;
    var high:f64=0f64;
    for e in events {
        if e.time>=w.startTime-1e-8f64 && e.time<w.endTime-1e-8f64 {
            if onsets==0 {
                first=e.index;
                low=e.midi;
                high=e.midi;
            } else {
                low=m.min(low,e.midi);
                high=m.max(high,e.midi);
            }
            onsets=onsets+1;
        }
    }
    return Summary{onsets:onsets,first:first,pitched:!percussion && onsets>0,low:low,high:high};
}
pub fn summaries(events:List<Attack>,percussion:Bool,windows:List<Window>)->List<Summary> {
    let audible=events.filter(fn(e)=>e.duration>0f64);
    return windows.map(fn(w)=>summary(audible,percussion,w));
}
pub fn beats(values:List<f64>)->List<f64> {return values.map(fn(x)=>form.decimal(x,1e9f64));}
record Note {shaped:Bool,connected:Bool,}
record Part {events:u32,shaped:u32,connected:u32,}
pub fn part(rows:List<Note>)->Part {
    var shaped:u32=0;
    var connected:u32=0;
    for row in rows {
        if row.shaped {shaped=shaped+1;}
        if row.connected {connected=connected+1;}
    }
    return Part{events:length(rows),shaped:shaped,connected:connected};
}
pub fn placements(counts:List<u32>)->List<u32> {
    return counts.map_indexed(fn(i)=>fn(n)=>if n>0 {i+1} else {0}).filter(fn(i)=>i>0).map(fn(i)=>i-1);
}
pub fn revise(tracks:u32,unpin:Bool)->Bool {return tracks>0 || unpin;}

record Span {start:f64,end:f64,}
pub fn length_of(origin:f64,end:f64)->f64 {return end-origin;}
pub fn span(origin:f64,start:f64,end:f64)->Span {return Span{start:origin+start,end:origin+end};}
pub fn phases(s:Span,values:List<f64>)->List<f64> {return values.map(fn(x)=>s.start+(s.end-s.start)*x);}
pub fn sequence(spans:List<Span>)->List<u32> {
    let ids=recall.order(spans.map(fn(s)=>s.start));
    var valid:Bool=true;
    var last:f64=0f64;
    for i in ids {
        let s=spans.at_or(i,Span{start:0f64,end:0f64});
        if s.start+1e-9f64<last {valid=false;}
        last=s.end;
    }
    return if valid {ids} else {[]};
}
