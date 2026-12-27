module StudioAscii;
import "porttype_assets.ink" as font;
import "js_math.ink" as m;
import "js_number.ink" as n;
import "rig.ink" as r;
record Glyph {lo:u32,hi:u32,}
record Atlas {codes:List<u32>,pixels:List<u32>,table:List<f64>,counts:List<u32>,height:u32,}
fn bit(g:Glyph,i:u32)->u32 {
    let word=if i<24 {g.lo} else {g.hi};
    return word_and(wrapping_shr(word,rem_or(i,24,0)),1);
}
// The six kza-ascii.js circles sample a 6x8 cell. Accumulate the
// quarter-pixel samples once per circle, then reuse across all glyphs.
record Weight {pixel:u32,count:u32,}
record Stencil {pixels:List<Weight>,total:u32,}
pub fn circles()->List<r.Point> {
    return [r.point(1.55f64,1.95f64,0f64),r.point(4.45f64,1.55f64,0f64),
        r.point(1.55f64,4.25f64,0f64),r.point(4.45f64,3.85f64,0f64),
        r.point(1.55f64,6.55f64,0f64),r.point(4.45f64,6.15f64,0f64)];
}
fn radius()->f64 {return 1.75f64;}
fn stencil(c:r.Point)->Stencil {
    let limit2=radius()*radius();
    var pixels:Buffer<Weight>=Buffer.empty();
    var total:u32=0;
    for j in 0..48 {
        let x=f64_from_u32(rem_or(j,6,0))+0.125f64-c.x;
        let y=f64_from_u32(quot_or(j,6,0))+0.125f64-c.y;
        var count:u32=0;
        for i in 0..16 {
            let dx=x+0.25f64*f64_from_u32(rem_or(i,4,0));
            let dy=y+0.25f64*f64_from_u32(quot_or(i,4,0));
            if dx*dx+dy*dy<=limit2 {count=count+1;}
        }
        if count>0 {pixels=pixels.push(Weight{pixel:j,count:count});}
        total=total+count;
    }
    return Stencil{pixels:pixels.freeze(),total:total};
}
fn sample(g:Glyph,c:Stencil)->f64 {
    var lit:u32=0;
    for w in c.pixels {lit=lit+w.count*bit(g,w.pixel);}
    return f64_from_u32(lit)/f64_from_u32(c.total);
}
fn vector(g:Glyph,centers:List<Stencil>)->List<f64> {
    var values:Buffer<f64>=Buffer.empty();
    for center in centers {values=values.push(sample(g,center));}
    var total:f64=0f64;
    for i in 0..48 {total=total+f64_from_u32(bit(g,i));}
    return values.push(total/48f64).freeze();
}
fn group(indices:List<u32>,features:List<List<f64>>)->List<List<f64>> {
    var peak:Buffer<f64>=buffer_fill(7,0f64);
    for index in indices {
        let values=features.at_or(index,[]);
        for i in 0..7 {let next=m.max(peak.at_or(i,0f64),values.at_or(i,0f64));peak=peak.set(i,next);}
    }
    var rows:Buffer<List<f64>>=Buffer.empty();
    let maxima=peak.freeze();
    for index in indices {
        let values=features.at_or(index,[]);
        var row:Buffer<f64>=Buffer.empty();
        for i in 0..7 {
            let top=maxima.at_or(i,0f64);
            row=row.push(if top>0f64 {values.at_or(i,0f64)/top} else {0f64});
        }
        rows=rows.push(row.push(f64_from_u32(index)).freeze());
    }
    return rows.freeze();
}
fn table(groups:List<List<u32>>,features:List<List<f64>>,count:u32)->List<f64> {
    var data:Buffer<f64>=buffer_fill(count*8,0f64);
    var offset:u32=0;
    for indices in groups {
        for row in group(indices,features) {
            for j in 0..4 {
                data=data.set(offset+j,m.fround(row.at_or(j,0f64)));
                data=data.set(offset+count*4+j,m.fround(row.at_or(j+4,0f64)));
            }
            offset=offset+4;
        }
    }
    return data.freeze();
}
pub fn atlas(centers:List<r.Point>)->Atlas {
    let weights=centers.map(fn(c)=>stencil(c));
    let codes=font.codes();
    let lo=font.lo();
    let hi=font.hi();
    let h=n.uint32(ceil(f64_from_u32(length(codes))/64f64))*8;
    var pixels:Buffer<u32>=buffer_fill(h*384,0);
    var features:Buffer<List<f64>>=Buffer.empty();
    var id:u32=0;
    for code in codes {
        let g=Glyph{lo:lo.at_or(id,0),hi:hi.at_or(id,0)};
        features=features.push(vector(g,weights));
        let base=wrapping_shr(id,6)*3072+rem_or(id,64,0)*6;
        for j in 0..48 {
            let row=quot_or(j,6,0);
            pixels=pixels.set(base+row*384+rem_or(j,6,0),bit(g,j)*255);
        }
        id=id+1;
    }
    let groups=[font.letters(),font.symbols(),font.braille(),font.blocks()];
    let counts=groups.map(fn(values)=>length(values));
    var total:u32=0;
    for count in counts {total=total+count;}
    return Atlas{codes:codes,pixels:pixels.freeze(),table:table(groups,features.freeze(),total),counts:counts,height:h};
}

