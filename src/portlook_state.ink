module StudioPortLookState;
import "js_math.ink" as m;
import "js_number.ink" as n;

fn indices(size:u32)->List<u32> {
    return buffer_fill(size,0).freeze().map_indexed(fn(i)=>fn(v)=>i);
}

record Shelf {x:f64,y:f64,next:f64,height:f64,full:Bool,}
pub fn allocate(x:f64,y:f64,shelf:f64,w:f64,h:f64,width:f64,limit:f64)->Shelf {
    let wrap=x+w>width;
    let left=if wrap {0f64} else {x};
    let top=if wrap {y+shelf} else {y};
    return Shelf{x:left,y:top,next:left+w,height:if wrap {h} else {m.max(shelf,h)},full:top+h>limit};
}
pub fn color(rgb:f64)->List<f64> {
    return [n.bit_and(n.unsigned_right(rgb,16f64),255f64),n.bit_and(n.unsigned_right(rgb,8f64),255f64),n.bit_and(rgb,255f64),255f64];
}
pub fn encodeNormal(x:f64,y:f64,z:f64)->List<f64> {
    let scale=m.max(m.abs(x),m.max(m.abs(y),m.abs(z)));
    let values=[x/scale,y/scale,z/scale];
    let length=m.hypot_all(values);
    return values.map(fn(v)=>n.round(128f64+127f64*v/length));
}
record Axis {scale:f64,phase:f64,}
pub fn slip(start:f64,span:f64,to:f64,size:f64,flip:Bool)->Axis {
    if span==1f64 {return Axis{scale:0f64,phase:to+size*0.5f64};}
    let scale=(size-1f64)/(span-1f64)*(if flip {-1f64} else {1f64});
    let offset=if flip {size-1f64} else {0f64};
    return Axis{scale:scale,phase:to+0.5f64+offset-(start+0.5f64)*scale};
}
pub fn cell(from:f64,delta:f64,span:f64)->f64 {return from+delta*span;}
pub fn shell(front:f64,back:f64,lo:f64,span:f64)->List<f64> {
    if span==0f64 {return [0f64,0f64,0f64];}
    let a=n.round((front-lo)/span*4095f64);
    let b=n.round((back-lo)/span*4095f64);
    let key=a+b*4096f64;
    return [n.bit_and(key,255f64),n.bit_and(n.right(key,8f64),255f64),n.right(key,16f64)];
}

// Triangle order is observable by the chart, shadow and projection tables.
record Weight {a:f64,b:f64,c:f64,}
fn weight(d:f64,x:f64,y:f64)->Weight {return Weight{a:(d-x-y)/d,b:x/d,c:y/d};}
pub fn subdivide(divisions:u32)->List<Weight> {
    var rows:Buffer<Weight>=Buffer.empty();
    let d=f64_from_u32(divisions);
    for j in indices(divisions) {
        let y=f64_from_u32(j);
        for i in indices(divisions-j) {
            let x=f64_from_u32(i);
            let right=weight(d,x+1f64,y);
            let down=weight(d,x,y+1f64);
            rows=rows.push(weight(d,x,y)).push(right).push(down);
            if i+j+2<=divisions {rows=rows.push(down).push(right).push(weight(d,x+1f64,y+1f64));}
        }
    }
    return rows.freeze();
}
pub fn interpolate(a:f64,b:f64,c:f64,wa:f64,wb:f64,wc:f64)->f64 {return a*wa+b*wb+c*wc;}
pub fn quad(origin:List<f64>,right:List<f64>,up:List<f64>)->List<f64> {
    var points:Buffer<f64>=Buffer.empty();
    for v in [1f64,0f64] {
        for u in [0f64,1f64] {
            for i in indices(3) {
                points=points.push(origin.at_or(i,0f64)+right.at_or(i,0f64)*u+up.at_or(i,0f64)*v);
            }
        }
    }
    return points.freeze();
}
pub fn uv(start:f64,span:f64,t:f64)->f64 {return start+0.5f64+(span-1f64)*t;}
record Rect {x:f64,y:f64,width:f64,height:f64,}
pub fn outside(rect:Rect,w:f64,h:f64)->Bool {
    return rect.x<0f64||rect.y<0f64||rect.width<1f64||rect.height<1f64||rect.x+rect.width>w||rect.y+rect.height>h;
}
pub fn invalidRange(first:f64,count:f64,size:f64)->Bool {
    return first<0f64||count<1f64||n.remainder(first,3f64)!=0f64||n.remainder(count,3f64)!=0f64||(first+count)*5f64>size;
}
pub fn revision(last:f64)->f64 {return last+1f64;}
pub fn complete(first:f64,last:f64,requested:f64,current:f64)->Bool {return first==requested+1f64&&last==current;}
pub fn retained(size:u32)->Bool {return size<=32;}
record Row {from:f64,to:f64,destination:f64,}
pub fn copyRow(x:f64,y:f64,width:f64,w:f64,row:f64)->Row {
    let start=row*w*4f64;
    return Row{from:start,to:start+w*4f64,destination:((row+y)*width+x)*4f64};
}
pub fn budget(current:f64,w:f64,h:f64)->f64 {return current-(w+1f64)*(h+1f64);}

