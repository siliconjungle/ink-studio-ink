module Studio.SandToolsTests;

import "../src/sand_grid.ink" as g;
import "../src/sand_state.ink" as st;
import "../src/sand_tools.ink" as t;
import "../src/rig.ink" as r;

// KIT.sandbox at ee23e527, 5^3 interior, 0.25 spacing, seed 7.
// Sample the actual commands before the first simulation step.
fn center()->r.Point {return r.point(1f64,-0.5f64,2f64);}
fn loc(x:f64,y:f64,z:f64)->r.Point {return r.add(center(),r.scale(r.point(x,y,z),0.25f64));}
fn paint(p:r.Point,mode:u32)->String {
    let d=r.scale(r.sub(p,center()),4f64);
    if d.y!=0f64 {return "";}
    if mode==1 && d.z==0f64 {
        if d.x==0f64 {return "sand";}
        if d.x==1f64 {return "water";}
        if d.x== -1f64 {return "wood";}
    }
    if mode==2 && d.x*d.x<=1f64 && d.z*d.z<=1f64 {
        if d.x==0f64 && d.z==0f64 {return "wood";}
        return "water";
    }
    return "";
}
fn room(mode:u32)->Result<g.Spec,String> {
    let field=g.grid(loc(-2.5f64,-2.5f64,-2.5f64),r.point(1.25f64,1.25f64,1.25f64),0.25f64,None)?;
    let painted=g.fill(g.Grid{..field,seed:7f64},fn(p)=>paint(p,mode))?;
    return g.spec(painted,None,[],[]);
}
fn cell(name:String,temp:f64)->Option<t.Cell> {return Some(t.Cell{name:name,temp:temp});}
fn shell(spec:g.Spec)->Bool {
    let wall=t.count(st.create(spec),"wall");
    let missing=t.count(wall.s,"missing");
    let outside=t.at(missing.s,loc(-3f64,0f64,0f64));
    let inside=t.at(outside.s,loc(-2f64,0f64,0f64));
    return wall.value==218 && missing.value==0 && outside.value==None && inside.value==cell("air",20f64);
}
fn test_queries_exclude_the_wall_but_count_it()->Bool {return room(0).fold(fn(q)=>shell(q),fn(e)=>false);}

