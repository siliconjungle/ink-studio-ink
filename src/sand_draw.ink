module Studio.SandDraw;

import "sand_grid.ink" as grid;
import "js_number.ink" as js;
import "geometry_profile.ink" as seq;

// kq-sandbox.js draw, ee23e527. Retain the live lanes of the isotropic
// splats. Expand a row into the world's sixteen-float layout on upload.
record Splat {x:f32,y:f32,z:f32,alpha:f32,variance:f32,rgb:u32,flags:u32,}
record State {
    slots:u32,flyStart:u32,fresh:Bool,flies:u32,block:List<List<Splat>>,tail:List<Splat>,rows:List<u32>,
    groups:List<List<u32>>,next:u32,free:List<u32>,returned:u32,
}
record Work {
    runs:u32,block:Buffer<List<Splat>>,rows:Buffer<u32>,groups:Buffer<List<u32>>,
    next:u32,free:Buffer<u32>,returned:u32,
}
record Paint {state:u32,lo:f64,hi:f64,alpha:f64,ramp:List<u32>,}
record Light {paints:List<Paint>,fire:List<u32>,stamp:List<u32>,sid:u32,}
record Colour {rgb:u32,alpha:f64,emission:u32,}

fn blank()->Splat {
    return Splat{x:0.0,y: -100.0,z:0.0,alpha:0.0,variance:0.0,rgb:0,flags:0};
}
fn countRows(slots:u32)->u32 {return wrapping_shr(slots,9)+choose((slots&511)==0,0,1);}
pub fn create(slots:u32)->State {
    let share=js.uint32(floor(f64_from_u32(slots)*0.06f64));
    let reserve=choose(share<512,512,choose(share>6000,6000,share));
    let start=if slots<=reserve {0} else {slots-reserve};
    let empty:List<Splat>=[];
    let count=wrapping_shr(start,5);
    let bit:u32=1;
    return State{slots:slots,flyStart:start,fresh:true,flies:0,block:buffer_fill(count,empty).freeze(),tail:[],
        rows:buffer_fill(countRows(slots),bit).freeze(),groups:[],next:0,free:[],returned:0};
}
pub fn clearRows(s:State)->State {
    let clear:u32=0;
    return State{..s,rows:buffer_fill(countRows(s.slots),clear).freeze()};
}
pub fn rowsHit(s:State)->List<u32> {return s.rows;}
pub fn slot(s:State,index:u32)->Splat {
    if index>=s.flyStart {return s.tail.at_or(index-s.flyStart,blank());}
    return s.block.at_or(wrapping_shr(index,5),[]).at_or(index&31,blank());
}
fn words(q:Splat)->List<f32> {
    let out:Buffer<f32>=Buffer.empty();
    let a=out.push(q.x).push(q.y).push(q.z).push(q.alpha);
    let b=a.push(q.variance).push(0.0).push(0.0).push(f32_from_f64(f64_from_u32(q.rgb)));
    let c=b.push(q.variance).push(0.0).push(q.variance).push(f32_from_f64(f64_from_u32(q.flags)));
    return c.push(0.0).push(0.0).push(0.0).push(0.0).freeze();
}
pub fn row(s:State,index:u32)->List<f32> {
    if index>=countRows(s.slots) {return [];}
    var out:Buffer<f32>=Buffer.empty();
    let start=index*512;
    for k in seq.indices(choose(s.slots-start<512,s.slots-start,512)) {
        for value in words(slot(s,start+k)) {out=out.push(value);}
    }
    return out.freeze();
}
fn emptyPaint()->Paint {return Paint{state:1,lo:0f64,hi:0f64,alpha:1f64,ramp:[]};}
fn lighting(f:grid.Frame,stamp:List<u32>)->Light {
    var paints:Buffer<Paint>=Buffer.empty();
    var i:u32=0;
    for m in f.spec.table.rows {
        paints=paints.push(Paint{state:m.state,lo:m.glow0,hi:m.glow1,alpha:m.alpha,ramp:f.spec.colors.at_or(i,[])});
        i=i+1;
    }
    let fire=f.spec.colors.at_or(js.uint32(f64_from_i32(f.spec.table.fire)),[]);
    // The 16-bit step counter skips zero on wrap.
    let sid=if f.steps==0 {0} else {1+rem_or(f.steps-1,65535,0)};
    return Light{paints:paints.freeze(),stamp:stamp,fire:fire,sid:sid};
}
fn see(f:grid.Frame,l:Light,i:u32)->Bool {
    let state=l.paints.at_or(f.material.at_or(i,1),emptyPaint()).state;
    return state==0 || state==5 || state==6;
}
fn exposed(f:grid.Frame,l:Light,i:u32)->Bool {
    let dx=f.spec.field.n.x;
    let plane=dx*f.spec.field.n.z;
    return see(f,l,i-1) || see(f,l,i+1) || see(f,l,i-dx) || see(f,l,i+dx) || see(f,l,i-plane) || see(f,l,i+plane);
}
fn pick(ramp:List<u32>,t:f64)->u32 {
    if length(ramp)==0 {return 0;}
    if t<=0f64 {return ramp.at_or(0,0);}
    if t>=1f64 {return ramp.at_or(length(ramp)-1,0);}
    return ramp.at_or(js.uint32(floor(t*f64_from_u32(length(ramp)))),0);
}
fn shade(f:grid.Frame,l:Light,i:u32,m:u32,p:Paint,tone:f64)->f64 {
    let g=f.spec.field;
    let dx=g.n.x;
    let plane=dx*g.n.z;
    var t:f64=0.45f64+tone*0.26f64;
    if see(f,l,i+plane) {t=t+0.24f64;}
    if see(f,l,i-plane) {t=t-0.14f64;}
    if see(f,l,choose(g.sun.x<0f64,i-1,i+1)) {t=t+0.1f64;}
    if see(f,l,choose(g.sun.z<0f64,i-dx,i+dx)) {t=t+0.08f64;}
    if p.state==4 {
        let recent=l.stamp.at_or(i,0);
        if recent==l.sid || recent==((l.sid+65535)&65535) {t=t+0.22f64;}
        for k in 1..4 {
            if f.material.at_or(i+plane*k,0)==m {t=t-0.08f64;}
        }
    }
    return t;
}
fn opacity(p:Paint,life:u32)->f64 {
    if p.state==5 {return p.alpha*choose(life>=45,1f64,f64_div(f64_from_u32(life),60f64)+0.25f64);}
    if p.state==6 {return 0.95f64;}
    return choose(p.alpha<1f64,p.alpha,3f64);
}
fn colour(f:grid.Frame,l:Light,i:u32,m:u32,p:Paint,tone:f64)->Colour {
    if length(p.ramp)==0 {return Colour{rgb:0,alpha:1f64,emission:0};}
    let a=opacity(p,f.life.at_or(i,0));
    let temp=f.temp.at_or(i,0f64);
    if p.hi!=0f64 {
        let t=f64_div(temp-p.lo,p.hi-p.lo)+tone*0.25f64;
        return Colour{rgb:pick(p.ramp,t),alpha:a,emission:32};
    }
    if temp>520f64 && length(l.fire)>0 {
        return Colour{rgb:pick(l.fire,f64_div(temp-520f64,700f64)),alpha:a,emission:32};
    }
    return Colour{rgb:pick(p.ramp,shade(f,l,i,m,p,tone)),alpha:a,emission:0};
}
fn splat(x:f64,y:f64,z:f64,size:f64,c:Colour,flags:u32)->Splat {
    return Splat{x:f32_from_f64(x),y:f32_from_f64(y),z:f32_from_f64(z),variance:f32_from_f64(size*size),
        rgb:c.rgb,alpha:f32_from_f64(c.alpha),flags:c.emission+flags};
}
fn cell(f:grid.Frame,l:Light,x:u32,y:u32,z:u32)->Option<Splat> {
    let g=f.spec.field;
    let i=grid.index(g.n,x,y,z);
    let m=f.material.at_or(i,0);
    if m<=1 || f.baked.at_or(i,0)!=0 {return None;}
    let p=l.paints.at_or(m,emptyPaint());
    let mist=p.state==5 || p.state==6;
    if !mist && !exposed(f,l,i) {return None;}
    let tone=f64_div(f64_from_u32(f.tone.at_or(i,0)),255f64)-0.5f64;
    let c=colour(f,l,i,m,p,tone);
    let j=tone*0.18f64;
    let size=choose(p.state==5,0.9f64,choose(p.state==6,0.66f64,0.6f64));
    return Some(splat(g.at.x+(f64_from_u32(x)-0.5f64+j)*g.cell,
        g.at.y+(f64_from_u32(y)-0.5f64+j*0.5f64)*g.cell,
        g.at.z+(f64_from_u32(z)-0.5f64-j)*g.cell,g.cell*size,c,choose(mist,16,0)));
}

