module Studio.RenderFrameBrushes;
import "rig.ink" as r;
import "animation_frames.ink" as shape;
import "render_frame_splats.ink" as frame;

// KIT.frameSplats draw.vortex and draw.sweep. Preflight a whole command,
// including both end caps, before consuming any of the reserved span.
record Spiral {
    axis:r.Point,inner:f64,outer:f64,height:f64,turns:f64,phase:f64,arms:u32,segments:u32,style:frame.Style,
}
record Ribbon {width:f64,spacing:f64,color:u32,density:f64,emissive:Bool,}
pub fn spiral()->Spiral {
    return Spiral{axis:r.point(0f64,1f64,0f64),inner:0.3f64,outer:1.2f64,height:2f64,turns:1f64,
        phase:0f64,arms:3,segments:16,style:frame.defaults()};
}
pub fn ribbon()->Ribbon {
    return Ribbon{width:0.06f64,spacing:0.05f64,color:1,density:3.5f64,emissive:false};
}
fn finite(v:Spiral)->Bool {
    return is_finite(v.inner) && is_finite(v.outer) && v.inner>=0f64 && v.outer>=0f64 &&
        is_finite(v.height) && is_finite(v.turns) && is_finite(v.phase) && v.arms>0 && v.segments>0;
}
fn coil(d:frame.Draw,v:shape.Vortex,p:shape.Paint)->frame.Draw {
    let slots=quot_or(d.span.n-d.used,v.segments,0);
    if p.density==0f64 {return frame.Draw{..d,accepted:true};}
    if v.arms>slots {return frame.Draw{..d,accepted:false};}
    return repeat_until(v.arms*v.segments,d,fn(state)=>false,
        fn(i)=>fn(state)=>frame.push(state,shape.chord(v,p,i)));
}
pub fn vortex(d:frame.Draw,center:r.Point,v:Spiral)->frame.Draw {
    if d.issue!=None {return d;}
    let a=shape.axis(v.axis);
    if !frame.valid(center) || !a.valid || !finite(v) {
        return frame.failed(d,"A vortex needs finite geometry, a nonzero axis and positive arm and segment counts");
    }
    let q=shape.vortex(center,a.up,v.inner,v.outer,v.height,v.turns,v.phase,v.arms,v.segments);
    return match frame.paint(d.palette,v.style) {
        Ok(p)=>coil(d,q,p),
        Err(why)=>frame.failed(d,why),
    };
}
fn band(d:frame.Draw,sections:List<shape.Section>,s:Ribbon,p:shape.Paint)->frame.Draw {
    if p.density==0f64 {return frame.Draw{..d,accepted:true};}
    let q=shape.sweep(sections,s.width,s.spacing);
    if q.count>d.span.n-d.used {return frame.Draw{..d,accepted:false};}
    var state:frame.Draw=frame.Draw{..d,accepted:true};
    for face in q.faces {
        for row in shape.patch(face,p,0,face.count) {state=frame.push(state,row);}
    }
    return state;
}
pub fn sweep(d:frame.Draw,sections:List<shape.Section>,s:Ribbon)->frame.Draw {
    if d.issue!=None {return d;}
    let size=length(sections);
    let proper=foldl(sections,true,fn(q)=>fn(ok)=>ok && frame.valid(q.base) && frame.valid(q.tip));
    if size<2 || size>25 || !proper || !is_finite(s.width) || s.width<=0f64 || !is_finite(s.spacing) || s.spacing<=0f64 {
        return frame.failed(d,"A sweep needs two to 25 sections, positive thickness and spacing");
    }
    let style=frame.Style{..frame.defaults(),width:shape.sweep_width(s.spacing),color:s.color,
        density:s.density,emissive:s.emissive,depth:true};
    return match frame.paint(d.palette,style) {
        Ok(p)=>band(d,sections,s,p),
        Err(why)=>frame.failed(d,why),
    };
}
