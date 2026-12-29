module Studio.TypeGeometryTests;
import "../src/porttype_geometry.ink" as g;
import "../src/porttype_core.ink" as t;
import "../src/geometry_path.ink" as path;
import "../src/geometry_families.ink" as families;
import "../src/js_math.ink" as m;
import "../src/rig.ink" as r;

fn near(a:f64,b:f64)->Bool {return m.abs(a-b)<1e-8f64;}
fn point(p:r.Point,x:f64,y:f64,z:f64)->Bool {return near(p.x,x) && near(p.y,y) && near(p.z,z);}
fn blank()->t.TextRun {
    return t.TextRun{font:t.bitmap(),text:"",size:0f64,glyphs:[],lines:[],width:0f64,height:0f64};
}
fn word(text:String,size:f64,align:String)->t.TextRun {
    let o=t.LayoutOptions{..t.layoutDefaults(),size:size,align:align};
    return t.kitLayout(text,None,o).fold(fn(v)=>v,fn(e)=>blank());
}
fn portable()->t.TextRun {
    let p=t.FontMetrics{..t.metrics(1000f64,800f64,-200f64),lineGap:100f64};
    let glyphs=[t.letter("A",700f64,[]),t.letter("V",650f64,[]),t.letter(" ",300f64,[])];
    let f=t.font(p,glyphs,[t.pair("A","V",-100f64)]).fold(fn(v)=>v,fn(e)=>t.bitmap());
    return t.layout("AV A",f,t.layoutDefaults()).fold(fn(v)=>v,fn(e)=>blank());
}
fn custom(i:f64,time:f64)->g.Local {
    let k=1f64+i*0.1f64;
    return g.Local{position:r.point(0f64,m.sin(time+i),0f64),rotation:r.point(0f64,0f64,i*0.1f64),scale:r.point(k,k,k),opacity:1f64};
}
fn options(time:f64)->g.Options {
    let w=g.Timing{..g.timing(),stagger:0.2f64};
    let s=g.Scramble{..g.scramble(),timing:g.Timing{..g.timing(),stagger:0.1f64},seed:72f64,chars:"AV"};
    return g.Options{..g.defaults(),position:r.point(3f64,1f64,2f64),rotation:r.point(0f64,0f64,1.5707963267948966f64),
        scale:2f64,writeOn:Some(w),scramble:Some(s),
        transforms:[custom(0f64,time),custom(1f64,time),custom(2f64,time),custom(3f64,time)]};
}
fn test_seekable_local_transforms()->Bool {
    let run=portable();
    let o=g.Options{..options(0.5f64),transforms:[]};
    let a=g.poseWith(run,0.5f64,o,fn(item,at)=>custom(f64_from_u32(item.index),at)).fold(fn(v)=>v,fn(e)=>[]);
    let late=g.pose(run,99f64,options(99f64)).fold(fn(v)=>v,fn(e)=>[]);
    let b=g.pose(run,0.5f64,options(0.5f64)).fold(fn(v)=>v,fn(e)=>[]);
    let positions=a.map(fn(f)=>f.transform.offset);
    let progress=a.map(fn(f)=>f.progress);
    let rows=a.map(fn(f)=>f.transform.axes.x);
    return a==b && length(a)==4 && point(positions.at_or(0,r.zero()),2.041148922791594f64,1f64,2f64) &&
        point(positions.at_or(1,r.zero()),1.005010026791891f64,2.2f64,2f64) &&
        near(progress.at_or(1,0f64),0.3f64) && near(progress.at_or(2,0f64),0.1f64) &&
        a.map(fn(f)=>f.ch)==["A","A"," ","V"] && late.map(fn(f)=>f.ch)==["A","V"," ","A"] &&
        point(rows.at_or(1,r.zero()),-0.21963351662302183f64,-2.1890091636116566f64,0f64);
}
fn test_invalid_poses()->Bool {
    let run=word("A",1f64,"left");
    let o=g.defaults();
    let nan=f64_from_bits(0x7ff8000000000000);
    let bad=g.Options{..o,transforms:[g.Local{..g.local(),opacity:2f64}]};
    let short=g.Options{..o,writeOn:Some(g.Timing{..g.timing(),duration:0f64})};
    let empty=g.Options{..o,scramble:Some(g.Scramble{..g.scramble(),chars:""})};
    return g.pose(run,0f64,bad)==Err("invalid per-glyph transform") &&
        g.pose(run,0f64,short)==Err("invalid animation timing") && g.pose(run,0f64,empty)==Err("invalid scrambling") &&
        g.pose(run,0f64,g.Options{..o,scale:-1f64})==Err("invalid glyph transform") &&
        g.pose(run,0f64,g.Options{..o,position:r.point(nan,0f64,0f64)})==Err("invalid glyph transform");
}
fn route(points:List<r.Point>)->Option<path.Path> {
    return path.path(points,path.defaults()).fold(fn(v)=>Some(v),fn(e)=>None);
}
fn straight(length:f64)->g.Options {
    return g.Options{..g.defaults(),path:route([r.zero(),r.point(length,0f64,0f64)])};
}
fn test_transport_and_clipping()->Bool {
    let run=word("FORM",0.4f64,"left");
    let o=straight(3f64);
    let frames=g.pose(run,0f64,g.Options{..o,offset:0.5f64}).fold(fn(v)=>v,fn(e)=>[]);
    let clipped=g.pose(run,0f64,g.Options{..o,offset:9f64}).fold(fn(v)=>v,fn(e)=>[]);
    let wrapped=g.pose(run,0f64,g.Options{..o,offset:9f64,wrap:true}).fold(fn(v)=>v,fn(e)=>[]);
    let start=frames.map(fn(v)=>v.transform.offset).at_or(0,r.zero());
    let axes=frames.map(fn(v)=>v.transform.axes).at_or(0,r.identity());
    return length(frames)==4 && point(start,0.5f64,0f64,0f64) &&
        point(r.apply(axes,r.point(1f64,0f64,0f64)),1f64,0f64,0f64) &&
        clipped.map(fn(f)=>f.opacity)==[0f64,0f64,0f64,0f64] && wrapped.map(fn(f)=>f.opacity)==[1f64,1f64,1f64,1f64] &&
        point(wrapped.map(fn(v)=>v.transform.offset).at_or(0,r.zero()),0f64,0f64,0f64);
}
fn test_bent_path_frame()->Bool {
    let run=word("FORM",0.4f64,"left");
    let p=route([r.zero(),r.point(2f64,0f64,0f64),r.point(2f64,3f64,0f64)]);
    let frames=g.pose(run,0f64,g.Options{..g.defaults(),path:p,offset:1.8f64}).fold(fn(v)=>v,fn(e)=>[]);
    let start=frames.map(fn(v)=>v.transform.offset).at_or(0,r.zero());
    let axes=frames.map(fn(v)=>v.transform.axes).at_or(0,r.identity());
    return point(start,1.857039886464607f64,-0.11073075665991747f64,0f64) &&
        point(axes.x,0.5805890701131835f64,-0.8141967401464519f64,0f64) &&
        near(frames.map(fn(f)=>f.pathDistance.fold(fn(v)=>v,fn(e)=>0f64)).at_or(0,0f64),1.936f64);
}
fn test_fitted_runs_and_clipped_pens()->Bool {
    let a=word("FORM",1f64,"center");
    let b=word("FORM",1f64,"right");
    let o=g.Options{..straight(4f64),fit:true};
    let center=g.pose(a,0f64,o).fold(fn(v)=>v,fn(e)=>[]);
    let right=g.pose(b,0f64,o).fold(fn(v)=>v,fn(e)=>[]);
    let pens=g.outlineStrokes(word("FORM",1f64,"left"),0f64,g.Options{..straight(4f64),offset:20f64})
        .fold(fn(v)=>v,fn(e)=>[]);
    let visible=[1f64,1f64,1f64,1f64];
    return center.map(fn(f)=>f.opacity)==visible && right.map(fn(f)=>f.opacity)==visible &&
        near(center.map(fn(f)=>f.transform.offset.x).at_or(0,1f64),0f64) &&
        near(right.map(fn(f)=>f.transform.offset.x).at_or(0,1f64),0f64) &&
        near(center.map(fn(f)=>f.transform.axes.x.x).at_or(0,0f64),4f64/2.76f64) &&
        pens.map(fn(f)=>length(f.strokes))==[0,0,0,0];
}
fn test_world_outline_and_reverse()->Bool {
    let run=word("II",1f64,"left");
    let w=g.Timing{..g.timing(),reverse:true,stagger:1f64};
    let o=g.Options{..g.defaults(),writeOn:Some(w),position:r.point(1f64,2f64,3f64),scale:2f64};
    let pens=g.outlineStrokes(run,1f64,o).fold(fn(v)=>v,fn(e)=>[]);
    let lines=pens.map(fn(p)=>p.strokes).at_or(1,[]);
    let line=lines.at_or(0,[]);
    return pens.map(fn(p)=>length(p.strokes))==[0,1] && length(line)==5 &&
        point(line.at_or(0,r.zero()),1.46f64,2f64,3f64) && point(line.at_or(2,r.zero()),1.68f64,3.4f64,3f64);
}

