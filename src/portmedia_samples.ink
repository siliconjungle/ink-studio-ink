module StudioMediaSamples;
import "portmedia_editmath.ink" as f;
import "portmedia_core.ink" as a;
import "portmedia_music.ink" as music;
import "portmedia_recipe.ink" as recipe;
import "js_math.ink" as m;
import "js_number.ink" as n;

fn u(x:f64)->u32 {return a.idx(x);}
fn real(x:u32)->f64 {return f64_from_u32(x);}
fn smaller(x:u32,y:u32)->u32 {return if x<y {x} else {y};}
fn larger(x:u32,y:u32)->u32 {return if x>y {x} else {y};}
pub fn valid_audio(rate:f64,channels:f64,size:f64)->Bool {return a.valid_audio(rate,channels,size);}
pub fn normalized(data:List<f64>)->Bool {return a.normalized(data);}
pub fn transient_size(rate:f64)->f64 {return a.transient_size(rate);}
pub fn midi(semitone:f64,octave:f64)->f64 {return music.midi(semitone,octave);}
pub fn header(family:String,key:String,seed:f64,rate:f64,duration:f64,peak:f64,encoding:String)->recipe.Header {
    return recipe.header(family,key,seed,rate,duration,peak,encoding);
}
pub fn fits(t:recipe.Timing,duration:f64,scale:f64,ranges:Bool)->Bool {return recipe.fits(t,duration,scale,ranges);}
pub fn attacks(r:a.Recording,d:a.Detection)->List<a.Detected> {return a.transient_track(r,d);}

// IDs interned by the host. Slot 0 denotes an absent or invalid ID.
// Optional marker text and strength stay in the source table at meta.
record Mark {id:u32,at:u32,meta:u32,attack:Bool,}
record Clip {id:u32,from:u32,to:u32,reverse:Bool,slice:u32,}
record Join {left:u32,right:u32,frames:u32,power:Bool,}
record Doc {markers:List<Mark>,clips:List<Clip>,joins:List<Join>,}
record State {doc:Doc,issue:u32,step:u32,detail:u32,}
fn zero_mark()->Mark {return Mark{id:0,at:0,meta:0,attack:false};}
fn zero_join()->Join {return Join{left:0,right:0,frames:0,power:false};}
fn part(id:u32,first:u32,last:u32)->Clip {return Clip{id:id,from:first,to:last,reverse:false,slice:0};}
fn zero_clip()->Clip {return part(0,0,0);}
fn row(doc:Doc,i:u32)->Clip {return doc.clips.at_or(i,zero_clip());}
fn mark(doc:Doc,i:u32)->Mark {return doc.markers.at_or(i,zero_mark());}
fn fail(code:u32,step:u32,detail:u32)->State {
    return State{doc:Doc{markers:[],clips:[],joins:[]},issue:code,step:step,detail:detail};
}
fn ready(doc:Doc)->State {return State{doc:doc,issue:0,step:0,detail:0};}
fn ordered(markers:List<Mark>)->List<Mark> {
    let order=markers.map_indexed(fn(i)=>fn(x)=>wrapping_shl(word_widen_u32_to_u64(x.at),32) | word_widen_u32_to_u64(i)).sort();
    return order.map(fn(key)=>markers.at_or(word_narrow_u64_to_u32(key),zero_mark()));
}
fn unique(ids:List<u32>)->Bool {
    let keys=ids.sort();
    var prev:u32=0;
    var ok:Bool=true;
    for id in keys {ok=ok && id!=prev;prev=id;}
    return ok;
}
fn find_clip(doc:Doc,id:u32)->u32 {
    let count=length(doc.clips);
    return repeat_until(count,count,fn(v)=>v<count,fn(i)=>fn(v)=>if row(doc,i).id==id {i} else {v});
}
fn find_mark(doc:Doc,id:u32)->u32 {
    let count=length(doc.markers);
    return repeat_until(count,count,fn(v)=>v<count,fn(i)=>fn(v)=>if mark(doc,i).id==id {i} else {v});
}
fn adjacent(doc:Doc,left:u32,right:u32)->Bool {
    let i=find_clip(doc,left);
    return i+1<length(doc.clips) && row(doc,i+1).id==right;
}
fn incoming(doc:Doc,id:u32)->Join {
    var result:Join=zero_join();
    for j in doc.joins {if j.right==id {result=j;}}
    return result;
}
fn joins_valid(doc:Doc)->u32 {
    var result:u32=0;
    var seen:Buffer<u32>=buffer_fill(length(doc.clips),0);
    for j in doc.joins {
        if result==0 {
            let i=find_clip(doc,j.right);
            if j.frames==0 || seen.at_or(i,0)>0 {result=3;} else {
                if !adjacent(doc,j.left,j.right) {result=4;} else {seen=seen.set(i,1);}
            }
        }
    }
    return result;
}
pub fn validate(doc:Doc,channels:u32)->State {
    let sorted=ordered(doc.markers);
    if !unique(sorted.map(fn(x)=>x.id)) {return fail(1,0,0);}
    var distinct:Bool=true;
    var previous:u32=0;
    for x in sorted {distinct=distinct && x.at+1!=previous;previous=x.at+1;}
    if !distinct {return fail(1,0,0);}
    if !unique(doc.clips.map(fn(x)=>x.id)) {return fail(2,0,0);}
    let issue=joins_valid(doc);
    if issue!=0 {return fail(issue,0,0);}
    var beyond:Bool=false;
    var size:f64=0f64;
    var i:u32=0;
    for c in doc.clips {
        let before=incoming(doc,c.id).frames;
        let after=incoming(doc,row(doc,i+1).id).frames;
        beyond=beyond || before+after>c.to-c.from;
        size=size+real(c.to-c.from)-real(before);
        i=i+1;
    }
    if beyond {return fail(5,0,0);}
    if size*real(channels)>32e6f64 {return fail(6,0,0);}
    return ready(Doc{markers:sorted,clips:doc.clips,joins:doc.joins});
}
record Region {marker:Mark,to:u32,}
fn regions(doc:Doc,frames:u32,leading:u32)->List<Region> {
    let items=ordered(doc.markers);
    let first=Mark{id:leading,at:0,meta:0,attack:false};
    let rows=if length(items)==0 || items.at_or(0,first).at!=0 {[first].concat(items)} else {items};
    let end=Mark{id:0,at:frames,meta:0,attack:false};
    return rows.map_indexed(fn(i)=>fn(x)=>Region{marker:x,to:rows.at_or(i+1,end).at});
}
fn by_slice(rows:List<Region>,id:u32)->Region {
    var result:Region=Region{marker:zero_mark(),to:0};
    for x in rows {if x.marker.id==id {result=x;}}
    return result;
}