record Footprint {skip:Bool,count:f64,mx:f64,my:f64,hx:f64,hy:f64,}
pub fn footprint(ux:f64,vx:f64,uy:f64,vy:f64)->Footprint {
    let dx=ux*ux+vx*vx; let dy=uy*uy+vy*vy; let skew=ux*uy+vx*vy;
    let skip=0.5f64*(dx+dy+m.hypot_all([dx-dy,2f64*skew]))<=1f64;
    let count=if m.abs(ux*vx)<=1e-7f64&&m.abs(uy*vy)<=1e-7f64 {1f64} else {4f64};
    let mx=if dx>=dy {ux} else {uy}; let my=if dx>=dy {vx} else {vy};
    let nx=if dx>=dy {uy} else {ux}; let ny=if dx>=dy {vy} else {vx};
    return Footprint{skip:skip,count:count,mx:mx,my:my,
        hx:m.max(0.0001f64,(m.abs(mx)/count+m.abs(nx))*0.5f64),
        hy:m.max(0.0001f64,(m.abs(my)/count+m.abs(ny))*0.5f64)};
}
record Strip {left:f64,right:f64,top:f64,bottom:f64,area:f64,}
pub fn strip(fp:Footprint,i:f64,u:f64,v:f64,w:f64,h:f64)->Strip {
    let phase=(i+0.5f64)/fp.count-0.5f64;
    let x=u+fp.mx*phase; let y=v+fp.my*phase;
    let left=m.max(0f64,x-fp.hx); let right=m.min(w,x+fp.hx);
    let top=m.max(0f64,y-fp.hy); let bottom=m.min(h,y+fp.hy);
    return Strip{left:left,right:right,top:top,bottom:bottom,area:(right-left)*(bottom-top)};
}
pub fn selectColor(sum:List<f64>,marks:List<f64>,area:f64,protectedColors:List<f64>,colors:List<f64>,
    swatches:List<f64>,alpha:f64,coverage:f64,tolerance:f64)->f64 {
    let total=sum.at_or(3,0f64);
    if !(total>0f64)||total<area*alpha {return -1f64;}
    var winner:f64=-1f64;
    var highest:f64=-1f64;
    for i in indices(length(protectedColors)) {
        let score=marks.at_or(i,0f64);
        if score>=total*coverage&&score>highest {winner=protectedColors.at_or(i,0f64);highest=score;}
    }
    if winner>=0f64 {return winner;}
    let r=sum.at_or(0,0f64)/(255f64*total);
    let g=sum.at_or(1,0f64)/(255f64*total);
    let b=sum.at_or(2,0f64)/(255f64*total);
    var best:f64=4f64;
    var scores:Buffer<f64>=Buffer.empty();
    for i in indices(length(colors)) {
        let x=r-swatches.at_or(i*3,0f64);
        let y=g-swatches.at_or(i*3+1,0f64);
        let z=b-swatches.at_or(i*3+2,0f64);
        let score=x*x+y*y+z*z;
        scores=scores.push(score);
        best=m.min(best,score);
    }
    for i in indices(length(colors)) {
        if winner<0f64&&scores.at_or(i,0f64)<=best+tolerance {winner=colors.at_or(i,-1f64);}
    }
    return winner;
}

