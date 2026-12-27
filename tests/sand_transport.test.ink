module Studio.SandTransportTests;
import "../src/sand_transport.ink" as transport;
import "../src/sand_grid.ink" as g;
import "../src/sand_state.ink" as st;
import "../src/rig.ink" as r;

// kq-sandbox.js at ee23e527. Capture one original transport call with
// the xorshift state set after initialization. Check both the destination
// and the final word, even when a blocked branch made no visible move.
// 20 x 5 x 5 padded field. The origin i=243 has neighbours at
// 242/244 (-/+x), 223/263 (-/+z), 143/343 (-/+y).
fn layout()->Result<g.Spec,String> {
    let field=g.grid(r.point(0f64,0f64,0f64),r.point(18f64,3f64,3f64),1f64,None)?;
    let names=["air","wall","sand","water","oil","lava","steam","smoke","fumes","poison","fire","stone"];
    return g.spec(g.Grid{..field,names:names},None,[],[]);
}
record Cell {i:u32,m:u32,}
fn c(i:u32,m:u32)->Cell {return Cell{i:i,m:m};}
fn channel(count:u32,above:u32)->List<Cell> {
    var cells:List<Cell>=[c(343,above),c(244+count,0)];
    for i in 0..13 {
        if i<count {cells=cells.concat([c(244+i,3)]);}
    }
    return cells;
}
fn trial(spec:g.Spec,m:u32,seed:u32,slots:List<Cell>,target:u32,rng:u32,displaced:u32)->Bool {
    let i:u32=243;
    let wall:u32=1;
    var cells:Buffer<u32>=buffer_fill(500,wall);
    cells=cells.set(i,m);
    for slot in slots {cells=cells.set(slot.i,slot.m);}
    let field=g.Grid{..spec.field,material:cells.freeze()};
    let s=st.create(g.Spec{..spec,field:field});
    let start=st.Live{..s,rng:seed,sid:23,temp:s.temp.set(i,93f64),life:s.life.set(i,17),tone:s.tone.set(i,255)};
    let q=transport.move(start,i,m);
    let expected:u32=if target==i {0} else {23};
    return q.rng==rng && q.material.at_or(i,99)==displaced && q.material.at_or(target,99)==m &&
        q.temp.at_or(target,0f64)==93f64 && q.life.at_or(target,0)==17 && q.tone.at_or(target,0)==255 &&
        q.stamp.at_or(i,99)==expected && q.stamp.at_or(target,99)==expected;
}

// Sand falls, slips around a blocked corner or stays held by friction. Stone stays fixed.
fn test_powder_transport()->Bool {
    return layout().fold(fn(q)=>
        trial(q,2,1,[c(143,3)],143,1,3) &&
        trial(q,2,1,[c(143,10)],143,1,10) &&
        trial(q,2,1,[c(142,0),c(144,4),c(244,0)],144,67634689,4) &&
        trial(q,2,12345,[c(142,0),c(242,0)],243,3336926330,2) &&
        trial(q,2,100,[c(123,0),c(223,0),c(142,0),c(242,0)],123,2466775534,0) &&
        trial(q,11,1,[c(143,0)],243,1,11),fn(e)=>false);
}

// Oil floats on water. Thick lava sometimes skips the entire move. Water searches five cells.
fn test_liquid_transport()->Bool {
    return layout().fold(fn(q)=>
        trial(q,3,100,[c(143,4)],143,100,4) &&
        trial(q,4,1,[c(143,3)],243,67634689,4) &&
        trial(q,5,12345,[c(143,0)],243,3336926330,5) &&
        trial(q,5,1,[c(143,0)],143,270369,0) &&
        trial(q,3,1,[c(142,0),c(144,0),c(244,0)],144,270369,0) &&
        trial(q,3,1,[c(244,0),c(245,0),c(246,0),c(247,0),c(248,0),c(148,0)],248,270369,0) &&
        trial(q,3,1,[c(244,0),c(245,0),c(246,0),c(247,0),c(248,0),c(249,0),c(149,0)],243,67634689,3),fn(e)=>false);
}

// Push through twelve neighbours, stop at thirteen. Check cohesion and walking on water.
fn test_pressure_transport()->Bool {
    return layout().fold(fn(q)=>
        trial(q,3,1,channel(12,2),256,67634689,0) &&
        trial(q,3,1,channel(13,3),243,67634689,3) &&
        trial(q,3,4000,[c(343,3),c(244,0)],243,4247411137,3) &&
        trial(q,3,1,[c(242,0)],243,67634689,3) &&
        trial(q,3,1,[c(143,3),c(242,0)],242,67634689,0) &&
        trial(q,3,1,[c(242,0),c(241,3)],242,67634689,0) &&
        trial(q,3,1,[c(242,0),c(241,3),c(223,3),c(263,3)],243,67634689,3) &&
        trial(q,3,100,[c(242,0),c(241,3)],243,2466775534,3),fn(e)=>false);
}

// Steam may bubble through liquid. Fumes sink. A lateral drift cannot enter fire or the same gas.
fn test_gas_transport()->Bool {
    return layout().fold(fn(q)=>
        trial(q,6,1,[c(343,0)],343,270369,0) &&
        trial(q,6,1,[c(343,3)],343,67634689,3) &&
        trial(q,6,4000,[c(343,3),c(263,7)],263,3737906623,7) &&
        trial(q,7,1,[c(343,10)],343,270369,10) &&
        trial(q,7,1,[c(343,6),c(223,10)],243,2647435461,7) &&
        trial(q,8,1,[c(143,7)],143,270369,7) &&
        trial(q,8,1,[c(143,9)],243,2647435461,8) &&
        trial(q,8,1,[c(143,10)],243,2647435461,8) &&
        trial(q,6,14000,[c(343,0),c(242,7)],242,250081078,7) &&
        trial(q,6,14000,[c(343,0),c(242,6)],243,250081078,6),fn(e)=>false);
}

// Straight up, diagonally up and level use one, two and two draws respectively.
fn test_fire_transport()->Bool {
    return layout().fold(fn(q)=>
        trial(q,10,1,[c(343,6)],343,270369,6) &&
        trial(q,10,1,[c(343,3)],243,270369,10) &&
        trial(q,10,9876,[c(344,0)],344,1683702475,0) &&
        trial(q,10,14000,[c(244,0)],244,1966506840,0) &&
        trial(q,10,14000,[c(244,10)],243,1966506840,10),fn(e)=>false);
}
