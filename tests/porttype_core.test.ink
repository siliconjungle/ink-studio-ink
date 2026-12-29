module Studio.TypeCoreTests;
import "../src/porttype_core.ink" as t;
import "../src/js_math.ink" as m;
import "../src/rig.ink" as r;
import "../src/splats_author.ink" as splats;
import "../src/studio_linked.ink" as linked;

fn near(x:f64,y:f64)->Bool {return m.abs(x-y)<1e-8f64;}
fn square()->List<t.Command> {
    return [t.move(0f64,0f64),t.line(600f64,0f64),t.line(600f64,700f64),t.line(0f64,700f64),t.close()];
}
fn curves()->List<t.Command> {
    return [t.move(0f64,0f64),t.quadratic(t.xy(500f64,1000f64),t.xy(1000f64,0f64)),
        t.cubic(t.xy(800f64,-500f64),t.xy(200f64,-500f64),t.xy(0f64,0f64)),t.close()].concat(square());
}
fn test_contours()->Bool {
    let coarse=t.flatten(curves(),40f64).fold(fn(v)=>v,fn(e)=>[]);
    let fine=t.flatten(curves(),0.5f64).fold(fn(v)=>v,fn(e)=>[]);
    let arch=fine.at_or(0,[]);
    let top=arch.filter(fn(p)=>near(p.y,500f64));
    return length(fine)==2 && length(arch)==112 && length(coarse.at_or(0,[]))==10 &&
        length(top)==1 && length(fine.at_or(1,[]))==4;
}
fn test_outline_validation()->Bool {
    let far=t.line(1e9f64+1f64,0f64);
    let nan=t.line(0f64,f64_from_bits(0x7ff8000000000000));
    return t.flatten([t.line(1f64,2f64)],1f64)==Err("outline must start with M") &&
        t.flatten([t.move(0f64,0f64)],1f64)==Err("close each contour with Z") &&
        t.flatten(square(),0f64)==Err("invalid outline tolerance") &&
        t.flatten([t.move(0f64,0f64),far,t.close()],1f64)==Err("invalid outline command") &&
        t.flatten([t.move(0f64,0f64),nan,t.close()],1f64)==Err("invalid outline command");
}
fn test_duplicate_and_degenerate_points()->Bool {
    let p=t.move(1f64,1f64);
    let line=t.line(1f64,1f64);
    let cs=[p,line,t.close(),p,t.line(2f64,0f64),t.line(2f64,2f64),line,t.close()];
    let loops=t.flatten(cs,1f64);
    let tiny=t.flattenLoop([p,line,t.line(2f64,0f64)],1f64,2);
    return loops==Ok([[t.xy(1f64,1f64),t.xy(2f64,0f64),t.xy(2f64,2f64)]]) &&
        tiny.overflow && tiny.used==3 && t.flatten([],1f64)==Ok([]);
}
fn paths()->List<List<t.XY>> {
    return [[t.xy(0f64,0f64),t.xy(2f64,0f64),t.xy(2f64,2f64),t.xy(0f64,2f64)],
        [t.xy(5f64,0f64),t.xy(6f64,0f64),t.xy(6f64,1f64),t.xy(5f64,1f64)]];
}
fn endpoint(strokes:List<t.Stroke>,i:u32)->List<f64> {
    let points=strokes.at_or(i,t.Stroke{loop:0,points:[]}).points;
    return points.at_or(length(points)-1,t.StrokePoint{source:0,coords:[]}).coords;
}
fn test_write_on()->Bool {
    let a=t.checkedStrokes(paths(),0.5f64).fold(fn(v)=>v,fn(e)=>[]);
    let b=t.checkedStrokes(paths(),0.75f64).fold(fn(v)=>v,fn(e)=>[]);
    let c=t.checkedStrokes(paths(),1f64).fold(fn(v)=>v,fn(e)=>[]);
    return t.checkedStrokes(paths(),0f64)==Ok([]) && length(a)==1 && endpoint(a,0)==[0f64,2f64] &&
        length(b)==2 && endpoint(b,1)==[6f64,0f64] && length(c)==2 &&
        endpoint(c,1)==[5f64,0f64] && t.checkedStrokes(paths(),1.01f64)==Err("write-on progress must be 0..1");
}
fn test_transform_and_smooth()->Bool {
    let axes=r.axes(r.point(0f64,-2f64,0f64),r.point(3f64,0f64,0f64),r.point(0f64,0f64,4f64));
    return t.transform(axes,r.point(2f64,3f64,-1f64),r.point(5f64,4f64,7f64))==r.point(-1f64,10f64,3f64) &&
        linked.typeSmooth(-1f64)==0f64 && linked.typeSmooth(0.25f64)==0.15625f64 && linked.typeSmooth(2f64)==1f64 &&
        splats.smooth(-1f64)==0f64 && splats.smooth(0.25f64)==0.15625f64 && splats.smooth(2f64)==1f64;
}