// Standard atlas(circles()) extents and [start,count] pairs for
// ascii, symbols, braille and blocks, in the renderer’s SET order.
record Layout {width:u32,per:u32,radius:f64,centers:List<r.Point>,sets:List<Vec2<u32>>,columns:u32,}
pub fn layout(a:Atlas)->Layout {
    var sets:Buffer<Vec2<u32>>=Buffer.empty();
    var start:u32=0;
    for count in a.counts {
        sets=sets.push(vec2(start,count));
        start=start+count;
    }
    return Layout{width:384,per:64,radius:radius(),centers:circles(),sets:sets.freeze(),columns:start};
}
fn lum(c:r.Point)->f64 {return c.x*0.299f64+c.y*0.587f64+c.z*0.114f64;}
pub fn palette(colors:List<f64>)->List<r.Point> {
    return colors.map(fn(h)=>r.point(n.bit_and(n.right(h,16f64),255f64)/255f64,n.bit_and(n.right(h,8f64),255f64)/255f64,n.bit_and(h,255f64)/255f64));
}
pub fn brightest(pal:List<r.Point>)->u32 {
    var index:u32=0;
    var best:u32=0;
    var peak:f64=-1f64;
    for c in pal {
        let l=lum(c);
        if l>peak {peak=l;best=index;}
        index=index+1;
    }
    return best;
}
fn snap(pal:List<r.Point>,color:r.Point)->u32 {
    var index:u32=0;
    var best:u32=0;
    var lowest:f64=1e9f64;
    for c in pal {
        let d=r.sub(color,c);
        let cost=d.x*d.x*0.3f64+d.y*d.y*0.59f64+d.z*d.z*0.11f64;
        if cost<lowest {lowest=cost;best=index;}
        index=index+1;
    }
    return best;
}
record Cell {colors:List<r.Point>,levels:List<f64>,lo:f64,hi:f64,mean:r.Point,}
fn divide(c:r.Point,k:f64)->r.Point {return r.point(c.x/k,c.y/k,c.z/k);}
pub fn average(samples:List<r.Point>)->r.Point {
    var sum:r.Point=samples.at_or(0,r.zero());
    for p in samples {sum=r.add(sum,p);}
    return divide(sum,6f64);
}
pub fn cell(colors:List<r.Point>)->Cell {
    var lo:f64=9f64;
    var hi:f64=-9f64;
    var mean:r.Point=r.zero();
    for c in colors {
        let light=lum(c);
        lo=m.min(lo,light);
        hi=m.max(hi,light);
        mean=r.add(mean,divide(c,6f64));
    }
    return Cell{colors:colors,levels:colors.map(fn(c)=>lum(c)),lo:lo,hi:hi,mean:mean};
}
pub fn sparse(c:Cell)->Bool {return c.hi-c.lo<0.16f64;}
pub fn highlight(c:Cell,lights:List<r.Point>,points:List<r.Point>,centers:List<r.Point>)->Cell {
    var peak:f64=m.max(0.075f64,lum(c.mean)*1.5f64);
    var hit:u32=length(lights);
    var i:u32=0;
    for light in lights {
        let value=lum(light);
        if value>peak {peak=value;hit=i;}
        i=i+1;
    }
    if hit==length(lights) {return c;}
    var best:u32=0;
    var error:f64=1e30f64;
    var j:u32=0;
    for center in centers {
        let delta=r.sub(center,points.at_or(hit,r.zero()));
        let d=r.dot(delta,delta);
        if d<error {best=j;error=d;}
        j=j+1;
    }
    let k=best;
    let value=lights.at_or(hit,r.zero());
    let colors=c.colors.map_indexed(fn(idx)=>fn(color)=>if idx==k {value} else {color});
    let levels=c.levels.map_indexed(fn(idx)=>fn(old)=>if idx==k {1f64} else {0f64});
    return Cell{colors:colors,levels:levels,lo:0f64,hi:1f64,mean:c.mean};
}
record Entry {samples:List<f64>,coverage:f64,index:u32,}
pub fn entries(data:List<f64>,count:u32,start:u32,size:u32)->List<Entry> {
    return buffer_fill(size,0).freeze().map_indexed(fn(i)=>fn(v)=>entry(data,count,start+i));
}
fn entry(data:List<f64>,count:u32,i:u32)->Entry {
    let a=i*4;
    let b=(i+count)*4;
    let samples=[data.at_or(a,0f64),data.at_or(a+1,0f64),data.at_or(a+2,0f64),data.at_or(a+3,0f64),data.at_or(b,0f64),data.at_or(b+1,0f64)];
    return Entry{samples:samples,coverage:data.at_or(b+2,0f64),index:n.uint32(data.at_or(b+3,0f64))};
}
fn diffuse(e:Entry,want:f64,x:f64,y:f64,i:f64)->f64 {
    var total:f64=0f64;
    for v in e.samples {total=total+v;}
    let avg=total/6f64;
    var variance:f64=0f64;
    for v in e.samples {variance=variance+(v-avg)*(v-avg);}
    let noise=(m.sin((x*13.1f64+y*7.7f64+i*0.37f64)*43.1f64)+1f64)/2f64;
    return m.abs(e.coverage-want)+0.9f64*variance/6f64+0.015f64*noise;
}
fn matchCost(e:Entry,values:List<f64>)->f64 {
    var sum:f64=0f64;
    for i in 0..6 {
        let d=e.samples.at_or(i,0f64)-values.at_or(i,0f64);
        sum=sum+d*d;
    }
    return sum;
}
fn tint(c:r.Point,gain:f64,bias:f64)->r.Point {return r.add(r.scale(c,gain),r.point(bias,bias,bias));}
fn colorGroup(c:Cell,values:List<f64>,fg:Bool)->r.Point {
    if sparse(c) {return if fg {tint(c.mean,1.35f64,0.04f64)} else {c.mean};}
    var color:r.Point=r.zero();
    var amount:f64=0f64;
    for i in 0..6 {
        if (values.at_or(i,0f64)>0.5f64)==fg {color=r.add(color,c.colors.at_or(i,r.zero()));amount=amount+1f64;}
    }
    let result=divide(color,m.max(1f64,amount));
    return if fg {result} else {r.scale(result,0.9f64)};
}
record Choice {glyph:u32,fg:u32,bg:u32,}
pub fn selectGlyph(c:Cell,rows:List<Entry>,pal:List<r.Point>,x:f64,y:f64,mode:u32,ink:u32)->Choice {
    let flat=sparse(c);
    let want=m.pow(m.min(1f64,m.max(0f64,lum(c.mean)/0.75f64)),0.9f64);
    let values=if flat {c.levels} else {c.levels.map(fn(l)=>m.pow((l-c.lo)/(c.hi-c.lo),1.6f64))};
    var index:f64=0f64;
    var best:u32=0;
    var cost:f64=1e9f64;
    for e in rows {
        let d=if flat {diffuse(e,want,x,y,index)} else {matchCost(e,values)};
        if d<cost {cost=d;best=e.index;}
        index=index+1f64;
    }
    let fg=colorGroup(c,values,true);
    let fi=snap(pal,fg);
    let bi=snap(pal,colorGroup(c,values,false));
    let front=if mode>0 {ink} else {if fi==bi {snap(pal,tint(fg,1.7f64,0.1f64))} else {fi}};
    return Choice{glyph:best,fg:front,bg:if mode==2 {0} else {bi}};
}
pub fn offsets(x:f64,y:f64,w:f64,h:f64,center:r.Point,radius:f64)->List<r.Point> {
    let u=x+center.x/6f64*w;
    let v=y+center.y/8f64*h;
    let a=radius/6f64*w*0.6f64;
    let b=radius/8f64*h*0.6f64;
    return [r.point(u,v,0f64),r.point(u+a,v,0f64),r.point(u-a,v,0f64),r.point(u,v+b,0f64),r.point(u,v-b,0f64)];
}
pub fn rgb(red:f64,green:f64,blue:f64)->r.Point {return r.point(red/255f64,green/255f64,blue/255f64);}
pub fn address(x:f64,y:f64,w:f64,h:f64)->f64 {
    return (m.min(h-1f64,m.max(0f64,trunc(y)))*w+m.min(w-1f64,m.max(0f64,trunc(x))))*3f64;
}
pub fn pixel(glyph:f64,x:f64,y:f64,g:f64,per:f64,w:f64)->f64 {
    return (floor(glyph/per)*8f64+trunc(y/g))*w+n.remainder(glyph,per)*6f64+trunc(x/g);
}