// Tab, nonbreaking space and en space survive scrambling. U+200B is
// not a trimming character, and the supplementary symbol is one choice.
fn test_unicode_scramble()->Bool {
    let run=word("A\t  😀​\nV",1f64,"left");
    let o=g.Options{..g.defaults(),scramble:Some(g.Scramble{..g.scramble(),chars:"🅰XZ",rate:32f64,seed:-13f64})};
    let a=g.pose(run,0.25f64,o).fold(fn(v)=>v,fn(e)=>[]);
    let b=g.pose(run,1.25f64,o).fold(fn(v)=>v,fn(e)=>[]);
    return a.map(fn(f)=>f.ch)==["Z","\t"," "," ","Z","X","🅰"] &&
        a.map(fn(f)=>f.ch)==a.map(fn(f)=>f.glyph.id) && b.map(fn(f)=>f.ch)==["A","\t"," "," ","😀","​","V"];
}

fn samePosition(p:r.Point,q:r.Point)->Bool {return point(p,q.x,q.y,q.z);}
fn test_closed_path_period()->Bool {
    let run=word("FORM",0.4f64,"left");
    let circle=families.Ellipse{x:2f64,y:2f64,exponent:2f64,phase:0f64};
    let recipe=families.Recipe{family:families.Family.Superellipse(circle),options:families.defaults()};
    let curve:Option<path.Path>=families.create(recipe).fold(fn(v)=>Some(v.route.path),fn(e)=>None);
    let distance=curve.fold(fn(v)=>v.rail.distance,fn(e)=>0f64);
    let o=g.Options{..g.defaults(),path:curve,wrap:true};
    let a=g.pose(run,0f64,o).fold(fn(v)=>v,fn(e)=>[]);
    let b=g.pose(run,0f64,g.Options{..o,offset:distance}).fold(fn(v)=>v,fn(e)=>[]);
    let points=b.map(fn(f)=>f.transform.offset);
    let same=a.map(fn(f)=>samePosition(f.transform.offset,points.at_or(f.index,r.zero())));
    return distance>12.55f64 && distance<12.57f64 && length(b)==4 && same==[true,true,true,true];
}
fn test_outline_callback_and_opacity()->Bool {
    let run=word("II",1f64,"left");
    let parts=g.outlineStrokesWith(run,0.5f64,g.defaults(),fn(glyph,time)=>g.Local{..g.local(),
        position:r.point(time,2f64,0f64),opacity:f64_from_u32(glyph.index)});
    let drawings=parts.fold(fn(v)=>v,fn(e)=>[]);
    let starts=drawings.map(fn(row)=>row.strokes.at_or(0,[]).at_or(0,r.zero()));
    return drawings.map(fn(row)=>length(row.strokes))==[0,1] && point(starts.at_or(1,r.zero()),0.73f64,2f64,0f64);
}

