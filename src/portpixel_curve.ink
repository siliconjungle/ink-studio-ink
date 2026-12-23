module StudioPortPixelCurve;
import "js_math.ink" as m;
import "js_number.ink" as n;

record Segment { id:u32,x:f64,y:f64,tx:f64,ty:f64,span:f64,start:f64,end:f64,along:f64,x0:u32,y0:u32,w:u32,h:u32, }
record Curve { segments:List<Segment>,span:f64,closed:Bool,round:Bool,feather:f64,overlap:String,issue:String, }
record Axis { first:u32,size:u32, }
fn interval(a:f64,b:f64,pad:f64,size:f64)->Axis {
    let first=m.max(0f64,ceil(m.min(a,b)-pad-0.5f64));
    let last=m.min(size-1f64,floor(m.max(a,b)+pad-0.5f64));
    return Axis{first:n.uint32(first),size:n.uint32(m.max(0f64,last-first+1f64))};
}
record Params { width:f64,height:f64,closed:Bool,round:Bool,feather:f64,overlap:String, }
fn segment(i:u32,points:List<List<f64>>,widths:List<f64>,s:Params,along:f64)->Segment {
    let next=rem_or(i+1,length(points),0);
    let x=points.at_or(i,[]).at_or(0,0f64);
    let y=points.at_or(i,[]).at_or(1,0f64);
    let u=points.at_or(next,[]).at_or(0,0f64);
    let v=points.at_or(next,[]).at_or(1,0f64);
    let span=m.hypot(u-x,v-y);
    let a=widths.at_or(i,0f64)/2f64;
    let b=widths.at_or(next,0f64)/2f64;
    let pad=m.max(a,b)+s.feather*0.5f64;
    let col=interval(x,u,pad,s.width);
    let row=interval(y,v,pad,s.height);
    return Segment{id:i,x:x,y:y,tx:if span>0f64 { (u-x)/span } else { 0f64 },
        ty:if span>0f64 { (v-y)/span } else { 0f64 },span:span,start:a,end:b,along:along,
        x0:col.first,y0:row.first,w:col.size,h:row.size};
}
pub fn plan(points:List<List<f64>>,widths:List<f64>,s:Params)->Curve {
    var segments:Buffer<Segment>=Buffer.empty();
    var visits:f64=0f64;
    var span:f64=0f64;
    var issue:String="";
    var i:u32=0;
    var wide:Bool=false;
    for p in points {
        if s.closed || i+1<length(points) {
            let part=segment(i,points,widths,s,span);
            if part.span==0f64 {
                if part.start!=part.end { issue="Coincident curve map vertices need matching widths"; }
            } else {
                segments=segments.push(part);
                visits=visits+f64_from_u32(part.w*part.h);
                span=span+part.span;
                wide=wide || part.start>0f64 || part.end>0f64;
            }
        }
        i=i+1;
    }
    if issue=="" && (!wide || (s.closed && segments.len()<3) || segments.len()>4096) {
        issue="Curve map needs nonzero segments and a nonzero strip";
    }
    if issue=="" && visits>48000000f64 { issue="Curve map exceeds its pixel/segment work budget"; }
    return Curve{segments:segments.freeze(),span:span,closed:s.closed,round:s.round,feather:s.feather,overlap:s.overlap,issue:issue};
}
record Pixel { id:f64,along:f64,across:f64,tx:f64,ty:f64,u:f64,v:f64,coverage:f64,core:Bool,score:f64, }
fn empty()->Pixel { return Pixel{id: -1f64,along:0f64,across:0f64,tx:0f64,ty:0f64,u:0f64,v:0f64,coverage:0f64,core:false,score:0f64}; }
record Context { part:Segment,before:Segment,join:Bool,start:Bool,end:Bool,feather:f64,span:f64,overlap:String, }
fn unit(v:f64)->f64 { return m.max(0f64,m.min(1f64,v)); }
fn replace(old:Pixel,core:Bool,score:f64,along:f64,rule:String)->Bool {
    if old.id<0f64 || (core && !old.core) { return true; }
    if !core && old.core { return false; }
    if rule=="first" { return false; }
    if rule=="last" { return true; }
    let delta=score-old.score;
    return if m.abs(delta)<=1e-10f64 { along<old.along } else { delta<0f64 };
}
fn choose_hit(c:Context,old:Pixel,score:f64,station:f64,across:f64,radius:f64)->Pixel {
    let reach=radius+c.feather*0.5f64;
    if radius==0f64 || score>reach*reach { return old; }
    let alpha=if c.feather==0f64 { 1f64 } else { unit(0.5f64+(radius-sqrt(score))/c.feather) };
    if alpha==0f64 { return old; }
    let coverage=f64_from_f32(f32_from_f64(m.max(old.coverage,alpha)));
    let core=score<=radius*radius;
    let along=c.part.along+station;
    if !replace(old,core,score,along,c.overlap) { return Pixel{..old,coverage:coverage}; }
    return Pixel{id:f64_from_u32(c.part.id),along:along,across:across,tx:c.part.tx,ty:c.part.ty,
        u:unit(along/c.span),v:unit(0.5f64+0.5f64*(across/radius)),coverage:coverage,core:core,score:score};
}
fn measure(c:Context,x:f64,y:f64,old:Pixel)->Pixel {
    let s=c.part;
    let dx=x-s.x;
    let dy=y-s.y;
    let foot=dx*s.tx+dy*s.ty;
    if foot<0f64 && (if c.join { dx*c.before.tx+dy*c.before.ty<0f64 } else { !c.start }) { return old; }
    if foot>s.span && !c.end { return old; }
    let at=if foot<0f64 { 0f64 } else { if foot>s.span { s.span } else { foot } };
    let across=dy*s.tx-dx*s.ty;
    let radius=s.start+(s.end-s.start)*(at/s.span);
    let beyond=foot-at;
    return choose_hit(c,old,across*across+beyond*beyond,at,across,radius);
}
fn draw(c:Context,w:u32,first:u32,count:u32,buffer0:Buffer<Pixel>)->Buffer<Pixel> {
    let s=c.part;
    let y0=if s.y0<first { first } else { s.y0 };
    let y1=if s.y0+s.h>first+count { first+count } else { s.y0+s.h };
    if y1<=y0 || s.w==0 { return buffer0; }
    return repeat_until((y1-y0)*s.w,buffer0,fn(b)=>false,fn(i)=>fn(b)=>
        write(c,w,first,s.x0+rem_or(i,s.w,0),y0+quot_or(i,s.w,0),b));
}
fn write(c:Context,w:u32,first:u32,x:u32,y:u32,b:Buffer<Pixel>)->Buffer<Pixel> {
    let index=(y-first)*w+x;
    let pixel=measure(c,f64_from_u32(x)+0.5f64,f64_from_u32(y)+0.5f64,b.at_or(index,empty()));
    return b.set(index,pixel);
}
pub fn batch(curve:Curve,w:u32,first:u32,count:u32)->List<Pixel> {
    var output:Buffer<Pixel>=buffer_fill(w*count,empty());
    var i:u32=0;
    let size=length(curve.segments);
    for s in curve.segments {
        let before=curve.segments.at_or(if i==0 { size-1 } else { i-1 },s);
        let caps=!curve.closed && curve.round;
        let c=Context{part:s,before:before,join:i>0 || curve.closed,start:caps && i==0,end:caps && i+1==size,
            feather:curve.feather,span:curve.span,overlap:curve.overlap};
        output=draw(c,w,first,count,output);
        i=i+1;
    }
    return output.freeze();
}
