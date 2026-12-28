module Studio.SandDrawTests;
import "../src/sand_draw.ink" as d;
import "../src/sand_grid.ink" as g;
import "../src/sand_materials.ink" as mat;
import "../src/geometry_profile.ink" as seq;
import "../src/rig.ink" as r;

// KIT.sandbox(spec).draw, ee23e527e767bd90a47edc8a817c6774dbfd7a83.
// Float32 columns at time step 2, deterministic tone 128. The five
// colours of each ramp label material*10 + stop, already RGB packed.
fn side(i:u32)->u32 {
    let x=rem_or(i,10,0);
    let z=rem_or(quot_or(i,10,0),5,0);
    return choose(x==0 || x==9 || z==0 || z==4 || i<50 || i>=250,1,0);
}
fn sample()->g.Frame {
    let n=g.Size{x:10,y:6,z:5};
    let names=["air","wall","stone","water","steam","fire","lava","glass"];
    let ids=seq.indices(300);
    let zero:u32=0;
    let empty=buffer_fill(300,zero).freeze();
    let base=g.Grid{n:n,at:r.point(2f64,-3f64,1f64),cell:0.25f64,amb:20f64,names:names,catalog:mat.standard(),
        material:ids.map(fn(i)=>side(i)),temp:ids.map(fn(i)=>20f64),baked:empty,
        sources:[],heaters:[],sinks:[],ramps:[],sun:r.point(-0.5f64,0.7f64,-0.5f64),tool:"flame",open:true,rate:30f64,seed:1f64};
    let ramps=seq.indices(8).map(fn(i)=>[10*i,10*i+1,10*i+2,10*i+3,10*i+4]);
    let table=mat.resolve(names,20f64,[],[]);
    let fallback=mat.resolveRow(names,20f64,mat.base("wall",1,0f64,0f64,0f64,[]));
    let spec=g.Spec{field:base,table:table,colors:ramps,wall:table.rows.at_or(1,fallback)};
    let codes:List<u32>=[2,3,4,5,6,7,2,3];
    let heat=[800f64,20f64,100f64,660f64,950f64,20f64];
    return g.Frame{spec:spec,material:ids.map(fn(i)=>if i>=61 && i<=68 {codes.at_or(i-61,0)} else {side(i)}),
        temp:ids.map(fn(i)=>if i>=61 {heat.at_or(i-61,20f64)} else {20f64}),baked:empty,
        tone:ids.map(fn(i)=>128),life:ids.map(fn(i)=>choose(i==63,15,0)),redraw:[0,0],steps:2,flying:[]};
}
fn stamps()->List<u32> {return seq.indices(300).map(fn(i)=>choose(i==62,1,0));}
fn test_shading_and_block_layout()->Bool {
    let s=d.draw(d.create(1024),sample(),stamps(),false);
    let q=d.slot(s,0);
    let slots:List<u32>=[0,1,2,3,4,5,6,32];
    let rgb=slots.map(fn(i)=>d.slot(s,i).rgb);
    return d.rowsHit(s)==[1,1] && rgb==[52,34,43,51,62,73,23,33] &&
        q.flags==32 && q.alpha==3.0 && q.variance==0.0225 && q.x==2.1250882148742676 &&
        q.y== -2.874955892562866 && q.z==1.1249117851257324 &&
        d.slot(s,2).alpha==0.2 && d.slot(s,2).flags==16 && d.slot(s,3).flags==48 &&
        d.slot(s,3).alpha==0.95 && d.slot(s,4).flags==32 && d.slot(s,5).alpha==0.7;
}