record Action {code:String,id:u32,marker:Mark,body:Mark,tail:Mark,clips:List<Clip>,join:Join,x:f64,y:f64,issue:u32,}
record Source {frames:u32,channels:u32,rate:f64,leading:u32,}
fn changed(doc:Doc,markers:List<Mark>)->State {
    return ready(Doc{markers:markers,clips:doc.clips,joins:doc.joins});
}
fn insert(doc:Doc,x:Mark,step:u32)->State {
    if length(doc.markers)>=4096 || find_mark(doc,x.id)<length(doc.markers) {return fail(7,step,0);}
    if x.id==0 {return fail(8,step,0);}
    return changed(doc,doc.markers.concat([x]));
}
fn split(doc:Doc,op:Action,s:Source,hit:Mark,step:u32)->State {
    var end:u32=s.frames;
    for x in doc.markers {if x.at>hit.at {end=smaller(end,x.at);}}
    let span=real(end-hit.at);
    let body=if op.x== -1f64 {real(hit.at)+m.max(1f64,m.min(n.round(0.012f64*s.rate),floor(span/3f64)))} else {op.x};
    let tail=if op.y== -1f64 {real(hit.at)+m.max(body-real(hit.at)+1f64,floor(span*0.7f64))} else {op.y};
    if !(body>real(hit.at) && tail>body && tail<real(end)) {return fail(9,step,0);}
    let marks=doc.markers.map(fn(x)=>if x.id==hit.id {Mark{id:x.id,at:x.at,meta:x.meta,attack:true}} else {x});
    let first=insert(Doc{markers:marks,clips:doc.clips,joins:doc.joins},Mark{id:op.body.id,at:u(body),meta:op.body.meta,attack:false},step);
    if first.issue!=0 {return first;}
    return insert(first.doc,Mark{id:op.tail.id,at:u(tail),meta:op.tail.meta,attack:false},step);
}
fn change_marker(doc:Doc,op:Action,s:Source,step:u32)->State {
    if op.code=="add" {
        if find_mark(doc,op.id)<length(doc.markers) {return fail(7,step,0);}
        return insert(doc,op.marker,step);
    }
    let pos=find_mark(doc,op.id);
    if pos==length(doc.markers) {return fail(if op.code=="delete" {10} else {11},step,0);}
    if op.code=="splitHit" {return split(doc,op,s,mark(doc,pos),step);}
    var marks:Buffer<Mark>=Buffer.empty();
    for x in doc.markers {
        if x.id!=op.id {marks=marks.push(x);} else {
            if op.code=="move" {marks=marks.push(Mark{id:x.id,at:u(op.x),meta:x.meta,attack:x.attack});}
        }
    }
    return changed(doc,marks.freeze());
}
fn assemble(doc:Doc,op:Action,s:Source,step:u32)->State {
    let slices=regions(doc,s.frames,s.leading);
    var rows:Buffer<Clip>=Buffer.empty();
    var issue:u32=0;
    var count:u32=0;
    for c in op.clips {
        if issue==0 {
            if c.to==0 && c.slice!=0 {
                let r=by_slice(slices,c.slice);
                if r.marker.id==0 {issue=12;} else {
                    if c.id==0 || r.to<=r.marker.at {issue=13;}
                    rows=rows.push(Clip{id:c.id,from:r.marker.at,to:r.to,reverse:c.reverse,slice:c.slice});
                }
            } else {
                if c.id==0 {issue=13;}
                rows=rows.push(c);
            }
            count=count+1;
        }
    }
    if issue!=0 {return fail(issue,step,count-1);}
    return ready(Doc{markers:doc.markers,clips:rows.freeze(),joins:[]});
}
fn edge(doc:Doc,j:Join,step:u32)->State {
    if !adjacent(doc,j.left,j.right) {return fail(4,step,0);}
    var joins:Buffer<Join>=Buffer.empty();
    for x in doc.joins {if x.left!=j.left || x.right!=j.right {joins=joins.push(x);}}
    if j.frames>0 {joins=joins.push(j);}
    return ready(Doc{markers:doc.markers,clips:doc.clips,joins:joins.freeze()});
}
fn adjust(doc:Doc,op:Action,s:Source,step:u32)->State {
    let pos=find_clip(doc,op.id);
    if pos>=length(doc.clips) {return fail(14,step,0);}
    let c=row(doc,pos);
    let trim=op.code=="trim";
    let slip=op.code=="slip";
    if trim && !(op.x>=0f64 && op.y>=0f64 && op.x+op.y<real(c.to-c.from)) {return fail(15,step,0);}
    if slip && !(real(c.from)+op.x>=0f64 && real(c.to)+op.x<=real(s.frames)) {return fail(16,step,0);}
    let first=if trim {c.from+u(if c.reverse {op.y} else {op.x})} else {if slip {u(real(c.from)+op.x)} else {c.from}};
    let last=if trim {c.to-u(if c.reverse {op.x} else {op.y})} else {if slip {u(real(c.to)+op.x)} else {c.to}};
    let next=Clip{id:c.id,from:first,to:last,reverse:if op.code=="reverse" {!c.reverse} else {c.reverse},slice:c.slice};
    let clips=doc.clips.map_indexed(fn(i)=>fn(x)=>if i==pos {next} else {x});
    return ready(Doc{markers:doc.markers,clips:clips,joins:doc.joins});
}
fn change(doc:Doc,op:Action,s:Source,step:u32)->State {
    if op.issue!=0 {return fail(op.issue,step,0);}
    if op.code=="assemble" {return assemble(doc,op,s,step);}
    if op.code=="crossfade" {return edge(doc,op.join,step);}
    if op.code=="trim" || op.code=="slip" || op.code=="reverse" {return adjust(doc,op,s,step);}
    return change_marker(doc,op,s,step);
}
pub fn execute(doc:Doc,ops:List<Action>,s:Source)->State {
    var result:State=ready(doc);
    var step:u32=0;
    for op in ops {
        if result.issue==0 {result=change(result.doc,op,s,step);}
        step=step+1;
    }
    if result.issue!=0 {return result;}
    if length(result.doc.joins)>=length(result.doc.clips) {return fail(17,0,0);}
    return validate(result.doc,s.channels);
}

