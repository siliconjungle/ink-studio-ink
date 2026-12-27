module Studio.RenderLightRoomTests;
import "../src/render_light_field.ink" as field;
import "../src/render_light_map.ink" as colour;
import "../src/render_light_room.ink" as room;
import "../src/portlens_bake.ink" as kernel;

// SlateRoomLight.plan fire, quartz and veilWater. Coarse spacing isolates
// mask ownership within the interpreter budget. A separate 0.25m sweep
// below exercises reciprocal transport and bank attenuation.
fn pit()->field.Source {
    return field.Source{x: -8f64,z:0f64,y:0.42f64,radius:0.62f64,reach:3.95f64,colour:[1f64,0.397f64,0.096f64],index:Some(0)};
}
fn quartz()->field.Source {
    return field.Source{x:8f64,z:0f64,y:0.47f64,radius:0.618f64,reach:3.84f64,colour:[0.627f64,0.214f64,1f64],index:Some(1)};
}
fn pot(x:f64)->field.Wall {
    return field.Wall{x:x,z:0f64,u:x,v:0f64,r:0.424f64,base:0f64,top:2f64};
}
fn pool()->field.Painted {
    let stream=field.Material{material:7,colour:[0.437f64,0.226f64,0.824f64],reach:3.6f64,rise:1.18f64};
    return field.Painted{n:1,cell:4f64,paint:[7],ground:[1.2f64],materials:[stream]};
}
fn scene(prior:room.Keeper,walls:List<field.Wall>)->room.Keeper {
    return room.update(prior,4f64,[pit(),quartz()],walls,Some(pool())).fold(fn(v)=>v,fn(e)=>room.empty());
}
fn test_loose_pot_across_two_sources_and_paint()->Bool {
    let a=scene(room.empty(),[]);
    let b=scene(a,[pot(-8f64)]);
    let c=scene(b,[pot(8f64)]);
    let d=scene(c,[pot(8f64),pot(0f64)]);
    let opened=scene(d,[]);
    return a.tiles.map(fn(t)=>t.x)==[-4f64,0f64,-2f64]&&b.tiles.map(fn(t)=>t.x)==[0f64,-2f64]
        &&c.tiles.map(fn(t)=>t.x)==[-4f64,-2f64]&&d.tiles.map(fn(t)=>t.x)==[-4f64]
        &&opened==a&&a.tiles.map(fn(t)=>t.light.at_or(12,0f64))==[255f64,255f64,255f64];
}
fn switches(placed:colour.LightMap)->Bool {
    let fire=colour.mix(placed,Some([true,false]));
    let gem=colour.mix(fire,Some([false,true]));
    let dark=colour.mix(gem,Some([false,false]));
    // InkLightMap.mix RGBA8 words, with source height in the high byte.
    return fire.width==9&&fire.height==5&&fire.pixels.at_or(20,0)==1226335743
        &&gem.pixels.at_or(24,0)==1241462688&&gem.pixels.at_or(20,0)==1308622848
        &&dark.active&&dark.pixels.at_or(22,0)==1322400367&&dark.pixels.at_or(24,0)==1308622848;
}
fn test_switches_keep_painted_light()->Bool {
    let baked=scene(room.empty(),[]);
    return colour.create(4f64,0f64,0f64).fold(fn(m)=>room.install(m,baked).fold(fn(v)=>switches(v),fn(e)=>false),fn(e)=>false);
}
fn test_moved_and_cancelled_jobs()->Bool {
    let start=scene(room.empty(),[]);
    let blocked=scene(start,[pot(-8f64)]);
    let subset=room.changed(blocked,4f64,[pit(),quartz()],[]);
    let far=room.changed(start,4f64,[pit(),quartz()],[pot(99f64)]);
    let moved=field.Source{..quartz(),x:4f64};
    let next=room.update(blocked,4f64,[moved,pit()],[],None).fold(fn(v)=>v,fn(e)=>room.empty());
    return subset==[pit()]&&length(far)==0&&next.tiles.map(fn(t)=>t.x)==[-1f64,-4f64]
        &&room.update(start,4f64,[pit(),pit()],[],None).fold(fn(v)=>false,fn(e)=>true);
}
fn test_grazing_capsules()->Bool {
    let s=pit();
    let b=field.Wall{..pot(-1f64),u: -8f64,base:s.y+0.42f64};
    let below=field.Wall{..b,base: -2f64,top:s.y-0.72f64};
    return room.near(b,s)&&room.near(below,s)&&!room.near(field.Wall{..b,base:b.base+0.001f64},s)
        &&!room.near(field.Wall{..below,top:below.top-0.001f64},s);
}