// A chunk can own at most sixteen runs. Only gather visible cells for
// which a slot exists. Exhaustion never evicts another chunk's runs.
fn collect(f:grid.Frame,l:Light,c:u32,capacity:u32,order:List<u32>)->List<Splat> {
    let n=f.spec.field.n;
    let dims=grid.chunks(n);
    let x0=rem_or(c,dims.x,0)*8;
    let z0=rem_or(quot_or(c,dims.x,0),dims.z,0)*8;
    let y0=quot_or(c,dims.x*dims.z,0)*8;
    var out:Buffer<Splat>=Buffer.empty();
    var used:u32=0;
    for k in order {
        let x=x0+(k&7);
        let z=z0+(wrapping_shr(k,3)&7);
        let y=y0+wrapping_shr(k,6);
        if used<capacity && x>0 && y>0 && z>0 && x+1<n.x && y+1<n.y && z+1<n.z {
            let v=cell(f,l,x,y,z).fold(fn(q)=>q,fn(unit)=>blank());
            if v.alpha!=0.0 {
                out=out.push(v);
                used=used+1;
            }
        }
    }
    return out.freeze();
}
// The initial stack counts up from zero. Returned runs have precedence
// over untouched runs and are popped in reverse order of release.
fn assign(s:Work,c:u32,old:List<u32>,keep:u32)->Work {
    var next:u32=s.next;
    var top:u32=s.returned;
    var free:Buffer<u32>=s.free;
    var mine:Buffer<u32>=Buffer.empty();
    for k in seq.indices(keep) {
        if k<length(old) {mine=mine.push(old.at_or(k,0));}
        else {
            if top>0 {
                top=top-1;
                mine=mine.push(free.at_or(top,0));
            } else {
                mine=mine.push(next);
                next=next+1;
            }
        }
    }
    let released=if length(old)>keep {length(old)-keep} else {0};
    for k in seq.indices(released) {
        free=free.set(top,old.at_or(length(old)-1-k,0));
        top=top+1;
    }
    return Work{..s,groups:s.groups.set(c,mine.freeze()),free:free,next:next,returned:top};
}
fn hidden(v:Splat)->Splat {return Splat{..v,alpha:0.0,y: -100.0};}
fn chunk(s:Work,f:grid.Frame,l:Light,c:u32,order:List<u32>)->Work {
    let prior=s.groups.at_or(c,[]);
    let available=s.runs-s.next+s.returned+length(prior);
    if available==0 {return s;}
    let cells=collect(f,l,c,available*32,order);
    let keep=wrapping_shr(length(cells)+31,5);
    let allocated=if keep==length(prior) {s} else {assign(s,c,prior,keep)};
    let mine=allocated.groups.at_or(c,[]);
    let runs=if length(prior)>keep {prior} else {mine};
    var block:Buffer<List<Splat>>=allocated.block;
    var rows:Buffer<u32>=allocated.rows;
    var base:u32=0;
    for run in runs {
        let old=block.at_or(run,[]);
        let values=writeRun(old,cells,base);
        if base<length(cells) || old!=values {rows=rows.set(wrapping_shr(run,4),1);}
        block=block.set(run,values);
        base=base+32;
    }
    return Work{..allocated,block:block,rows:rows};
}
fn writeRun(old:List<Splat>,cells:List<Splat>,base:u32)->List<Splat> {
    var out:Buffer<Splat>=Buffer.empty();
    for k in seq.indices(32) {
        let value=if base+k<length(cells) {cells.at_or(base+k,blank())} else {hidden(old.at_or(k,blank()))};
        out=out.push(value);
    }
    return out.freeze();
}
fn airborne(g:grid.Grid,p:grid.Particle,paint:Paint,k:u32)->Splat {
    let last=if length(paint.ramp)==0 {0} else {length(paint.ramp)-1};
    let alt=1+(k&1);
    let glowing=paint.hi!=0f64;
    let rgb=paint.ramp.at_or(choose(glowing || alt>last,last,alt),0);
    let colour=Colour{rgb:rgb,alpha:choose(paint.state==5,0.5f64,3f64),emission:choose(glowing,32,0)};
    return splat(g.at.x+(grid.single(p.p.x)-1f64)*g.cell,g.at.y+(grid.single(p.p.y)-1f64)*g.cell,
        g.at.z+(grid.single(p.p.z)-1f64)*g.cell,g.cell*0.55f64,colour,0);
}
fn flying(s:State,f:grid.Frame,l:Light)->State {
    var out:Buffer<Splat>=Buffer.empty();
    var rows:Buffer<u32>=buffer(s.rows);
    var k:u32=0;
    for p in f.flying {
        let index=s.flyStart+k;
        if index<s.slots {
            let paint=l.paints.at_or(p.material,emptyPaint());
            out=out.push(airborne(f.spec.field,p,paint,k));
            rows=rows.set(wrapping_shr(index,9),1);
            k=k+1;
        }
    }
    // Preserve the stale lanes of retired particles, touching each row
    // only when a previously live particle actually disappears.
    for i in seq.indices(if k<length(s.tail) {length(s.tail)-k} else {0}) {
        let j=k+i;
        out=out.push(hidden(s.tail.at_or(j,blank())));
        if j<s.flies {rows=rows.set(wrapping_shr(s.flyStart+j,9),1);}
    }
    return State{..s,tail:out.freeze(),rows:rows.freeze(),flies:k};
}
// Caller owns the frame's step stamps and P.dirty flag. After drawing,
// consume frame.redraw and P.dirty, and clearRows after the row upload.
pub fn draw(s:State,f:grid.Frame,stamp:List<u32>,flyDirty:Bool)->State {
    let count=grid.volume(grid.chunks(f.spec.field.n));
    let fresh=s.fresh || count!=length(s.groups);
    var active:Bool=fresh;
    for flag in f.redraw {if flag!=0 {active=true;}}
    if !active && !flyDirty {return s;}
    let l=lighting(f,stamp);
    let initial=if fresh && !s.fresh {create(s.slots)} else {s};
    let next=if active {redraw(initial,f,l,count,fresh)} else {s};
    return if flyDirty {flying(next,f,l)} else {next};
}
fn redraw(s:State,f:grid.Frame,l:Light,count:u32,fresh:Bool)->State {
    let empty:List<u32>=[];
    let groups=if fresh {buffer_fill(count,empty)} else {buffer(s.groups)};
    let clear:u32=0;
    let free=if fresh {buffer_fill(length(s.block),clear)} else {buffer(s.free)};
    var w:Work=Work{runs:length(s.block),block:buffer(s.block),rows:buffer(s.rows),groups:groups,
        next:s.next,free:free,returned:s.returned};
    let order=seq.indices(512);
    let flags=if fresh {seq.indices(count)} else {f.redraw};
    var c:u32=0;
    for flag in flags {
        if c<count && (fresh || flag!=0) {w=chunk(w,f,l,c,order);}
        c=c+1;
    }
    return State{..s,block:w.block.freeze(),groups:w.groups.freeze(),free:w.free.freeze(),rows:w.rows.freeze(),
        next:w.next,returned:w.returned,fresh:false};
}