record Span {clip:Clip,start:u32,end:u32,fade:Join,}
record Plan {rows:List<Span>,end:u32,}
fn span(plan:Plan,i:u32)->Span {
    return plan.rows.at_or(i,Span{clip:zero_clip(),start:0,end:0,fade:zero_join()});
}
fn layout(doc:Doc,skip:u32)->Plan {
    var end:u32=0;
    var out:Buffer<Span>=Buffer.empty();
    for clip in doc.clips {
        let fade=if clip.id==skip {zero_join()} else {incoming(doc,clip.id)};
        let start=end-fade.frames;
        end=start+(clip.to-clip.from);
        out=out.push(Span{clip:clip,start:start,end:end,fade:fade});
    }
    return Plan{rows:out.freeze(),end:end};
}
fn single(first:u32,last:u32,id:u32)->Plan {
    return layout(Doc{markers:[],clips:[part(id,first,last)],joins:[]},0);
}
fn offset(c:Clip,i:u32,channels:u32)->u32 {
    return u(if c.reverse {f.reverse_index(real(c.from),real(c.to),real(i),real(channels))}
        else {f.forward_index(real(c.from),real(c.to),real(i),real(channels))});
}
fn amplitude(x:Join,i:u32,direction:f64)->f64 {
    let t=real(i+1)/real(x.frames+1);
    return if x.power {f.power(t,direction)} else {f.linear(t,direction)};
}
fn get(r:a.Recording,i:u32)->f64 {return r.samples.at_or(i,0f64);}
fn peak_at(r:a.Recording,left:Clip,right:Span,initial:f64)->f64 {
    let edge=right.fade;
    var peak:f64=initial;
    for i in a.indices(edge.frames) {
        let l=offset(left,left.to-left.from-edge.frames+i,r.channels);
        let h=offset(right.clip,i,r.channels);
        let x=amplitude(edge,i,0f64);
        let y=amplitude(edge,i,1f64);
        for c in a.indices(r.channels) {peak=m.max(peak,m.abs(get(r,l+c)*x+get(r,h+c)*y));}
    }
    return peak;
}
fn gain_for(r:a.Recording,plan:Plan)->f64 {
    var peak:f64=1f64;
    var prev:Clip=zero_clip();
    for x in plan.rows {
        if x.fade.power {peak=peak_at(r,prev,x,peak);}
        prev=x.clip;
    }
    return 1f64/peak;
}
fn weight(x:Span,outgoing:Join,frame:u32)->f64 {
    let remaining=x.end-frame;
    if remaining<=outgoing.frames {return amplitude(outgoing,outgoing.frames-remaining,0f64);}
    if frame-x.start<x.fade.frames {return amplitude(x.fade,frame-x.start,1f64);}
    return 1f64;
}
fn add(r:a.Recording,x:Span,next:Join,first:u32,last:u32,data:Buffer<f64>)->Buffer<f64> {
    let start=larger(first,x.start);
    let end=smaller(last,x.end);
    var out:Buffer<f64>=data;
    let channels=a.indices(r.channels);
    if end>start {
        for i in a.indices(end-start) {
            let frame=start+i;
            let w=weight(x,next,frame);
            let source=offset(x.clip,frame-x.start,r.channels);
            let dest=(frame-first)*r.channels;
            for c in channels {
                let value=out.at_or(dest+c,0f64)+get(r,source+c)*w;
                out=out.set(dest+c,value);
            }
        }
    }
    return out;
}
record Window {data:List<f64>,firstSample:f64,endSample:f64,center:f64,issue:u32,}
fn empty(code:u32)->Window {return Window{data:[],firstSample:0f64,endSample:0f64,center:0f64,issue:code};}
fn window(r:a.Recording,plan:Plan,first:f64,last:f64,center:f64,gain:f64)->Window {
    if !(first>=0f64 && first<last && last<=real(plan.end)) {return empty(30);}
    if (last-first)*real(r.channels)>32e6f64 {return empty(31);}
    var out:Buffer<f64>=buffer_fill(u(last-first)*r.channels,0f64);
    var i:u32=0;
    for x in plan.rows {
        out=add(r,x,span(plan,i+1).fade,u(first),u(last),out);
        i=i+1;
    }
    let data=out.freeze();
    let result=if gain<1f64 {data.map(fn(x)=>m.max(-1f64,m.min(1f64,x*gain)))} else {data};
    return Window{data:result,firstSample:first,endSample:last,center:center,issue:0};
}
record PlacedJoin {fade:Join,at:u32,}
fn placed(plan:Plan)->List<PlacedJoin> {
    var out:Buffer<PlacedJoin>=Buffer.empty();
    for x in plan.rows {if x.fade.frames>0 {out=out.push(PlacedJoin{fade:x.fade,at:x.start});}}
    return out.freeze();
}
record Render {value:Window,regions:List<Region>,rows:List<Span>,gain:f64,selected:Mark,joins:List<PlacedJoin>,}
pub fn render(r:a.Recording,doc:Doc,leading:u32,slice:u32,first:f64,end:f64)->Render {
    let slices=regions(doc,u(r.frames),leading);
    let cut=by_slice(slices,slice);
    if slice!=0 && cut.marker.id==0 {return Render{value:empty(32),regions:[],rows:[],gain:0f64,selected:zero_mark(),joins:[]};}
    let plan=if slice!=0 {single(cut.marker.at,cut.to,slice)} else {layout(doc,0)};
    let gain=gain_for(r,plan);
    let last=if end== -1f64 {real(plan.end)} else {end};
    return Render{value:window(r,plan,first,last,0f64,gain),regions:slices,rows:plan.rows,gain:gain,selected:cut.marker,joins:placed(plan)};
}
record Preview {edited:Window,dry:Window,gain:f64,fade:Join,}
fn around(r:a.Recording,p:Plan,at:u32,overlap:u32,before:f64,after:f64,gain:f64)->Window {
    let b=f.bounds(real(at),before,after,real(overlap),f.Shape_bounds_0{end:real(p.end)});
    return window(r,p,b.firstSample,b.endSample,b.center,gain);
}
fn preview(w:Window)->Preview {return Preview{edited:w,dry:empty(0),gain:1f64,fade:zero_join()};}
record Handles {marker:u32,left:u32,right:u32,before:f64,after:f64,}
pub fn audition(r:a.Recording,doc:Doc,h:Handles)->Preview {
    let before=if h.before== -1f64 {n.round(0.2f64*r.rate)} else {h.before};
    let after=if h.after== -1f64 {n.round(0.35f64*r.rate)} else {h.after};
    if !(before>=0f64 && after>=0f64 && before+after>0f64 && before<=2f64*r.rate && after<=2f64*r.rate) {return preview(empty(33));}
    if h.marker!=0 {
        let x=mark(doc,find_mark(doc,h.marker));
        if x.id==0 {return preview(empty(34));}
        return preview(around(r,single(0,u(r.frames),0),x.at,0,before,after,1f64));
    }
    if !adjacent(doc,h.left,h.right) {return preview(empty(4));}
    let i=find_clip(doc,h.left)+1;
    let plan=layout(doc,0);
    let x=span(plan,i);
    let dry=layout(doc,h.right);
    let gain=gain_for(r,plan);
    let wet=around(r,plan,x.start,x.fade.frames,before,after,gain);
    let hard=around(r,dry,span(dry,i).start,0,before,after,gain);
    return Preview{edited:wet,dry:hard,gain:gain,fade:x.fade};
}

