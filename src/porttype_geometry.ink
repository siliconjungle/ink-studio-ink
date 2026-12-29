module StudioTextGeometry;
import "porttype_core.ink" as t;
import "porttype_font.ink" as sf;
import "sprite_surface.ink" as surface;
import "portlook_state.ink" as packing;
import "geometry_path.ink" as curves;
import "geometry_profile.ink" as profile;
import "sculpt_capture.ink" as sculpt;
import "rig_bake.ink" as rig;
import "gaussian.ink" as gaussian;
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
pub fn poseWith(run:t.TextRun,time:f64,o:Options,sample:fn(t.PlacedGlyph,f64)->Local)->Result<List<Frame>,String> {
    let issue=poseError(time,o);
    if issue!="" {return Err(issue);}
    let locals=run.glyphs.map(fn(g)=>sample(g,time));
    return pose(run,time,Options{..o,transforms:locals});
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
            let drawn:Result<t.Glyph,String>=if ch==g.ch && ch!="\t" {Ok(g.glyph)} else {t.glyph(run.font,ch)};
            if error=="" {error=drawn.fold(fn(item)=>"",fn(e)=>e);}
            let glyph=drawn.fold(fn(item)=>item,fn(e)=>g.glyph);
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

pub fn outlineStrokesWith(run:t.TextRun,time:f64,o:Options,sample:fn(t.PlacedGlyph,f64)->Local)->Result<List<Drawing>,String> {
    return poseWith(run,time,o,sample).fold(fn(frames)=>pens(frames,run.font),fn(e)=>Err(e));
}

// Validate the complete pose before applying a single mesh edit or rig update.
fn finite(p:r.Point)->Bool {return is_finite(p.x) && is_finite(p.y) && is_finite(p.z);}
pub fn validFrames(frames:List<Frame>,count:u32)->Bool {
    if length(frames)!=count {return false;}
    var valid:Bool=true;
    var i:u32=0;
    for f in frames {
        let a=f.transform.axes;
        valid=valid && f.index==i && t.single(f.ch) && finite(f.transform.offset) &&
            finite(a.x) && finite(a.y) && finite(a.z) && t.within(f.progress,0f64,1f64) &&
            t.within(f.opacity,0f64,1f64) && f.scale>0f64 && is_finite(f.scale);
        i=i+1;
    }
    return valid;
}

record SpriteOptions {
    width:u32,limit:u32,pixelsPerEm:f64,padding:u32,color:u32,position:r.Point,scrambleChars:String,
}
record Tile {ch:String,rect:Rect,bounds:List<f64>,}
record Cursor {x:u32,y:u32,shelf:u32,}
record Sprites {mesh:surface.Mesh,tiles:List<Tile>,range:surface.Range,next:Cursor,}
record Sheet {image:surface.Raster,tiles:List<Tile>,next:Cursor,}
pub fn spriteDefaults()->SpriteOptions {
    return SpriteOptions{width:1024,limit:4096,pixelsPerEm:32f64,padding:1,color:0xffffff,
        position:r.zero(),scrambleChars:""};
}
fn blankTile()->Tile {return Tile{ch:"",rect:Rect{x:0f64,y:0f64,width:0f64,height:0f64},bounds:[]};}
fn cached(tiles:List<Tile>,key:String)->Tile {
    var entry:Tile=blankTile();
    for tile in tiles {if tile.ch==key {entry=tile;}}
    return entry;
}
fn tileFor(tiles:List<Tile>,ch:String)->Tile {
    return cached(tiles,if ch=="\t" {" "} else {ch});
}
record Cache {tiles:List<Tile>,images:Buffer<t.Image>,x:f64,y:f64,shelf:f64,issue:String,}
fn reserveTile(s:Cache,ch:String,p:t.Image,o:SpriteOptions)->Cache {
    let w=f64_from_u32(p.width);
    let h=f64_from_u32(p.height);
    let row=packing.allocate(s.x,s.y,s.shelf,w,h,f64_from_u32(o.width),f64_from_u32(o.limit));
    if p.width>o.width || row.full {return Cache{..s,issue:"sprite surface atlas is full"};}
    if (row.y+row.height)*f64_from_u32(o.width)>4194304f64 {return Cache{..s,issue:"sprite atlas pixel budget exceeded"};}
    let box=Rect{x:row.x,y:row.y,width:w,height:h};
    let tile=Tile{ch:ch,rect:box,bounds:p.bounds};
    return Cache{tiles:s.tiles.concat([tile]),images:s.images.push(p),x:row.next,y:row.y,shelf:row.height,issue:""};
}
// The sprite painter only consumes alpha as a mask. Raster at one sample,
// so each cached pixel is either the opaque requested RGB or fully clear.
fn sheet(run:t.TextRun,o:SpriteOptions,start:Cursor,prior:List<u32>)->Result<Sheet,String> {
    if o.width==0 || o.limit==0 || o.width>4194304 {return Err("expected positive atlas dimensions");}
    let chars=t.characters(run.text).map(fn(c)=>if c=="\n" || c=="\r" || c=="\t" {" "} else {c});
    let opts=t.RasterOptions{pixelsPerEm:o.pixelsPerEm,padding:o.padding,color:o.color,samples:1};
    var s:Cache=Cache{tiles:[],images:Buffer.empty(),x:f64_from_u32(start.x),y:f64_from_u32(start.y),
        shelf:f64_from_u32(start.shelf),issue:""};
    for ch in chars.concat(t.characters(o.scrambleChars)) {
        if s.issue=="" && cached(s.tiles,ch).ch=="" {
            s=match t.raster(run.font,ch,opts) {
                Ok(p)=>reserveTile(s,ch,p,o),
                Err(e)=>Cache{..s,issue:e},
            };
        }
    }
    if s.issue!="" {return Err(s.issue);}
    let next=Cursor{x:n.uint32(s.x),y:n.uint32(s.y),shelf:n.uint32(s.shelf)};
    return Ok(assembleSheet(o.width,next,s.tiles,s.images.freeze(),prior));
}
fn assembleSheet(width:u32,next:Cursor,tiles:List<Tile>,images:List<t.Image>,prior:List<u32>)->Sheet {
    let rows=if next.y+next.shelf==0 {1} else {next.y+next.shelf};
    var pixels:Buffer<u32>=buffer_fill(width*rows*4,0);
    var previous:u32=0;
    for byte in prior {pixels=pixels.set(previous,byte);previous=previous+1;}
    var index:u32=0;
    for image in images {
        let rect=tiles.at_or(index,blankTile()).rect;
        let start=(n.uint32(rect.y)*width+n.uint32(rect.x))*4;
        let stride=image.width*4;
        var i:u32=0;
        for byte in image.rgba {
            let target=start+quot_or(i,stride,0)*width*4+rem_or(i,stride,0);
            pixels=pixels.set(target,byte);
            i=i+1;
        }
        index=index+1;
    }
    return Sheet{image:surface.Raster{width:width,height:rows,pixels:pixels.freeze()},tiles:tiles,next:next};
}
fn quadValues(tile:Tile,f:Frame)->List<f32> {
    let quad=face(bounds(tile.bounds,f.scale),f.transform);
    let rect=tile.rect;
    var values:Buffer<f32>=Buffer.empty();
    for i in 0..6 {
        let u=if i==1 || i==4 || i==5 {1f64} else {0f64};
        let v=if i==2 || i==3 || i==5 {1f64} else {0f64};
        let p=r.add(r.add(quad.x,r.scale(quad.y,u)),r.scale(quad.z,1f64-v));
        for value in [p.x,p.y,p.z,rect.x+0.5f64+(rect.width-1f64)*u,rect.y+0.5f64+(rect.height-1f64)*v] {
            values=values.push(f32_from_f64(value));
        }
    }
    return values.freeze();
}
fn initialMesh(cache:Sheet,frames:List<Frame>,base:surface.Mesh)->Result<Sprites,String> {
    var vertices:Buffer<f32>=Buffer.empty();
    var complete:Bool=true;
    for f in frames {
        let tile=tileFor(cache.tiles,f.ch);
        complete=complete && tile.ch!="";
        for value in quadValues(tile,f) {vertices=vertices.push(value);}
    }
    if !complete {return Err("missing glyph region");}
    let atlas=surface.Atlas{image:cache.image,history:surface.fresh()};
    let extra=length(cache.image.pixels)-length(base.atlas.image.pixels);
    let clear:u32=0;
    let normals:List<u32>=if length(base.normalPixels)==0 {[]} else {base.normalPixels.concat(buffer_fill(extra,clear).freeze())};
    let mesh=surface.Mesh{atlas:atlas,vertices:base.vertices.concat(vertices.freeze()),normalPixels:normals,
        geometry:surface.freshGeometry()};
    let range=surface.Range{first:quot_or(length(base.vertices),5,0),count:length(frames)*6};
    return Ok(Sprites{mesh:mesh,tiles:cache.tiles,range:range,next:cache.next});
}
fn buildSprites(run:t.TextRun,o:SpriteOptions,base:surface.Mesh,start:Cursor)->Result<Sprites,String> {
    let initial=pose(run,0f64,Options{..defaults(),position:o.position});
    return initial.fold(fn(frames)=>sheet(run,o,start,base.atlas.image.pixels).fold(
        fn(cache)=>initialMesh(cache,frames,base),fn(e)=>Err(e)),fn(e)=>Err(e));
}
pub fn sprites(run:t.TextRun,o:SpriteOptions)->Result<Sprites,String> {
    let image=surface.Raster{width:o.width,height:0,pixels:[]};
    let base=surface.Mesh{atlas:surface.Atlas{image:image,history:surface.fresh()},
        vertices:[],normalPixels:[],geometry:surface.freshGeometry()};
    return buildSprites(run,o,base,Cursor{x:0,y:0,shelf:0});
}
// Extend the builder before animation. Supply the cursor returned by the
// previous group, including the partially occupied final shelf.
pub fn appendSprites(run:t.TextRun,o:SpriteOptions,base:surface.Mesh,start:Cursor)->Result<Sprites,String> {
    let image=base.atlas.image;
    if o.width!=image.width || image.width==0 || image.height==0 || image.height>o.limit ||
        image.width>quot_or(4194304,image.height,0) || length(image.pixels)!=image.width*image.height*4 ||
        (length(base.normalPixels)!=0 && length(base.normalPixels)!=length(image.pixels)) ||
        rem_or(length(base.vertices),15,0)!=0 {return Err("invalid sprite atlas");}
    let empty=start.x==0 && start.y==0 && start.shelf==0 && image.height==1;
    if !empty && (start.x>image.width || start.y>=image.height || start.shelf!=image.height-start.y) {
        return Err("invalid sprite packing cursor");
    }
    return buildSprites(run,o,base,start);
}
// Pick the final shared mesh before applying this group's frames. The caller
// threads the updated mesh to the next group, preserving its change history.
pub fn bindSprites(s:Sprites,mesh:surface.Mesh)->Result<Sprites,String> {
    let count=quot_or(length(mesh.vertices),5,0);
    if mesh.atlas.image.width!=s.mesh.atlas.image.width || mesh.atlas.image.height<s.mesh.atlas.image.height ||
        rem_or(length(mesh.vertices),15,0)!=0 || s.range.first>count || s.range.count>count-s.range.first {
        return Err("invalid sprite geometry range");
    }
    return Ok(Sprites{..s,mesh:mesh});
}
pub fn updateSprites(s:Sprites,frames:List<Frame>)->Result<Sprites,String> {
    if !validFrames(frames,quot_or(s.range.count,6,0)) {return Err("expected one finite, ordered pose per glyph");}
    let before=s.mesh.vertices;
    if rem_or(s.range.count,6,0)!=0 || s.range.first>quot_or(length(before),5,0) ||
        s.range.count>quot_or(length(before),5,0)-s.range.first {return Err("invalid sprite geometry range");}
    let slots=frames.map(fn(f)=>tileFor(s.tiles,f.ch));
    if length(slots.filter(fn(tile)=>tile.ch==""))>0 {return Err("reserve every scramble character");}
    var edits:Buffer<Update>=Buffer.empty();
    for f in frames {
        let at=(s.range.first+f.index*6)*5;
        let tile=slots.at_or(f.index,blankTile());
        var old:Buffer<f64>=Buffer.empty();
        for i in 0..30 {old=old.push(f64_from_f32(before.at_or(at+i,0.0)));}
        for edit in patch(bounds(tile.bounds,f.scale),f.transform,tile.rect,f.opacity,f.progress,old.freeze()) {
            edits=edits.push(Update{index:at+edit.index,value:edit.value});
        }
    }
    let changes=edits.freeze();
    if length(changes)==0 {return Ok(s);}
    var updated:Buffer<f32>=Buffer.empty();
    for v in before {updated=updated.push(v);}
    for edit in changes {updated=updated.set(edit.index,f32_from_f64(edit.value));}
    let vertices=updated.freeze();
    let history=surface.markGeometryDirty(s.mesh.geometry,vertices,Some(s.range));
    return history.fold(fn(h)=>Ok(Sprites{..s,mesh:surface.Mesh{..s.mesh,vertices:vertices,geometry:h}}),fn(e)=>Err(e));
}

// Author one joint per glyph (including whitespace), reserving a contiguous
// range of joint IDs chosen by the caller. Only nonempty outlines are baked.
record ExtrudeOptions {
    position:r.Point,depth:Option<f64>,resolution:Option<f64>,tolerance:Option<f64>,
    firstJoint:u32,material:rig.Binding,
}
record Part {index:u32,ch:String,origin:r.Point,loops:List<List<XY>>,}
record Extrusion {
    parts:List<Part>,initial:List<Frame>,firstJoint:u32,depth:f64,resolution:f64,material:rig.Binding,
}
pub fn extrusionDefaults(material:rig.Binding)->ExtrudeOptions {
    return ExtrudeOptions{position:r.zero(),depth:None,resolution:None,tolerance:None,firstJoint:1,material:material};
}
fn loopsXY(loops:List<List<t.XY>>)->List<List<XY>> {
    return loops.map(fn(loop)=>loop.map(fn(p)=>XY{x:p.x,y:p.y}));
}
pub fn extrude(run:t.TextRun,o:ExtrudeOptions)->Result<Extrusion,String> {
    let d=o.depth.fold(fn(v)=>v,fn(e)=>depth(run.size));
    let res=o.resolution.fold(fn(v)=>v,fn(e)=>resolution(run.size));
    if !finite(o.position) || !is_finite(d) || !is_finite(res) || d<=0f64 || res<=0f64 {
        return Err("expected positive depth/resolution and a finite position");
    }
    if o.firstJoint==0 || o.firstJoint>65535 || length(run.glyphs)>65535-o.firstJoint {return Err("glyph joint range overflow");}
    var parts:Buffer<Part>=Buffer.empty();
    var issue:String="";
    for g in run.glyphs {
        if issue=="" {
            let outline=t.outline(run.font,g.ch,o.tolerance);
            issue=outline.fold(fn(v)=>"",fn(e)=>e);
            let loops=outline.fold(fn(v)=>scale(loopsXY(v),g.scale),fn(e)=>[]);
            parts=parts.push(Part{index:g.index,ch:g.ch,origin:origin(g.x,g.y,o.position),loops:loops});
        }
    }
    if issue!="" {return Err(issue);}
    let items=parts.freeze();
    let frames=pose(run,0f64,Options{..defaults(),position:o.position});
    return frames.fold(fn(fs)=>Ok(Extrusion{parts:items,initial:fs,firstJoint:o.firstJoint,
        depth:d,resolution:res,material:o.material}),fn(e)=>Err(e));
}
pub fn stampText(s:sculpt.Sculpt,x:Extrusion)->sculpt.Sculpt {
    var result:sculpt.Sculpt=s;
    let brush=sculpt.brush(sculpt.Options{..sculpt.defaults(),spacing:x.resolution});
    for part in x.parts {
        if length(part.loops)>0 {
            let id=x.firstJoint+part.index;
            let binding=rig.Binding{..x.material,joints:vec2(id,id),blend:None};
            let loops=part.loops.map(fn(loop)=>loop.map(fn(p)=>profile.uv(p.x,p.y)));
            result=sculpt.extrude(result,loops,part.origin,x.depth,r.identity(),0f64,Some(binding),brush);
        }
    }
    return result;
}

// Project the baked joint samples once. A later write-on changes alpha
// independently of pose, leaving all rest positions and sample IDs intact.
record Sample {id:u32,owner:u32,base:r.Point,alpha:f64,coverage:f64,}
record BoundText {
    parts:List<Part>,samples:List<Sample>,frames:List<Frame>,bones:List<r.Transform>,repaint:List<u32>,
}
record Painted {id:u32,position:r.Point,alpha:f64,}
fn emptyPart()->Part {return Part{index:0,ch:"",origin:r.zero(),loops:[]};}
fn neutral()->r.Transform {return r.Transform{axes:r.identity(),offset:r.zero()};}
fn single(p:r.Point)->r.Point {return r.point(m.fround(p.x),m.fround(p.y),m.fround(p.z));}
fn bone(parts:List<Part>,f:Frame)->r.Transform {
    // rig.set computes the pivot in binary64 before storing all twelve lanes
    // in the stage's Float32Array. Do not round A before computing the offset.
    let pose=r.pivot(f.transform.axes,parts.at_or(f.index,emptyPart()).origin,f.transform.offset);
    let a=pose.axes;
    return r.Transform{axes:r.axes(single(a.x),single(a.y),single(a.z)),offset:single(pose.offset)};
}
pub fn bindText(x:Extrusion,points:List<gaussian.SkinPoint>)->BoundText {
    let paths=x.parts.map(fn(p)=>edges(p.loops));
    var samples:Buffer<Sample>=Buffer.empty();
    var i:u32=0;
    for p in points {
        if p.joints.x>=x.firstJoint && p.joints.x<x.firstJoint+length(x.parts) {
            let owner=p.joints.x-x.firstJoint;
            let part=x.parts.at_or(owner,emptyPart());
            let path=paths.at_or(owner,Path{edges:[],total:0f64});
            let pos=r.point(f64_from_f32(p.center.x),f64_from_f32(p.center.y),f64_from_f32(p.center.z));
            let at=project(path,part.origin,XY{x:pos.x,y:pos.y});
            samples=samples.push(Sample{id:i,owner:owner,base:pos,alpha:f64_from_f32(p.alpha),coverage:m.fround(at)});
        }
        i=i+1;
    }
    return BoundText{parts:x.parts,samples:samples.freeze(),frames:x.initial,bones:x.initial.map(fn(f)=>bone(x.parts,f)),repaint:[]};
}
pub fn updateText(s:BoundText,frames:List<Frame>)->Result<BoundText,String> {
    if !validFrames(frames,length(s.parts)) {return Err("expected one finite, ordered pose per glyph");}
    var fixed:Bool=true;
    var changes:Buffer<Bool>=Buffer.empty();
    for f in frames {
        let prev=s.frames.at_or(f.index,f);
        fixed=fixed && f.ch==s.parts.at_or(f.index,emptyPart()).ch;
        changes=changes.push(f.opacity!=prev.opacity || f.progress!=prev.progress);
    }
    if !fixed {return Err("baked SDF glyph topology is fixed");}
    let dirty=changes.freeze();
    let ids=s.samples.filter(fn(p)=>dirty.at_or(p.owner,false)).map(fn(p)=>p.id);
    return Ok(BoundText{..s,frames:frames,bones:frames.map(fn(f)=>bone(s.parts,f)),repaint:ids});
}
fn sampleColor(p:Sample,axes:r.Transform,progress:f64,opacity:f64)->Painted {
    let q=r.place(axes,p.base);
    return Painted{id:p.id,position:single(q),
        alpha:m.fround(alpha(p.alpha,progress,p.coverage,opacity))};
}
pub fn paintText(s:BoundText)->List<Painted> {
    let progress=s.frames.map(fn(f)=>f.progress);
    let opacity=s.frames.map(fn(f)=>f.opacity);
    return s.samples.map(fn(p)=>sampleColor(p,s.bones.at_or(p.owner,neutral()),
        progress.at_or(p.owner,0f64),opacity.at_or(p.owner,0f64)));
}
