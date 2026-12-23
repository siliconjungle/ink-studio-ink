module StudioGraphPatterns;
import "js_math.ink" as m;
import "js_number.ink" as n;
import "geometry_math.ink" as g;

fn seq(size:u32)->List<u32> {return buffer_fill(size,0).freeze().map_indexed(fn(i)=>fn(x)=>i);}
fn real(x:u32)->f64 {return f64_from_u32(x);}
fn mod(x:f64,period:f64)->f64 {return n.remainder(n.remainder(x,period)+period,period);}
fn unit(x:f64)->f64 {return m.min(1f64,m.max(0f64,x));}
fn rad(deg:f64)->f64 {return n.remainder(deg,360f64)*3.141592653589793f64/180f64;}
record XY {x:f64,y:f64,}
fn xy(x:f64,y:f64)->XY {return XY{x:x,y:y};}
record Domain {width:u32,height:u32,wrapX:Bool,wrapY:Bool,minimum:f64,}
record Box {x:f64,y:f64,width:f64,height:f64,}
record Row {id:u32,area:u32,bounds:Box,offX:f64,offY:f64,u:f64,v:f64,centerX:f64,centerY:f64,angle:f64,wx:Bool,wy:Bool,crossX:Bool,crossY:Bool,seedX:u32,seedY:u32,}
record Walk {labels:Buffer<u32>,xs:Buffer<f64>,ys:Buffer<f64>,queue:Buffer<u32>,head:u32,tail:u32,wx:Bool,wy:Bool,}
record Split {walk:Walk,rows:Buffer<Row>,count:u32,}
record Field {labels:List<u32>,xs:List<f64>,ys:List<f64>,rows:List<Row>,}
fn xpos(p:u32,d:Domain)->u32 {return rem_or(p,d.width,0);}
fn ypos(p:u32,d:Domain)->u32 {return quot_or(p,d.width,0);}
fn enqueue(w:Walk,p:u32,id:u32,x:f64,y:f64)->Walk {
    return Walk{..w,labels:w.labels.set(p,id),xs:w.xs.set(p,x),ys:w.ys.set(p,y),
        queue:w.queue.set(w.tail,p),tail:w.tail+1};
}
// A single grid step can only cross an edge once. Use the extent as
// the sentinel for a missing neighbor on a nonperiodic axis.
fn adjacent(x:u32,size:u32,delta:f64,wrap:Bool)->u32 {
    if delta==0f64 { return x; }
    if delta<0f64 {
        if x>0 { return x-1; }
        return if wrap { size-1 } else { size };
    }
    return if x+1==size && wrap { 0 } else { x+1 };
}
record Origin { x:u32,y:u32,u:f64,v:f64, }
fn neighbor(d:Domain,active:List<Bool>,w:Walk,id:u32,p:Origin,step:XY)->Walk {
    let x=adjacent(p.x,d.width,step.x,d.wrapX);
    let y=adjacent(p.y,d.height,step.y,d.wrapY);
    if x==d.width || y==d.height {return w;}
    let q=y*d.width+x;
    if !active.at_or(q,false) {return w;}
    let mark=w.labels.at_or(q,0);
    let a=p.u+step.x;
    let b=p.v+step.y;
    if mark==0 {return enqueue(w,q,id,a,b);}
    if mark!=id {return w;}
    if d.wrapX && !w.wx && w.xs.at_or(q,0f64)!=a {return Walk{..w,wx:true,wy:w.wy || (d.wrapY && w.ys.at_or(q,0f64)!=b)};}
    if d.wrapY && !w.wy && w.ys.at_or(q,0f64)!=b {return Walk{..w,wy:true};}
    return w;
}
fn visit(d:Domain,active:List<Bool>,steps:List<XY>,id:u32,w:Walk)->Walk {
    let p=w.queue.at_or(w.head,0);
    let origin=Origin{x:xpos(p,d),y:ypos(p,d),u:w.xs.at_or(p,0f64),v:w.ys.at_or(p,0f64)};
    var state:Walk=Walk{..w,head:w.head+1};
    for step in steps { state=neighbor(d,active,state,id,origin,step); }
    return state;
}
record Bounds {left:f64,top:f64,right:f64,bottom:f64,u:f64,v:f64,}
record Moments {xx:f64,yy:f64,xy:f64,}
fn extend(b:Bounds,q:XY)->Bounds {
    return Bounds{left:m.min(b.left,q.x),top:m.min(b.top,q.y),right:m.max(b.right,q.x),
        bottom:m.max(b.bottom,q.y),u:b.u+q.x,v:b.v+q.y};
}
fn recordMoment(s:Moments,q:XY,u:f64,v:f64)->Moments {
    let x=q.x-u;
    let y=q.y-v;
    return Moments{xx:s.xx+x*x,yy:s.yy+y*y,xy:s.xy+x*y};
}
fn orientation(s:Moments)->f64 {
    let eps=1e-12f64*(s.xx+s.yy);
    if m.abs(2f64*s.xy)<=eps {return if s.yy-s.xx>eps {1.5707963267948966f64} else {0f64};}
    return m.fround(0.5f64*m.atan2(2f64*s.xy,s.xx-s.yy));
}
fn chartRow(area:u32,wx:Bool,wy:Bool,d:Domain,id:u32,b:Bounds,s:Moments)->Row {
    let x=if d.wrapX {mod(b.left,real(d.width))} else {b.left};
    let y=if d.wrapY {mod(b.top,real(d.height))} else {b.top};
    let box=Box{x:x,y:y,width:b.right-b.left+1f64,height:b.bottom-b.top+1f64};
    let u=b.u/real(area)+(x-b.left)+0.5f64;
    let v=b.v/real(area)+(y-b.top)+0.5f64;
    return Row{id:id,area:area,bounds:box,offX:x-b.left,offY:y-b.top,u:u,v:v,
        centerX:if d.wrapX {mod(u,real(d.width))} else {u},centerY:if d.wrapY {mod(v,real(d.height))} else {v},
        angle:orientation(s),wx:wx,wy:wy,crossX:wx || x+box.width>real(d.width),
        crossY:wy || y+box.height>real(d.height),seedX:xpos(id-1,d),seedY:ypos(id-1,d)};
}
fn writePosition(w:Walk,d:Domain,row:Row,i:u32)->Walk {
    let p=w.queue.at_or(i,0);
    let q=xy(if w.wx {real(xpos(p,d))} else {w.xs.at_or(p,0f64)},if w.wy {real(ypos(p,d))} else {w.ys.at_or(p,0f64)});
    return Walk{..w,xs:w.xs.set(p,q.x+row.offX+0.5f64),ys:w.ys.set(p,q.y+row.offY+0.5f64)};
}
fn erase(w:Walk,i:u32)->Walk {
    let p=w.queue.at_or(i,0);
    return Walk{..w,labels:w.labels.set(p,4294967295),xs:w.xs.set(p,0f64),ys:w.ys.set(p,0f64)};
}
fn component(d:Domain,active:List<Bool>,steps:List<XY>,p:u32,s:Split)->Split {
    if !active.at_or(p,false) || s.walk.labels.at_or(p,0)!=0 {return s;}
    let reset=Walk{..s.walk,head:0,tail:0,wx:false,wy:false};
    let first=enqueue(reset,p,p+1,real(xpos(p,d)),real(ypos(p,d)));
    let w=repeat_until(length(active),first,fn(z)=>z.head>=z.tail,fn(i)=>fn(z)=>visit(d,active,steps,p+1,z));
    if real(w.tail)<d.minimum {
        let cleared=repeat_until(w.tail,w,fn(z)=>false,fn(i)=>fn(z)=>erase(z,i));
        return Split{..s,walk:cleared};
    }
    let inf=m.infinity();
    var b:Bounds=Bounds{left:inf,right: -inf,top:inf,bottom: -inf,u:0f64,v:0f64};
    var points:Buffer<XY>=Buffer.empty();
    for i in seq(w.tail) {
        let key=w.queue.at_or(i,0);
        let x=if w.wx {real(xpos(key,d))} else {w.xs.at_or(key,0f64)};
        let y=if w.wy {real(ypos(key,d))} else {w.ys.at_or(key,0f64)};
        b=extend(b,xy(x,y));
        points=points.push(xy(x,y));
    }
    var moments:Moments=Moments{xx:0f64,yy:0f64,xy:0f64};
    for q in points.freeze() {moments=recordMoment(moments,q,b.u/real(w.tail),b.v/real(w.tail));}
    let row=chartRow(w.tail,w.wx,w.wy,d,p+1,b,moments);
    let shifted=repeat_until(w.tail,w,fn(z)=>false,fn(i)=>fn(z)=>writePosition(z,d,row,i));
    return Split{walk:shifted,rows:s.rows.push(row),count:s.count+1};
}
pub fn flood(values:List<f64>,d:Domain,diagonal:Bool,threshold:f64,flip:Bool,divisor:f64)->Field {
    let four=[xy(1f64,0f64),xy(-1f64,0f64),xy(0f64,1f64),xy(0f64,-1f64)];
    let steps=if diagonal {four.concat([xy(1f64,1f64),xy(-1f64,1f64),xy(1f64,-1f64),xy(-1f64,-1f64)])} else {four};
    let count=length(values);
    let active=values.map(fn(x)=>(x/divisor>=threshold)!=flip);
    let w=Walk{labels:buffer_fill(count,0),xs:buffer_fill(count,0f64),ys:buffer_fill(count,0f64),
        queue:buffer_fill(count,0),head:0,tail:0,wx:false,wy:false};
    let initial=Split{walk:w,rows:Buffer.empty(),count:0};
    let result=repeat_until(count,initial,fn(s)=>s.count>32768,fn(p)=>fn(s)=>component(d,active,steps,p,s));
    return Field{labels:result.walk.labels.freeze().map(fn(id)=>if id==4294967295 {0} else {id}),
        xs:result.walk.xs.freeze(),ys:result.walk.ys.freeze(),rows:result.rows.freeze()};
}

