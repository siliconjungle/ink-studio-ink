module Studio.PixelSprites;

import "rig.ink" as r;
import "portpixel_material.ink" as material;
import "portpixel_look.ink" as look;
import "js_number.ink" as number;
import "pixel_gpu.ink" as gpu;
import "geometry_math.ink" as math;

// KIT.pixel, kpz-sprite.js. The input sprites are K.sprite.art records,
// with cell zero at the root. None in pats denotes a pattern without an
// edge. Some(empty edge) still has spacing and may win an anchor cell.
record Sprite {w:u32,h:u32,ax:f64,sink:f64,hang:Bool,cells:List<u32>,}
record Edge {up:List<Sprite>,side:List<Sprite>,down:List<Sprite>,every:f64,share:f64,}
pub fn edge()->Edge {
    return Edge{up:[],side:[],down:[],every:6f64,share:0.7f64};
}
fn spacing(e:Edge)->f64 {return if number.truthy(e.every) {e.every} else {6f64};}
record World {count:u32,detail:f64,data:List<f32>,pix:Option<List<f32>>,pats:List<Option<Edge>>,}
record Cloud {n:u32,data:List<f32>,}
fn resolution(detail:f64)->f64 {return if number.truthy(detail) {detail} else {12f64};}
pub fn anchorKeep(detail:f64,fp:f64)->f64 {
    return look.keep(resolution(detail),fp);
}
// Take lane values rather than passing an entire packed list through
// a function call per point (the evaluator copies list arguments).
fn point(x:f32,y:f32,z:f32)->r.Point {
    return r.point(f64_from_f32(x),f64_from_f32(y),f64_from_f32(z));
}
record Winner {dab:u32,k:f64,target:material.Candidate,}
fn emitCloud(data:Buffer<f32>,pix:Buffer<f32>,detail:f64,winners:List<Winner>)->Cloud {
    var out:Buffer<f32>=Buffer.empty();
    for win in winners {
        let j=win.dab*8;
        let v=point(data.at_or(2*j,0.0),data.at_or(2*j+1,0.0),data.at_or(2*j+2,0.0));
        let normal=point(pix.at_or(j+3,0.0),pix.at_or(j+4,0.0),pix.at_or(j+5,0.0));
        let row=material.anchor(v,normal,win.target.center,win.target.cell,win.k,detail,
            f64_from_u32(win.dab),f64_from_f32(pix.at_or(j,0.0)),f64_from_f32(pix.at_or(j+1,0.0)));
        for value in row {out=out.push(f32_from_f64(value));}
    }
    return Cloud{n:length(winners),data:out.freeze()};
}
fn interval(ramp:f32,pattern:f32,steps:List<f64>)->f64 {
    if !number.truthy(f64_from_f32(ramp)) {return 0f64;}
    let k=f64_from_f32(pattern)-1f64;
    let index=u32_from_f64(k).fold(fn(i)=>i,fn(unit)=>32);
    if k!=f64_from_u32(index) {return 0f64;}
    return steps.at_or(index,0f64);
}
fn contender(v:r.Point,pattern:f32,j:u32,every:f64,detail:f64)->Winner {
    let k=f64_from_f32(pattern)-1f64;
    let dab=wrapping_shr(j,3);
    return Winner{dab:dab,k:k,target:material.candidate(v,k,every,detail)};
}
// The hash map resolves cells, while the dense buffer retains first-seen
// order even when a later dab is closer. Preserve the JS numeric key,
// including aliases across a 4096-cell boundary.
fn collect(data:Buffer<f32>,pix:Buffer<f32>,count:u32,steps:List<f64>,detail:f64)->Cloud {
    var slots:Map<u64,u32>=Map.empty();
    var winners:Buffer<Winner>=Buffer.empty();
    var j:u32=0;
    // data has 16 entries per dab and its length fits u32. Scan only
    // active rows, even when a world retains spare storage capacity.
    while j<8*count limit 8192 {
        let end=j+262144;
        while j<end && j<8*count limit 32768 {
            let every=interval(pix.at_or(j,0.0),pix.at_or(j+2,0.0),steps);
            if every!=0f64 {
                let v=point(data.at_or(2*j,0.0),data.at_or(2*j+1,0.0),data.at_or(2*j+2,0.0));
                let next=contender(v,pix.at_or(j+2,0.0),j,every,detail);
                let key=f64_bits(next.target.key);
                let slot=slots.get_or(key,winners.len());
                if slot==winners.len() {
                    slots=slots.set(key,slot);
                    winners=winners.push(next);
                } else {
                    if next.target.d2 < winners.at_or(slot,next).target.d2 {
                        winners=winners.set(slot,next);
                    }
                }
            }
            j=j+8;
        }
    }
    return emitCloud(data,pix,detail,winners.freeze());
}
// Retain the returned cloud with its source world, independent of camera
// scale. None means no sprite channel. A present channel can yield n=0.
pub fn anchors(w:World)->Option<Cloud> {
    if w.pix==None {return None;}
    let pix=w.pix.fold(fn(v)=>v,fn(unit)=>[]);
    if w.count>wrapping_shr(length(w.data),4) || w.count>wrapping_shr(length(pix),3) {return None;}
    var active:Bool=false;
    for pat in w.pats {
        active=active || pat.fold(fn(e)=>length(e.up)+length(e.side)+length(e.down)>0,fn(unit)=>false);
    }
    if !active {return None;}
    let steps=w.pats.take(32).map(fn(p)=>p.fold(fn(e)=>spacing(e),fn(unit)=>0f64));
    return Some(collect(buffer(w.data),buffer(pix),w.count,steps,resolution(w.detail)));
}