fn empty()->g.Particle {return g.Particle{p:r.zero(),v:r.zero(),material:0,temp:0f64};}
fn spells(spec:g.Spec)->Bool {
    let flame=t.count(t.cast(st.create(spec),"flame",center(),t.defaults()),"fire");
    let edge=t.at(flame.s,loc(1f64,1f64,0f64));
    let cold=t.at(t.cast(edge.s,"frost",center(),t.defaults()),center());
    let ice=t.count(t.cast(cold.s,"ice",center(),t.defaults()),"ice");
    let dug=t.at(t.cast(ice.s,"dig",center(),t.defaults()),center());
    let next=t.cast(dug.s,"water",center(),t.Options{..t.defaults(),n:1});
    return flame.value==7 && edge.value==cell("air",310.1903076171875f64) &&
        cold.value==cell("air",780f64) && ice.value==7 && dug.value==cell("air",-15f64) &&
        next.flying.at_or(0,empty()).p==r.point(3.0397205352783203f64,5.3282246589660645f64,2.7785181999206543f64);
}
fn test_flame_frost_ice_dig_then_pour_keeps_random_stream()->Bool {
    return room(0).fold(fn(q)=>spells(q),fn(e)=>false);
}
fn snow(spec:g.Spec)->Bool {
    let a=t.cast(st.create(spec),"frost",center(),t.defaults());
    let b=t.cast(a,"frost",center(),t.defaults());
    let amount=t.count(b,"snow");
    let site=t.at(amount.s,loc(-1f64,-1f64,-1f64));
    let corner=t.at(site.s,loc(-2f64,-2f64,-2f64));
    return amount.value==1 && site.value==cell("snow",-10f64) && corner.value==cell("air",-104.52994537353516f64);
}
fn test_frost_scans_x_z_y_and_narrows_each_pass()->Bool {
    return room(0).fold(fn(q)=>snow(q),fn(e)=>false);
}
fn chain(spec:g.Spec)->Bool {
    let start=t.shock(st.create(spec),center(),4);
    let a=t.at(start,loc(-1f64,0f64,-1f64));
    let b=t.at(a.s,loc(0f64,0f64,-1f64));
    let c=t.at(b.s,loc(-1f64,0f64,0f64));
    let core=t.at(c.s,center());
    let full=t.cast(st.create(spec),"chain",center(),t.defaults());
    let wood=t.at(full,center());
    return a.value==cell("water",38f64) && b.value==a.value && c.value==cell("water",20f64) &&
        core.value==cell("wood",320f64) && wood.value==cell("wood",1220f64);
}
fn test_chain_stops_by_seen_size_and_heats_each_contact()->Bool {
    return room(2).fold(fn(q)=>chain(q),fn(e)=>false);
}
fn dry(spec:g.Spec)->Bool {
    let a=t.at(t.shock(st.create(spec),center(),0),center());
    let b=t.at(a.s,loc(1f64,0f64,0f64));
    let c=t.at(b.s,loc(1f64,1f64,0f64));
    return a.value==cell("air",420f64) && b.value==cell("air",220f64) && c.value==cell("air",20f64);
}
fn test_chain_without_liquid_uses_heat_falloff()->Bool {
    return room(0).fold(fn(q)=>dry(q),fn(e)=>false);
}
fn drink(spec:g.Spec)->Bool {
    let s=t.cast(st.create(spec),"gulp",center(),t.Options{..t.defaults(),r:0.5f64});
    let a=s.flying.at_or(0,empty());
    let b=s.flying.at_or(1,empty());
    let first=s.spec.field.names.at_or(a.material,"");
    let second=s.spec.field.names.at_or(b.material,"");
    let air=t.count(s,"air");
    let solid=t.at(air.s,loc(-1f64,0f64,0f64));
    return first=="sand" && second=="water" && a.p==r.point(3.5f64,3.5f64,3.5f64) &&
        a.v==r.point(0f64,0.30000001192092896f64,0f64) && b.v.x== -0.675000011920929f64 &&
        air.value==124 && solid.value==cell("wood",20f64);
}
fn test_gulp_draws_loose_cells_and_leaves_wood()->Bool {
    return room(1).fold(fn(q)=>drink(q),fn(e)=>false);
}
fn liquid(spec:g.Spec)->Bool {
    let s=t.cast(st.create(spec),"unlisted",center(),t.defaults());
    let a=t.cast(s,"water",center(),t.Options{..t.defaults(),r:0.45f64,n:3});
    let b=t.cast(a,"venom",center(),t.Options{..t.defaults(),n:1});
    let first=b.flying.at_or(0,empty());
    let last=b.flying.at_or(62,empty());
    return length(b.flying)==63 && first.p==r.point(2.809976577758789f64,6.624174118041992f64,3.9352192878723145f64) &&
        first.v.y== -0.20000000298023224f64 && b.spec.field.names.at_or(last.material,"")=="acid" &&
        last.p==r.point(4.158411502838135f64,5.501628875732422f64,3.118967294692993f64);
}
fn test_named_pour_then_venom_fixed_amount_and_offset()->Bool {
    return room(0).fold(fn(q)=>liquid(q),fn(e)=>false);
}
// sim.blasts() returns Float32Array.from(evs), after the world-cell-world roundtrip.
fn packed(b:st.Blast)->st.Blast {
    return st.Blast{p:r.point(g.single(b.p.x),g.single(b.p.y),g.single(b.p.z)),
        radius:g.single(b.radius),power:g.single(b.power),push:b.push};
}
fn impacts(spec:g.Spec)->Bool {
    let o=t.Options{..t.defaults(),r:0.6f64,power:2f64};
    let a=t.cast(st.create(spec),"nova",center(),o);
    let b=t.cast(a,"bolt",center(),o);
    let c=t.cast(b,"fist",center(),o);
    return c.events.freeze().map(fn(burst)=>packed(burst))==[
        st.Blast{p:center(),radius:0.6000000238418579f64,power:2f64,push:true},
        st.Blast{p:center(),radius:0.3499999940395355f64,power:1.100000023841858f64,push:false},
        st.Blast{p:r.point(1f64,-0.30000001192092896f64,2f64),radius:0.6000000238418579f64,power:0.8999999761581421f64,push:false}];
}
fn test_impulse_options_applied_per_spell_in_world_space()->Bool {
    return room(0).fold(fn(q)=>impacts(q),fn(e)=>false);
}

fn full(spec:g.Spec)->Bool {
    let zero:u32=0;
    let pool=st.Live{..st.create(spec),flying:buffer_fill(6000,empty()).freeze(),ages:buffer_fill(6000,zero).freeze()};
    let blocked=t.cast(pool,"gulp",center(),t.Options{..t.defaults(),r:0.26f64});
    let sand=t.at(blocked,center());
    let water=t.at(sand.s,loc(1f64,0f64,0f64));
    let poured=t.pour(water.s,center(),"water",1,0f64);
    let unchanged=length(poured.flying)==6000 && !poured.flyDirty;
    // Free the slots after the failed pour, exactly as resetting P.n in the probe.
    let cleared=st.Live{..poured,flying:[],ages:[]};
    let first=t.cast(cleared,"water",center(),t.Options{..t.defaults(),n:1});
    return unchanged && sand.value==cell("sand",20f64) && water.value==cell("water",20f64) &&
        first.flying.at_or(0,empty()).p==r.point(3.4497671127319336f64,5.04617166519165f64,2.845442295074463f64);
}
fn test_full_pool_keeps_pulled_cells_but_pour_consumes_draws()->Bool {
    return room(1).fold(fn(q)=>full(q),fn(e)=>false);
}
fn defaultAmounts(spec:g.Spec)->Bool {
    let a=t.cast(st.create(spec),"acid",center(),t.defaults());
    let b=t.cast(st.create(spec),"water",center(),t.defaults());
    return length(a.flying)==60 && length(b.flying)==90 &&
        a.flying.at_or(0,empty()).p==r.point(3.1166536808013916f64,5.657874584197998f64,3.741788387298584f64) &&
        b.flying.at_or(89,empty()).p==r.point(4.362565994262695f64,5.066773414611816f64,3.8673689365386963f64);
}
fn test_acid_and_named_material_use_different_defaults()->Bool {
    return room(0).fold(fn(q)=>defaultAmounts(q),fn(e)=>false);
}