fn hash(text:String,initial:u32)->u32 {
    return repeat_until(string_byte_len(text),initial,fn(h)=>false,fn(i)=>fn(h)=>
        (h^string_byte_at(text,i).fold(fn(c)=>c,fn(unit)=>0))*16777619);
}
fn random(base:u32,slot:String)->f64 {
    return scramble(hash(slot,base));
}
fn scramble(h:u32)->f64 {
    let a=(h^wrapping_shr(h,16))*2146121005;
    let b=(a^wrapping_shr(a,15))*2221713035;
    return real(b^wrapping_shr(b,16))/4294967296f64;
}
record Region {id:u32,area:u32,angle:f64,bounds:Box,u:f64,v:f64,x:f64,y:f64,seedX:u32,seedY:u32,key:String,}
record Options {width:u32,height:u32,kind:u32,degrees:f64,align:Bool,norm:Bool,}
fn snap(x:f64)->f64 {return if m.abs(x)<0.00000000000001f64 {0f64} else {x};}
fn constants(r:Region,o:Options,s:XY,palette:List<f64>)->List<f64> {
    let b=r.bounds;
    if o.kind==0 {return [real(r.area)];}
    if o.kind==1 {return [r.angle];}
    if o.kind==2 {return [r.x/s.x,r.y/s.y];}
    if o.kind==3 {return [b.x/s.x,b.y/s.y,b.width/s.x,b.height/s.y];}
    if o.kind==9 {return [(real(r.seedX)+0.5f64)/s.x,(real(r.seedY)+0.5f64)/s.y];}
    if o.kind==5 {return [b.x,b.y,b.width,b.height];}
    if o.kind==6 {
        let angle=rad(o.degrees)+(if o.align {r.angle} else {0f64});
        return [snap(m.cos(angle)),snap(m.sin(angle)),r.u,r.v];
    }
    if o.kind==4 {return [];}
    let base=hash(r.key,2166136261);
    if o.kind==7 {return [random(base,"value")];}
    if length(palette)>0 {
        let i=g.unsigned(floor(random(base,"palette")*real(length(palette))/4f64))*4;
        return seq(4).map(fn(j)=>palette.at_or(i+j,0f64));
    }
    return [floor(random(base,"red")*256f64),floor(random(base,"green")*256f64),floor(random(base,"blue")*256f64),255f64];
}
fn gradients(labels:List<f64>,pos:List<f64>,slots:List<u32>,values:List<List<f64>>)->List<f64> {
    let span=length(values);
    var low:Buffer<f64>=buffer_fill(span,1000000000000000f64);
    var high:Buffer<f64>=buffer_fill(span,-1000000000000000f64);
    var projections:Buffer<f64>=Buffer.empty();

        for p in seq(length(labels)) {
            let j=slots.at_or(p,0);
            let a=values.at_or(j,[]);
            let t=a.at_or(0,0f64)*(pos.at_or(p*2,0f64)-a.at_or(2,0f64))+a.at_or(1,0f64)*(pos.at_or(p*2+1,0f64)-a.at_or(3,0f64));
            projections=projections.push(t);
            if labels.at_or(p,0f64)>0f64 {
                let l=low.at_or(j,0f64);
                let h=high.at_or(j,0f64);
                low=low.set(j,m.min(t,l));
                high=high.set(j,m.max(t,h));
            }
        }
    let lo=low.freeze();
    let hi=high.freeze();
    let proj=projections.freeze();
    return slots.map_indexed(fn(p)=>fn(j)=>gradientValue(proj.at_or(p,0f64),lo.at_or(j,0f64),hi.at_or(j,0f64)));
}
fn gradientValue(t:f64,l:f64,h:f64)->f64 {
    return if h-l<=0.000000000001f64 {0.5f64} else {(t-l)/(h-l)};
}
pub fn mapRegions(labels:List<f64>,pos:List<f64>,rows:List<Region>,o:Options,palette:List<f64>)->List<f64> {
    let s=if o.norm {xy(real(o.width),real(o.height))} else {xy(1f64,1f64)};
    let k=o.kind;
    let values=rows.map(fn(r)=>constants(r,o,s,palette));
    var lookup:Buffer<u32>=buffer_fill(length(labels)+1,0);
    var idx:u32=0;
    for r in rows {lookup=lookup.set(r.id,idx);idx=idx+1;}
    let index=lookup.freeze();
    let slots=labels.map(fn(id)=>index.at_or(g.unsigned(id),0));
    let gradient=if k==6 {gradients(labels,pos,slots,values)} else {[]};
    let channels:u32=if k==3 || k==8 {4} else {if k==2 || k==4 || k==5 || k==9 {2} else {1}};
    let zeros=buffer_fill(channels,0f64).freeze();
    var output:Buffer<f64>=Buffer.empty();
    for p in seq(length(labels)) {
        let j=slots.at_or(p,0);
        let a=values.at_or(j,[]);
        let x=pos.at_or(p*2,0f64);
        let y=pos.at_or(p*2+1,0f64);
        let pixel=if labels.at_or(p,0f64)==0f64 {zeros}
            else {if k==4 {[x/s.x,y/s.y]}
            else {if k==5 {[(x-a.at_or(0,0f64))/a.at_or(2,1f64),(y-a.at_or(1,0f64))/a.at_or(3,1f64)]}
            else {if k==6 {[gradient.at_or(p,0f64)]} else {a}}}};
        for v in pixel {output=output.push(v);}
    }
    return output.freeze();
}
pub fn texel(u:f64,v:f64,width:u32,height:u32)->u32 {
    return g.unsigned(floor(v*real(height)))*width+g.unsigned(floor(u*real(width)));
}