fn particle(m:u32)->g.Particle {
    return g.Particle{p:r.point(1.3f64,3.7f64,2.2f64),v:r.zero(),material:m,temp:900f64};
}
fn test_flying_update_and_retirement()->Bool {
    let f=sample();
    let flight=g.Frame{..f,flying:[particle(4),particle(3),particle(5)]};
    let s=d.draw(d.create(1024),flight,stamps(),true);
    let p=d.slot(s,512);
    let clean=d.draw(d.clearRows(s),f,[],false);
    let retired=d.draw(clean,f,[],true);
    let old=d.slot(retired,512);
    return p.alpha==0.5 && p.rgb==41 && p.x==2.075000047683716 && p.y== -2.325000047683716 &&
        p.z==1.2999999523162842 && p.variance==0.018906250596046448 && p.flags==0 &&
        d.slot(s,513).rgb==32 && d.slot(s,514).rgb==54 && d.slot(s,514).flags==32 &&
        d.rowsHit(clean)==[0,0] && d.slot(clean,512)==p && d.rowsHit(retired)==[0,1] &&
        old.alpha==0.0 && old.y== -100.0 && old.rgb==41 && old.variance==p.variance &&
        d.rowsHit(d.draw(d.clearRows(retired),f,[],true))==[0,0];
}
fn test_exhaustion_and_run_reuse()->Bool {
    let f=sample();
    let s=d.draw(d.create(544),f,stamps(),false);
    let cleared=g.Frame{..f,material:f.spec.field.material,redraw:[1,0]};
    let hidden=d.draw(d.clearRows(s),cleared,[],false);
    let reused=d.draw(d.clearRows(hidden),g.Frame{..f,redraw:[0,1]},[],false);
    return s.flyStart==32 && s.groups.at_or(0,[])==[0] && length(s.groups.at_or(1,[]))==0 &&
        d.rowsHit(hidden)==[1,0] && d.slot(hidden,0).y== -100.0 && d.slot(hidden,0).rgb==52 &&
        d.slot(hidden,0).alpha==0.0 && hidden.returned==1 && reused.returned==0 &&
        reused.groups.at_or(1,[])==[0] && d.slot(reused,0).rgb==33 && d.slot(reused,0).x==3.8750882148742676;
}
fn test_liquid_depth_and_stamp_wrap()->Bool {
    let f=sample();
    let cells=buffer(f.spec.field.material).set(61,3).set(111,3).set(161,3).set(211,3);
    let deep=g.Frame{..f,material:cells.freeze(),temp:f.spec.field.temp,redraw:[1,0]};
    let s=d.draw(d.create(1024),deep,[],false);
    let fresh=d.draw(d.clearRows(s),g.Frame{..deep,steps:65536},[],false);
    return d.slot(s,0).rgb==31 && d.slot(s,3).rgb==32 &&
        d.slot(fresh,0).rgb==32 && d.slot(fresh,3).rgb==33 && d.rowsHit(fresh)==[1,0];
}
fn test_hidden_solids_and_baked_cells()->Bool {
    let f=sample();
    let stone:u32=2;
    let buried=buffer_fill(300,stone).set(62,4).set(63,5);
    let visible=g.Frame{..f,material:buried.freeze(),baked:buffer(f.baked).set(61,1).freeze()};
    let s=d.draw(d.create(1024),visible,[],false);
    // Two adjacent emitters plus their solid neighbours, excluding
    // border walls and a baked neighbour at 61.
    return d.slot(s,0).flags==16 && d.slot(s,0).rgb==42 && d.slot(s,1).flags==48 &&
        d.slot(s,6).alpha==3.0 && d.slot(s,7).alpha==0.0;
}
fn test_partial_row_and_fly_reservation()->Bool {
    let s=d.draw(d.create(1),g.Frame{..sample(),flying:[particle(4),particle(3)]},[],true);
    let values=d.row(s,0);
    return length(d.row(s,1))==0 && d.rowsHit(s)==[1] && s.flyStart==0 && s.flies==1 &&
        d.create(24000).flyStart==22560 && d.create(400000).flyStart==394000 &&
        values==[2.075000047683716,-2.325000047683716,1.2999999523162842,0.5,
            0.018906250596046448,0.0,0.0,41.0,0.018906250596046448,0.0,0.018906250596046448,0.0,0.0,0.0,0.0,0.0];
}
fn test_multi_run_return_order_and_sleeping_neighbour()->Bool {
    let f=sample();
    let dense=g.Frame{..f,material:f.spec.field.material.map(fn(m)=>choose(m==1,1,4)),redraw:[1,0]};
    let s=d.draw(d.create(1024),dense,[],false);
    let vacant=d.draw(d.clearRows(s),g.Frame{..dense,material:f.spec.field.material},[],false);
    let restored=d.draw(vacant,dense,[],false);
    return s.groups==[[0,1,2],[3]] && d.slot(s,83).alpha==0.1 && d.slot(s,84).alpha==0.0 &&
        d.slot(s,107).alpha==0.1 && d.slot(s,108).alpha==0.0 &&
        vacant.returned==3 && d.slot(vacant,96)==d.slot(s,96) &&
        restored.groups==s.groups && d.slot(restored,32).x==3.1250882148742676 &&
        d.slot(restored,64).x==2.3750882148742676 && d.slot(restored,96).x==3.8750882148742676;
}

fn test_sun_signs_and_red_heat_threshold()->Bool {
    let f=sample();
    let field=f.spec.field;
    let stone=g.Frame{..f,material:buffer(field.material).set(61,2).freeze(),
        temp:buffer(field.temp).set(61,520f64).freeze(),redraw:[1,0]};
    let s=d.draw(d.create(1024),stone,[],false);
    let hot=g.Frame{..stone,temp:buffer(stone.temp).set(61,g.single(520.01f64)).freeze()};
    let glow=d.slot(d.draw(d.clearRows(s),hot,[],false),0);
    let reverse=g.Spec{..f.spec,field:g.Grid{..field,sun:r.point(1f64,0.7f64,1f64)}};
    let lit=d.slot(d.draw(s,g.Frame{..stone,spec:reverse},[],false),0);
    return d.slot(s,0).rgb==23 && d.slot(s,0).flags==0 && glow.rgb==50 && glow.flags==32 && lit.rgb==24;
}
