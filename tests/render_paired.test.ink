module Studio.RenderPairedTests;

import "../src/render_light_field.ink" as field;
import "../src/render_shadow_volume.ink" as shadow;
import "../src/render_contact_grid.ink" as contacts;
import "../src/render_paint_mip.ink" as paint;
import "../src/render_splat_upload.ink" as splats;
import "../src/render_splats.ink" as rects;
import "../src/render_frame_pacing.ink" as pacing;
import "../src/render_spatial_grade.ink" as grade;
import "../src/render_volume_lighting.ink" as volume;
import "../src/render_shadow_art.ink" as art;
import "../src/render_grid.ink" as grid;
import "../src/rig.ink" as r;

// Directly comparable values from tests/realtime-rendering.test.js,
// ee23e527e767bd90a47edc8a817c6774dbfd7a83. The registrations also
// exercise additional operations beyond these individual comparisons.
fn test_non_power_of_two_light_side()->Bool {
    let mask:Buffer<f64>=buffer_fill(36,0f64);
    return field.solve(mask.freeze(),6).fold(fn(v)=>false,fn(e)=>true);
}
fn test_chamfer_diagonal_distance()->Bool {
    let mask=[1f64,0f64,0f64,0f64];
    let d=field.distances(mask,2,0.5f64).fold(fn(v)=>v,fn(e)=>[]);
    return d==[0f64,0.5f64,0.5f64,0.7071067690849304f64];
}
fn test_room_rejects_a_wall_with_inverted_heights()->Bool {
    let lamp=field.Source{index:Some(0),x:-1f64,y:1f64,z:0f64,radius:0.38f64,reach:4f64,colour:[1f64,0.6f64,0.15f64]};
    let wall=field.Wall{x:0f64,u:0f64,z:-3f64,v:3f64,r:0.2f64,base:9f64,top:2f64};
    return field.bake(0.2f64,[lamp],[wall],None).fold(fn(v)=>false,fn(e)=>true);
}
fn test_neighbouring_shadow_ranges_and_forced_outside_box()->Bool {
    let a=shadow.envelope([-1f64,-1f64,-1f64,91f64,1f64,1f64,1f64,19f64],0,8,4,0,6,0f64);
    let b=shadow.Box{..a,first:6};
    let c=shadow.Box{..a,first:12,center:r.point(6f64,0f64,0f64)};
    let v=shadow.Volume{center:r.zero(),extent:3f64,basis:shadow.axes(r.point(0f64,1f64,0f64))};
    return shadow.runs([a,b,c],v,[])==[0,12] &&
        shadow.runs([a,b,c],v,[-1f64,0f64,1f64])==[6,12];
}
fn contact(c:contacts.Contacts,i:u32)->contacts.Contacts {
    let b=contacts.Body{x:-0.1f64,y:0f64,z:3f64,radius:0.4f64,strength:0.75f64,pressure:0f64};
    let opacity=if i==0 {0.3f64} else { -0.3f64 };
    return contacts.setPin(contacts.setBody(c,i,b),i,b.x,b.y,b.z,0f64,0f64,0.2f64,0.1f64,opacity).next;
}
fn test_twelve_wrapped_contacts_retain_twenty_four_bits()->Bool {
    let a=repeat_until(12,contacts.create(),fn(v)=>false,fn(i)=>fn(v)=>contact(v,i));
    let b=contacts.setLoad(a,0,0.5f64);
    let cells=contacts.finishSlots(b,12,12,4,0f64).fold(fn(c)=>c.cells,fn(e)=>[]);
    let x=u32_from_f64(f64_from_f32(cells.at_or(61,0.0))).fold(fn(n)=>n,fn(unit)=>0);
    let z=u32_from_f64(f64_from_f32(cells.at_or(6,0.0))).fold(fn(n)=>n,fn(unit)=>0);
    return (x&z)==0xffffff && cells.at_or(0,0.0)==0.75 && cells.at_or(3,0.0)==1.0 && cells.at_or(48,0.0)==0.5;
}