record Bake {left:f64,top:f64,dx:f64,dy:f64,samples:u32,stride:u32,}
record Point {x:f64,y:f64,center:Bool,}
pub fn bake(bounds:List<f64>,w:u32,h:u32,samples:u32)->Bake {
    let l=bounds.at_or(0,0f64);
    let t=bounds.at_or(1,0f64);
    return Bake{left:l,top:t,dx:(bounds.at_or(2,0f64)-l)/real(w),dy:(bounds.at_or(3,0f64)-t)/real(h),
        samples:samples,stride:if samples==1 {1} else {1+samples*samples}};
}
pub fn bakeLine(b:Bake,y:u32,width:u32)->List<Point> {
    return seq(width*b.stride).map(fn(i)=>bakePoint(b,y,i));
}
fn bakePoint(b:Bake,y:u32,i:u32)->Point {
    let k=rem_or(i,b.stride,0);
    let t=if k==0 {0} else {k-1};
    let u=if k==0 {0.5f64} else {(real(rem_or(t,b.samples,0))+0.5f64)/real(b.samples)};
    let v=if k==0 {0.5f64} else {(real(quot_or(t,b.samples,0))+0.5f64)/real(b.samples)};
    return Point{x:b.left+(real(quot_or(i,b.stride,0))+u)*b.dx,y:b.top+(real(y)+v)*b.dy,center:k==0};
}
record Hit {distance:f64,value:f64,height:f64,}
record Plane {signed:f64,value:f64,height:f64,coverage:f64,}
fn reduceHit(b:Bake,points:List<Hit>,p:u32)->Plane {
    let base=p*b.stride;
    let count=b.samples*b.samples;
    let empty=Hit{distance:1f64,value:0f64,height:0f64};
    let center=points.at_or(base,empty);
    var hits:f64=0f64;
    var sum:f64=0f64;
    for k in seq(count) {
        let q=points.at_or(base+b.stride-count+k,empty);
        if q.distance<=0f64 {hits=hits+1f64;sum=sum+q.value;}
    }
    return Plane{signed:center.distance,value:sum/real(count),height:center.height,coverage:hits/real(count)};
}
pub fn bakePlanes(b:Bake,points:List<Hit>)->List<Plane> {
    return seq(quot_or(length(points),b.stride,0)).map(fn(i)=>reduceHit(b,points,i));
}
record Window {base:f64,requested:f64,span:f64,origin:f64,}
pub fn defaultRank(size:u32)->u32 {return if size>=4 && size<=64 {size} else {32};}
pub fn rankExtent(size:f64,rank:f64)->f64 {return rank*m.max(1f64,n.round(size/rank));}
pub fn window(base:f64,size:f64,other:f64,scale:f64,expand:Bool,wrap:Bool,step:f64,offset:f64,tile:f64)->Window {
    let requested=base*scale*(if expand {size/m.min(size,other)} else {1f64});
    let span=if (expand || scale!=1f64) && wrap && step>0f64 {m.max(step,n.round(requested/step)*step)} else {requested};
    return Window{base:base,requested:requested,span:span,origin:offset+(if wrap {mod(tile,1f64)} else {tile})*span};
}
pub fn centers(origin:f64,span:f64,size:u32)->List<f64> {
    return seq(size).map(fn(i)=>origin+(real(i)+0.5f64)*span/real(size));
}