record Interval {first:f64,end:f64,}
record Segment {first:f64,end:f64,recipe:u32,edit:u32,}
pub fn segments(limit:f64,rules:List<Interval>,changes:List<Interval>)->List<Segment> {
    let none=Interval{first:limit,end:limit};
    var ri:u32=0; var ci:u32=0; var start:f64=0f64;
    var out:Buffer<Segment>=Buffer.empty();
    for step in indices(1+2*(length(rules)+length(changes))) {
        if start<limit {
            let r=rules.at_or(ri,none); let c=changes.at_or(ci,none);
            let stop=m.min(if r.first<=start {r.end} else {r.first},if c.first<=start {c.end} else {c.first});
            let recipe=if r.first<=start {ri} else {length(rules)};
            let edit=if c.first<=start {ci} else {length(changes)};
            out=out.push(Segment{first:start,end:stop,recipe:recipe,edit:edit});
            if stop==r.end {ri=ri+1;}
            if stop==c.end {ci=ci+1;}
            start=stop;
        }
    }
    return out.freeze();
}
pub fn shifted(x:f64,y:f64,right:f64,bottom:f64)->Rect {
    return Rect{x:x,y:y,width:right-x+1f64,height:bottom-y+1f64};
}
pub fn channels(colors:List<f64>)->List<f64> {
    var out:Buffer<f64>=Buffer.empty();
    for rgb in colors {
        let parts=color(rgb);
        for i in 0..3 {out=out.push(parts.at_or(i,0f64)/255f64);}
    }
    return out.freeze();
}

