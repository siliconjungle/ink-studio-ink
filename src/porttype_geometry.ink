module StudioTextGeometry;
import "porttype_core.ink" as t;
import "porttype_font.ink" as sf;
import "geometry_path.ink" as curves;
import "rig.ink" as r;
import "js_math.ink" as m;
import "js_number.ink" as n;

record XY {x:f64,y:f64,}
record Edge {x:f64,y:f64,dx:f64,dy:f64,len:f64,start:f64,}
record Path {edges:List<Edge>,total:f64,}
record Rect {x:f64,y:f64,width:f64,height:f64,}
record Bounds {x0:f64,y0:f64,x1:f64,y1:f64,}
pub fn origin(x:f64,y:f64,p:r.Point)->r.Point {return r.point(x+p.x,y+p.y,p.z);}
pub fn depth(size:f64)->f64 {return size*0.18f64;}
pub fn resolution(size:f64)->f64 {return size/38f64;}
pub fn scale(loops:List<List<XY>>,s:f64)->List<List<XY>> {
    return loops.map(fn(loop)=>loop.map(fn(p)=>XY{x:p.x*s,y:p.y*s}));
}
pub fn edges(loops:List<List<XY>>)->Path {
    var result:Buffer<Edge>=Buffer.empty();
    var total:f64=0f64;
    for points in loops {
        var i:u32=0;
        for a in points {
            let b=points.at_or(rem_or(i+1,length(points),0),a);
            let dx=b.x-a.x;
            let dy=b.y-a.y;
            let len=m.hypot(dx,dy);
            result=result.push(Edge{x:a.x,y:a.y,dx:dx,dy:dy,len:len,start:total});
            total=total+len;
            i=i+1;
        }
    }
    return Path{edges:result.freeze(),total:total};
}
fn project(path:Path,origin:r.Point,p:XY)->f64 {
    let x=p.x-origin.x;
    let y=p.y-origin.y;
    var best:f64=f64_from_bits(9218868437227405312);
    var at:f64=0f64;
    for e in path.edges {
        let denom=if e.len==0f64 {1f64} else {e.len*e.len};
        let u=m.max(0f64,m.min(1f64,((x-e.x)*e.dx+(y-e.y)*e.dy)/denom));
        let a=x-e.x-u*e.dx;
        let b=y-e.y-u*e.dy;
        let d=a*a+b*b;
        if d<best {best=d;at=e.start+u*e.len;}
    }
    return if path.total==0f64 {0f64} else {at/path.total};
}
pub fn coverage(loops:List<List<XY>>,origin:r.Point,samples:List<XY>)->List<f64> {
    let path=edges(loops);
    return samples.map(fn(p)=>project(path,origin,p));
}
pub fn alpha(value:f64,progress:f64,coverage:f64,opacity:f64)->f64 {
    let fraction=m.min(1f64,m.max(0f64,(progress-coverage)/0.025f64));
    let u=if progress==0f64 || progress==1f64 {progress} else {fraction*fraction*(3f64-2f64*fraction)};
    return value*(u*opacity);
}
pub fn bounds(values:List<f64>,scale:f64)->Bounds {
    return Bounds{x0:values.at_or(0,0f64)*scale,y0:values.at_or(1,0f64)*scale,x1:values.at_or(2,0f64)*scale,y1:values.at_or(3,0f64)*scale};
}
pub fn face(b:Bounds,frame:r.Transform)->r.Matrix {
    let p=r.place(frame,r.point(b.x0,b.y0,0f64));
    let u=r.apply(frame.axes,r.point(b.x1-b.x0,0f64,0f64));
    let v=r.apply(frame.axes,r.point(0f64,b.y1-b.y0,0f64));
    return r.axes(p,u,v);
}
fn corner(b:Bounds,frame:r.Transform,rect:Rect,progress:f64,i:u32)->List<f64> {
    let u=if i==1 || i==4 || i==5 {1f64} else {0f64};
    let v=if i==2 || i==3 || i==5 {1f64} else {0f64};
    let p=r.place(frame,r.point(b.x0+(b.x1-b.x0)*u*progress,b.y1+(b.y0-b.y1)*v,0f64));
    return [p.x,p.y,p.z,rect.x+0.5f64+(rect.width-1f64)*u*progress,rect.y+0.5f64+(rect.height-1f64)*v];
}
record Update {index:u32,value:f64,}
pub fn patch(b:Bounds,frame:r.Transform,rect:Rect,opacity:f64,progress:f64,old:List<f64>)->List<Update> {
    let shown=if opacity>0f64 {progress} else {0f64};
    var out:Buffer<Update>=Buffer.empty();
    var index:u32=0;
    for i in 0..6 {
        for value in corner(b,frame,rect,shown,i) {
            if m.abs(old.at_or(index,0f64)-value)>1e-6f64 {out=out.push(Update{index:index,value:value});}
            index=index+1;
        }
    }
    return out.freeze();
}
pub fn worldLines(lines:List<List<XY>>,frame:r.Transform,scale:f64)->List<List<r.Point>> {
    return lines.map(fn(line)=>line.map(fn(p)=>r.place(frame,r.point(p.x*scale,p.y*scale,0f64))));
}

