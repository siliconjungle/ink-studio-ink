module Studio.PixelPaletteLookup;
import "geometry_math.ink" as m;
import "rig.ink" as r;
import "pixel_look.ink" as look;

// PixelPaletteLookup's two 32³ grids are stacked in one 256² RGBA8UI
// image. One little-endian word holds up to four authored slot IDs.
// Compile only the comparisons here. A CPU caller can query one texel
// without materialising the image used by the WebGL renderer.
record Plane {slope:r.Point,base:f64,corner:f64,}
record Lookup {identity:u64,key:List<u32>,rgb:List<r.Point>,planes:List<List<Plane>>,all:List<u32>,solid:List<u32>,}
record Cube {x:u32,y:u32,z:u32,size:u32,ids:List<u32>,}
pub fn minColors()->u32 {return 16;}
fn channel(word:u32,shift:u32)->f64 {
    return f64_from_f32(f32_from_f64(f64_from_u32(wrapping_shr(word,shift)&255)/255f64));
}
fn color(word:u32)->r.Point {return r.point(channel(word,16),channel(word,8),channel(word,0));}
fn compare(a:r.Point,b:r.Point)->Plane {
    let w=m.f32Point(r.point(0.3f64,0.55f64,0.15f64));
    let d=r.sub(b,a);
    let slope=r.point(w.x*d.x/16f64,w.y*d.y/16f64,w.z*d.z/16f64);
    let base=w.x*(a.x*a.x-b.x*b.x)+w.y*(a.y*a.y-b.y*b.y)+w.z*(a.z*a.z-b.z*b.z);
    return Plane{slope:slope,base:base,corner:r.min(0f64,slope.x)+r.min(0f64,slope.y)+r.min(0f64,slope.z)};
}
fn unique(key:List<u32>,skip:Bool)->List<u32> {
    var ids:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for word in key {
        var seen:Bool=skip && i==0;
        var j:u32=0;
        while j<i && !seen limit 255 {
            if !skip || j!=0 {seen=word==key.at_or(j,0);}
            j=j+1;
        }
        if !seen {ids=ids.push(i);}
        i=i+1;
    }
    return ids.freeze();
}
// 255 is the sentinel, so the largest usable slot is 254. Slate
// supplies only its first 64 base colours. An absent JS array entry
// becomes zero under the same bitwise mask as an explicit black slot.
fn paletteKey(colors:List<u32>,count:u32)->Result<List<u32>,String> {
    if count>255 {return Err("Palette indices must fit below the 255 sentinel");}
    var words:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    while i<count limit 255 {
        words=words.push(colors.at_or(i,0)&16777215);
        i=i+1;
    }
    return Ok(words.freeze());
}
fn build(key:List<u32>,identity:u64)->Lookup {
    let rgb=key.map(fn(c)=>color(c));
    let planes=rgb.map(fn(a)=>rgb.map(fn(b)=>compare(a,b)));
    return Lookup{identity:identity,key:key,rgb:rgb,planes:planes,all:unique(key,false),solid:unique(key,length(key)>1)};
}
pub fn compile(colors:List<u32>,count:u32)->Result<Lookup,String> {
    let key=paletteKey(colors,count)?;
    return Ok(build(key,0));
}

