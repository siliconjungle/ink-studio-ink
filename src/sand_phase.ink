module Studio.SandPhase;
import "sand_state.ink" as st;
import "sand_materials.ink" as mat;
import "js_math.ink" as math;
import "rig.ink" as r;

// A lifetime of one still allows the last step of heat and contact.
// Only the following visit expires the cell. A fire samples smoke even
// when smoke and the default residue happen to be the same material.
fn expire(s:st.Live,i:u32,row:mat.Row)->st.Live {
    let smoke=s.spec.table.smoke;
    let amb=s.spec.field.amb;
    let old=s.temp.at_or(i,amb);
    let q=if row.state==6 {st.roll(s)} else {st.Roll{s:s,value:0f64}};
    let leave=choose(row.state==6 && q.value<row.smoke,smoke,row.leaves);
    let k:u32=if leave<0 {0} else {st.fromInt(leave)};
    let kind=st.kind(q.s.spec,k);
    let changed=st.become(q.s,i,k);
    if kind==0 {return st.heat(changed,i,math.min(old,200f64));}
    if row.hold && kind==5 {return st.heat(changed,i,math.min(old,amb+60f64));}
    return changed;
}

fn flames(s:st.Live,i:u32,chance:f64)->st.Live {
    if chance==0f64 {return s;}
    let above=st.neighbor(s.spec.field.n,i,5);
    let fire=s.spec.table.fire;
    let q=st.roll(s);
    if q.value<chance && st.kind(q.s.spec,q.s.material.at_or(above,1))==0 && fire>=0 {
        return st.heat(st.become(q.s,above,st.fromInt(fire)),above,900f64);
    }
    return q.s;
}

// Ignited powder is cleared directly. It does not spend a tone draw,
// reset its life, stamp itself or apply the blast during the heat scan.
fn ignite(s:st.Live,i:u32,row:mat.Row)->st.Live {
    if row.ignite== -2 {
        let c=st.asPoint(st.coords(s.spec.field.n,i));
        let centre=r.point(c.x+0.5f64,c.y+0.5f64,c.z+0.5f64);
        let blast=st.Blast{p:centre,radius:row.radius,power:row.power,push:false};
        let vacant=st.touched(st.Live{..s,material:s.material.set(i,0)},i);
        return st.Live{..vacant,pending:vacant.pending.push(blast)};
    }
    let k=st.fromInt(row.ignite);
    let heat=math.max(s.temp.at_or(i,s.spec.field.amb),st.row(s.spec,k).temp);
    return st.heat(st.become(s,i,k),i,heat);
}
fn dissolve(s:st.Live,i:u32,chance:f64)->st.Live {
    let fumes=s.spec.table.fumes;
    let q=st.roll(s);
    let k:u32=if q.value<chance && fumes>=0 {st.fromInt(fumes)} else {0};
    return st.become(q.s,i,k);
}
fn acid(s:st.Live,i:u32,j:u32,m:mat.Row,n:u32)->st.Live {
    if m.eats==0f64 {return s;}
    let other=st.row(s.spec,n);
    if other.acid==0f64 || other.state==1 {return s;}
    let gate=st.roll(s);
    if !(gate.value<m.eats*other.acid*4f64) {return gate.s;}
    let residue=dissolve(gate.s,j,m.fumes);
    let use=st.roll(residue);
    return if use.value<0.3f64 {dissolve(use.s,i,0.4f64)} else {use.s};
}
fn contact(s:st.Live,i:u32,m:u32,row:mat.Row)->st.Live {
    let q=st.roll(s);
    let dir=u32_from_f64(floor(q.value*6f64)).fold(fn(v)=>v,fn(unit)=>0);
    let j=st.neighbor(q.s.spec.field.n,i,dir);
    let n=q.s.material.at_or(j,1);
    if n<=1 {return q.s;}
    let entry=mat.reaction(q.s.spec.table,m,n);
    if !entry.fold(fn(pair)=>true,fn(unit)=>false) {return acid(q.s,i,j,row,n);}
    let pair=entry.fold(fn(p)=>p,fn(unit)=>mat.Reaction{a: -1,b: -1,chance:0f64});
    let gate=st.roll(q.s);
    if gate.value<pair.chance {
        let first=if pair.a>=0 {st.become(gate.s,i,st.fromInt(pair.a))} else {gate.s};
        return if pair.b>=0 {st.become(first,j,st.fromInt(pair.b))} else {first};
    }
    return acid(gate.s,i,j,row,n);
}

// Compare the unrounded accumulator t. Read stored Float32 temperature
// only where the source reads T[i]. A failed gate falls through to the
// next eligible transition, without drawing for ineligible ones.
fn phase(s:st.Live,i:u32,m:u32,row:mat.Row,t:f64)->st.Live {
    var live:st.Live=s;
    if row.melt>=0 && t>=row.meltAt {
        let q=st.roll(live);
        if q.value<0.25f64 {return st.heat(st.become(q.s,i,st.fromInt(row.melt)),i,row.meltAt+4f64);}
        live=q.s;
    }
    if row.freeze>=0 && t<=row.freezeBelow {
        let q=st.roll(live);
        if q.value<0.25f64 {return st.become(q.s,i,st.fromInt(row.freeze));}
        live=q.s;
    }
    if row.boil>=0 && t>=row.boilAt {
        let q=st.roll(live);
        if q.value<0.25f64 {return st.heat(st.become(q.s,i,st.fromInt(row.boil)),i,row.boilAt+6f64);}
        live=q.s;
    }
    if row.condense>=0 && t<=row.condenseBelow {
        let q=st.roll(live);
        if q.value<row.chance {return st.become(q.s,i,st.fromInt(row.condense));}
        live=q.s;
    }
    if row.ignite!= -1 && t>=row.igniteAt {
        let q=st.roll(live);
        if q.value<0.4f64 {return ignite(q.s,i,row);}
        live=q.s;
    }
    return contact(live,i,m,row);
}
pub fn react(s:st.Live,i:u32,t:f64)->st.Live {
    let m=s.material.at_or(i,1);
    let row=st.row(s.spec,m);
    if row.state<=1 {return s;}
    let remaining=s.life.at_or(i,0);
    if row.life1!=0 && remaining==0 {return expire(s,i,row);}
    let alive=if row.life1!=0 {st.Live{..s,life:s.life.set(i,remaining-1)}} else {s};
    return phase(flames(alive,i,row.flames),i,m,row,t);
}