record EdgeTable {any:Bool,per:List<f32>,sprites:List<Sprite>,}
record Run {offset:u32,items:List<Sprite>,}
record Atlas {sprites:List<Sprite>,runs:List<Run>,}
record Addition {atlas:Atlas,start:f64,count:f64,}
// At most 64 nonempty runs are stored. Only identical whole lists share
// an offset. An oversized list does not reserve space or poison later runs.
fn add(a:Atlas,items:List<Sprite>)->Addition {
    let size=f64_from_u32(length(items));
    let empty=Addition{atlas:a,start:0f64,count:0f64};
    if size==0f64 || size>64f64 {return empty;}
    var offset:u32=length(a.sprites);
    for run in a.runs {
        if run.items==items {offset=run.offset;}
    }
    let first=f64_from_u32(offset);
    if offset<length(a.sprites) {return Addition{atlas:a,start:first,count:size};}
    if !material.fits(first,size) {return empty;}
    let run=Run{offset:offset,items:items};
    let next=Atlas{sprites:a.sprites.concat(items),runs:a.runs.concat([run])};
    return Addition{atlas:next,start:first,count:size};
}
pub fn edgeTable(pats:List<Option<Edge>>)->EdgeTable {
    var a:Atlas=Atlas{sprites:[],runs:[]};
    var per:Buffer<f32>=buffer_fill(256,0.0);
    for k in 0..32 {
        let spec=pats.at_or(k,None);
        if spec!=None {
            let e=spec.fold(fn(v)=>v,fn(unit)=>edge());
            let u=add(a,e.up);
            let s=add(u.atlas,e.side);
            let d=add(s.atlas,e.down);
            a=d.atlas;
            let row=material.edge_table(u.start,u.count,s.start,s.count,d.start,d.count,spacing(e),e.share);
            var j:u32=k*8;
            for v in row {per=per.set(j,f32_from_f64(v));j=j+1;}
        }
    }
    return EdgeTable{any:length(a.sprites)>0,per:per.freeze(),sprites:a.sprites};
}