// Same design metrics, Unicode input, kerning and outline as the pinned
// tests/typography.test.js portable fixture at ee23e527.
fn portable()->t.Font {
    let spec=t.FontMetrics{..t.metrics(1000f64,800f64,-200f64),lineGap:100f64};
    let glyphs=[t.letter("A",700f64,square()),t.letter("V",650f64,square()),t.letter("😀",1000f64,square()),
        t.letter(" ",300f64,[]),t.letter("?",600f64,square())];
    return t.font(spec,glyphs,[t.pair("A","V",-100f64)]).fold(fn(v)=>v,fn(e)=>t.Font{provider:t.Provider.Dictionary,metrics:spec,glyphs:[],pairs:[]});
}
fn render(text:String,o:t.LayoutOptions)->t.TextRun {
    let f=portable();
    return t.layout(text,f,o).fold(fn(v)=>v,fn(e)=>t.TextRun{font:f,text:"",size:0f64,glyphs:[],lines:[],width:-1f64,height:-1f64});
}
fn test_unicode_layout()->Bool {
    let opts=t.LayoutOptions{..t.layoutDefaults(),size:2f64,align:"center",tracking:0.05f64};
    let run=render("AV\n😀 A",opts);
    let widths=run.lines.map(fn(q)=>q.width);
    let xs=run.glyphs.map(fn(g)=>g.x);
    let ys=run.glyphs.map(fn(g)=>g.y);
    return length(run.glyphs)==5 && run.glyphs.map(fn(g)=>g.ch)==["A","V","😀"," ","A"] &&
        run.glyphs.map(fn(g)=>g.index)==[0,1,2,3,4] && run.glyphs.map(fn(g)=>g.line)==[0,0,1,1,1] &&
        near(widths.at_or(0,0f64),2.55f64) && near(widths.at_or(1,0f64),4.1f64) &&
        near(xs.at_or(0,0f64),-1.275f64) && near(xs.at_or(1,0f64),-0.025f64) &&
        near(ys.at_or(2,0f64),-2.2f64) && near(run.width,4.1f64) && near(run.height,4.2f64);
}
fn test_kerning_and_fallback()->Bool {
    let f=portable();
    let noKern=t.LayoutOptions{..t.layoutDefaults(),kerning:false};
    let empty=t.Font{provider:t.Provider.Dictionary,metrics:t.metrics(500f64,400f64,-100f64),glyphs:[],pairs:[]};
    return near(render("AV",noKern).width,1.35f64) && near(render("AV",t.layoutDefaults()).width,1.25f64) &&
        t.glyph(f,"Ж")==t.glyph(f,"?") && !t.has(f,"Ж") && t.has(f,"😀") &&
        t.glyph(empty,"Z")==Ok(t.letter(".notdef",300f64,[])) &&
        t.glyph(f,"AV")==Err("expected one Unicode code point") &&
        t.outline(f,"A",None)==Ok([[t.xy(0f64,0f64),t.xy(600f64,0f64),t.xy(600f64,700f64),t.xy(0f64,700f64)]]);
}
fn test_tabs_line_breaks_and_right_alignment()->Bool {
    let o=t.LayoutOptions{..t.layoutDefaults(),align:"right",lineHeight:Some(1.75f64)};
    let run=render("A\tV\r\n\r😀\n",o);
    let empty=render("",o);
    let gaps=render("A\nV",o);
    return length(run.lines)==4 && near(run.height,6.25f64) && near(run.width,2.55f64) &&
        run.glyphs.map(fn(g)=>g.ch)==["A","\t","V","😀"] && run.glyphs.map(fn(g)=>g.glyph.id)==["A"," ","V","😀"] &&
        near(run.glyphs.map(fn(g)=>g.advance).at_or(1,0f64),1.2f64) &&
        near(run.glyphs.map(fn(g)=>g.x).at_or(0,0f64),-2.55f64) &&
        run.lines.map(fn(l)=>l.baseline)==[-0f64,-1.75f64,-3.5f64,-5.25f64] &&
        near(gaps.lines.map(fn(q)=>q.width).at_or(1,0f64),0.65f64) &&
        length(empty.lines)==1 && empty.width==0f64 && empty.height==1f64;
}
fn test_font_snapshot()->Bool {
    let p=t.metrics(1000f64,800f64,-200f64);
    var a:t.Glyph=t.letter("A",700f64,square());
    var k:t.Pair=t.pair("A","A",-30f64);
    let f=t.font(p,[a],[k]).fold(fn(v)=>v,fn(e)=>t.Font{provider:t.Provider.Dictionary,metrics:p,glyphs:[],pairs:[]});
    a=t.letter("A",99f64,[]);
    k=t.pair("A","A",30f64);
    let stored=t.glyph(f,"A").fold(fn(g)=>g,fn(e)=>a);
    return stored.advance==700f64 && stored.commands.at_or(1,t.close()).a.x==600f64 &&
        t.kerning(f,"A","A")==Ok(-30f64) && k.value==30f64 && a.advance==99f64;
}
fn test_invalid_font()->Bool {
    let p=t.metrics(1000f64,800f64,-200f64);
    let bad=t.font(p,[t.letter("A",-1f64,[]),t.letter("B",500f64,[])],[t.pair("A","V",1e10f64)]);
    let face=bad.fold(fn(v)=>v,fn(e)=>t.bitmap());
    return t.font(t.metrics(0f64,1f64,0f64),[],[])==Err("invalid font metrics") &&
        t.font(t.FontMetrics{..p,lineGap:-1f64},[],[])==Err("invalid line gap") &&
        t.canRead(face,"A")==Err("invalid glyph advance") && t.has(face,"B") &&
        t.font(p,[t.letter("A",1f64,[t.close()])],[])==Err("outline must start with M") &&
        t.kerning(face,"A","V")==Err("invalid kerning") && t.kerning(face,"B","A")==Ok(0f64);
}
fn test_invalid_layout()->Bool {
    let o=t.layoutDefaults();
    let f=portable();
    let nan=f64_from_bits(0x7ff8000000000000);
    return t.layout("A",f,t.LayoutOptions{..o,size:0f64})==Err("invalid layout settings") &&
        t.layout("A",f,t.LayoutOptions{..o,tracking:nan})==Err("invalid layout settings") &&
        t.layout("A",f,t.LayoutOptions{..o,align:"middle"})==Err("invalid layout settings") &&
        t.layout("A",f,t.LayoutOptions{..o,lineHeight:Some(-1f64)})==Err("invalid line height");
}