fn texel(i:u32)->u32 {
    let row=quot_or(i,12,0);
    let col=rem_or(i,12,0);
    if col<8 {return 0x8c12f400+row+col;}
    return if row<4 {0x05040302} else {0x4d35a5c7};
}
fn test_eight_square_paint_and_two_auxiliary_charts()->Bool {
    let blank:Buffer<u32>=buffer_fill(96,0);
    let source=blank.freeze().map_indexed(fn(i)=>fn(v)=>texel(i));
    let small=paint.mip(source,8,4).fold(fn(v)=>v,fn(e)=>[]);
    return small.at_or(0,0)==0x8c12f403 && small.at_or(2,0)==0x05040302 &&
        small.at_or(5,0)==0x4d35a5c7 && paint.mip(source,8,1).fold(fn(v)=>v==source,fn(e)=>false);
}
fn rectangle(x:u32,y:u32,w:u32,h:u32,offset:u32)->rects.Rectangle {
    return rects.Rectangle{x:x,y:y,width:w,height:h,offset:offset};
}
fn test_partial_upload_on_five_splats_per_row()->Bool {
    let source:Buffer<f32>=buffer_fill(480,0.0);
    let resident:Buffer<f32>=buffer_fill(480,-1.0);
    let upload=splats.upload(resident,source.freeze(),3,21,5);
    let writes=upload.writes.map(fn(t)=>t.rect);
    let pixels=upload.texture.freeze();
    return writes==[rectangle(12,0,8,1,48),rectangle(0,1,20,3,80),rectangle(0,4,4,1,320)] &&
        pixels.at_or(47,0.0)== -1.0 && pixels.at_or(48,1.0)==0.0 && pixels.at_or(335,1.0)==0.0 &&
        pixels.at_or(336,0.0)== -1.0;
}
fn run(c:pacing.Controller,n:u32,interval:f64)->pacing.Controller {
    return repeat_until(n,c,fn(v)=>false,fn(i)=>fn(v)=>pacing.sample(v,v.clock.last+interval,true));
}
fn test_two_budgets_after_a_stall_sustained_load_and_recovery()->Bool {
    let start=pacing.createWith([1000f64,500f64]).fold(fn(v)=>v,fn(e)=>pacing.create());
    let dt=1000f64/60f64;
    let a=run(run(run(start,150,dt),1,90f64),100,dt);
    let b=run(a,120,32f64);
    let c=pacing.sample(b,b.clock.last+2500f64,false);
    return pacing.pixels(b)==500f64 && pacing.pixels(a)==1000f64 && pacing.pixels(run(c,720,dt))==1000f64;
}
fn color(name:String,p:r.Point)->f64 {
    if name=="sun" {return p.x-0.5f64;}
    return if p.z<1f64 {2f64} else {-1f64};
}
fn test_center_of_the_sun_and_mist_volume()->Bool {
    let end=r.point(2f64,2f64,2f64);
    let bounds=grade.Bounds{min:r.zero(),max:end,size:end};
    let baked:Option<grade.Grade>=grade.bake(bounds,["sun","mist"],fn(name,p)=>color(name,p)).fold(fn(v)=>Some(v),fn(e)=>None);
    let a=grade.probe(grade.context(baked),"spatial-grade",r.point(1f64,1f64,1f64));
    return a.reply.value.map(fn(v)=>v.amount)==[0.5f64,0.5f64] && a.reply.value.map(fn(v)=>v.name)==["sun","mist"];
}
fn dab(x:f64,tag:u32)->volume.Caster {
    return volume.Caster{position:r.point(x,0.5f64,0.5f64),cov:r.diagonal(0f64,0f64,0f64),alpha:1f64,tag:tag};
}
fn test_air_and_skipped_rows_do_not_enter_the_solid_volume()->Bool {
    let world=volume.Scene{world:1,light:1,dabs:[dab(0.5f64,0),dab(1.5f64,131072),dab(2.5f64,0)],
        bindings:[],bones:[],normals:[]};
    let shape=volume.grid(r.zero(),r.point(4f64,4f64,4f64),1f64,1.6f64);
    let opts=volume.defaults(3);
    let active=volume.Options{..opts,grid:Some(shape),skip:[volume.Run{first:2,end:3}]};
    let off=volume.Disabled{contact:false,shadows:false,air:false,mist:true};
    let state=volume.load(volume.create(),world,active,off);
    let words=state.volume.fold(fn(f)=>f.words,fn(u)=>[]);
    return (words.at_or(0,0)&255)==96 && words.at_or(0,0)==96 && volume.active(state,world);
}

// tests/shadow-art.test.js and tests/render-grid.test.js.
fn test_decreasing_shadow_ramp_is_invalid()->Bool {
    let base=art.defaults();
    let bad=art.Settings{..base,ramp:Some([0.6f64,0.1f64,1f64])};
    return art.prepare(Some(bad)).fold(fn(v)=>false,fn(e)=>true);
}
fn test_pixel_budget_before_frame_allocation()->Bool {
    let hex=grid.defaults("hex");
    let settings=grid.Definition{..hex,maxPixels:12};
    let cost=grid.prepare(settings).fold(fn(p)=>grid.dimensions(p,4,4).fold(fn(v)=>v.pixels,fn(e)=> -1f64),fn(e)=> -2f64);
    return cost== -1f64;
}