// Catalogue text is normalized at the Unicode boundary, then matched and
// ranked as UTF-16 code units. Reuse the bank's lexicographic merge passes.
record Listing {title:List<u32>,terms:List<List<u32>>,id:List<u32>,fields:List<String>,duration:f64,pitch:f64,}
record Query {tokens:List<List<u32>>,phrase:List<u32>,fields:List<String>,pitch:f64,cents:f64,low:f64,high:f64,offset:f64,limit:u32,}
fn at_text(hay:List<u32>,needle:List<u32>,start:u32)->Bool {
    if start+length(needle)>length(hay) {return false;}
    return repeat_until(length(needle),true,fn(v)=> !v,fn(i)=>fn(v)=>hay.at_or(start+i,0)==needle.at_or(i,0));
}
fn contains(hay:List<u32>,needle:List<u32>)->Bool {
    if length(hay)<length(needle) {return false;}
    return repeat_until(length(hay)-length(needle)+1,false,fn(v)=>v,fn(i)=>fn(v)=>at_text(hay,needle,i));
}
fn has_word(terms:List<List<u32>>,token:List<u32>)->Bool {
    return repeat_until(length(terms),false,fn(v)=>v,fn(i)=>fn(v)=>contains(terms.at_or(i,[]),token));
}
fn selected(row:Listing,q:Query)->Bool {
    if row.duration<q.low || row.duration>q.high {return false;}
    if q.pitch>=0f64 && (row.pitch<0f64 || m.abs(row.pitch-q.pitch)*100f64>q.cents+1e-8f64) {return false;}
    var i:u32=0;
    var ok:Bool=true;
    for key in q.fields {
        ok=ok && (key=="" || key==row.fields.at_or(i,""));
        i=i+1;
    }
    return ok;
}
fn rank(row:Listing,q:Query)->f64 {
    if !selected(row,q) {return -1f64;}
    if length(q.tokens)==0 {return 3f64;}
    var ok:Bool=true;
    var title:Bool=true;
    for token in q.tokens {
        ok=ok && has_word(row.terms,token);
        title=title && contains(row.title,token);
    }
    if !ok {return -1f64;}
    if at_text(row.title,q.phrase,0) {return if length(row.title)==length(q.phrase) {0f64} else {1f64};}
    return if title {2f64} else {3f64};
}
record Results {total:u32,items:List<u32>,}
pub fn search(rows:List<Listing>,q:Query)->Results {
    let entries=rows.map(fn(x)=>a.Entry{id:x.title.concat([0]).concat(x.id),values:[],fields:[]});
    var hits:Buffer<a.Score>=Buffer.empty();
    var i:u32=0;
    for row in rows {
        let distance=rank(row,q);
        if distance>=0f64 {hits=hits.push(a.Score{index:i,distance:distance,distances:[]});}
        i=i+1;
    }
    let found=hits.freeze();
    let total=length(found);
    let one:u32=1;
    let sorted=repeat_until(14,found,fn(v)=>false,fn(k)=>fn(v)=>
        if wrapping_shl(one,k)<total {a.merge_scores(v,entries,wrapping_shl(1,k))} else {v});
    let start=u(m.min(real(total),q.offset));
    let indices=a.indices(smaller(q.limit,total-start));
    return Results{total:total,items:indices.map(fn(j)=>sorted.at_or(start+j,a.Score{index:0,distance:0f64,distances:[]}).index)};
}
record Capture {first:u32,end:u32,absoluteFirst:f64,absoluteEnd:f64,}
pub fn crop(first:u32,end:u32,channels:u32,base:f64)->Capture {
    return Capture{first:first*channels,end:end*channels,absoluteFirst:base+real(first),absoluteEnd:base+real(end)};
}
pub fn duration(frames:f64,rate:f64)->f64 {return frames/rate;}
record Tap {rate:f64,channels:f64,frames:f64,}
pub fn taps(rows:List<Tap>,first:f64,last:f64,explicit:Bool)->u32 {
    let base=rows.at_or(0,Tap{rate:0f64,channels:0f64,frames:0f64});
    var channels:f64=0f64;
    var aligned:Bool=true;
    var valid:Bool=first>=0f64 && last>first;
    for tap in rows {
        aligned=aligned && tap.rate==base.rate && (explicit || tap.frames==base.frames);
        valid=valid && last<=tap.frames;
        channels=channels+tap.channels;
    }
    if !aligned {return 1;}
    if !valid {return 2;}
    if (last-first)*channels>32e6f64 {return 3;}
    return 0;
}
pub fn local_marks(markers:List<f64>,first:f64)->List<f64> {return markers.map(fn(x)=>x-first);}
