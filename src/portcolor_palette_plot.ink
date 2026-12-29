module Studio.PalettePlot;
import "portcolor_palette.ink" as k;
import "portcolor_palette_colors.ink" as c;
import "portcolor_palette_roles.ink" as roles;
import "splat_builder.ink" as b;
import "rig.ink" as r;

record Settings {space:String,size:f64,radius:f64,frame:Option<String>,}
pub fn defaults()->Settings {return Settings{space:"rgb",size:4f64,radius:0.023f64,frame:None};}
record Point {index:u32,swatch:String,word:u32,coordinates:List<f64>,position:r.Point,}
record Axis {label:String,range:List<f64>,from:r.Point,to:r.Point,color:String,word:u32,}
record Plot {space:String,size:f64,radius:f64,frame:String,axes:List<Axis>,points:List<Point>,}
fn component(values:List<f64>,i:u32)->f64 {return values.at_or(i,0f64);}
fn position(x:f64,y:f64,z:f64,lab:Bool,size:f64)->r.Point {
    let center=if lab {0f64} else {0.5f64};
    return r.point(k.plot_component(x,center,size),k.plot_component(y,0.5f64,size),k.plot_component(z,center,size));
}
fn point(i:u32,rgb:List<f64>,lab:Bool,size:f64)->Point {
    let values=if lab {c.lab(rgb)} else {rgb};
    let x=component(values,if lab {1} else {0});
    let y=component(values,if lab {0} else {1});
    let at=position(x,y,component(values,2),lab,size);
    return Point{index:i,swatch:c.text(rgb),word:c.packed(rgb),coordinates:values,position:at};
}
fn endpoint(i:u32,value:f64,lab:Bool,size:f64)->r.Point {
    return position(if i==0 {value} else {0f64},if i==1 {value} else {0f64},if i==2 {value} else {0f64},lab,size);
}
fn axis(i:u32,lab:Bool,size:f64)->Axis {
    let labels=if lab {["a","L","b"]} else {["R","G","B"]};
    let words:List<u32>=if lab {[0xdf8cb3,0xe3e7e7,0xefc477]} else {[0xef766e,0x7dcb8e,0x76a5ec]};
    let word=words.at_or(i,0);
    let lo=if lab && i!=1 { -0.35f64} else {0f64};
    let hi=if lab && i!=1 {0.35f64} else {1f64};
    return Axis{label:labels.at_or(i,""),range:[lo,hi],from:endpoint(i,lo,lab,size),
        to:endpoint(i,hi,lab,size),color:c.hex(word),word:word};
}
pub fn plot(palette:List<List<f64>>,s:Settings)->Result<Plot,String> {
    let lab=s.space=="oklab";
    let frame=s.frame.fold(fn(v)=>v,fn(n)=>if lab {"axes"} else {"box"});
    if length(palette)==0 || length(palette)>256 || (!lab && s.space!="rgb") ||
        (frame!="box" && frame!="axes" && frame!="off") || !is_finite(s.size) || s.size<0.01f64 || s.size>10000f64 ||
        !is_finite(s.radius) || s.radius<0.001f64 || s.radius>0.15f64 {
        return Err("Use 1–256 swatches, rgb or oklab space, a positive plot size, radius in [.001, .15], and box, axes or off");
    }
    if !c.checked(palette) {return Err("A palette plot swatch needs three finite RGB channels");}
    let points=palette.map_indexed(fn(i)=>fn(rgb)=>point(i,rgb,lab,s.size));
    let axes=c.series(3).map(fn(i)=>axis(i,lab,s.size));
    return Ok(Plot{space:s.space,size:s.size,radius:s.radius,frame:frame,axes:axes,points:points});
}