// Actual 257-cell sewer coordinates and original 128-cell bank transform.
// A covered patch remains addressable by pool, unlike a covered lamp.
fn test_deck_covers_whole_patch()->Bool {
    let wall=field.Block{x:128f64,z:139f64,u:128f64,v:141f64,radius:0.424f64};
    let patch:List<u32>=[139*257+128,140*257+128,141*257+128];
    let result=field.shore(257,0.25f64,[patch],[wall]).fold(fn(bs)=>bs,fn(e)=>[]);
    let b=result.at_or(0,field.Bank{size:0,ox:0f64,oz:0f64,stride:0f64,light:[]});
    return length(result)==1&&b.ox==64f64&&b.oz==76f64&&b.stride==1f64&&b.size==128
        &&length(b.light)==16384&&field.sample(b,129f64,140f64)==0f64;
}
// InkLightField.solve(mask,4) and distances(mask,4,.25), followed by
// bank's byte falloff. The second row catches partial visibility around
// the end of the capsule. Source pixels themselves receive no spill.
fn test_quarter_metre_partial_occlusion()->Bool {
    let g=kernel.Grid{size:4,ox:127f64,oz:139f64,stride:1f64,w:0.25f64};
    let cells=[35851f64,36108f64,36365f64];
    let pillar=kernel.Block{x:129f64,z:139f64,u:129f64,v:140f64,radius:0.12f64};
    let mask=kernel.shoreMask(g,cells,257f64,[pillar]);
    let reversed=kernel.Block{..pillar,z:pillar.v,v:pillar.z};
    if kernel.shoreMask(g,cells,257f64,[reversed])!=mask {return false;}
    let b=kernel.reflect(g,mask,6f64,0.43f64);
    return b.light==[154f64,0f64,0f64,0f64,178f64,0f64,0f64,8f64,
        156f64,0f64,115f64,45f64,75f64,115f64,61f64,34f64];
}

fn test_paving_rejects_high_walk_and_clears_old_spill()->Bool {
    let b=field.Bank{size:2,ox:0f64,oz:0f64,stride:2f64,light:[0f64,127f64,255f64,128f64]};
    let paint:List<u32>=[7,1,1,1,1,1,1,1,1];
    let ground=[0f64,1.49f64,0f64,1.47f64,1.48f64,0f64,0f64,0f64,0f64];
    let layer=field.paving(b,3,paint,ground,1,[0]).fold(fn(v)=>v,fn(e)=>field.Layer{values:[],gain:0f64});
    let half=field.Layer{..layer,gain:field.gain(2f64,1f64)};
    let dry=field.Layer{..layer,gain:field.gain(2f64,2f64)};
    let full=field.surfaceWord(1.25f64,[layer],4);
    let lower=field.surfaceWord(full,[half,dry],4);
    return full==16641.25f64&&lower==16513.25f64&&field.surfaceWord(lower,[dry],4)==1.25f64
        &&field.surfaceWord(full,[layer],1)==1.25f64&&layer.values.at_or(3,0f64)==128f64;
}