// A frame is sampled from absolute time. The optional local transforms
// are the caller's per-glyph samples for that time, in run order.
record Timing {start:f64,stagger:f64,duration:f64,reverse:Bool,}
record Scramble {timing:Timing,chars:String,rate:f64,seed:f64,}
record Local {position:r.Point,rotation:r.Point,scale:r.Point,opacity:f64,}
record Options {
    path:Option<curves.Path>,offset:f64,fit:Bool,wrap:Bool,position:r.Point,rotation:r.Point,scale:f64,
    writeOn:Option<Timing>,scramble:Option<Scramble>,transforms:List<Local>,
}
record Frame {
    index:u32,ch:String,glyph:t.Glyph,transform:r.Transform,progress:f64,opacity:f64,scale:f64,pathDistance:Option<f64>,
}
pub fn timing()->Timing {return Timing{start:0f64,stagger:0f64,duration:1f64,reverse:false};}
pub fn scramble()->Scramble {
    return Scramble{timing:timing(),chars:"ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789",rate:16f64,seed:1f64};
}
pub fn local()->Local {return Local{position:r.zero(),rotation:r.zero(),scale:r.point(1f64,1f64,1f64),opacity:1f64};}
pub fn defaults()->Options {
    return Options{path:None,offset:0f64,fit:false,wrap:false,position:r.zero(),rotation:r.zero(),scale:1f64,
        writeOn:None,scramble:None,transforms:[]};
}
fn vector(a:r.Point)->Bool {
    return t.within(a.x,-1e9f64,1e9f64) && t.within(a.y,-1e9f64,1e9f64) && t.within(a.z,-1e9f64,1e9f64);
}
fn validLocal(a:Local)->Bool {
    return vector(a.position) && vector(a.rotation) && vector(a.scale) &&
        a.scale.x>=0f64 && a.scale.y>=0f64 && a.scale.z>=0f64 && t.within(a.opacity,0f64,1f64);
}
fn validTiming(a:Timing)->Bool {
    return t.within(a.start,-1e9f64,1e9f64) && t.within(a.stagger,0f64,1e6f64) && t.within(a.duration,1e-6f64,1e6f64);
}
fn validScramble(s:Scramble)->Bool {
    return t.within(s.rate,1e-5f64,1e6f64) && s.chars!="" &&
        m.abs(s.seed)<=9007199254740991f64 && floor(s.seed)==s.seed;
}
fn poseError(time:f64,o:Options)->String {
    if !t.within(time,-1e9f64,1e9f64) {return "expected a layout and finite time";}
    if !vector(o.position) || !vector(o.rotation) || !t.within(o.scale,1e-6f64,1e6f64) ||
        !t.within(o.offset,-1e9f64,1e9f64) {return "invalid glyph transform";}
    if o.path.fold(fn(path)=>!t.within(path.rail.distance,1e-8f64,1e9f64),fn(e)=>false) {
        return "expected a transported curve path";
    }
    if o.writeOn.fold(fn(w)=>!validTiming(w),fn(e)=>false) ||
        o.scramble.fold(fn(s)=>!validTiming(s.timing),fn(e)=>false) {return "invalid animation timing";}
    if o.scramble.fold(fn(s)=>!validScramble(s),fn(e)=>false) {return "invalid scrambling";}
    return "";
}
fn whitespace(ch:String)->Bool {
    let cp=sf.codepoint(ch);
    return (cp>=9 && cp<=13) || cp==32 || cp==160 || cp==0x1680 || (cp>=0x2000 && cp<=0x200a) ||
        cp==0x2028 || cp==0x2029 || cp==0x202f || cp==0x205f || cp==0x3000 || cp==0xfeff;
}
fn animated(ch:String,alphabet:List<String>,sample:f64)->String {
    if sample<0f64 || whitespace(ch) {return ch;}
    return alphabet.at_or(n.uint32(sample),ch);
}
fn glyphInput(g:t.PlacedGlyph)->t.GlyphInput {
    return t.GlyphInput{index:f64_from_u32(g.index),x:g.x,y:g.y,advance:g.advance};
}
fn animation(o:Options,time:f64)->t.Animation {
    let w=o.writeOn.fold(fn(v)=>v,fn(e)=>timing());
    return t.Animation{time:time,start:w.start,stagger:w.stagger,duration:w.duration,
        reverse:w.reverse,enabled:o.writeOn.fold(fn(v)=>true,fn(e)=>false)};
}
fn substitutions(o:Options,count:u32)->t.Scramble {
    let s=o.scramble.fold(fn(v)=>v,fn(e)=>scramble());
    return t.Scramble{start:s.timing.start,stagger:s.timing.stagger,duration:s.timing.duration,
        rate:s.rate,seed:s.seed,count:f64_from_u32(count)};
}
fn pathTransform(f:curves.Frame,g:t.PlacedGlyph,stage:t.Stage,a:t.Adjust)->Result<r.Transform,String> {
    if !vector(f.p) || !vector(f.tangent) || !vector(f.normal) || !vector(f.binormal) {return Err("invalid path frame");}
    let p=r.point(t.onPath(f.p.x,f.tangent.x,g.advance,stage.factor,f.normal.x,g.y),
        t.onPath(f.p.y,f.tangent.y,g.advance,stage.factor,f.normal.y,g.y),
        t.onPath(f.p.z,f.tangent.z,g.advance,stage.factor,f.normal.z,g.y));
    return Ok(t.glyphFrame(stage,f.matrix,p,a));
}
fn place(g:t.PlacedGlyph,s:t.Placement,stage:t.Stage,path:Option<curves.Path>,v:Local)->Result<r.Transform,String> {
    let a=t.Adjust{delta:v.position,turn:v.rotation,scales:v.scale};
    let flat=r.point(g.x*stage.factor,g.y*stage.factor,0f64);
    return path.fold(fn(route)=>curves.frame(route,s.sample).fold(
        fn(f)=>pathTransform(f,g,stage,a),fn(e)=>Err("invalid path frame")),
        fn(e)=>Ok(t.glyphFrame(stage,r.identity(),flat,a)));
}
pub fn pose(run:t.TextRun,time:f64,o:Options)->Result<List<Frame>,String> {
    let issue=poseError(time,o);
    if issue!="" {return Err(issue);}
    let pathLength=o.path.fold(fn(path)=>path.rail.distance,fn(e)=>0f64);
    let stage=t.textStage(o.rotation,o.position,o.scale,run.width,o.offset,pathLength,o.wrap,
        pathLength>0f64 && o.fit,run.glyphs.map(fn(g)=>g.x));
    let chars=o.scramble.fold(fn(s)=>t.characters(s.chars),fn(e)=>[]);
    let plan=t.planGlyphs(run.glyphs.map(fn(g)=>glyphInput(g)),stage,animation(o,time),substitutions(o,length(chars)));
    return sampleFrames(run,o,stage,chars,plan);
}
fn sampleFrames(run:t.TextRun,o:Options,stage:t.Stage,chars:List<String>,plan:List<t.Placement>)->Result<List<Frame>,String> {
    var frames:Buffer<Frame>=Buffer.empty();
    var error:String="";
    for g in run.glyphs {
        let v=o.transforms.at_or(g.index,local());
        if error=="" && !validLocal(v) {error="invalid per-glyph transform";}
        if error=="" {
            let s=plan.at_or(g.index,t.Placement{visible:false,progress:0f64,distance:0f64,sample:0f64,substitute:-1f64});
            let matrix=place(g,s,stage,o.path,v);
            error=matrix.fold(fn(f)=>"",fn(e)=>e);
            let transform=matrix.fold(fn(f)=>f,fn(e)=>r.Transform{axes:r.identity(),offset:r.zero()});
            let ch=animated(g.ch,chars,s.substitute);
            let glyph=if ch==g.ch && ch!="\t" {g.glyph} else {t.glyph(run.font,ch).fold(fn(item)=>item,fn(e)=>g.glyph)};
            let distance:Option<f64>=if stage.path>0f64 {Some(s.distance)} else {None};
            frames=frames.push(Frame{index:g.index,ch:ch,glyph:glyph,transform:transform,progress:s.progress,
                opacity:choose(s.visible,v.opacity,0f64),scale:g.scale,pathDistance:distance});
        }
    }
    if error!="" {return Err(error);}
    return Ok(frames.freeze());
}

