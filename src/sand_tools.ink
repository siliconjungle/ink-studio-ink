module Studio.SandTools;

import "sand_grid.ink" as g;
import "sand_materials.ink" as mat;
import "sand_state.ink" as st;
import "sand_blast.ink" as blast;
import "rig.ink" as r;
import "geometry_math.ink" as geom;
import "js_number.ink" as js;
import "js_math.ink" as math;

// KIT.sandbox, kq-sandbox.js ee23e527. World points and radii enter
// here. Both blastAt and fling work in continuous cell coordinates.
record Options {r:f64,power:f64,n:u32,heat:f64,fire:Bool,keep:Bool,}
pub fn defaults()->Options {
    return Options{r:0f64,power:0f64,n:0,heat:600f64,fire:true,keep:false};
}
fn fallback(x:f64,value:f64)->f64 {return choose(js.truthy(x),x,value);}
fn raised(p:r.Point,dy:f64)->r.Point {return r.point(p.x,p.y+dy,p.z);}

// Return ownership of the live buffers with the answer, as st.roll does.
record Cell {name:String,temp:f64,}
record Probe {s:st.Live,value:Option<Cell>,}
record Count {s:st.Live,value:u32,}
pub fn at(s:st.Live,p:r.Point)->Probe {
    let field=s.spec.field;
    let i=blast.ix(field.n,g.toCell(field,p));
    if i==0 {return Probe{s:s,value:None};}
    let name=field.names.at_or(s.material.at_or(i,1),"wall");
    let t=s.temp.at_or(i,field.amb);
    return Probe{s:s,value:Some(Cell{name:name,temp:t})};
}
pub fn count(s:st.Live,name:String)->Count {
    let k=mat.idOf(s.spec.field.names,name);
    if k<0 {return Count{s:s,value:0};}
    let id=st.fromInt(k);
    let size=g.volume(s.spec.field.n);
    var total:u32=0;
    var i:u32=0;
    while i<size limit 65536 {
        var j:u32=0;
        while i<size && j<65536 limit 65536 {
            if s.material.at_or(i,1)==id {total=total+1;}
            i=i+1;
            j=j+1;
        }
    }
    return Count{s:s,value:total};
}

fn toss(s:st.Live,c:r.Point,rc:f64,k:u32,temp:f64)->st.Live {
    let first=st.roll(s);
    let a=first.value*6.283f64;
    let second=st.roll(first.s);
    let u=sqrt(second.value)*rc;
    let third=st.roll(second.s);
    let p=r.point(c.x+math.cos(a)*u,c.y+third.value*rc,c.z+math.sin(a)*u);
    return blast.fling(third.s,p,r.point(0f64,-0.2f64,0f64),k,temp);
}
pub fn pour(s:st.Live,p:r.Point,name:String,n:u32,radius:f64)->st.Live {
    let field=s.spec.field;
    let code=mat.idOf(field.names,name);
    if code<0 {return s;}
    let k=st.fromInt(code);
    let temp=st.row(s.spec,k).temp;
    let c=g.toCell(field,p);
    let rc=r.max(1f64,f64_div(fallback(radius,0.25f64),field.cell));
    var live:st.Live=s;
    var i:u32=0;
    // Even a full particle pool consumes all three draws per attempt.
    while i<n limit 65536 {
        var j:u32=0;
        while i<n && j<65536 limit 65536 {
            live=toss(live,c,rc,k,temp);
            i=i+1;
            j=j+1;
        }
    }
    return live;
}
pub fn explode(s:st.Live,p:r.Point,radius:f64,power:f64,o:Options)->st.Live {
    let field=s.spec.field;
    return blast.blastAt(s,g.toCell(field,p),f64_div(radius,field.cell),power,o.heat,o.fire,o.keep);
}
pub fn push(s:st.Live,p:r.Point,radius:f64,power:f64)->st.Live {
    return explode(s,p,radius,power,Options{..defaults(),heat:0f64,fire:false,keep:true});
}