// Slate app.js uploads RGBA32F. Retain these with the source world
// across camera changes. Only anchorKeep depends on screen footprint.
record Texture {width:u32,height:u32,data:List<f32>,}
record Upload {sprites:Option<Texture>,anchors:Option<Texture>,instances:u32,}
pub fn edgeTexture(table:EdgeTable)->Option<Texture> {
    if !table.any {return None;}
    var data:Buffer<f32>=buffer_fill(4608,0.0);
    for k in 0..32 {
        for i in 0..8 {data=data.set(k*48+i,table.per.at_or(k*8+i,0.0));}
    }
    var base:u32=32*48;
    for sp in table.sprites.take(64) {
        data=data.set(base,f32_from_f64(f64_from_u32(sp.w))).set(base+1,f32_from_f64(f64_from_u32(sp.h)));
        data=data.set(base+2,f32_from_f64(sp.ax)).set(base+3,f32_from_f64(sp.sink));
        var j:u32=base+4;
        for cell in sp.cells.take(44) {data=data.set(j,f32_from_f64(f64_from_u32(cell)));j=j+1;}
        base=base+48;
    }
    return Some(Texture{width:12,height:96,data:data.freeze()});
}
pub fn anchorTexture(c:Cloud)->Option<Texture> {
    if c.n==0 || c.n>268435455 || length(c.data)!=c.n*12 {return None;}
    let rows=wrapping_shr(c.n+255,8);
    let pad=rows*3072-length(c.data);
    let words=if pad==0 {c.data} else {c.data.concat(buffer_fill(pad,0.0).freeze())};
    return Some(Texture{width:768,height:rows,data:words});
}
// A material table may exist with no qualifying dabs. Conversely, if
// all runs exceeded the atlas limit Slate skips the anchor pass entirely.
pub fn upload(w:World)->Upload {
    if w.pix==None {return Upload{sprites:None,anchors:None,instances:0};}
    let table=edgeTable(w.pats);
    let empty=Upload{sprites:edgeTexture(table),anchors:None,instances:0};
    if !table.any {return empty;}
    return anchors(w).fold(fn(c)=>Upload{..empty,anchors:anchorTexture(c),instances:c.n},fn(unit)=>empty);
}

// Reconstruction pins the original cell winner, even after it moves to
// another cell. Poses are indexed by dab, not by compact anchor number.
record Motion {pivot:r.Point,shift:r.Point,rotation:Option<r.Matrix>,}
fn xyz(data:List<f32>,i:u32)->r.Point {
    return point(data.at_or(i,0.0),data.at_or(i+1,0.0),data.at_or(i+2,0.0));
}
fn vector(out:Buffer<f32>,p:r.Point)->Buffer<f32> {
    return out.push(f32_from_f64(p.x)).push(f32_from_f64(p.y)).push(f32_from_f64(p.z));
}
fn carry(q:Motion,p:r.Point)->r.Point {
    return q.rotation.fold(fn(m)=>r.add(r.add(q.pivot,q.shift),r.apply(m,r.sub(p,q.pivot))),fn(unit)=>r.add(p,q.shift));
}
fn move(out:Buffer<f32>,rows:List<f32>,k:u32,pose:Motion,moving:Bool)->Buffer<f32> {
    let p=xyz(rows,k);
    let normal=xyz(rows,k+4);
    let turn=pose.rotation.fold(fn(m)=>r.apply(m,normal),fn(unit)=>normal);
    let at=if moving {carry(pose,p)} else {p};
    var data:Buffer<f32>=vector(vector(out,at).push(rows.at_or(k+3,0.0)),turn);
    for j in 7..12 {data=data.push(rows.at_or(k+j,0.0));}
    return data;
}
pub fn anchoredSprites(base:Cloud,poses:Map<u32,Motion>,hidden:List<Bool>)->Cloud {
    let rest=Motion{pivot:r.zero(),shift:r.zero(),rotation:None};
    let rows=base.data;
    let count=quot_or(length(rows),12,0);
    var data:Buffer<f32>=Buffer.empty();
    var i:u32=0;
    while i<base.n && i<count limit 16384 {
        let end=i+32768;
        while i<base.n && i<count && i<end limit 32768 {
            let k=i*12;
            let dab=rows.at_or(k+3,0.0);
            let id=math.unsigned(f64_from_f32(dab));
            if !hidden.at_or(id,false) {
                let pose=poses.get_or(id,rest);
                data=move(data,rows,k,pose,poses.contains(id));
            }
            i=i+1;
        }
    }
    let n=quot_or(data.len(),12,0);
    return Cloud{n:n,data:data.freeze()};
}

