module StudioLensGraph;
import "js_math.ink" as m;
import "js_number.ink" as n;
import "rig.ink" as r;

record Quality {scale:f64,pixels:f64,samples:f64,span:f64,}
record Bank {enabled:Bool,grid:Bool,rules:f64,refresh:Bool,}
record Pane {enabled:Bool,w:f64,h:f64,linear:Bool,mask:Bool,}
record Dependency {id:u32,last:f64,}
record Node {kind:String,enabled:Bool,effect:Bool,motion:Bool,address:Bool,linear:Bool,regions:f64,slots:f64,
    quality:Quality,bank:Bank,pane:Pane,id:u32,input:u32,dependencies:List<Dependency>,}
record Frame {w:f64,h:f64,full:f64,}
record Size {width:f64,height:f64,pixels:f64,samples:f64,}
fn dimensions(node:Node,f:Frame)->Size {
    let q=node.quality;
    let scale=m.min(q.scale,sqrt(q.pixels/f.full));
    var w:f64=m.max(1f64,floor(f.w*scale));
    var h:f64=m.max(1f64,floor(f.h*scale));
    if w*h>q.pixels {
        if w>=h {w=m.max(1f64,floor(q.pixels/h));} else {h=m.max(1f64,floor(q.pixels/w));}
    }
    var samples:f64=q.samples;
    if node.kind=="outline" {samples=m.min(8f64,samples);}
    if node.kind=="pixelSort" {samples=m.min(q.span,samples);}
    return Size{width:w,height:h,pixels:w*h,samples:samples};
}
fn active(node:Node)->Bool {return node.enabled || node.kind=="mask";}
fn flag(v:Bool)->f64 {return if v {1f64} else {0f64};}
fn multiplier(name:String,samples:f64)->f64 {
    if name=="pixelSort" {return samples*samples+2f64*samples;}
    if name=="bloom" || name=="halation" || name=="outline" {return samples;}
    return 3f64;
}
fn cost(node:Node,f:Frame,size:Size)->f64 {
    if !active(node) {return 0f64;}
    if node.effect {return size.pixels*multiplier(node.kind,size.samples)+f.full*5f64;}
    if node.kind=="frameAge" {return size.pixels+f.full*node.regions;}
    let bank=node.bank;
    if bank.enabled {return size.pixels*(1f64+flag(bank.grid)+bank.rules+flag(bank.refresh))+f.full;}
    return rasterCost(node,f,size);
}
fn rasterCost(node:Node,f:Frame,size:Size)->f64 {
    if node.kind=="motionSmear" {return size.pixels*4f64+f.full*4f64;}
    if node.address {return f.full*(if node.linear {5f64} else {2f64});}
    let p=node.pane;
    if p.enabled {return f.full+m.min(f.w,p.w)*m.min(f.h,p.h)*(if p.linear {4f64} else {1f64})*(1f64+flag(p.mask));}
    return f.full;
}
fn scratch(node:Node,full:f64,pixels:f64)->f64 {
    if node.effect {return pixels;}
    if node.motion || node.address {return 4f64*full;}
    if node.kind=="frameAge" && node.regions>1f64 {return full;}
    return 0f64;
}
fn retained(node:Node,pixels:f64)->f64 {
    if !node.enabled {return 0f64;}
    let name=node.kind;
    if name=="frameAge" {return pixels*node.slots;}
    if name=="history" || name=="feedback" || name=="motionSmear" || name=="frameBank" {return pixels;}
    return 0f64;
}
record Totals {scratch:f64,history:f64,bytes:f64,work:f64,}
record Row {size:Size,work:f64,}
record Report {transientPixels:f64,transientBytes:f64,historyPixels:f64,historyBytes:f64,work:f64,passes:List<Row>,}
fn accumulate(t:Totals,node:Node,f:Frame,row:Row)->Totals {
    let pixels=row.size.pixels;
    let history=retained(node,pixels);
    let tmp=if active(node) {scratch(node,f.full,pixels)} else {0f64};
    return Totals{scratch:m.max(t.scratch,tmp),history:t.history+history,
        bytes:t.bytes+history*(if node.kind=="frameAge" {4f64} else {8f64}),work:t.work+row.work};
}
// A disabled pass aliases its input. Each distinct live producer occupies
// one reusable slot until its last alias is released. Scene always owns slot 0.
fn visit(nodes:List<Node>,count:u32)->List<u32> {
    var producer:Buffer<u32>=buffer_fill(count,0);
    var events:Buffer<u32>=Buffer.empty();
    var index:f64=0f64;
    for node in nodes {
        let id=if active(node) {node.id} else {producer.at_or(node.input,0)};
        producer=producer.set(node.id,id);
        if id!=0 {events=events.push(id);}
        for dep in node.dependencies {
            if dep.last==index {
                let source=producer.at_or(dep.id,0);
                producer=producer.set(dep.id,0);
                if source!=0 {events=events.push(source+count);}
            }
        }
        index=index+1f64;
    }
    return events.freeze();
}
fn capacity(nodes:List<Node>,count:u32)->f64 {
    var refs:Buffer<u32>=buffer_fill(count,0);
    var current:f64=1f64;
    var peak:f64=1f64;
    for event in visit(nodes,count) {
        let id=rem_or(event,count,0);
        let before=refs.at_or(id,0);
        let next=if event<count {before+1} else {before-1};
        refs=refs.set(id,next);
        if before==0 {current=current+1f64;}
        if next==0 {current=current-1f64;}
        peak=m.max(peak,current);
    }
    return peak;
}
pub fn resources(nodes:List<Node>,count:u32,w:f64,h:f64)->Report {
    let frame=Frame{w:w,h:h,full:w*h};
    var t:Totals=Totals{scratch:0f64,history:0f64,bytes:0f64,work:0f64};
    var rows:Buffer<Row>=Buffer.empty();
    for node in nodes {
        let size=dimensions(node,frame);
        let row=Row{size:size,work:cost(node,frame,size)};
        t=accumulate(t,node,frame,row);
        rows=rows.push(row);
    }
    let peak=capacity(nodes,count)*frame.full+t.scratch;
    return Report{transientPixels:peak,transientBytes:peak*4f64,historyPixels:t.history,historyBytes:t.bytes,work:t.work,passes:rows.freeze()};
}
record Owner {entity:u32,object:u32,material:u32,}
fn owner(row:Owner)->u32 {
    if row.entity!=0 {return row.entity;}
    if row.object!=0 {return row.object;}
    return row.material;
}
pub fn groups(rows:List<Owner>,count:u32)->List<u32> {
    var ids:Buffer<u32>=buffer_fill(count,0);
    var next:u32=1;
    var result:Buffer<u32>=Buffer.empty();
    result=result.push(0);
    for row in rows {
        let key=owner(row);
        if ids.at_or(key,0)==0 {
            ids=ids.set(key,next);
            next=next+1;
        }
        result=result.push(ids.at_or(key,0));
    }
    return result.freeze();
}
pub fn cube(size:u32)->List<r.Point> {
    let axis=buffer_fill(size,0f64).freeze().map_indexed(fn(i)=>fn(v)=>f64_from_u32(i)/(f64_from_u32(size)-1f64));
    var out:Buffer<r.Point>=Buffer.empty();
    for b in axis {for g in axis {for red in axis {out=out.push(r.point(red,g,b));}}}
    return out.freeze();
}
fn byte(v:f64)->f64 {return n.round(m.max(0f64,m.min(1f64,v))*255f64);}
record Cube {data:List<f64>,samples:List<f64>,}
pub fn pack(rows:List<r.Point>)->Cube {
    var data:Buffer<f64>=Buffer.empty();
    var samples:Buffer<f64>=Buffer.empty();
    for p in rows {
        let x=byte(p.x);
        let y=byte(p.y);
        let z=byte(p.z);
        data=data.push(x).push(y).push(z).push(255f64);
        samples=samples.push(x/255f64).push(y/255f64).push(z/255f64);
    }
    return Cube{data:data.freeze(),samples:samples.freeze()};
}
