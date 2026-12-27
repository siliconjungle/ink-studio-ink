module Studio.SandTransport;
import "sand_state.ink" as st;
import "sand_grid.ink" as g;

// kq-sandbox.js DI4 is -x, +x, -z, +z. st.neighbor also supplies
// -y and +y as directions 4 and 5. Take the top two RNG bits for
// floor(R()*4), retaining that first direction for liquid spread.
fn side(s:g.Spec,i:u32,d:u32)->u32 {return st.neighbor(s.field.n,i,d&3);}
fn down(s:g.Spec,i:u32)->u32 {return st.neighbor(s.field.n,i,4);}
fn up(s:g.Spec,i:u32)->u32 {return st.neighbor(s.field.n,i,5);}
fn direction(state:u32)->u32 {return wrapping_shr(state,30);}

// m and n are material IDs, not cell indices.
pub fn sinks(s:g.Spec,m:u32,n:u32)->Bool {
    let dest=st.row(s,n);
    if dest.airy!=0 {return true;}
    return dest.state==4 && n!=m && dest.density<st.row(s,m).density;
}
record Trial {s:st.Live,pass:Bool,}
pub fn rises(s:st.Live,m:u32,n:u32)->Trial {
    let dest=st.row(s.spec,n);
    if dest.state==4 {
        let q=st.roll(s);
        return Trial{s:q.s,pass:q.value<0.4f64};
    }
    let pass=dest.state==0 || (dest.airy!=0 && dest.density>st.row(s.spec,m).density);
    return Trial{s:s,pass:pass};
}
pub fn drifts(s:g.Spec,n:u32)->Bool {return st.row(s,n).airy==1;}

// A blocked corner prevents a diagonal fall even if the lower cell
// itself is empty. Returning i means all four directions were blocked.
record Drop {s:st.Live,j:u32,}
fn diagonal(s:st.Live,i:u32,m:u32,b:u32,r:u32)->Drop {
    var target:u32=i;
    var k:u32=0;
    while k<4 && target==i limit 4 {
        let j=side(s.spec,b,r+k);
        if sinks(s.spec,m,s.material.at_or(j,1)) && sinks(s.spec,m,s.material.at_or(side(s.spec,i,r+k),1)) {target=j;}
        k=k+1;
    }
    return Drop{s:s,j:target};
}
pub fn movePowder(s:st.Live,i:u32,m:u32)->st.Live {
    let b=down(s.spec,i);
    if sinks(s.spec,m,s.material.at_or(b,1)) {return st.swap(s,i,b);}
    let slide=st.row(s.spec,m).slide;
    let chance=st.roll(s);
    if !(chance.value<slide) {return chance.s;}
    let q=st.roll(chance.s).s;
    let r=direction(q.rng);
    let hit=diagonal(q,i,m,b,r);
    return if hit.j==i {hit.s} else {st.swap(hit.s,i,hit.j)};
}