fn digit(h:u32,i:u32)->u32 {return (h^(48+rem_or(i,10,0)))*16777619;}
fn pick(salt:u32,id:u32)->f64 {
    let a=if id>=1000 {digit(salt,quot_or(id,1000,0))} else {salt};
    let b=if id>=100 {digit(a,quot_or(id,100,0))} else {a};
    let c=if id>=10 {digit(b,quot_or(id,10,0))} else {b};
    return scramble(digit(c,id));
}
record Selector {ids:List<u32>,types:List<u32>,all:Bool,anyType:Bool,first:u32,last:u32,low:u32,high:u32,invert:Bool,key:String,fraction:f64,}
record Selection {ids:List<u32>,data:List<f64>,}
fn flags(ids:List<u32>,all:Bool)->List<Bool> {
    var table:Buffer<Bool>=buffer_fill(4097,all);
    for i in ids {table=table.set(i,true);}
    return table.freeze();
}
fn allowed(s:Selector,salt:u32,id:u32,t:u32)->Bool {
    return id>=s.first && id<=s.last && t>=s.low && t<=s.high && pick(salt,id)<s.fraction;
}
pub fn select(ids:List<f64>,types:List<f64>,coverage:List<f64>,divisor:f64,s:Selector)->Selection {
    let chosen=flags(s.ids,s.all);
    let kinds=flags(s.types,s.anyType);
    let salt=hash(s.key,2166136261);
    var found:Buffer<Bool>=buffer_fill(4097,false);
    var data:Buffer<f64>=Buffer.empty();
    for p in seq(length(ids)) {
        let id=g.unsigned(ids.at_or(p,0f64));
        let t=g.unsigned(types.at_or(p,0f64));
        let take=id!=0 && (s.invert!=(chosen.at_or(id,false) && kinds.at_or(t,false) && allowed(s,salt,id,t)));
        if take {found=found.set(id,true);}
        data=data.push(if take {coverage.at_or(p,0f64)/divisor} else {0f64});
    }
    let marked=found.freeze();
    var selected:Buffer<u32>=Buffer.empty();
    for i in seq(4097) {if marked.at_or(i,false) {selected=selected.push(i);}}
    return Selection{ids:selected.freeze(),data:data.freeze()};
}
record Stamp {visiblePixels:u32,coverageSum:f64,firstX:f64,firstY:f64,lastX:f64,lastY:f64,}
pub fn inspect(data:List<f64>,w:u32,h:u32)->Stamp {
    var r:Stamp=Stamp{visiblePixels:0,coverageSum:0f64,firstX:real(w),firstY:real(h),lastX:0f64,lastY:0f64};
    for p in seq(length(data)) {
        let c=data.at_or(p,0f64);
        if c>0f64 {
            let x=real(rem_or(p,w,0));
            let y=real(quot_or(p,w,0));
            r=Stamp{visiblePixels:r.visiblePixels+1,coverageSum:r.coverageSum+c,firstX:m.min(x,r.firstX),
                firstY:m.min(y,r.firstY),lastX:m.max(x+1f64,r.lastX),lastY:m.max(y+1f64,r.lastY)};
        }
    }
    return r;
}
pub fn normal(data:List<f64>,max:f64,premul:Bool)->List<f64> {
    let alpha=if premul {data.at_or(3,0f64)/m.max(max,1f64)} else {1f64};
    if alpha==0f64 {return [0f64,0f64,1f64];}
    return seq(3).map(fn(i)=>normalUnit(data.at_or(i,0f64),max)/alpha);
}
fn normalUnit(v:f64,max:f64)->f64 {return if max>0f64 {2f64*v/max-1f64} else {v};}
record Transform {angle:f64,scale:List<f64>,offset:List<f64>,opacity:f64,by:u32,textures:u32,key:String,}
record Sample {weight:f64,index:u32,u:f64,v:f64,}
fn mapped(t:Transform,salt:u32,c:f64,s:f64,id:u32,shape:u32,a:f64,b:f64,w:f64)->Sample {
    let index=if t.by==2 {g.unsigned(floor(pick(salt,id)*real(t.textures)))} else {if t.by==1 {id-1} else {shape-1}};
    return Sample{weight:w*t.opacity,index:rem_or(index,t.textures,0),
        u:(0.5f64+c*a-s*b)*t.scale.at_or(0,1f64)+t.offset.at_or(0,0f64),
        v:(0.5f64+s*a+c*b)*t.scale.at_or(1,1f64)+t.offset.at_or(1,0f64)};
}
pub fn scatter(ids:List<f64>,types:List<f64>,uv:List<f64>,weights:List<f64>,t:Transform)->List<Sample> {
    let salt=hash(t.key,2166136261);
    let c=m.cos(rad(t.angle));
    let s=m.sin(rad(t.angle));
    return weights.map_indexed(fn(p)=>fn(w)=>mapped(t,salt,c,s,g.unsigned(ids.at_or(p,0f64)),g.unsigned(types.at_or(p,0f64)),
        uv.at_or(p*2,0f64)-0.5f64,uv.at_or(p*2+1,0f64)-0.5f64,w));
}
pub fn gray(previous:f64,divisor:f64,solid:f64,value:f64,tint:Bool,w:f64)->f64 {
    let old=previous/divisor;
    let next=solid*value*(if tint {old} else {1f64});
    return old+(next-old)*w;
}
pub fn amount(w:f64,a:f64,b:f64)->f64 {return unit(w*a*b);}
pub fn opacity(w:f64,old:f64,tint:Bool)->f64 {return if tint {old} else {w+old*(1f64-w)};}
pub fn blend(old:f64,solid:f64,sample:f64,w:f64,was:f64,alpha:f64,tint:Bool)->f64 {
    let value=solid*sample;
    return if tint {old*(1f64-w+value*w)} else {(value*w+old*was*(1f64-w))/alpha};
}

