module StudioFont;
import "js_number.ink" as n;
import "js_math.ink" as m;

record Vertex {x:f64,y:f64,on:Bool,}
record Transform {xx:f64,xy:f64,yx:f64,yy:f64,}
record Delta {x:f64,y:f64,}
record Segment {kind:u32,x:f64,y:f64,u:f64,v:f64,}
record Coords {next:u32,values:List<f64>,}
record Simple {valid:Bool,points:List<Vertex>,}
fn byte(data:List<u32>,p:u32)->f64 {return f64_from_u32(data.at_or(p,0));}
fn signed(data:List<u32>,p:u32)->f64 {
    let x=byte(data,p)*256f64+byte(data,p+1);
    return if x>=32768f64 {x-65536f64} else {x};
}
fn axis(flags:List<u32>,data:List<u32>,start:u32,short:u32,same:u32)->Coords {
    var values:Buffer<f64>=Buffer.empty();
    var at:u32=start;
    var value:f64=0f64;
    for flag in flags {
        if word_and(flag,short)!=0 {
            let d=byte(data,at);
            value=value+(if word_and(flag,same)!=0 {d} else {-d});
            at=at+1;
        } else {
            if word_and(flag,same)==0 {
                value=value+signed(data,at);
                at=at+2;
            }
        }
        values=values.push(value);
    }
    return Coords{next:at,values:values.freeze()};
}
pub fn decode(flags:List<u32>,data:List<u32>)->Simple {
    let xs=axis(flags,data,0,2,16);
    let ys=axis(flags,data,xs.next,4,32);
    let points=flags.map_indexed(fn(i)=>fn(f)=>Vertex{x:xs.values.at_or(i,0f64),y:ys.values.at_or(i,0f64),on:word_and(f,1)!=0});
    return Simple{valid:ys.next<=length(data),points:points};
}
fn affine(q:Vertex,t:Transform)->Vertex {
    return Vertex{x:t.xx*q.x+t.xy*q.y,y:t.yx*q.x+t.yy*q.y,on:q.on};
}
pub fn composite(points:List<Vertex>,t:Transform,flags:u32,a:f64,b:f64,parent:Vertex)->List<Vertex> {
    let scaled=points.map(fn(q)=>affine(q,t));
    let byPosition=word_and(flags,2)!=0;
    let target=scaled.at_or(n.uint32(b),parent);
    let offset=Vertex{x:a,y:b,on:false};
    let p=if word_and(flags,2048)!=0 {affine(offset,t)} else {offset};
    let delta=if !byPosition {Delta{x:parent.x-target.x,y:parent.y-target.y}} else {
        if word_and(flags,4)!=0 {Delta{x:n.round(p.x),y:n.round(p.y)}} else {Delta{x:p.x,y:p.y}}
    };
    return scaled.map(fn(q)=>Vertex{x:q.x+delta.x,y:q.y+delta.y,on:q.on});
}
fn implied(raw:List<Vertex>)->List<Vertex> {
    var points:Buffer<Vertex>=Buffer.empty();
    var i:u32=0;
    for a in raw {
        let b=raw.at_or(rem_or(i+1,length(raw),0),a);
        points=points.push(a);
        if !a.on && !b.on {points=points.push(Vertex{x:(a.x+b.x)/2f64,y:(a.y+b.y)/2f64,on:true});}
        i=i+1;
    }
    return points.freeze();
}
pub fn contour(raw:List<Vertex>)->List<Segment> {
    let points=implied(raw);
    let size=length(points);
    var first:u32=0;
    var found:Bool=false;
    for p in points {
        if p.on {found=true;}
        if !found {first=first+1;}
    }
    var result:Buffer<Segment>=Buffer.empty();
    var i:u32=first+1;
    var skip:Bool=false;
    for unused in points {
        let q=points.at_or(rem_or(i,size,0),unused);
        let end=points.at_or(rem_or(i+1,size,0),q);
        if !skip {
            let kind:u32=if q.on {1} else {2};
            result=result.push(Segment{kind:kind,x:q.x,y:q.y,u:end.x,v:end.y});
        }
        skip=!skip && !q.on;
        i=i+1;
    }
    return result.freeze();
}
pub fn advanceOffset(id:f64,metrics:f64)->f64 {return m.min(id,metrics-1f64)*4f64;}
pub fn format4(code:f64,delta:f64,relative:Bool,total:f64)->f64 {
    let id=if relative && code==0f64 {0f64} else {n.bit_and(code+delta,65535f64)};
    return if id<total {id} else {0f64};
}
pub fn format12(code:f64,start:f64,base:f64,total:f64)->f64 {
    let id=base+code-start;
    return if id<total {id} else {0f64};
}
pub fn pair(left:f64,right:f64)->f64 {return left*65536f64+right;}
pub fn gpos(base:f64,a:f64,b:f64,width:f64,f1:u32,f2:u32)->f64 {
    var size:f64=0f64;
    for i in 0..8 {
        let bit:u32=wrapping_shl(1,i);
        if word_and(f1,bit)!=0 {size=size+2f64;}
        if word_and(f2,bit)!=0 {size=size+2f64;}
    }
    return base+16f64+(a*width+b)*size;
}
pub fn validFont(units:f64,ascender:f64,descender:f64)->Bool {
    return units>=1f64 && units<=1e6f64 && m.abs(ascender)<=1e9f64 && m.abs(descender)<=1e9f64 && ascender>descender;
}
pub fn commands(kinds:List<u32>)->u32 {
    var open:Bool=false;
    var error:u32=0;
    for k in kinds {
        if error==0 {
            if k>4 {error=1;}
            else {
                if k==0 {
                    if open {error=2;}
                    open=true;
                } else {
                    if !open {error=3;}
                    if k==4 {open=false;}
                }
            }
        }
    }
    if error!=0 {return error;}
    return if open {2} else {0};
}

pub fn fallback(advance:f64,commands:List<List<f64>>)->List<List<f64>> {
    let rows=commands.map(fn(row)=>row.map(fn(v)=>v*100f64));
    var result:Buffer<List<f64>>=Buffer.empty();
    result=result.push([advance*110f64]);
    for row in rows {result=result.push(row);}
    return result.freeze();
}