// Digging and pulling clear just the material byte. Calling become here
// would reset lifetime, consume a tone and stamp the cell as transformed.
fn clearCell(s:st.Live,i:u32)->st.Live {
    return st.wakeAt(st.Live{..s,material:s.material.set(i,0)},i);
}
record Hit {i:u32,mid:r.Point,delta:r.Point,d:f64,}
fn drawIn(s:st.Live,h:Hit,power:f64)->st.Live {
    let id=s.material.at_or(h.i,1);
    let kind=st.kind(s.spec,id);
    if kind!=3 && kind!=4 {return s;}
    let speed=power*(0.5f64+0.5f64*h.d);
    let dist=fallback(geom.len(h.delta),1f64);
    let direction=r.point(f64_div(h.delta.x,dist),f64_div(h.delta.y,dist),f64_div(h.delta.z,dist));
    let v=raised(r.scale(direction,speed),0.3f64);
    let before=length(s.flying);
    let t=s.temp.at_or(h.i,s.spec.field.amb);
    let sent=blast.fling(s,h.mid,v,id,t);
    if length(sent.flying)==before {return sent;}
    return clearCell(sent,h.i);
}
fn addHeat(s:st.Live,i:u32,delta:f64)->st.Live {
    let t=s.temp.at_or(i,s.spec.field.amb);
    return st.heat(s,i,t+delta);
}
fn transform(s:st.Live,i:u32,k:i32,t:f64)->st.Live {
    return st.heat(st.become(s,i,st.fromInt(k)),i,t);
}
fn frost(s:st.Live,i:u32,d:f64,kind:u32)->st.Live {
    let snow=s.spec.table.snow;
    let cold=addHeat(s,i,-120f64*(1f64-d*0.5f64));
    if kind==6 {return st.become(cold,i,0);}
    if kind!=0 || d>=0.6f64 {return cold;}
    let die=st.roll(cold);
    if die.value<0.05f64 && snow>=0 {return transform(die.s,i,snow,-10f64);}
    return die.s;
}
fn thermal(s:st.Live,i:u32,d:f64,tool:String,value:f64)->st.Live {
    let table=s.spec.table;
    let kind=st.kind(s.spec,s.material.at_or(i,1));
    if tool=="flame" {
        if kind==0 && d<0.8f64 && table.fire>=0 {return transform(s,i,table.fire,900f64);}
        return addHeat(s,i,520f64*(1f64-d*0.5f64));
    }
    if tool=="frost" {return frost(s,i,d,kind);}
    if tool=="ice" {
        if kind==0 && table.ice>=0 {return transform(s,i,table.ice,-15f64);}
        return s;
    }
    return addHeat(s,i,value*(1f64-d*0.6f64));
}
fn applyCell(s:st.Live,h:Hit,tool:String,value:f64)->st.Live {
    if tool=="dig" {
        if s.material.at_or(h.i,1)>1 {return clearCell(s,h.i);}
        return s;
    }
    if tool=="pull" {return drawIn(s,h,value);}
    return st.wakeAt(thermal(s,h.i,h.d,tool,value),h.i);
}
record Brush {c:r.Point,rc:f64,tool:String,value:f64,}
record Scan {s:st.Live,first:u32,}
fn visit(scan:Scan,b:Brush,x:u32,y:u32,z:u32)->Scan {
    let mid=r.point(f64_from_u32(x)+0.5f64,f64_from_u32(y)+0.5f64,f64_from_u32(z)+0.5f64);
    let delta=r.sub(b.c,mid);
    let d=f64_div(geom.len(delta),b.rc);
    if !(d<1f64) {return scan;}
    let i=g.index(scan.s.spec.field.n,x,y,z);
    if b.tool=="chain" {
        if scan.first==0 && st.kind(scan.s.spec,scan.s.material.at_or(i,1))==4 {return Scan{..scan,first:i};}
        return scan;
    }
    let hit=Hit{i:i,mid:mid,delta:delta,d:d};
    return Scan{s:applyCell(scan.s,hit,b.tool,b.value),first:0};
}
fn near(s:st.Live,p:r.Point,radius:f64,tool:String,value:f64)->Scan {
    let field=s.spec.field;
    let c=g.toCell(field,p);
    let rc=f64_div(radius,field.cell);
    if rc==0f64 {return Scan{s:s,first:0};}
    let b=Brush{c:c,rc:rc,tool:tool,value:value};
    let xs=blast.rangeCells(c.x,rc,field.n.x);
    let zs=blast.rangeCells(c.z,rc,field.n.z);
    var scan:Scan=Scan{s:s,first:0};
    for y in blast.rangeCells(c.y,rc,field.n.y) {
        for z in zs {
            for x in xs {scan=visit(scan,b,x,y,z);}
        }
    }
    return scan;
}
pub fn heat(s:st.Live,p:r.Point,radius:f64,delta:f64)->st.Live {return near(s,p,radius,"heat",delta).s;}
pub fn dig(s:st.Live,p:r.Point,radius:f64)->st.Live {return near(s,p,radius,"dig",0f64).s;}
pub fn pull(s:st.Live,p:r.Point,radius:f64,power:f64)->st.Live {return near(s,p,radius,"pull",power).s;}