record Prefix {sums:List<f64>,marks:List<f64>,colors:List<f64>,carry:List<f64>,}
pub fn prefix(size:u32,data:List<f64>,above:List<f64>,accents:List<f64>,protect:List<f64>,carry:List<f64>,discover:Bool)->Prefix {
    let sums=prefixPlane(size,data,above,[],carry,false);
    let marks=if length(protect)>0 {prefixPlane(size,data,accents,protect,carry,true)} else {Plane{values:[],carry:[]}};
    var colors:Buffer<f64>=Buffer.empty();
    if discover {
        for i in indices(size) {
            if data.at_or(i*4+3,0f64)>=128f64 {colors=colors.push(rgb24(data,i*4));}
        }
    }
    var next:Buffer<f64>=Buffer.empty();
    for value in sums.carry {next=next.push(value);}
    for value in marks.carry {next=next.push(value);}
    return Prefix{sums:sums.values,marks:marks.values,colors:colors.freeze(),carry:next.freeze()};
}
record Plane {values:List<f64>,carry:List<f64>,}
fn rgb24(data:List<f64>,p:u32)->f64 {
    return data.at_or(p,0f64)*65536f64+data.at_or(p+1,0f64)*256f64+data.at_or(p+2,0f64);
}
fn prefixPlane(size:u32,data:List<f64>,above:List<f64>,protect:List<f64>,carry:List<f64>,marks:Bool)->Plane {
    var running:Buffer<f64>=buffer_fill(4,0f64);
    for i in 0..4 {running=running.set(i,carry.at_or(if marks {i+4} else {i},0f64));}
    var sums:Buffer<f64>=Buffer.empty();
    for i in indices(size) {
        let p=i*4;
        for c in 0..4 {
            let value=if marks {if protect.at_or(c,-1f64)==rgb24(data,p) {1f64} else {0f64}}
                else {if c==3 {1f64} else {data.at_or(p+c,0f64)}};
            let total=running.at_or(c,0f64)+(if data.at_or(p+3,0f64)>=128f64 {value} else {0f64});
            running=running.set(c,total);
            sums=sums.push(above.at_or(p+c,0f64)+total);
        }
    }
    return Plane{values:sums.freeze(),carry:running.freeze()};
}
fn cuts(lo:f64,hi:f64)->List<f64> {
    let a=floor(lo); let b=ceil(hi);
    let next=m.min(a+1f64,b);
    return [a,next,m.max(next,floor(hi)),b];
}
record Tap {a:f64,b:f64,c:f64,d:f64,weight:f64,}
record Filter {skip:Bool,area:f64,taps:List<Tap>,}
pub fn filterPlan(rect:Rect,u:f64,v:f64,ux:f64,vx:f64,uy:f64,vy:f64)->Filter {
    let fp=footprint(ux,vx,uy,vy);
    let stride=rect.width+1f64;
    var area:f64=0f64;
    var taps:Buffer<Tap>=Buffer.empty();
    for i in 0..4 {
        if !fp.skip&&f64_from_u32(i)<fp.count {
            let s=strip(fp,f64_from_u32(i),u-rect.x,v-rect.y,rect.width,rect.height);
            if s.right>s.left&&s.bottom>s.top {
                area=area+s.area;
                for tap in stripTaps(s,stride) {taps=taps.push(tap);}
            }
        }
    }
    return Filter{skip:fp.skip,area:area,taps:taps.freeze()};
}
pub fn accumulate(taps:List<Tap>,corners:List<f64>)->List<f64> {
    var values:Buffer<f64>=Buffer.empty();
    for c in 0..4 {
        var sum:f64=0f64;
        var offset:u32=c;
        for tap in taps {
            sum=sum+tap.weight*(corners.at_or(offset+12,0f64)-corners.at_or(offset+8,0f64)
                -corners.at_or(offset+4,0f64)+corners.at_or(offset,0f64));
            offset=offset+16;
        }
        values=values.push(sum);
    }
    return values.freeze();
}
fn stripTaps(s:Strip,stride:f64)->List<Tap> {
    var taps:Buffer<Tap>=Buffer.empty();
    let xs=cuts(s.left,s.right); let ys=cuts(s.top,s.bottom);
    for j in 0..3 {
        let y=ys.at_or(j,0f64); let bottom=ys.at_or(j+1,0f64);
        if bottom!=y {
            let yw=(m.min(s.bottom,bottom)-m.max(s.top,y))/(bottom-y);
            for k in 0..3 {
                let x=xs.at_or(k,0f64); let right=xs.at_or(k+1,0f64);
                if x!=right {
                    let w=yw*(m.min(s.right,right)-m.max(s.left,x))/(right-x);
                    taps=taps.push(Tap{a:(y*stride+x)*4f64,b:(y*stride+right)*4f64,
                        c:(bottom*stride+x)*4f64,d:(bottom*stride+right)*4f64,weight:w});
                }
            }
        }
    }
    return taps.freeze();
}

// At most 32 discovered swatches. Return a 33rd to signal an invalid implicit palette.
pub fn discoverPalette(previous:List<f64>,pixels:List<f64>)->List<f64> {
    var colors:List<f64>=previous;
    for rgb in pixels {
        if length(colors)<=32 {
            var next:Buffer<f64>=Buffer.empty();
            var inserted:Bool=false;
            for value in colors {
                if !inserted&&rgb<=value {
                    if rgb<value {next=next.push(rgb);}
                    inserted=true;
                }
                next=next.push(value);
            }
            if !inserted {next=next.push(rgb);}
            colors=next.freeze();
        }
    }
    return colors;
}