// Keep a cache per renderer, shared across its resident textures. As in
// the original Map, hits move to the newest end. Recompiling an evicted
// key produces a new table identity even for a still-bound old texture.
// Only comparison data is retained here. Rasterise on a requested upload.
record Cache {recent:List<Lookup>,last:u64,}
record Compiled {cache:Cache,table:Lookup,}
pub fn emptyCache()->Cache {return Cache{recent:[],last:0};}
pub fn compileCached(cache:Cache,colors:List<u32>,count:u32)->Result<Compiled,String> {
    let key=paletteKey(colors,count)?;
    let found=cache.recent.filter(fn(t)=>t.key==key);
    let hit=length(found)!=0;
    let serial=if hit {cache.last} else {cache.last+1};
    let table=if hit {found.at_or(0,build([],0))} else {build(key,serial)};
    let rest=cache.recent.filter(fn(t)=>t.key!=key);
    let tail=if length(rest)<8 {rest} else {rest.drop(1)};
    return Ok(Compiled{cache:Cache{recent:tail.concat([table]),last:serial},table:table});
}
fn viable(row:List<Plane>,ids:List<u32>,p:r.Point,size:f64)->Bool {
    var keep:Bool=true;
    for other in ids {
        if keep {
            let d=row.at_or(other,Plane{slope:r.zero(),base:0f64,corner:0f64});
            keep=r.dot(d.slope,p)+d.base+d.corner*size<=2e-6f64;
        }
    }
    return keep;
}
// Eliminate only against the parent's candidates. Removing colours
// against a different set changes tie behaviour near cube boundaries.
fn refine(plan:Lookup,c:Cube)->Cube {
    let p=r.point(f64_from_u32(c.x),f64_from_u32(c.y),f64_from_u32(c.z));
    let ids=c.ids.filter(fn(id)=>viable(plan.planes.at_or(id,[]),c.ids,p,f64_from_u32(c.size)));
    return Cube{..c,ids:ids};
}
fn root(plan:Lookup,solid:Bool)->Cube {
    return Cube{x:0,y:0,z:0,size:32,ids:if solid {plan.solid} else {plan.all}};
}
fn pack(ids:List<u32>)->u32 {
    if length(ids)>4 {return 4294967295;}
    return ids.at_or(0,255) | wrapping_shl(ids.at_or(1,255),8) |
        wrapping_shl(ids.at_or(2,255),16) | wrapping_shl(ids.at_or(3,255),24);
}
fn child(c:Cube,x:u32,y:u32,z:u32)->Cube {
    let h=wrapping_shr(c.size,1);
    return Cube{x:c.x+(x&h),y:c.y+(y&h),z:c.z+(z&h),size:h,ids:c.ids};
}
pub fn texel(plan:Lookup,index:u32)->u32 {
    if index>=65536 {return 4294967295;}
    let x=index&31;
    let y=wrapping_shr(index,5)&31;
    let z=wrapping_shr(index,10)&31;
    var c:Cube=root(plan,index>=32768);
    for i in 0..6 {
        if length(c.ids)>1 {
            c=refine(plan,c);
            if c.size>1 && length(c.ids)>1 {c=child(c,x,y,z);}
        }
    }
    return pack(c.ids);
}
fn component(x:f64)->u32 {return m.unsigned(r.min(31f64,floor(x*32f64)));}
// Outside [0,1] the original shader always scans the full palette.
pub fn address(rgb:r.Point,solid:Bool)->Option<u32> {
    let c=m.f32Point(rgb);
    if !(c.x>=0f64 && c.y>=0f64 && c.z>=0f64 && c.x<=1f64 && c.y<=1f64 && c.z<=1f64) {return None;}
    return Some(component(c.x)+32*component(c.y)+1024*component(c.z)+choose(solid,32768,0));
}
fn distance(c:r.Point,p:r.Point)->f32 {
    let x=f32_from_f64(c.x)-f32_from_f64(p.x);
    let y=f32_from_f64(c.y)-f32_from_f64(p.y);
    let z=f32_from_f64(c.z)-f32_from_f64(p.z);
    return x*x*0.30+y*y*0.55+z*z*0.15;
}
pub fn nearest(plan:Lookup,rgb:r.Point,solid:Bool)->u32 {
    let c=m.f32Point(rgb);
    let word=address(c,solid).fold(fn(k)=>texel(plan,k),fn(unit)=>4294967295);
    let full=(word&255)==255;
    let first:u32=choose(solid && length(plan.rgb)>1,1,0);
    var best:u32=first;
    var score:f32=1000000000.0;
    var i:u32=0;
    while i<choose(full,length(plan.rgb)-first,4) limit 255 {
        let slot=if full {i+first} else {wrapping_shr(word,i*8)&255};
        if slot!=255 {
            let d=distance(c,plan.rgb.at_or(slot,r.zero()));
            if d<score {score=d;best=slot;}
        }
        i=i+1;
    }
    return best;
}

// Optional packed GPU image. Fill uniform cubes at once and visit only
// ambiguous children. Depth first needs at most 1+5*7 pending cubes.
fn children(c:Cube)->List<Cube> {
    let h=wrapping_shr(c.size,1);
    var next:Buffer<Cube>=Buffer.empty();
    for i in 0..8 {
        next=next.push(child(c,(i&1)*h,(wrapping_shr(i,1)&1)*h,wrapping_shr(i,2)*h));
    }
    return next.freeze();
}
// A row contains eight green slices of 32 red entries. Clip the
// traversal as well as writes so a partial upload need not build 256 rows.
record Span {start:u32,end:u32,offset:u32,}
fn paint(data:Buffer<u32>,c:Cube,span:Span)->Buffer<u32> {
    var out:Buffer<u32>=data;
    let word=pack(c.ids);
    var row:u32=0;
    while row<c.size*c.size limit 1024 {
        let z=c.z+quot_or(row,c.size,0);
        let y=c.y+rem_or(row,c.size,0);
        let base=span.offset+c.x+32*y+1024*z;
        if base>=span.start && base<span.end {
            var dx:u32=0;
            while dx<c.size limit 32 {
                out=out.set(base-span.start+dx,word);
                dx=dx+1;
            }
        }
        row=row+1;
    }
    return out;
}
fn overlaps(c:Cube,span:Span)->Bool {
    let first=span.offset+32*c.y+1024*c.z;
    let last=first+1056*(c.size-1);
    return first<span.end && last>=span.start;
}
fn grid(plan:Lookup,span:Span,data:Buffer<u32>)->Buffer<u32> {
    var out:Buffer<u32>=data;
    let first=root(plan,span.offset!=0);
    var pending:List<Cube>=[first];
    while length(pending)>0 limit 37449 {
        let next=pending.at_or(0,first);
        pending=pending.drop(1);
        if overlaps(next,span) {
            let c=refine(plan,next);
            if length(c.ids)>1 && c.size>1 {
                pending=children(c).concat(pending);
            } else {
                if length(c.ids)>0 && length(c.ids)<=4 {out=paint(out,c,span);}
            }
        }
    }
    return out;
}
pub fn rasterRows(plan:Lookup,first:u32,count:u32)->List<u32> {
    if first>=256 || count==0 || count>256-first {return [];}
    let span=Span{start:first*256,end:(first+count)*256,offset:0};
    let blank:Buffer<u32>=buffer_fill(count*256,4294967295);
    return grid(plan,Span{..span,offset:32768},grid(plan,span,blank)).freeze();
}
pub fn raster(plan:Lookup)->List<u32> {return rasterRows(plan,0,256);}

