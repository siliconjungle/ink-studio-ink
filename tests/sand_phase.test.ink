module Studio.SandPhaseTests;
import "../src/sand_phase.ink" as phase;
import "../src/sand_grid.ink" as g;
import "../src/sand_state.ink" as st;
import "../src/sand_materials.ink" as mat;
import "../src/rig.ink" as r;

// Single heat-scan visits sampled from kq-sandbox.js at ee23e527.
// Keep the authored material order. Cell (2,1,3) has index 42 and the
// six faces are 41,43,37,47,17,67. World scale must not move a blast.
fn layout()->Result<g.Spec,String> {
    let field=g.grid(r.point(-3f64,8f64,2f64),r.point(0.75f64,0.5f64,0.75f64),0.25f64,Some(23.5f64))?;
    let names=mat.materials().map(fn(m)=>m.name);
    return g.spec(g.Grid{..field,names:names},None,[],[]);
}
record Cell {kind:u32,temp:f64,life:u32,tone:u32,stamp:u32,}
fn cell(k:u32,t:f64,life:u32,tone:u32,stamp:u32)->Cell {
    return Cell{kind:k,temp:t,life:life,tone:tone,stamp:stamp};
}
fn run(spec:g.Spec,m:u32,t:f64,life:u32,seed:u32,n:u32,j:u32)->st.Live {
    let s=st.create(spec);
    let begin=st.Live{..s,material:s.material.set(42,m).set(j,n),life:s.life.set(42,life),
        tone:s.tone.set(42,99).set(j,88),sid:23,rng:seed};
    return phase.react(st.heat(begin,42,t),42,t);
}
fn check(spec:g.Spec,m:u32,t:f64,life:u32,seed:u32,n:u32,j:u32,a:Cell,b:Cell,rng:u32)->Bool {
    let q=run(spec,m,t,life,seed,n,j);
    let first=cell(q.material.at_or(42,0),q.temp.at_or(42,0f64),q.life.at_or(42,0),q.tone.at_or(42,0),q.stamp.at_or(42,0));
    let other=cell(q.material.at_or(j,0),q.temp.at_or(j,0f64),q.life.at_or(j,0),q.tone.at_or(j,0),q.stamp.at_or(j,0));
    let changed=length(q.changed.freeze());
    let pending=q.pending.freeze();
    let blast=st.Blast{p:r.point(2.5f64,1.5f64,3.5f64),radius:3.200000047683716f64,power:7f64,push:false};
    let detonated=m==26 && a.kind==0;
    let dirty=detonated || a.stamp!=0 || b.stamp!=0;
    return first==a && other==b && q.rng==rng && pending==choose(detonated,[blast],[]) &&
        changed==choose(dirty,1,0) && length(q.events.freeze())==0;
}

fn test_lifetime()->Bool {
    return layout().fold(fn(q)=>
        check(q,0,300f64,0,42,0,41,cell(0,300f64,0,99,0),cell(0,23.5f64,0,88,0),42) &&
        check(q,1,300f64,0,42,0,41,cell(1,300f64,0,99,0),cell(0,23.5f64,0,88,0),42) &&
        check(q,18,950f64,0,1,0,41,cell(19,83.5f64,164,157,23),cell(0,23.5f64,0,88,0),2647435461) &&
        check(q,18,950f64,0,9876,0,41,cell(19,83.5f64,261,140,23),cell(0,23.5f64,0,88,0),2353446282) &&
        check(q,17,780f64,0,1,0,41,cell(19,83.5f64,160,4,23),cell(0,23.5f64,0,88,0),67634689) &&
        check(q,21,720f64,0,1,0,41,cell(22,720f64,0,0,23),cell(0,23.5f64,0,88,0),270369) &&
        check(q,19,499f64,0,1,0,41,cell(0,200f64,0,0,23),cell(0,23.5f64,0,88,0),270369) &&
        check(q,14,45f64,0,1,0,41,cell(0,45f64,0,0,23),cell(0,23.5f64,0,88,0),270369) &&
        check(q,19,-10f64,0,1,0,41,cell(0,-10f64,0,0,23),cell(0,23.5f64,0,88,0),270369),fn(e)=>false);
}