fn test_scalar_limit_precedes_newline_normalization()->Bool {
    var text:String="\r\n";
    for unused in 0..11 {text=string_concat(text,text);}
    let f=portable();
    let n=t.layout(text,f,t.layoutDefaults()).fold(fn(v)=>length(v.lines),fn(e)=>0);
    return n==2049 && t.layout(string_concat(text,"😀"),f,t.layoutDefaults())==Err("expected a font and at most 4096 characters");
}

fn test_invalid_portable_raster()->Bool {
    let o=t.RasterOptions{..t.rasterDefaults(),pixelsPerEm:0f64};
    return t.raster(portable(),"A",o)==Err("invalid glyph raster options");
}
fn test_numeric_glyph_ids()->Bool {
    let p=t.metrics(1000f64,800f64,-200f64);
    let letter=t.letter("A",600f64,square());
    let a=t.Glyph{..letter,numericId:Some(-42f64)};
    let f=t.font(p,[a],[]).fold(fn(v)=>v,fn(e)=>t.bitmap());
    let fractional=t.Glyph{..letter,numericId:Some(1.5f64)};
    let large=t.Glyph{..letter,numericId:Some(9007199254740992f64)};
    let badFraction=t.font(p,[fractional],[]).fold(fn(v)=>v,fn(e)=>t.bitmap());
    let badLarge=t.font(p,[large],[]).fold(fn(v)=>v,fn(e)=>t.bitmap());
    return t.glyph(f,"A")==Ok(a) && t.glyph(badFraction,"A")==Err("invalid glyph ID") &&
        t.glyph(badLarge,"A")==Err("invalid glyph ID");
}

fn test_stroke_extra_coordinates()->Bool {
    let points=[[0f64,0f64,20f64],[0f64,0f64,0f64],[3f64,4f64,10f64]];
    let pens=t.strokePath([points],0.25f64).fold(fn(v)=>v,fn(e)=>[]);
    let nan=f64_from_bits(0x7ff8000000000000);
    return length(pens)==1 && endpoint(pens,0)==[1.5f64,2f64,5f64] &&
        t.strokePath([points],nan)==Err("write-on progress must be 0..1") &&
        t.strokePath([points],-1f64)==Err("write-on progress must be 0..1");
}

fn invalid(ch:String)->Option<t.Glyph> {return Some(t.letter(ch,1f64,[t.close()]));}
fn invalidProvider(spec:t.FontMetrics)->Result<t.Font,String> {
    return t.fontFor("A","",spec,fn(ch)=>invalid(ch),fn(a,b)=>0f64);
}
fn invalidPairs(spec:t.FontMetrics)->Result<t.Font,String> {
    return t.fontFor("AV","",spec,fn(ch)=>None,fn(a,b)=>f64_from_bits(0x7ff8000000000000));
}
fn test_provided_font_rejections()->Bool {
    let spec=t.metrics(1000f64,800f64,-200f64);
    let empty=invalidPairs(spec);
    let face=empty.fold(fn(v)=>v,fn(e)=>t.bitmap());
    return invalidProvider(spec)==Err("outline must start with M") &&
        t.layout("AV",face,t.layoutDefaults())==Err("invalid kerning") &&
        t.glyph(face,"A")==Ok(t.letter(".notdef",600f64,[]));
}