// app.js uploadWorld. The material arrays and edge slots use the same
// pattern indices. Keep them for subsequent camera and animation frames.
record Pass {pix:Texture,materials:gpu.Packed,edges:Upload,detail:f64,count:u32,}
pub fn prepare(w:World,patterns:gpu.World,pixel:Bool,stream:Bool)->Result<Option<Pass>,String> {
    if !pixel || stream || w.pix==None {return Ok(None);}
    if w.count>wrapping_shr(length(w.data),4) {return Err("Invalid pixel world size");}
    let height=wrapping_shr(w.count+1023,10);
    let size=height*8192;
    let src=w.pix.fold(fn(p)=>p.take(size),fn(unit)=>[]);
    let padded=if length(src)==size {src} else {src.concat(buffer_fill(size-length(src),0.0).freeze())};
    let tex=Texture{width:2048,height:height,data:padded};
    let raw=gpu.gpu(patterns);
    let packed=gpu.Packed{..raw,lens:gpu.outlineLens(raw)};
    let edges=upload(w);
    return Ok(Some(Pass{pix:tex,materials:packed,edges:edges,detail:w.detail,count:w.count}));
}
pub fn reconstructed(p:Pass,poses:Map<u32,Motion>,hidden:List<Bool>)->Pass {
    let e=p.edges;
    if e.instances==0 {return p;}
    let source=e.anchors.fold(fn(t)=>t.data,fn(unit)=>[]);
    let moved=anchoredSprites(Cloud{n:e.instances,data:source},poses,hidden);
    return Pass{..p,edges:Upload{..e,anchors:anchorTexture(moved),instances:moved.n}};
}