fn test_flames()->Bool {
    return layout().fold(fn(q)=>
        check(q,21,720f64,1,1,0,67,cell(21,720f64,0,99,0),cell(18,900f64,10,157,23),307599695) &&
        check(q,21,720f64,2,1,11,67,cell(21,720f64,1,99,0),cell(11,23.5f64,0,88,0),67634689) &&
        check(q,17,780f64,2,1,0,67,cell(17,780f64,1,99,0),cell(18,900f64,10,157,23),307599695) &&
        check(q,21,720f64,2,14000,0,67,cell(21,720f64,1,99,0),cell(0,23.5f64,0,88,0),1966506840),fn(e)=>false);
}

fn test_thresholds()->Bool {
    return layout().fold(fn(q)=>
        check(q,2,1250f64,0,1,0,41,cell(15,1254f64,0,4,23),cell(0,23.5f64,0,88,0),67634689) &&
        check(q,11,-1f64,0,1,0,41,cell(12,-1f64,0,4,23),cell(0,23.5f64,0,88,0),67634689) &&
        check(q,11,100f64,0,1,0,41,cell(14,106f64,506,157,23),cell(0,23.5f64,0,88,0),2647435461) &&
        check(q,14,70f64,15,1,0,41,cell(11,70f64,0,4,23),cell(0,23.5f64,0,88,0),67634689) &&
        check(q,14,70f64,15,5000,0,41,cell(14,70f64,14,99,0),cell(0,23.5f64,0,88,0),3161427090) &&
        check(q,11,99.999999f64,0,1,0,41,cell(11,100f64,0,99,0),cell(0,23.5f64,0,88,0),270369) &&
        check(q,11,-0.99999999f64,0,1,0,41,cell(11,-1f64,0,99,0),cell(0,23.5f64,0,88,0),270369) &&
        check(q,14,70.000001f64,2,1,0,41,cell(14,70f64,1,99,0),cell(0,23.5f64,0,88,0),270369) &&
        check(q,11,200f64,0,14000,0,41,cell(11,200f64,0,99,0),cell(0,23.5f64,0,88,0),1966506840) &&
        check(q,15,720f64,0,1,0,41,cell(3,720f64,0,4,23),cell(0,23.5f64,0,88,0),67634689),fn(e)=>false);
}

fn test_ignition()->Bool {
    return layout().fold(fn(q)=>
        check(q,20,280f64,0,1,0,41,cell(21,720f64,81,157,23),cell(0,23.5f64,0,88,0),2647435461) &&
        check(q,16,230f64,0,1,0,41,cell(17,780f64,71,157,23),cell(0,23.5f64,0,88,0),2647435461) &&
        check(q,20,900.125f64,0,1,0,41,cell(21,900.125f64,81,157,23),cell(0,23.5f64,0,88,0),2647435461) &&
        check(q,26,170f64,7,1,0,41,cell(0,170f64,7,99,0),cell(0,23.5f64,0,88,0),270369) &&
        check(q,26,169.999999f64,7,1,0,41,cell(26,170f64,7,99,0),cell(0,23.5f64,0,88,0),270369) &&
        check(q,26,230f64,7,14000,0,41,cell(26,230f64,7,99,0),cell(0,23.5f64,0,88,0),1966506840),fn(e)=>false);
}

