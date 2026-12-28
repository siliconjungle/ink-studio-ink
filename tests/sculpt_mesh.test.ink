module Studio.SculptMeshTests;
import "../src/sculpt_capture.ink" as s;
import "../src/sculpt_forms.ink" as forms;
import "../src/geometry_look.ink" as look;
import "../src/rig.ink" as r;
import "../src/rig_bake.ink" as rig;
import "../src/splat_builder.ink" as builder;

// kb-mesh.js at ee23e527, a two-material open quad with an explicit sheet
// thickness, KIT.mesh.look({hues:2,shades:3}) and a .1 capture spacing.
fn sheet()->forms.Mesh {
    let pos=[r.zero(),r.point(0.2f64,0f64,0f64),r.point(0.2f64,0.2f64,0f64),r.point(0f64,0.2f64,0f64)];
    return forms.mesh(pos,[0,1,2,0,2,3],2,Some(0.06f64));
}
fn scene()->s.Prepared {
    let mesh=sheet();
    let colors=[r.point(1f64,0f64,0f64),r.point(0f64,0f64,1f64)];
    let table=look.look(mesh.points,mesh.tri,colors,false,2,3,false,[],460811);
    let tag=rig.Binding{joints:vec2(7,8),blend:None,palette:vec4(0,0,0,0),tones:0,bias:0f64,alpha:1.0,eye:false};
    let sc=s.Sculpt{..s.makeSculpt(),res:0.1f64};
    return s.ready(s.meshLook(sc,mesh,table,tag,s.brush(s.defaults())),8187);
}
fn near(a:f64,x:f64)->Bool {return a>x-1e-12f64 && a<x+1e-12f64;}
fn test_mesh_field_and_triangle_materials()->Bool {
    let a=scene();
    let red=r.point(0.18f64,0.02f64,0.03f64);
    let blue=r.point(0.02f64,0.18f64,0.03f64);
    return near(s.distance(a,red),5.587936155460049e-10f64)&&near(s.distance(a,r.point(0.1f64,0.1f64,0.1f64)),0.07000000029802322f64) &&
        s.meshToneAt(a,red,0.5f64)==Some(2) && s.meshToneAt(a,blue,0.5f64)==Some(5) &&
        s.meshToneAt(a,blue,1f64)==Some(6) && a.recipe.solids.map(fn(p)=>near(p.part.geometry.bound,0.20142135623730953f64))==[true];
}
fn test_mesh_sheet_bakes_two_sides_with_rest_ramp()->Bool {
    let result=s.bakePrepared(scene(),builder.makeBuilder(8187,[460811,4523280,12189955,16719121,394575,65980,2235903]));
    let rows=result.points;
    let first=rows.map(fn(p)=>p.center==vec3(0.13505640855105083,0.08603194180038937,0.03)&&p.normal.z==1.0);
    let last=rows.map(fn(p)=>p.center==vec3(0.04512233375330724,0.07528204275525399,-0.03)&&p.normal.z== -1.0);
    return length(rows)==10 && first.at_or(0,false)&&last.at_or(9,false) &&
        length(rows.filter(fn(p)=>p.joints.x==7&&p.palette.z==3&&p.tones==3))==10;
}