// Rebirth SPR_VS and SPR_FS. View axes are world-to-camera rows and
// halfHeight is tan(FOV/2) or the orthographic half height. Coordinates
// on both the depth buffer and sprite layer start at the lower left.
record View {
    eye:r.Point,axes:r.Matrix,width:u32,height:u32,ortho:Bool,halfHeight:f64,
    distance:f64,radius:f64,footprint:f64,gap:f64,time:f64,
}
record Card {x:f64,y:f64,depth:f64,at:r.Point,normal:r.Point,category:u32,sprite:u32,ramp:u32,band:u32,}
record Under {depth:f64,indexPlusOne:u32,}
fn value(a:List<f32>,i:u32)->f64 {return f64_from_f32(a.at_or(i,0.0));}
fn index(a:List<f32>,i:u32)->u32 {return math.unsigned(trunc(value(a,i)+0.5f64));}
fn animated(p:r.Point,data:List<f32>,i:u32,t:f64)->r.Point {
    let k=16*i;
    if (index(data,k+11)&15)!=11 {return p;}
    let phase=value(data,k+12);
    let speed=value(data,k+13);
    let span=value(data,k+14);
    let x=p.x+span*math.sin(t*speed+p.y*1.3f64+p.z*0.9f64+phase);
    return r.point(x,p.y+span*0.6f64*math.sin(t*speed*1.3f64+x*1.1f64+phase),p.z);
}
fn orient(v:View,c:r.Point,normal:r.Point)->u32 {
    let n=r.apply(v.axes,normal);
    let facing=if v.ortho {-n.z} else {r.dot(n,c)/r.magnitude(c)};
    if math.abs(facing)>0.95f64 {return 4;}
    let x=if v.ortho {n.x} else {c.x*n.z-n.x*c.z};
    let y=if v.ortho {n.y} else {c.y*n.z-n.y*c.z};
    let size=sqrt(x*x+y*y);
    if size<1e-12f64 {return 4;}
    if y/size>0.38f64 {return 0;}
    if y/size< -0.38f64 {return 3;}
    return if x>0f64 {1} else {2};
}
fn project(v:View,lens:List<f32>,sprites:List<f32>,a:List<f32>,data:List<f32>,i:u32,keep:f64)->Option<Card> {
    let k=i*12;
    let e=index(a,k+8)*48;
    if value(a,k+7)>=keep*value(sprites,e+7) {return None;}
    let p=animated(xyz(a,k),data,index(a,k+3),v.time);
    let c=r.apply(v.axes,r.sub(p,v.eye));
    if c.z> -0.05f64 {return None;}
    let normal=xyz(a,k+4);
    let cat=orient(v,c,normal);
    if cat==4 {return None;}
    return selectCard(v,lens,sprites,a,k,e,p,c,normal,cat);
}
fn selectCard(v:View,lens:List<f32>,sprites:List<f32>,a:List<f32>,k:u32,e:u32,p:r.Point,c:r.Point,normal:r.Point,cat:u32)->Option<Card> {
    let slot=e+(if cat==0 {0} else {if cat==3 {4} else {2}});
    let count=index(sprites,slot+1);
    let ramp=index(a,k+9);
    let n=index(lens,ramp)&15;
    if count==0 || n==0 {return None;}
    let picked=floor(value(a,k+11)*f64_from_u32(count));
    let s=index(sprites,slot)+math.unsigned(r.min(f64_from_u32(count-1),picked));
    let band=math.unsigned(look.band(value(a,k+10),f64_from_u32(n)));
    return positionCard(v,p,c,normal,cat,s,ramp,band);
}
fn positionCard(v:View,p:r.Point,c:r.Point,normal:r.Point,cat:u32,s:u32,ramp:u32,band:u32)->Option<Card> {
    let h=f64_from_u32(v.height);
    let scale=h*0.5f64/(v.halfHeight*(if v.ortho {1f64} else {-c.z}));
    let x=floor(c.x*scale+0.5f64*f64_from_u32(v.width));
    let y=floor(c.y*scale+0.5f64*h);
    let d=r.sat((-c.z-(v.distance-v.radius))/(2f64*v.radius));
    if d>=1f64 {return None;}
    return Some(Card{x:x,y:y,depth:d,at:p,normal:normal,category:cat,sprite:s,ramp:ramp,band:band});
}
pub fn cards(p:Pass,data:List<f32>,v:View)->List<Card> {
    if v.radius<=0f64 || v.halfHeight<=0f64 || v.height==0 || v.width==0 || p.count>wrapping_shr(length(data),4) {return [];}
    let a=p.edges.anchors.fold(fn(t)=>t.data,fn(unit)=>[]);
    let sprites=p.edges.sprites.fold(fn(t)=>t.data,fn(unit)=>[]);
    let keep=anchorKeep(p.detail,v.footprint);
    let out:Buffer<Card>=Buffer.empty();
    return repeat_until(p.edges.instances,out,fn(rows)=>false,fn(i)=>fn(rows)=>
        appendCard(rows,project(v,p.materials.lens,sprites,a,data,i,keep))).freeze();
}
fn appendCard(rows:Buffer<Card>,value:Option<Card>)->Buffer<Card> {
    return match value {Some(card)=>rows.push(card),None=>rows,};
}
fn hit(v:View,x:f64,y:f64,center:r.Point,n:r.Point)->r.Point {
    let h=f64_from_u32(v.height);
    let dx=(2f64*x+1f64-f64_from_u32(v.width))*v.halfHeight/h;
    let dy=(2f64*y+1f64-h)*v.halfHeight/h;
    let basis=r.transpose(v.axes);
    let eye=if v.ortho {r.add(v.eye,r.apply(basis,r.point(dx,dy,0f64)))} else {v.eye};
    let dir=r.apply(basis,if v.ortho {r.point(0f64,0f64,-1f64)} else {r.point(dx,dy,-1f64)});
    let den=r.dot(n,dir);
    if math.abs(den)<=1e-6f64 {return center;}
    let t=r.dot(n,r.sub(center,eye))/den;
    return if t>0f64 {r.add(eye,r.scale(dir,t))} else {center};
}
fn passes(p:Pass,data:List<f32>,v:View,c:Card,x:f64,y:f64,under:Under,root:Bool)->Bool {
    if under.depth>=0.995f64 {return true;}
    if under.depth<c.depth-0.008f64 {return false;}
    if root {return true;}
    let slot=under.indexPlusOne&16777215;
    let k=8*slot;
    if slot==0 || slot>p.count || value(p.pix.data,k-8)<0.5f64 {
        return under.depth-c.depth>v.gap/(2f64*v.radius);
    }
    let at=hit(v,x,y,xyz(data,16*(slot-1)),xyz(p.pix.data,k-5));
    return math.abs(r.dot(r.sub(at,c.at),c.normal))>3f64*v.footprint+0.02f64;
}
fn spriteCell(sprites:List<f32>,c:Card,dx:f64,dy:f64)->u32 {
    let k=(32+c.sprite)*48;
    let w=value(sprites,k);
    let h=value(sprites,k+1);
    let sink=trunc(value(sprites,k+3)+0.5f64);
    let side=c.category==1 || c.category==2;
    let outward=if side {if c.category==1 {dx} else {-dx}} else {if c.category==0 {dy} else {-dy}};
    let across=if side {if c.category==1 {-dy} else {dy}} else {dx};
    let row=outward-1f64+sink;
    let col=across+trunc(value(sprites,k+2)+0.5f64);
    if row<0f64 || row>=h || col<0f64 || col>=w {return 0;}
    return index(sprites,k+4+math.unsigned(row*w+col));
}
fn swatch(p:gpu.Packed,c:Card,cell:u32)->u32 {
    let size=index(p.lens,c.ramp)&15;
    let offset=r.min(f64_from_u32(size)-1f64,r.max(0f64,f64_from_u32(c.band+cell)-8f64));
    let id=if cell>=100 {cell-100} else {index(p.ramps,8*c.ramp+math.unsigned(offset))};
    return if id>63 {63} else {id};
}
fn pixel(p:Pass,data:List<f32>,v:View,c:Card,sprites:List<f32>,x:f64,y:f64,under:Under)->Option<u32> {
    let dx=x-c.x;
    let dy=y-c.y;
    if dx< -8f64 || dx>=8f64 || dy< -8f64 || dy>=8f64 {return None;}
    let cell=spriteCell(sprites,c,dx,dy);
    if cell==0 {return None;}
    let root=if c.category==0 {dy<=0f64} else {if c.category==1 {dx<=0f64} else {if c.category==2 {dx>=0f64} else {dy>=0f64}}};
    if !passes(p,data,v,c,x,y,under,root) {return None;}
    return Some(swatch(p.materials,c,cell));
}
// One sample of the edge layer. Ties keep the earlier draw (GL_LESS).
// Return the slot, so display grading is applied once after visibility.
pub fn sample(p:Pass,data:List<f32>,v:View,draws:List<Card>,x:u32,y:u32,under:Under)->Option<u32> {
    if x>=v.width || y>=v.height {return None;}
    let sprites=p.edges.sprites.fold(fn(t)=>t.data,fn(unit)=>[]);
    var depth:f64=1f64;
    var color:Option<u32>=None;
    for c in draws {
        if c.depth<depth {
            let q=pixel(p,data,v,c,sprites,f64_from_u32(x),f64_from_u32(y),under);
            if q!=None {color=q;depth=c.depth;}
        }
    }
    return color;
}