// Original 101x101 veilWater square at quarter-metre spacing. Probe only
// its four-cell overlap, including where all four cascades contribute.
fn seam(t:kernel.Tile,l:kernel.Layout,row:f64)->List<f64> {
    let x=24f64-t.x;
    let z=row-t.z;
    return [0f64,1f64,2f64,3f64].map(fn(i)=>floor(255f64*kernel.fade(1f64,t,l,x+i,z)+0.5f64));
}
fn test_painted_cascade_blend()->Bool {
    let lamp=kernel.Lamp{x:0f64,z:0f64,radius:0f64,y:1.2f64,reach:3.6f64,step:0.25f64,area:true};
    let l=kernel.layout(lamp,kernel.Box{x: -50f64,z: -50f64,u:50f64,v:50f64});
    let a=kernel.tile(l,l.a,l.b);
    let b=kernel.tile(l,l.a+l.span,l.b);
    let c=kernel.tile(l,l.a,l.b+l.span);
    let d=kernel.tile(l,l.a+l.span,l.b+l.span);
    return a.width==94&&a.x== -66f64&&d.width==43&&d.x==24f64
        &&seam(a,l,0f64)==[223f64,159f64,96f64,32f64]&&seam(b,l,0f64)==[32f64,96f64,159f64,223f64]
        &&seam(a,l,25f64)==[139f64,100f64,60f64,20f64]&&seam(b,l,25f64)==[20f64,60f64,100f64,139f64]
        &&seam(c,l,25f64)==[84f64,60f64,36f64,12f64]&&seam(d,l,25f64)==[12f64,36f64,60f64,84f64];
}

fn view(m:colour.LightMap,keep:room.Keeper,points:List<field.Source>,flags:List<Bool>)->colour.LightMap {
    return room.visible(m,keep,points).fold(fn(v)=>colour.mix(v,Some(flags)),fn(e)=>m);
}
fn portal(m:colour.LightMap)->Bool {
    let lamps=[pit(),quartz()];
    let first=room.visit(room.empty(),4f64,[quartz()],[]).fold(fn(v)=>v,fn(e)=>room.empty());
    let both=room.visit(first,4f64,lamps,[]).fold(fn(v)=>v,fn(e)=>room.empty());
    let back=room.visit(both,4f64,[quartz()],[]).fold(fn(v)=>v,fn(e)=>room.empty());
    let solo=view(m,first,[quartz()],[true]);
    let split=view(m,both,lamps,[true,false]);
    return first.sources==[quartz()]&&both.sources==[quartz(),pit()]&&both==back
        &&solo.pixels.at_or(12,0)==1241462688&&split.pixels.at_or(20,0)==1226335743
        &&split.pixels.at_or(24,1)==0&&view(m,back,[quartz()],[true])==solo;
}
fn test_portal_returns_to_sparse_switch_after_guest_leaves()->Bool {
    return colour.create(4f64,0f64,0f64).fold(fn(m)=>portal(m),fn(e)=>false);
}
fn covered(m:colour.LightMap)->Bool {
    let lamps=[pit(),quartz()];
    let prior=room.visit(room.empty(),4f64,lamps,[]).fold(fn(v)=>v,fn(e)=>room.empty());
    let next=room.visit(prior,4f64,lamps,[pot(-8f64)]).fold(fn(v)=>v,fn(e)=>room.empty());
    let dark=view(m,next,lamps,[true,false]);
    let lit=view(m,next,lamps,[false,true]);
    return length(next.tiles)==1&&!dark.active&&lit.active&&lit.pixels.at_or(12,0)==1241462688;
}
fn test_occluded_source_keeps_its_switch_in_visible_map()->Bool {
    return colour.create(4f64,0f64,0f64).fold(fn(m)=>covered(m),fn(e)=>false);
}
fn test_two_drains_pack_after_clipping_and_rounding()->Bool {
    let a=field.Bank{size:2,ox: -1f64,oz:0f64,stride:2f64,light:[0f64,127f64,255f64,128f64]};
    let b=field.Bank{..a,ox:0f64,light:[90f64,255f64,101f64,246f64]};
    let pair=field.pavingPair(3,a,b,[1]);
    return pair==[64+256*90,0,0,128+256*96,256*173,0,0,0,0];
}

