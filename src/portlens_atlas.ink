module StudioLensAtlas;
import "portlens_signals.ink" as signals;
import "js_number.ink" as n;
import "rig.ink" as r;

record Tile {x:u32,y:u32,width:u32,height:u32,}
record Placement {fits:Bool,overlap:Bool,retained:u32,tooLarge:Bool,uv:List<f64>,}
pub fn place(t:Tile,tiles:List<Tile>,w:u32,h:u32,budget:u32,retain:Bool,total:u32,limit:u32)->Placement {
    let right=t.x+t.width;
    let bottom=t.y+t.height;
    let area=t.width*t.height;
    let retained=if retain {total+area} else {total};
    var overlap:Bool=false;
    for row in tiles {
        if t.x<row.x+row.width && right>row.x && t.y<row.y+row.height && bottom>row.y {overlap=true;}
    }
    let fw=f64_from_u32(w);
    let fh=f64_from_u32(h);
    return Placement {fits:area>0 && right<=w && bottom<=h && area<=budget,overlap:overlap,retained:retained,
        tooLarge:retain && (area>limit || retained>4*limit),
        uv:[f64_from_u32(t.x)/fw,f64_from_u32(t.y)/fh,f64_from_u32(right)/fw,f64_from_u32(bottom)/fh]};
}
pub fn phase(x:f64)->f64 {return n.remainder(x,1f64);}
pub fn kernel(bandwidth:f64)->List<f64> {
    return buffer_fill(7,0).freeze().map_indexed(fn(i)=>fn(v)=>signals.weight(bandwidth,f64_from_u32(i)));
}
fn encode(data:List<f64>,x:u32)->r.Point {
    let p=x*4;
    let rgb=r.point(data.at_or(p,0f64),data.at_or(p+1,0f64),data.at_or(p+2,0f64));
    return r.point(r.dot(r.point(0.299f64,0.587f64,0.114f64),rgb),
        r.dot(r.point(0.595716f64,-0.274453f64,-0.321263f64),rgb),
        r.dot(r.point(0.211456f64,-0.522591f64,0.311135f64),rgb));
}
pub fn line(data:List<f64>,row:u32,luma:List<f64>,chroma:List<f64>,artifacts:f64,cosine:f64,sine:f64)->List<f64> {
    let width=quot_or(length(data),4,0);
    let pixels=buffer_fill(width,0).freeze().map_indexed(fn(i)=>fn(v)=>encode(data,i));
    let cp=[cosine,-sine,-cosine,sine];
    let sp=[sine,cosine,-sine,-cosine];
    let sign=if (row&1)==1 {-1f64} else {1f64};
    var out:Buffer<f64>=Buffer.empty();
    var x:u32=0;
    for center in pixels {
        let alpha=data.at_or(x*4+3,0f64);
        if alpha==0f64 {
            for c in 0..3 {out=out.push(data.at_or(x*4+c,0f64));}
        } else {
            let v=decode(data,pixels,x,width,center,luma,chroma,artifacts,sign,cp,sp);
            out=out.push(signals.byte(r.dot(r.point(1f64,0.956296f64,0.621024f64),v)));
            out=out.push(signals.byte(r.dot(r.point(1f64,-0.272122f64,-0.647381f64),v)));
            out=out.push(signals.byte(r.dot(r.point(1f64,-1.106989f64,1.704615f64),v)));
        }
        out=out.push(alpha);
        x=x+1;
    }
    return out.freeze();
}

fn decode(data:List<f64>,pixels:List<r.Point>,x:u32,width:u32,center:r.Point,luma:List<f64>,chroma:List<f64>,artifacts:f64,sign:f64,cp:List<f64>,sp:List<f64>)->r.Point {
    var sum:Sum=Sum {y:0f64,i:0f64,q:0f64,wy:0f64,wc:0f64,fi:0f64,fq:0f64};
    for k in 0..13 {
        let at=if x+k<6 {0} else {if x+k-6>=width {width-1} else {x+k-6}};
        let tap=if k<6 {6-k} else {k-6};
        let a=data.at_or(at*4+3,0f64);
        sum=add(sum,pixels.at_or(at,center),center.x,luma.at_or(tap,0f64)*a,chroma.at_or(tap,0f64)*a,cp.at_or(at&3,0f64),sp.at_or(at&3,0f64));
    }
    let i=sum.i/sum.wc;
    let q=sum.q/sum.wc;
    let y=sum.y/sum.wy+0.34f64*artifacts*sign*((center.y-i)*cp.at_or(x&3,0f64)+(center.z-q)*sp.at_or(x&3,0f64));
    let v=r.point(y,i+0.8f64*artifacts*sign*sum.fi/sum.wc,q+0.8f64*artifacts*sign*sum.fq/sum.wc);
    return v;
}
record Sum {y:f64,i:f64,q:f64,wy:f64,wc:f64,fi:f64,fq:f64,}
fn add(s:Sum,v:r.Point,center:f64,lw:f64,cw:f64,cp:f64,sp:f64)->Sum {
    let detail=(v.x-center)*cw;
    return Sum {y:s.y+v.x*lw,i:s.i+v.y*cw,q:s.q+v.z*cw,wy:s.wy+lw,wc:s.wc+cw,fi:s.fi+detail*cp,fq:s.fq+detail*sp};
}