record Drawing {glyph:Frame,strokes:List<List<r.Point>>,}
fn strokePoint(p:t.StrokePoint)->XY {return XY{x:p.coords.at_or(0,0f64),y:p.coords.at_or(1,0f64)};}
fn pens(frames:List<Frame>,font:t.Font)->Result<List<Drawing>,String> {
    var rows:Buffer<Drawing>=Buffer.empty();
    var error:String="";
    for f in frames {
        if error=="" {
            let progress=choose(f.opacity>0f64,f.progress,0f64);
            let result=t.outline(font,f.ch,None).fold(fn(loops)=>t.checkedStrokes(loops,progress),fn(e)=>Err(e));
            error=result.fold(fn(v)=>"",fn(e)=>e);
            let lines=result.fold(fn(v)=>v,fn(e)=>[]).map(fn(s)=>s.points.map(fn(p)=>strokePoint(p)));
            rows=rows.push(Drawing{glyph:f,strokes:worldLines(lines,f.transform,f.scale)});
        }
    }
    if error!="" {return Err(error);}
    return Ok(rows.freeze());
}
pub fn outlineStrokes(run:t.TextRun,time:f64,o:Options)->Result<List<Drawing>,String> {
    return pose(run,time,o).fold(fn(frames)=>pens(frames,run.font),fn(e)=>Err(e));
}