// Pressure can travel through twelve adjacent cells of the same
// liquid. It is the thirteenth cell that can receive the swap.
fn press(start:st.Live,i:u32,m:u32,r:u32)->st.Live {
    let gate=st.roll(start);
    if gate.value>0.8f64 {return gate.s;}
    let s=gate.s;
    var target:u32=i;
    var k:u32=0;
    while k<4 && target==i limit 4 {
        let d=r+k;
        var q:u32=side(s.spec,i,d);
        var through:u32=0;
        while through<12 && s.material.at_or(q,1)==m limit 12 {
            q=side(s.spec,q,d);
            through=through+1;
        }
        if sinks(s.spec,m,s.material.at_or(q,1)) {target=q;}
        k=k+1;
    }
    return if target==i {s} else {st.swap(s,i,target)};
}
fn spread(s:st.Live,i:u32,m:u32,b:u32,r:u32)->st.Live {
    let flow=st.row(s.spec,m).flow;
    var target:u32=i;
    var k:u32=0;
    while k<4 && target==i limit 4 {
        let d=r+k;
        var q:u32=i;
        var steps:u32=0;
        while steps<flow && target==i limit 255 {
            q=side(s.spec,q,d);
            if !sinks(s.spec,m,s.material.at_or(q,1)) {steps=flow;}
            else {
                if sinks(s.spec,m,s.material.at_or(down(s.spec,q),1)) {target=q;}
                steps=steps+1;
            }
        }
        k=k+1;
    }
    if target!=i {return st.swap(s,i,target);}
    return wander(s,i,m,b,r);
}
fn wander(start:st.Live,i:u32,m:u32,b:u32,r:u32)->st.Live {
    let gate=st.roll(start);
    if gate.value>0.3f64 {return gate.s;}
    let s=gate.s;
    let j=side(s.spec,i,r);
    if !sinks(s.spec,m,s.material.at_or(j,1)) {return s;}
    if s.material.at_or(b,1)==m {return st.swap(s,i,j);}
    // The destination's current neighbours include the departing cell.
    var here:u32=0;
    var there:u32=0;
    for d in 0..4 {
        if s.material.at_or(side(s.spec,i,d),1)==m {here=here+1;}
        if s.material.at_or(side(s.spec,j,d),1)==m {there=there+1;}
    }
    return if there>=2 && there>here {st.swap(s,i,j)} else {s};
}
pub fn moveLiquid(start:st.Live,i:u32,m:u32)->st.Live {
    let slow=st.row(start.spec,m).slow;
    let gate=if slow<1f64 {st.roll(start)} else {st.Roll{s:start,value:0f64}};
    if slow<1f64 && gate.value>slow {return gate.s;}
    let s=gate.s;
    let b=down(s.spec,i);
    if sinks(s.spec,m,s.material.at_or(b,1)) {return st.swap(s,i,b);}
    let q=st.roll(s).s;
    let r=direction(q.rng);
    let hit=diagonal(q,i,m,b,r);
    if hit.j!=i {return st.swap(hit.s,i,hit.j);}
    let spec=hit.s.spec;
    let above=st.kind(spec,hit.s.material.at_or(up(spec,i),1));
    return if above==4 || above==3 {press(hit.s,i,m,r)} else {spread(hit.s,i,m,b,r)};
}

fn gasDrift(s:st.Live,i:u32,m:u32)->st.Live {
    let gate=st.roll(s);
    if gate.value>=0.6f64 {return gate.s;}
    let q=st.roll(gate.s).s;
    let j=side(q.spec,i,direction(q.rng));
    let n=q.material.at_or(j,1);
    return if n!=m && drifts(q.spec,n) {st.swap(q,i,j)} else {q};
}
pub fn moveGas(start:st.Live,i:u32,m:u32)->st.Live {
    let density=st.row(start.spec,m).density;
    let light=density<0f64;
    let gate=st.roll(start);
    if gate.value>=choose(light,0.8f64,0.5f64) {return gasDrift(gate.s,i,m);}
    let s=gate.s;
    let j=if light {up(s.spec,i)} else {down(s.spec,i)};
    let n=s.material.at_or(j,1);
    if light {
        let trial=rises(s,m,n);
        return if trial.pass {st.swap(trial.s,i,j)} else {gasDrift(trial.s,i,m)};
    }
    let dest=st.row(s.spec,n);
    if dest.state==0 || (dest.state==5 && dest.density<density) {return st.swap(s,i,j);}
    return gasDrift(s,i,m);
}
pub fn moveFire(s:st.Live,i:u32,m:u32)->st.Live {
    let gate=st.roll(s);
    let q=if gate.value<0.55f64 {gate.s} else {st.roll(gate.s).s};
    let level=if gate.value<0.8f64 {up(q.spec,i)} else {i};
    let j=if gate.value<0.55f64 {level} else {side(q.spec,level,direction(q.rng))};
    let n=q.material.at_or(j,1);
    let kind=st.row(q.spec,n).state;
    return if kind==0 || (kind==5 && n!=m) {st.swap(q,i,j)} else {q};
}

// The step loop owns the stamp check and scan order.
pub fn move(s:st.Live,i:u32,m:u32)->st.Live {
    let kind=st.row(s.spec,m).state;
    if kind==3 {return movePowder(s,i,m);}
    if kind==4 {return moveLiquid(s,i,m);}
    if kind==5 {return moveGas(s,i,m);}
    if kind==6 {return moveFire(s,i,m);}
    return s;
}