pub fn salt(key:String)->u32 {return hash(key,2166136261);}
pub fn draw(slot:String,seed:u32)->f64 {return random(seed,slot);}
pub fn signed(slot:String,seed:u32)->f64 {return random(seed,slot)*2f64-1f64;}
pub fn periodic(x:f64,size:f64)->f64 {return mod(x,size);}
record Course {requested:f64,effective:f64,phases:List<f64>,}
pub fn offsets(count:u32,step:f64,wrap:Bool)->Course {
    let size=real(count);
    let steps=(if step<0f64 {-1f64} else {if step>0f64 {1f64} else {step}})*n.round(m.abs(step)*size);
    let phases=seq(count).map(fn(i)=>if wrap {mod(real(i)*steps,size)/size} else {mod(real(i)*step,1f64)});
    return Course{requested:step,effective:if wrap {steps/size} else {step},phases:phases};
}
record TileGrid {cols:u32,rows:u32,u:Bool,v:Bool,aspect:f64,}
record Extent {sx:f64,sy:f64,cos:f64,sin:f64,min:List<f64>,max:List<f64>,count:f64,}
fn limits(x:f64,r:f64,size:f64,wrap:Bool)->XY {
    let eps=1f64/1099511627776f64;
    let lo=floor((x-r-eps)*size);
    let hi=floor((x+r+eps)*size);
    return if wrap {xy(lo,hi)} else {xy(m.max(0f64,lo),m.min(size-1f64,hi))};
}
pub fn extent(grid:TileGrid,center:List<f64>,size:List<f64>,angle:f64)->Extent {
    let sx=size.at_or(0,1f64)*grid.aspect/real(grid.cols);
    let sy=size.at_or(1,1f64)/real(grid.rows);
    let c=m.cos(rad(angle));
    let s=m.sin(rad(angle));
    let ex=(m.abs(c)*sx+m.abs(s)*sy)/2f64/grid.aspect;
    let ey=(m.abs(s)*sx+m.abs(c)*sy)/2f64;
    let x=limits(center.at_or(0,0f64),ex,real(grid.cols),grid.u);
    let y=limits(center.at_or(1,0f64),ey,real(grid.rows),grid.v);
    return Extent{sx:sx,sy:sy,cos:c,sin:s,min:[x.x,y.x],max:[x.y,y.y],
        count:m.max(0f64,1f64+x.y-x.x)*m.max(0f64,1f64+y.y-y.x)};
}
record Copy {bucket:u32,x:f64,y:f64,}
pub fn copies(grid:TileGrid,center:List<f64>,box:Extent)->List<Copy> {
    let left=box.min.at_or(0,0f64);
    let top=box.min.at_or(1,0f64);
    let width=g.unsigned(m.max(0f64,box.max.at_or(0,0f64)+1f64-left));
    var output:Buffer<Copy>=Buffer.empty();
    for i in seq(g.unsigned(box.count)) {
        let x=left+real(rem_or(i,width,0));
        let y=top+real(quot_or(i,width,0));
        let u=if grid.u {mod(x,real(grid.cols))} else {x};
        let v=if grid.v {mod(y,real(grid.rows))} else {y};
        output=output.push(Copy{bucket:g.unsigned(v)*grid.cols+g.unsigned(u),
            x:center.at_or(0,0f64)-(x-u)/real(grid.cols),y:center.at_or(1,0f64)-(y-v)/real(grid.rows)});
    }
    return output.freeze();
}
fn phase(x:f64,wrap:Bool)->f64 {
    let scale=1099511627776f64;
    let k=n.round(x*scale);
    return (if wrap {mod(k,scale)} else {k})/scale;
}
fn tilePoint(grid:TileGrid,q:Point)->Copy {
    let x=phase(q.x,grid.u);
    let y=phase(q.y,grid.v);
    let outside=x<0f64 || y<0f64 || x>=1f64 || y>=1f64;
    return Copy{bucket:if outside {grid.cols*grid.rows} else {texel(x,y,grid.cols,grid.rows)},x:x,y:y};
}
pub fn tileLine(grid:TileGrid,b:Bake,y:u32,w:u32,start:u32)->List<Copy> {
    return seq(w*b.stride).map(fn(i)=>tilePoint(grid,bakePoint(b,y,i+start*b.stride)));
}
pub fn local(u:f64,v:f64,x:f64,y:f64,aspect:f64,c:f64,s:f64,sx:f64,sy:f64)->XY {
    let dx=(u-x)*aspect;
    let dy=v-y;
    return xy(0.5f64+(c*dx+s*dy)/sx,0.5f64+(c*dy-s*dx)/sy);
}
record InkHit {id:u32,row:u32,stampId:u32,rgba:List<f64>,opacity:f64,}
record Pixel {r:f64,g:f64,b:f64,a:f64,coverage:f64,id:u32,row:u32,stampId:u32,}
fn blank()->Pixel {return Pixel{r:0f64,g:0f64,b:0f64,a:0f64,coverage:0f64,id:0,row:0,stampId:0};}
fn paint(p:Pixel,q:InkHit)->Pixel {
    let w=(1f64-p.a)*q.opacity*q.rgba.at_or(3,0f64);
    return Pixel{r:p.r+q.rgba.at_or(0,0f64)*w,g:p.g+q.rgba.at_or(1,0f64)*w,b:p.b+q.rgba.at_or(2,0f64)*w,
        a:p.a+w,coverage:p.coverage+(1f64-p.coverage)*q.opacity,
        id:if p.id==0 {q.id} else {p.id},row:if p.id==0 {q.row} else {p.row},stampId:if p.id==0 {q.stampId} else {p.stampId}};
}
fn composite(hits:List<InkHit>,bg:List<f64>)->Pixel {
    let p=foldl(hits,blank(),fn(q)=>fn(total)=>paint(total,q));
    let w=(1f64-p.a)*bg.at_or(3,0f64);
    return Pixel{..p,r:p.r+bg.at_or(0,0f64)*w,g:p.g+bg.at_or(1,0f64)*w,b:p.b+bg.at_or(2,0f64)*w,a:p.a+w};
}
fn reduceTile(b:Bake,pixels:List<Pixel>,i:u32)->Pixel {
    let start=i*b.stride;
    let count=b.samples*b.samples;
    let p=pixels.at_or(start,blank());
    var sum:Pixel=blank();
    for k in seq(count) {
        let t=pixels.at_or(start+b.stride-count+k,blank());
        sum=Pixel{..sum,r:sum.r+t.r,g:sum.g+t.g,b:sum.b+t.b,a:sum.a+t.a,coverage:sum.coverage+t.coverage};
    }
    let a=if sum.a==0f64 {1f64} else {sum.a};
    return Pixel{..p,r:sum.r/a,g:sum.g/a,b:sum.b/a,a:sum.a/real(count),coverage:unit(sum.coverage/real(count))};
}
pub fn tilePixels(b:Bake,hits:List<List<InkHit>>,bg:List<f64>)->List<Pixel> {
    let pixels=hits.map(fn(group)=>composite(group,bg));
    return seq(quot_or(length(pixels),b.stride,0)).map(fn(i)=>reduceTile(b,pixels,i));
}