fn test_two_valve_pairs_round_before_water_mesh_quantization()->Bool {
    let south=0.34099878596838373f64;
    let north=0.34099873654619967f64;
    // 64 frames draining then one filling at 60 Hz. Packing the drop
    // in Q16 first gives 135, but the original light field receives 136.
    return field.bankGains(south,0.1598f64,north,north)==136 &&
        field.bankGains(south,south,north,0.1598f64)==136*256 &&
        field.bankGains(south,0f64,north,north*0.36f64)==255+163*256;
}

// InkLightMap.mix with the crystal moved from one fire centre to the
// other. A 4 m grid isolates ownership without running the ray solver.
fn ends(m:colour.LightMap)->List<u32> {
    return [m.pixels.at_or(16,0),m.pixels.at_or(18,0)];
}
fn shifted(m:colour.LightMap)->Bool {
    let a=field.Source{..pit(),x: -4f64};
    let b=field.Source{..pit(),x:4f64,index:Some(2)};
    let before=[a,field.Source{..quartz(),x: -4f64},b];
    let after=[a,field.Source{..quartz(),x:4f64},b];
    let first=room.visit(room.empty(),4f64,before,[]).fold(fn(k)=>k,fn(e)=>room.empty());
    let next=room.visit(first,4f64,after,[]).fold(fn(k)=>k,fn(e)=>room.empty());
    let lit=view(m,next,after,[true,true,true]);
    return length(room.unseen(first,after))==1 && length(next.sources)==3 &&
        ends(view(m,first,before,[true,true,true]))==[1241488639,1226335743] &&
        ends(lit)==[1226335743,1241488639] &&
        ends(colour.mix(lit,Some([false,true,true])))==[1224736768,1241488639] &&
        ends(colour.mix(lit,Some([true,true,false])))==[1226335743,1241462688] &&
        ends(colour.mix(lit,Some([false,true,false])))==[1224736768,1241462688];
}
fn test_move_crystal_then_switch_each_fire()->Bool {
    return colour.create(4f64,0f64,0f64).fold(fn(m)=>shifted(m),fn(e)=>false);
}

// Pinned editor/bank-light.js worker input from rebirth-bounce.mjs.
// Even a decreasing run retains both endpoints when the wall moves.
fn test_bank_points_and_reversed_capsule_in_cell_space()->Bool {
    let wall=field.bankBlock(3,0.25f64,0f64,0.25f64,0f64,-0.25f64,0.39f64);
    let jar=field.bankBlock(3,0.25f64,0.25f64,0f64,0.25f64,0f64,0.424f64);
    let moved=field.moveBlock(wall,3,0.25f64,-0.25f64,0.25f64,0.39f64);
    return wall==field.Block{x:1f64,z:2f64,u:1f64,v:0f64,radius:0.39f64} &&
        jar==field.Block{x:2f64,z:1f64,u:2f64,v:1f64,radius:0.424f64} &&
        moved==field.Block{..wall,x:0f64,u:0f64};
}
fn test_overlap_considers_every_emitter_and_retains_painted_occluders()->Bool {
    let both=field.Wall{..pot(9f64),u: -9f64};
    let high=field.Wall{..both,base:2f64,top:3f64};
    let items=[pot(-9f64),both,high,pot(8f64)];
    return room.occluders(items,[pit(),quartz()],false)==[pot(-9f64),both,pot(8f64)] &&
        room.occluders(items,[quartz()],false)==[both,pot(8f64)] &&
        room.occluders(items,[],true)==items;
}
fn pavingValue(a:f64,b:f64)->f64 {
    let first=field.Layer{values:[211f64],gain:field.gain(1f64,a)};
    let second=field.Layer{values:[18f64],gain:field.gain(1f64,b)};
    return field.intensity([first,second],0);
}
fn test_reversing_valves_on_overlapping_paving()->Bool {
    return pavingValue(0f64,1f64)==211f64 && pavingValue(0.36f64,1f64)==135f64 &&
        pavingValue(1f64,1f64)==0f64 && pavingValue(1f64,0.36f64)==12f64 &&
        pavingValue(1f64,0f64)==18f64 && pavingValue(0f64,0f64)==211f64;
}