record Placement {origin:r.Point,scale:f64,id:Option<String>,frameColor:List<f64>,}
pub fn placement()->Placement {return Placement{origin:r.zero(),scale:1f64,id:None,frameColor:c.rgb(0x50647a)};}
record Label {label:String,at:r.Point,color:String,}
record TagRange {first:u32,end:u32,object:String,tags:List<String>,}
// The native builder owns its buffers and has no metadata field. The two
// half-open descriptions therefore travel beside the updated builder.
record Emission {next:b.Builder,labels:List<Label>,ranges:List<TagRange>,issue:Option<String>,}
fn placed(point:r.Point,o:Placement)->r.Point {return r.add(r.scale(point,o.scale),o.origin);}
fn paint(word:u32)->b.Paint {
    let bytes=r.point(f64_from_u32(wrapping_shr(word,16)),f64_from_u32(wrapping_shr(word,8)&255),f64_from_u32(word&255));
    return b.Paint{..b.pigment(bytes,3f64),flags:48};
}
fn middle(a:r.Point,delta:r.Point,i:f64)->r.Point {
    return r.point(k.line_center(a.x,delta.x,i),k.line_center(a.y,delta.y,i),k.line_center(a.z,delta.z,i));
}
fn line(builder:b.Builder,o:Placement,a:r.Point,z:r.Point,width:f64,word:u32)->b.Builder {
    let delta=r.sub(z,a);
    let along=k.line_radius(r.magnitude(delta)*o.scale);
    let direction=r.unit(delta);
    let tint=paint(word);
    var out:b.Builder=builder;
    for i in 0..12 {
        let center=placed(middle(a,delta,f64_from_u32(i)),o);
        out=b.stick(out,center,direction,along,width,tint);
    }
    return out;
}
fn corner(i:u32,lab:Bool,size:f64)->r.Point {
    let lo=if lab { -0.35f64} else {0f64};
    let hi=if lab {0.35f64} else {1f64};
    return position(if (i&1)==0 {lo} else {hi},if (i&2)==0 {0f64} else {1f64},if (i&4)==0 {lo} else {hi},lab,size);
}
fn box(builder:b.Builder,o:Placement,lab:Bool,size:f64)->b.Builder {
    let word=c.packed(o.frameColor);
    let corners=c.series(8).map(fn(i)=>corner(i,lab,size));
    let width=size*o.scale*0.0032f64;
    var out:b.Builder=builder;
    for i in 0..8 {
        for j in 0..3 {
            let bit:u32=wrapping_shl(1,j);
            if (i&bit)==0 {out=line(out,o,corners.at_or(i,r.zero()),corners.at_or(i|bit,r.zero()),width,word);}
        }
    }
    return out;
}
fn frame(builder:b.Builder,o:Placement,plot:Plot,axes:List<Axis>)->b.Builder {
    let span=plot.size*o.scale;
    var out:b.Builder=if plot.frame=="box" {box(builder,o,plot.space=="oklab",plot.size)} else {builder};
    for item in axes {
        out=line(out,o,item.from,item.to,span*0.006f64,item.word);
        out=b.iso(out,placed(item.to,o),span*0.013f64,paint(item.word));
    }
    return out;
}
fn ranges(id:String,first:u32,swatches:u32,end:u32)->List<TagRange> {
    return [TagRange{first:first,end:swatches,object:id,tags:["palette-plot-frame"]},
        TagRange{first:swatches,end:end,object:id,tags:["palette-plot-swatch"]}];
}
pub fn emit(plot:Plot,builder:b.Builder,o:Placement)->Emission {
    let v=o.origin;
    if !is_finite(v.x) || !is_finite(v.y) || !is_finite(v.z) || !is_finite(o.scale) || o.scale<=0f64 ||
        o.id.fold(fn(key)=>!roles.label(key,256,true),fn(n)=>false) || !c.valid(o.frameColor) {
        return Emission{next:builder,labels:[],ranges:[],issue:Some("Plot placement needs a finite XYZ origin, positive scale and an optional object ID")};
    }
    let visible:List<Axis>=if plot.frame=="off" {[]} else {plot.axes};
    let first=builder.count;
    let drawn=frame(builder,o,plot,visible);
    let swatches=drawn.count;
    let radius=plot.size*o.scale*plot.radius;
    let result=foldl(plot.points,drawn,fn(row)=>fn(out)=>b.iso(out,placed(row.position,o),radius,paint(row.word)));
    let end=result.count;
    let tags=o.id.fold(fn(id)=>ranges(id,first,swatches,end),fn(n)=>[]);
    let labels=visible.map(fn(a)=>Label{label:a.label,at:placed(a.to,o),color:a.color});
    return Emission{issue:result.issue,next:result,labels:labels,ranges:tags};
}