record Choice {index:u32,coverage:f64,miss:Bool,}
fn proximity(k:u32,samples:u32)->f64 {
    let a=(real(rem_or(k,samples,0))+0.5f64)/real(samples)-0.5f64;
    let b=(real(quot_or(k,samples,0))+0.5f64)/real(samples)-0.5f64;
    return a*a+b*b;
}
fn chooseHit(hits:List<Bool>,b:Bake,i:u32)->Choice {
    let base=i*b.stride;
    let center=hits.at_or(base,false);
    let count=b.samples*b.samples;
    var selected:u32=base;
    var closest:f64=2f64;
    var total:u32=0;
    for k in seq(count) {
        let j=base+b.stride-count+k;
        if hits.at_or(j,false) {
            total=total+1;
            let d=proximity(k,b.samples);
            if !center && d<closest {selected=j;closest=d;}
        }
    }
    return Choice{index:selected,coverage:real(total)/real(count),miss:center && total==0};
}
pub fn splat(hits:List<Bool>,b:Bake)->List<Choice> {
    return seq(quot_or(length(hits),b.stride,0)).map(fn(i)=>chooseHit(hits,b,i));
}
pub fn extrusion(distance:f64,x:f64,y:f64,z:f64,half:f64,rounding:f64)->f64 {
    let edge=m.max(distance,m.max(m.abs(x)-0.5f64,m.abs(z)-0.5f64))+rounding;
    let cap=m.abs(y)-half+rounding;
    return m.hypot(m.max(0f64,edge),m.max(0f64,cap))+m.min(0f64,m.max(edge,cap))-rounding;
}
pub fn advance(t:f64,d:f64,epsilon:f64,safety:f64,size:f64)->f64 {
    return t-m.max(epsilon,d*safety)/size;
}
record Ray {lo:f64,hi:f64,miss:Bool,}
pub fn intersect(origin:List<f64>,direction:List<f64>,box:List<f64>,extent:f64,bottom:f64)->Ray {
    var ray:Ray=Ray{lo:m.max(-extent,bottom),hi:extent,miss:false};
    for axis in seq(3) {
        let d=direction.at_or(axis,0f64);
        let q=origin.at_or(axis,0f64);
        let b=box.at_or(axis,0f64);
        if m.abs(d)<0.000000000001f64 {
            if m.abs(q)>b {ray=Ray{..ray,miss:true};}
        } else {
            let a=(-b-q)/d;
            let f=(b-q)/d;
            ray=Ray{..ray,lo:m.max(ray.lo,m.min(a,f)),hi:m.min(ray.hi,m.max(a,f))};
        }
    }
    return ray;
}
fn wrapUv(v:f64,address:u32)->f64 {
    return if address==1 {v-floor(v)} else {if address==2 {unit(v)} else {v}};
}
pub fn uv(q:List<f64>,half:List<f64>,mode:u32,angle:f64,scale:List<f64>,offset:List<f64>,address:u32)->List<f64> {
    let x=q.at_or(0,0f64);
    let y=q.at_or(1,0f64);
    let z=q.at_or(2,0f64);
    let pi=3.141592653589793f64;
    let size=m.hypot_all(q);
    let ratio=y/(if size==0f64 {1f64} else {size});
    let u=if mode==0 {0.5f64+x/(2f64*half.at_or(0,1f64))} else {0.5f64+m.atan2(z,x)/(2f64*pi)};
    let v=if mode==0 {0.5f64+z/(2f64*half.at_or(2,1f64))} else {if mode==1 {0.5f64-y/(2f64*half.at_or(1,1f64))}
        else {0.5f64-m.asin(m.max(-1f64,m.min(1f64,ratio)))/pi}};
    let c=m.cos(rad(angle));
    let s=m.sin(rad(angle));
    let dx=u-0.5f64;
    let dy=v-0.5f64;
    return [wrapUv((0.5f64+c*dx-s*dy)*scale.at_or(0,1f64)+offset.at_or(0,0f64),address),
        wrapUv((0.5f64+s*dx+c*dy)*scale.at_or(1,1f64)+offset.at_or(1,0f64),address)];
}