fn test_pairs()->Bool {
    return layout().fold(fn(q)=>
        check(q,11,35f64,0,1,15,41,cell(14,35f64,746,18,23),cell(3,23.5f64,0,142,23),2398689233) &&
        check(q,15,1150f64,0,1,11,41,cell(3,1150f64,0,157,23),cell(14,23.5f64,528,142,23),2398689233) &&
        check(q,11,35f64,0,1,18,41,cell(11,35f64,0,99,0),cell(14,23.5f64,746,18,23),307599695) &&
        check(q,18,950f64,1,1,11,41,cell(14,950f64,746,18,23),cell(11,23.5f64,0,88,0),307599695) &&
        check(q,11,35f64,0,100,15,41,cell(11,35f64,0,99,0),cell(15,23.5f64,0,88,0),2466775534) &&
        check(q,23,35f64,0,1,11,41,cell(23,35f64,0,99,0),cell(11,23.5f64,0,88,0),67634689) &&
        check(q,23,35f64,0,2,1,41,cell(23,35f64,0,99,0),cell(1,23.5f64,0,88,0),540738) &&
        check(q,11,35f64,0,2702,15,43,cell(14,35f64,799,65,23),cell(3,23.5f64,0,38,23),645036881) &&
        check(q,11,35f64,0,5477,15,37,cell(14,35f64,773,24,23),cell(3,23.5f64,0,42,23),715869089) &&
        check(q,11,35f64,0,8215,15,47,cell(14,35f64,766,47,23),cell(3,23.5f64,0,3,23),59412819) &&
        check(q,11,35f64,0,10768,15,17,cell(14,35f64,607,136,23),cell(3,23.5f64,0,240,23),4034003603) &&
        check(q,11,35f64,0,13358,15,67,cell(14,35f64,840,33,23),cell(3,23.5f64,0,68,23),1155636540),fn(e)=>false);
}

fn test_acid()->Bool {
    return layout().fold(fn(q)=>
        check(q,23,21f64,0,1,20,41,cell(23,21f64,0,99,0),cell(0,23.5f64,0,18,23),2398689233) &&
        check(q,23,21f64,0,2,20,41,cell(0,21f64,0,83,23),cell(24,23.5f64,297,227,23),1401905590) &&
        check(q,23,21f64,0,5,20,41,cell(24,21f64,425,124,23),cell(0,23.5f64,0,213,23),2094324449) &&
        check(q,23,21f64,0,9,20,41,cell(23,21f64,0,99,0),cell(24,23.5f64,353,133,23),1984867804) &&
        check(q,23,21f64,0,10,20,41,cell(23,21f64,0,99,0),cell(20,23.5f64,0,88,0),671267850),fn(e)=>false);
}

fn custom(spec:g.Spec)->Bool {
    let fire=mat.find(mat.materials(),"fire").fold(fn(v)=>v,fn(unit)=>mat.base("fire",6,0f64,0f64,0f64,[]));
    let changed=mat.Material{..fire,leaves:"missing"};
    let never=mat.rule("acid","wood","water","steam",0f64);
    let t=mat.resolve(spec.field.names,spec.field.amb,[changed],[never]);
    let q=g.Spec{..spec,table:t};
    // The failed rule consumes its own roll before the acid check.
    return check(q,23,21f64,0,11,20,41,cell(24,21f64,349,254,23),cell(0,23.5f64,0,102,23),4270958077) &&
        check(q,18,950f64,0,9876,0,41,cell(0,200f64,0,100,23),cell(0,23.5f64,0,88,0),1683702475) &&
        check(q,18,950f64,0,1,0,41,cell(19,83.5f64,164,157,23),cell(0,23.5f64,0,88,0),2647435461) &&
        // Failed boiling still permits a water-lava reaction on this visit.
        check(q,11,100f64,0,4129,15,41,cell(14,100f64,655,136,23),cell(3,23.5f64,0,129,23),2167227161);
}
fn test_fallthrough_and_unknown_residue()->Bool {
    return layout().fold(fn(q)=>custom(q),fn(e)=>false);
}

fn pendingPair(spec:g.Spec)->Bool {
    let first=run(spec,26,170f64,7,1,26,43);
    let second=phase.react(st.heat(first,43,170f64),43,170f64);
    let blast=st.Blast{p:r.point(2.5f64,1.5f64,3.5f64),radius:3.200000047683716f64,power:7f64,push:false};
    let next=st.Blast{..blast,p:r.point(3.5f64,1.5f64,3.5f64)};
    return second.rng==67634689 && second.material.at_or(43,1)==0 && second.tone.at_or(43,0)==88 &&
        second.stamp.at_or(43,1)==0 && second.pending.freeze()==[blast,next] && length(second.events.freeze())==0;
}
fn test_two_deferred_blasts_in_scan_order()->Bool {
    return layout().fold(fn(q)=>pendingPair(q),fn(e)=>false);
}
