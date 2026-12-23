module StudioMediaProjection;
import "portmedia_core.ink" as core;
import "js_math.ink" as m;
import "js_number.ink" as n;
record Settings {start:f64,end:f64,rate:f64,root:f64,grid:f64,beats:f64,interval:f64,step:f64,minimum:f64,tail:f64,bend:Bool,scale:List<f64>,}
record Point {sample:f64,value:f64,}
record Press {index:u32,beat:f64,duration:f64,velocity:f64,}
record Curves {gainDb:List<List<f64>>,cutoffHz:List<List<f64>>,}
record Note {sample:f64,beat:f64,duration:f64,midi:f64,velocity:f64,curves:Curves,bends:List<List<f64>>,}
record Motif {origin:f64,trail:f64,total:f64,tail_note:f64,curves:Curves,hits:List<Press>,pitches:List<Note>,}
fn point(track:List<Point>,i:u32)->Point {return track.at_or(i,Point{sample:0f64,value:0f64});}
fn position(s:Settings,t:f64)->f64 {return m.max(0f64,m.min(s.beats,s.beats*(t-s.start)/(s.end-s.start)));}
fn snap(s:Settings,t:f64)->f64 {
    let raw=position(s,t);
    return core.six(if s.grid>0f64 {m.min(s.beats-0.00001f64,n.round(raw/s.grid)*s.grid)} else {raw});
}
fn press(s:Settings,attacks:List<core.Detected>)->List<Press> {
    var i:u32=0;
    var rows:Buffer<Press>=Buffer.empty();
    for x in attacks {
        let start=snap(s,x.sample);
        let next=if i+1<length(attacks) {snap(s,attacks.at_or(i+1,x).sample)} else {s.beats};
        if next-start>=0.00001f64 {
            let duration=core.six(m.min(0.19f64,(next-start)*0.72f64));
            let velocity=core.six(0.57f64+0.34f64*sqrt(x.strength));
            rows=rows.push(Press{index:i,beat:start,duration:duration,velocity:velocity});
        }
        i=i+1;
    }
    return rows.freeze();
}
fn curves(profile:core.Signature,start:f64,end:f64)->Curves {
    let times=[0f64,0.25f64,0.57f64,1f64];
    let samples=times.map(fn(t)=>core.measure_at(profile.timeline,start+t*(end-start)));
    var reference:f64=0.000001f64;
    for x in samples {reference=m.max(reference,x.rms);}
    let peak=reference;
    let gain=samples.map_indexed(fn(i)=>fn(x)=>[times.at_or(i,0f64),core.six(m.max(-22f64,20f64*m.log10(m.max(x.rms,0.00000001f64)/peak)))]);
    let hz=samples.map_indexed(fn(i)=>fn(x)=>[times.at_or(i,0f64),core.six(950f64+7900f64*x.brightness)]);
    return Curves{gainDb:gain,cutoffHz:hz};
}
fn nearest(s:Settings,value:f64)->f64 {
    let raw=m.min(127f64,m.max(0f64,value));
    if length(s.scale)==0 {return n.round(raw);}
    var best:f64=-1000f64;
    for i in core.indices(128) {
        let x=f64_from_u32(i);
        let offset=x-s.root;
        let degree=offset-12f64*floor(offset/12f64);
        for allowed in s.scale {
            if allowed==degree && m.abs(x-raw)<m.abs(best-raw) {best=x;}
        }
    }
    return best;
}
fn anchor(rows:List<core.Contour>)->f64 {
    if length(rows)==0 {return -1f64;}
    let a=rows.at_or(0,core.Contour{sample:0f64,midi:0f64,confidence:0f64});
    let b=rows.at_or(1,a);
    let c=rows.at_or(2,a);
    return core.middle_hz(a.midi,b.midi,c.midi,length(rows)>1,length(rows)>2);
}
fn clusters(track:List<Point>,s:Settings,window:f64)->List<u32> {
    var first:Point=point(track,0);
    var prev:Point=first;
    var starts:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for p in track {
        let gap=p.sample-prev.sample>m.max(window*1.6f64,s.rate*0.045f64);
        let change=p.sample-first.sample>=window && m.abs(p.value-first.value)>=s.step;
        if i==0 || gap || change {first=p;starts=starts.push(i);}
        prev=p;
        i=i+1;
    }
    return starts.freeze();
}
fn average(track:List<Point>,first:u32,stop:u32)->f64 {
    var sum:f64=0f64;
    for i in core.indices(stop-first) {sum=sum+point(track,first+i).value;}
    return sum/f64_from_u32(stop-first);
}
fn bends(track:List<Point>,first:u32,stop:u32,note:f64)->List<List<f64>> {
    let middle=first+wrapping_shr(stop-first,1);
    return [first,middle,stop-1].map_indexed(fn(i)=>fn(j)=>[f64_from_u32(i)*0.5f64,
        core.six(m.max(-95f64,m.min(95f64,(point(track,j).value-note)*100f64)))]);
}
record Candidate {from:f64,to:f64,beat:f64,end:f64,}
fn span(track:List<Point>,first:u32,stop:u32,s:Settings,window:f64)->Candidate {
    let pad=n.round(s.rate*0.004f64);
    let from=m.max(s.start,point(track,first).sample-pad);
    let next=point(track,stop).sample-pad;
    let edge=if stop>=length(track) || next==0f64 {s.end} else {next};
    let to=m.min(m.min(s.end,edge),m.max(point(track,stop-1).sample+n.round(s.rate*0.006f64),from+window));
    return Candidate{from:from,to:to,beat:snap(s,from),end:core.six(position(s,to))};
}
fn make_note(profile:core.Signature,track:List<Point>,s:Settings,first:u32,stop:u32,c:Candidate)->Note {
    let sample=point(track,first).sample;
    let midi=nearest(s,average(track,first,stop));
    let level=core.measure_at(profile.timeline,sample).rms/profile.peak;
    let velocity=core.six(0.43f64+0.51f64*m.min(1f64,level));
    let duration=m.min(core.six(c.end-c.beat),s.beats-c.beat);
    return Note{sample:sample,beat:c.beat,duration:duration,midi:midi,velocity:velocity,curves:curves(profile,c.from,c.to),
        bends:if s.bend {bends(track,first,stop,midi)} else {[]}};
}
fn pitches(profile:core.Signature,track:List<Point>,s:Settings)->List<Note> {
    let window=n.round(s.rate*s.minimum/1000f64);
    let starts=clusters(track,s,window);
    var rows:Buffer<Note>=Buffer.empty();
    var end:f64=-1f64;
    var i:u32=0;
    for first in starts {
        let stop=starts.at_or(i+1,length(track));
        let c=span(track,first,stop,s,window);
        if c.end-c.beat>=0.005f64 && c.beat>=end-1e-9f64 {
            let note=make_note(profile,track,s,first,stop,c);
            end=note.beat+note.duration;
            rows=rows.push(note);
        }
        i=i+1;
    }
    let all=rows.freeze();
    if length(all)<=64 {return all;}
    var picked:Buffer<Note>=Buffer.empty();
    var j:u32=0;
    var k:u32=0;
    for note in all {
        if j==core.idx(n.round(f64_from_u32(k)*f64_from_u32(length(all)-1)/63f64)) {
            picked=picked.push(note);
            k=k+1;
        }
        j=j+1;
    }
    return picked.freeze();
}
pub fn project(profile:core.Signature,track:List<core.Contour>,attacks:List<core.Detected>,tail:f64,s:Settings)->Motif {
    let root=anchor(track);
    let points=track.map(fn(p)=>Point{sample:p.sample,value:s.root+(p.midi-root)*s.interval});
    let trail=snap(s,profile.tail);
    let midi=if tail<0f64 || root<0f64 {s.root} else {nearest(s,s.root+(tail-root)*s.interval)};
    return Motif{origin:root,trail:trail,total:m.max(s.beats,trail+s.tail),tail_note:midi,
        curves:curves(profile,profile.tail,profile.end),hits:press(s,attacks),pitches:pitches(profile,points,s)};
}