// K.sprite.art with separate input lines. Keys use ASCII bytes, and a
// palette entry takes precedence over the signed relative shade.
record Key {code:u32,step:f64,palette:Option<u32>,}
record Line {text:String,indent:u32,end:u32,ink:Bool,}
fn glyph(s:String,i:u32)->u32 {return string_byte_at(s,i).fold(fn(a)=>a,fn(unit)=>32);}
fn line(s:String)->Line {
    let size=string_byte_len(s);
    let zero:u32=0;
    let indent=repeat_until(size,zero,fn(n)=>glyph(s,n)!=32,fn(i)=>fn(n)=>n+1);
    let end=repeat_until(size,size,fn(n)=>glyph(s,n-1)>32,fn(i)=>fn(n)=>n-1);
    let pigment=repeat_until(end,false,fn(ok)=>ok,fn(i)=>fn(ok)=>glyph(s,i)!=46 && glyph(s,i)!=32);
    return Line{text:s,indent:indent,end:end,ink:pigment};
}
fn shade(k:Key)->u32 {
    return k.palette.fold(fn(v)=>100+v,fn(unit)=>math.unsigned(8f64+r.max(-7f64,r.min(7f64,number.round(k.step)))));
}
fn code(ch:u32,keys:List<Key>)->u32 {
    if ch==46 || ch==32 {return 0;}
    var v:u32=99;
    if ch==35 {v=8;}
    if ch==43 {v=9;}
    if ch==42 {v=10;}
    if ch==45 {v=7;}
    if ch==61 {v=6;}
    for k in keys {if k.code==ch {v=shade(k);}}
    return v;
}
fn ordered(lines:List<Line>,hang:Bool)->List<Line> {
    let n=length(lines);
    let reversed=if hang {lines} else {lines.map_indexed(fn(i)=>fn(row)=>lines.at_or(n-i-1,row))};
    let one:u32=1;
    let last=foldl(reversed.map_indexed(fn(i)=>fn(row)=>if row.ink {i+1} else {one}),one,
        fn(i)=>fn(prev)=>if i>prev {i} else {prev});
    return reversed.take(last);
}
pub fn art(lines:List<String>,hang:Bool,ax:Option<f64>,sink:f64,keys:List<Key>)->Result<Sprite,String> {
    let sheet=lines.map(fn(s)=>line(s)).filter(fn(q)=>q.end>0);
    if length(sheet)==0 {return Err("Empty sprite");}
    let blank=Line{text:"",indent:0,end:0,ink:false};
    let pad=foldl(sheet,sheet.at_or(0,blank).indent,fn(q)=>fn(n)=>if q.indent<n {q.indent} else {n});
    let rows=ordered(sheet,hang);
    let w=foldl(rows,pad,fn(q)=>fn(n)=>if q.end>n {q.end} else {n})-pad;
    if w>7 || length(rows)>6 {return Err("Sprite exceeds 7 by 6");}
    var cells:Buffer<u32>=Buffer.empty();
    for q in rows {
        for i in 0..7 {
            if i<w {cells=cells.push(code(if i+pad<q.end {glyph(q.text,i+pad)} else {32},keys));}
        }
    }
    let values=cells.freeze();
    if length(values.filter(fn(v)=>v==99))!=0 {return Err("Unknown sprite key");}
    return Ok(Sprite{w:w,h:length(rows),ax:ax.fold(fn(x)=>x,fn(unit)=>f64_from_u32(quot_or(w-1,2,0))),
        sink:sink,hang:hang,cells:values});
}