record Association {id:u32,shapeId:u32,}
pub fn replacements(ids:List<u32>,shapeId:u32)->List<Association> {
    return ids.map(fn(i)=>Association{id:i,shapeId:shapeId});
}
fn validId(x:f64)->Bool {return x>=1f64 && x<=4096f64 && x==floor(x);}
record Relations {valid:Bool,visible:List<Association>,}
pub fn associations(ids:List<f64>,shapes:List<f64>,coverage:List<f64>,max:f64)->Relations {
    var table:Buffer<u32>=buffer_fill(4097,0);
    var visible:Buffer<Association>=Buffer.empty();
    var valid:Bool=true;
    for p in seq(length(ids)) {
        let a=ids.at_or(p,0f64);
        let b=shapes.at_or(p,0f64);
        let c=coverage.at_or(p,0f64);
        if a!=0f64 || b!=0f64 || c!=0f64 {
            if validId(a) && validId(b) && c/max>0f64 && c/max<=1f64 {
                let i=g.unsigned(a);
                let j=g.unsigned(b);
                let previous=table.at_or(i,0);
                if previous==0 {
                    visible=visible.push(Association{id:i,shapeId:j});
                    table=table.set(i,j);
                } else {if previous!=j {valid=false;}}
            } else {valid=false;}
        }
    }
    return Relations{valid:valid,visible:visible.freeze()};
}
