module StudioSplatStamps;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "js_math.ink" as math;

record Grid {width:f64,height:f64,ox:f64,oz:f64,dx:f64,dz:f64,}
record Pair {u:f64,v:f64,}
fn pair(u:f64,v:f64)->Pair {return Pair{u:u,v:v};}
fn index(x:f64)->u32 {return u32_from_f64(x).fold(fn(i)=>i,fn(unit)=>0);}
fn size(g:Grid)->u32 {return index(g.width*g.height);}
pub fn maximum(g:Grid)->Pair {return pair(g.ox+g.dx*g.width,g.oz+g.dz*g.height);}
pub fn center(g:Grid,x:f64,y:f64)->Pair {return pair(g.ox+(x+0.5f64)*g.dx,g.oz+(y+0.5f64)*g.dz);}
pub fn centers(g:Grid)->List<Pair> {
    return buffer_fill(size(g),0).freeze().map_indexed(fn(i)=>fn(k)=>center(g,f64_from_u32(rem_or(i,index(g.width),0)),floor(f64_from_u32(i)/g.width)));
}
record Write {channel:u32,value:f64,decay:f64,sum:Bool,}
record Mask {w:f64,h:f64,data:List<f64>,sx:f64,sy:f64,u:f64,v:f64,radius:f64,}
pub fn mask(w:f64,h:f64,data:List<f64>,sx:f64,sy:f64,x:f64,y:f64)->Mask {
    let length=m.len(r.point(x,y,0f64));
    return Mask{w:w,h:h,data:data,sx:sx,sy:sy,u:x/length,v:y/length,radius:m.len(r.point(sx,sy,0f64))*0.5f64};
}
record Stamp {at:Pair,time:f64,radius:f64,lifetime:f64,ring:Bool,speed:f64,width:f64,velocity:Pair,writes:List<Write>,mask:Mask,}
record Active {id:u32,at:Pair,radius:f64,ring:Bool,width:f64,mask:Mask,writes:List<Write>,left:u32,low:u32,cols:u32,rows:u32,}
record Plan {active:List<Active>,work:f64,}
fn faded(w:Write,age:f64)->Write {
    return Write{channel:w.channel,value:w.value*math.exp(-w.decay*age),decay:w.decay,sum:w.sum};
}
pub fn plan(g:Grid,events:List<Stamp>,time:f64)->Plan {
    var output:Buffer<Active>=Buffer.empty();
    var work:f64=0f64;
    var id:u32=0;
    for e in events {
        let age=time-e.time;
        if age>=0f64&&age<e.lifetime {
            let u=e.at.u+e.velocity.u*age;
            let v=e.at.v+e.velocity.v*age;
            let radius=e.radius+e.speed*age;
            let limit=radius+(if e.ring {e.width} else {0f64});
            let left=r.max(0f64,floor((u-limit-g.ox)/g.dx));
            let right=r.min(g.width-1f64,floor((u+limit-g.ox)/g.dx));
            let low=r.max(0f64,floor((v-limit-g.oz)/g.dz));
            let high=r.min(g.height-1f64,floor((v+limit-g.oz)/g.dz));
            if right>=left&&high>=low {
                let cols=right-left+1f64;
                let rows=high-low+1f64;
                work=work+rows*cols*f64_from_u32(length(e.writes));
                output=output.push(Active{id:id,at:pair(u,v),radius:radius,ring:e.ring,width:e.width,mask:e.mask,
                    writes:e.writes.map(fn(w)=>faded(w,age)),left:index(left),low:index(low),cols:index(cols),rows:index(rows)});
            }
        }
        id=id+1;
    }
    return Plan{active:output.freeze(),work:work};
}
fn abs(x:f64)->f64 {return if x<0f64 {-x} else {x};}
fn influence(row:Active,p:Pair)->f64 {
    let dx=p.u-row.at.u;
    let dy=p.v-row.at.v;
    let f=row.mask;
    if f.w>0f64 {
        let across=0.5f64+(-f.v*dx+f.u*dy)/f.sx;
        let along=0.5f64-(f.u*dx+f.v*dy)/f.sy;
        if across>=0f64&&across<1f64&&along>=0f64&&along<1f64 {
            return f.data.at_or(index(floor(along*f.h)*f.w+floor(across*f.w)),0f64);
        }
        return 0f64;
    }
    let d=m.len(r.point(dx,dy,0f64));
    let q=if row.ring {abs(d-row.radius)/row.width} else {d/row.radius};
    let s=1f64-q*q;
    return if q<1f64 {s*s} else {0f64};
}
fn paint(g:Grid,open:List<u32>,row:Active,i:u32,values:Buffer<f64>)->Buffer<f64> {
    let x=row.left+rem_or(i,row.cols,0);
    let y=row.low+index(floor(f64_from_u32(i)/f64_from_u32(row.cols)));
    let cell=y*index(g.width)+x;
    var out:Buffer<f64>=values;
    if open.at_or(cell,0)!=0 {
        let weight=influence(row,center(g,f64_from_u32(x),f64_from_u32(y)));
        if weight!=0f64 {
            for write in row.writes {
                let k=write.channel*size(g)+cell;
                let before=out.at_or(k,0f64);
                let amount=write.value*weight;
                out=out.set(k,math.fround(if write.sum {before+amount} else {r.max(before,amount)}));
            }
        }
    }
    return out;
}
pub fn render(g:Grid,open:List<u32>,active:List<Active>,channels:u32)->List<f64> {
    var out:Buffer<f64>=buffer_fill(size(g)*channels,0f64);
    for row in active {
        out=repeat_until(row.cols*row.rows,out,fn(a)=>false,fn(i)=>fn(a)=>paint(g,open,row,i,a));
    }
    return out.freeze();
}
record Trace {p:Pair,cell:u32,count:u32,source:u32,}
pub fn trace(g:Grid,active:List<Active>,open:List<u32>,channel:u32,x:f64,y:f64)->Trace {
    let p=center(g,x,y);
    let cell=index(y*g.width+x);
    var count:u32=0;
    var source:u32=0;
    var best:f64=0f64;
    if open.at_or(cell,0)!=0 {
        for row in active {
            for w in row.writes {
                if w.channel==channel {
                    let amount=math.fround(w.value*influence(row,p));
                    let score=abs(amount);
                    if amount>0f64||(w.sum&&amount<0f64) {
                        count=count+1;
                        if score>best {best=score;source=row.id+1;}
                    }
                }
            }
        }
    }
    return Trace{p:p,cell:cell,count:count,source:source};
}
record Corners {i:u32,j:u32,k:u32,l:u32,a:f64,b:f64,c:f64,d:f64,}
fn corners(g:Grid,x:f64,y:f64,open:List<u32>)->Corners {
    let u=r.max(0f64,r.min(g.width-1f64,x-0.5f64));
    let v=r.max(0f64,r.min(g.height-1f64,y-0.5f64));
    let ix=floor(u);
    let iz=floor(v);
    let jx=r.min(ix+1f64,g.width-1f64);
    let jz=r.min(iz+1f64,g.height-1f64);
    let fx=u-ix;
    let fz=v-iz;
    let i=index(iz*g.width+ix);
    let j=index(iz*g.width+jx);
    let k=index(jz*g.width+ix);
    let l=index(jz*g.width+jx);
    return Corners{i:i,j:j,k:k,l:l,a:(1f64-fx)*(1f64-fz)*f64_from_u32(open.at_or(i,0)),
        b:fx*(1f64-fz)*f64_from_u32(open.at_or(j,0)),c:(1f64-fx)*fz*f64_from_u32(open.at_or(k,0)),d:fx*fz*f64_from_u32(open.at_or(l,0))};
}
pub fn sample(g:Grid,open:List<u32>,data:List<f64>,u:f64,v:f64)->f64 {
    return sampleChannel(g,open,data,0,u,v);
}
// render() stores one contiguous slab per channel. Sample a named
// channel in place without copying its slab for each surface point.
pub fn sampleChannel(g:Grid,open:List<u32>,data:List<f64>,channel:u32,u:f64,v:f64)->f64 {
    let limit=maximum(g);
    if !is_finite(u)|| !is_finite(v)||u<g.ox||v<g.oz||u>limit.u||v>limit.v {return 0f64;}
    let x=(u-g.ox)/g.dx;
    let y=(v-g.oz)/g.dz;
    let col=r.min(g.width-1f64,floor(x));
    let row=r.min(g.height-1f64,floor(y));
    if open.at_or(index(row*g.width+col),0)==0 {return 0f64;}
    let q=corners(g,x,y,open);
    let total=q.a+q.b+q.c+q.d;
    if total==0f64 {return 0f64;}
    let n=size(g);
    if channel!=0 && channel>=quot_or(length(data),n,0) {return 0f64;}
    let start=n*channel;
    return (q.a*data.at_or(start+q.i,0f64)+q.b*data.at_or(start+q.j,0f64)+
        q.c*data.at_or(start+q.k,0f64)+q.d*data.at_or(start+q.l,0f64))/total;
}
pub fn stroke(a:r.Point,b:r.Point,spacing:f64,used:f64)->List<r.Point> {
    let count=ceil((b.x-a.x)/spacing);
    if count+used>=4096f64 {return [];}
    return buffer_fill(index(count),0).freeze().map_indexed(fn(i)=>fn(k)=>m.lerp(a,b,f64_from_u32(i)/count));
}