record Screen {w:f64,h:f64,cw:f64,ch:f64,cols:u32,rows:u32,dx:f64,dy:f64,g:f64,}
record Strip {w:f64,h:f64,start:f64,rgb:List<f64>,detail:List<u32>,}
record Settings {centers:List<r.Point>,radius:f64,pal:List<r.Point>,entries:List<Entry>,mode:u32,ink:u32,}
pub fn screen(width:f64,height:f64,px:f64,scale:f64)->Screen {
    let g=m.max(1f64,scale);
    let cw=g*6f64;
    let ch=g*8f64;
    let w=width*px;
    let h=height*px;
    return Screen{w:w,h:h,cw:cw,ch:ch,cols:n.uint32(ceil(w/cw)),rows:n.uint32(ceil(h/ch)),dx:cw/px,dy:ch/px,g:g};
}
pub fn stripRange(s:Screen,row:f64,height:f64)->r.Point {
    let y=row*s.dy;
    let lo=m.max(0f64,m.min(height-1f64,floor(y)));
    return r.point(lo,m.min(height,ceil(y+s.dy)+1f64),y);
}
fn read(pic:Strip,x:f64,y:f64)->r.Point {
    let i=n.uint32(address(x,y,pic.w,pic.h)-pic.start*pic.w*3f64);
    return rgb(pic.rgb.at_or(i,0f64),pic.rgb.at_or(i+1,0f64),pic.rgb.at_or(i+2,0f64));
}
fn circle(pic:Strip,s:Screen,x:f64,y:f64,c:r.Point,radius:f64)->r.Point {
    let samples=offsets(x,y,s.dx,s.dy,c,radius);
    return average(samples.map(fn(p)=>read(pic,p.x,p.y)));
}
fn detailCell(pic:Strip,s:Screen,x:f64,y:f64,c:Cell,centers:List<r.Point>)->Cell {
    let left=ceil(x-0.5f64);
    let top=ceil(y-0.5f64);
    let right=m.min(pic.w,ceil(x+s.dx-0.5f64));
    let bottom=m.min(pic.h,ceil(y+s.dy-0.5f64));
    let width=m.max(0f64,right-left);
    let count=n.uint32(width*m.max(0f64,bottom-top));
    var lights:Buffer<r.Point>=Buffer.empty();
    var positions:Buffer<r.Point>=Buffer.empty();
    var i:f64=0f64;
    for unused in buffer_fill(count,0).freeze() {
        let a=left+n.remainder(i,width);
        let b=top+floor(i/width);
        if pic.detail.at_or(n.uint32((b-pic.start)*pic.w+a),0)!=0 {
            lights=lights.push(read(pic,a,b));
            positions=positions.push(r.point((a+0.5f64-x)*6f64/s.dx,(b+0.5f64-y)*8f64/s.dy,0f64));
        }
        i=i+1f64;
    }
    return highlight(c,lights.freeze(),positions.freeze(),centers);
}
fn pickCell(pic:Strip,s:Screen,p:Settings,col:f64,row:f64)->Choice {
    let x=col*s.dx;
    let y=row*s.dy;
    let values=p.centers.map(fn(center)=>circle(pic,s,x,y,center,p.radius));
    let c=cell(values);
    let detail=if length(pic.detail)>0 && sparse(c) {detailCell(pic,s,x,y,c,p.centers)} else {c};
    let choice=selectGlyph(detail,p.entries,p.pal,col,row,p.mode,p.ink);
    return if length(p.pal)>256 {choice} else {Choice{..choice,fg:word_and(choice.fg,255)}};
}
pub fn rowCells(pic:Strip,s:Screen,p:Settings,row:f64)->List<Choice> {
    return buffer_fill(s.cols,0).freeze().map_indexed(fn(i)=>fn(v)=>pickCell(pic,s,p,f64_from_u32(i),row));
}
record Surface {pixels:List<u32>,width:f64,per:f64,}
record Scan {first:f64,count:u32,}
pub fn rowScan(s:Screen,row:f64)->Scan {
    let first=ceil(row*s.ch);
    let end=ceil(m.min(s.h,(row+1f64)*s.ch));
    return Scan{first:first,count:n.uint32(end-first)};
}
fn selected(surface:Surface,s:Screen,cells:List<Choice>,x:f64,y:f64)->u32 {
    let col=trunc(x/s.cw);
    let q=cells.at_or(n.uint32(col),Choice{glyph:0,fg:0,bg:0});
    let pos=pixel(f64_from_u32(q.glyph),x-col*s.cw,y,s.g,surface.per,surface.width);
    return if surface.pixels.at_or(n.uint32(pos),0)>127 {q.fg} else {q.bg};
}
record Band {bytes:List<u32>,invalid:Bool,}
pub fn render(surface:Surface,s:Screen,cells:List<Choice>,pal:List<r.Point>,row:f64,top:f64,rows:u32)->Band {
    let width=ceil(s.w);
    var out:Buffer<u32>=Buffer.empty();
    var invalid:Bool=false;
    var i:f64=0f64;
    for unused in buffer_fill(n.uint32(width)*rows,0).freeze() {
        let x=n.remainder(i,width);
        let y=top+floor(i/width)-row*s.ch;
        let id=selected(surface,s,cells,x,y);
        if id>=length(pal) {invalid=true;}
        let color=pal.at_or(id,r.zero());
        out=out.push(n.uint32(color.x*255f64+0.5f64));
        out=out.push(n.uint32(color.y*255f64+0.5f64));
        out=out.push(n.uint32(color.z*255f64+0.5f64));
        i=i+1f64;
    }
    return Band{bytes:out.freeze(),invalid:invalid};
}