// Only discovered liquids count towards reach. Expand a whole six-way
// neighbourhood even if this crosses the limit. A flammable solid is
// deliberately not marked seen: each adjacent visited liquid heats it.
record Front {s:st.Live,seen:Buffer<u32>,queue:Buffer<u32>,head:u32,tail:u32,}
// One bit per grid cell keeps lookups constant-time without a second
// grid of material-sized records. Only reached liquid enters the queue.
fn bit(i:u32)->u32 {return wrapping_shl(1,i&31);}
fn expand(f:Front)->Front {
    let i=f.queue.at_or(f.head,0);
    let dim=f.s.spec.field.n;
    var seen:Buffer<u32>=f.seen;
    var queue:Buffer<u32>=f.queue;
    var tail:u32=f.tail;
    var live:st.Live=st.wakeAt(addHeat(f.s,i,18f64),i);
    for dir in 0..6 {
        let j=st.neighbor(dim,i,dir);
        let slot=wrapping_shr(j,5);
        let word=seen.at_or(slot,4294967295);
        if (word & bit(j))==0 {
            let row=st.row(live.spec,live.material.at_or(j,1));
            if row.state==4 {
                seen=seen.set(slot,word | bit(j));
                queue=queue.push(j);
                tail=tail+1;
            } else {
                if row.ignite!= -1 {live=addHeat(live,j,300f64);}
            }
        }
    }
    return Front{s:live,seen:seen,queue:queue,head:f.head+1,tail:tail};
}
fn conduct(s:st.Live,start:u32,reach:u32)->st.Live {
    let zero:u32=0;
    let slots=wrapping_shr(g.volume(s.spec.field.n)-1,5)+1;
    let seen=buffer_fill(slots,zero).set(wrapping_shr(start,5),bit(start));
    var queue:Buffer<u32>=Buffer.empty();
    var f:Front=Front{s:s,seen:seen,queue:queue.push(start),head:0,tail:1};
    while f.head<f.tail && f.tail<reach limit 65536 {
        var batch:u32=0;
        while f.head<f.tail && f.tail<reach && batch<65536 limit 65536 {
            f=expand(f);
            batch=batch+1;
        }
    }
    return f.s;
}
pub fn shock(s:st.Live,p:r.Point,reach:u32)->st.Live {
    let scan=near(s,p,0.6f64,"chain",0f64);
    if scan.first==0 {return heat(scan.s,p,0.3f64,400f64);}
    return conduct(scan.s,scan.first,choose(reach==0,4000,reach));
}
pub fn cast(s:st.Live,spell:String,p:r.Point,o:Options)->st.Live {
    if spell=="flame" {return near(s,p,0.4f64,spell,0f64).s;}
    if spell=="frost" {return near(s,p,0.9f64,spell,0f64).s;}
    if spell=="nova" {return push(s,p,fallback(o.r,1.5f64),fallback(o.power,1.6f64));}
    if spell=="bolt" {return explode(s,p,0.35f64,1.1f64,Options{..defaults(),heat:150f64,fire:false});}
    if spell=="chain" {return shock(s,p,0);}
    if spell=="fist" {
        return explode(s,raised(p,0.2f64),fallback(o.r,0.9f64),0.9f64,Options{..defaults(),heat:0f64,fire:false});
    }
    if spell=="gulp" {return pull(s,p,fallback(o.r,1.8f64),0.9f64);}
    if spell=="venom" || spell=="acid" {return pour(s,raised(p,0.3f64),"acid",60,0.2f64);}
    if spell=="dig" {return dig(s,p,0.4f64);}
    if spell=="ice" {return near(s,p,0.35f64,spell,0f64).s;}
    if mat.idOf(s.spec.field.names,spell)>1 {
        return pour(s,raised(p,0.35f64),spell,choose(o.n==0,90,o.n),fallback(o.r,0.22f64));
    }
    return s;
}