// Per texture, bind nearest-filtered RGBA8UI. A disabled lookup keeps
// an existing table resident. Only a cold disabled bind needs a sentinel.
// The host materialises raster(plan) only when side is 256.
record Resident {ready:Bool,identity:u64,key:Option<List<u32>>,}
record Upload {resident:Resident,side:u32,}
pub fn cold()->Resident {return Resident{ready:false,identity:0,key:None};}
pub fn webgl(previous:Resident,table:Option<Lookup>)->Upload {
    let key=table.map(fn(p)=>p.key);
    let id=table.fold(fn(p)=>p.identity,fn(unit)=>0);
    if previous.ready && (key==None || (previous.key==key && previous.identity==id)) {return Upload{resident:previous,side:0};}
    return Upload{resident:Resident{ready:true,identity:id,key:key},side:choose(key==None,1,256)};
}

// Slate setPalette and bindPost. Role additions and the candidate table
// borrow the same sampler. Switching to additions leaves the last table
// resident, including when an intervening scene uses a smaller palette.
record Palette {base:List<u32>,display:List<u32>,count:u32,}
record State {cache:Cache,texture:Resident,}
record Binding {next:State,table:Option<Lookup>,side:u32,additionRows:u32,}
pub fn initial()->State {return State{cache:emptyCache(),texture:cold()};}
// A supplied worldCount is the native world's original palette length.
// Authored extension slots still participate in direct sprite lookups.
pub fn setPalette(colors:List<u32>,worldCount:Option<u32>,grade:look.Plan)->Result<Palette,String> {
    let size=worldCount.fold(fn(i)=>i,fn(unit)=>length(colors));
    let n=if size>64 {64} else {size};
    let raw=colors.take(64).map(fn(word)=>word&16777215);
    let output=look.colorGrade(raw,[],grade)?;
    let display=if length(output)==0 {raw} else {look.gradePalette(output)};
    return Ok(Palette{base:raw,display:display,count:n});
}
pub fn bindPost(s:State,p:Palette,contours:Bool,additionRows:u32)->Result<Binding,String> {
    if !contours || additionRows!=0 || p.count<minColors() {
        return Ok(Binding{next:s,table:None,side:0,additionRows:additionRows});
    }
    let plan=compileCached(s.cache,p.base,p.count)?;
    let upload=webgl(s.texture,Some(plan.table));
    return Ok(Binding{next:State{cache:plan.cache,texture:upload.resident},table:Some(plan.table),
        side:upload.side,additionRows:0});
}
// SPR_FS returns a direct palette slot. Never quantize that slot twice.
// For ordinary pixels, compare against ungraded colors before display.
pub fn resolve(p:Palette,b:Binding,slot:Option<u32>,rgb:r.Point,solid:Bool)->u32 {
    if slot!=None {return p.display.at_or(slot.fold(fn(i)=>i,fn(unit)=>0),0);}
    let id=b.table.fold(fn(plan)=>nearest(plan,rgb,solid),fn(unit)=>linear(p,rgb,solid));
    return p.display.at_or(id,0);
}
fn linear(p:Palette,rgb:r.Point,solid:Bool)->u32 {
    let c=m.f32Point(rgb);
    var best:u32=if solid && p.count>1 {1} else {0};
    var score:f32=1000000000.0;
    var i:u32=best;
    while i<p.count limit 64 {
        let d=distance(c,color(p.base.at_or(i,0)));
        if d<score {score=d;best=i;}
        i=i+1;
    }
    return best;
}
