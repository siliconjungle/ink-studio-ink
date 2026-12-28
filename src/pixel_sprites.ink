module Studio.PixelSprites;

import "rig.ink" as r;
import "portpixel_material.ink" as material;
import "portpixel_look.ink" as look;
import "js_number.ink" as number;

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