fn supply(ch:String)->Option<t.Glyph> {
    let box=[t.move(0f64,0f64),t.line(600f64,0f64),t.line(600f64,700f64),t.line(0f64,700f64),t.close()];
    if ch=="A" {return Some(t.letter(ch,700f64,box));}
    if ch=="V" {return Some(t.letter(ch,650f64,box));}
    if ch=="?" {return Some(t.letter(ch,600f64,box));}
    if ch=="😀" {return Some(t.Glyph{..t.letter(ch,1000f64,box),numericId:Some(42f64)});}
    if ch==" " {return Some(t.letter(ch,300f64,[]));}
    return None;
}
fn provided(text:String)->Result<t.Font,String> {
    let p=t.FontMetrics{..t.metrics(1000f64,800f64,-200f64),lineGap:100f64};
    return t.fontFor(text,"😀",p,fn(ch)=>supply(ch),fn(a,b)=>if a=="A" && b=="V" {-100f64} else {0f64});
}
fn test_provided_glyphs_and_animation_alphabet()->Bool {
    let text="AV\r\nA\tЖ";
    let face=provided(text).fold(fn(v)=>v,fn(e)=>t.bitmap());
    let run=t.layout(text,face,t.layoutDefaults()).fold(fn(v)=>v,fn(e)=>blank());
    let opts=g.Options{..g.defaults(),scramble:Some(g.Scramble{..g.scramble(),chars:"😀"})};
    let frames=g.pose(run,0.2f64,opts).fold(fn(v)=>v,fn(e)=>[]);
    let id=frames.map(fn(f)=>f.glyph.numericId.fold(fn(v)=>v,fn(e)=>0f64));
    return run.lines.map(fn(line)=>line.width)==[1.25f64,2.5f64] && run.glyphs.map(fn(p)=>p.glyph.id)==["A","V","A"," ","?"] &&
        id==[42f64,42f64,42f64,0f64,42f64] && frames.map(fn(f)=>f.glyph.id).at_or(3,"")=="?" &&
        frames.map(fn(f)=>f.ch)==["😀","😀","😀","\t","😀"] && t.kerning(face,"A","V")==Ok(-100f64);
}
