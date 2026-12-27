module Studio.RenderShadowVolumeTests;
import "../src/render_shadow_volume.ink" as s;
import "../src/rig.ink" as r;

fn near(a:f64,b:f64)->Bool {return a-b<1e-12f64 && b-a<1e-12f64;}
fn overhead()->s.Basis {return s.axes(r.point(0f64,1f64,0f64));}
fn test_axes_and_cache()->Bool {
    let a=overhead();
    let b=s.axes(r.point(0f64,0.65f64,1f64));
    let c=s.axes(r.point(0.001f64,0.65f64,1f64));
    return a.valid && a.right.x==1f64 && a.up.z== -1f64 && a.light.y==1f64 &&
        near(b.light.y,0.5449883505954141f64) && near(b.up.y,0.838443616300637f64) &&
        !s.axes(r.zero()).valid && !s.axes(r.point(0f64,-1f64,0f64)).valid &&
        !s.withinTexel(s.absent(),b,128,1f64) && !s.withinTexel(b,b,128,0f64) &&
        s.withinTexel(b,c,128,0.12f64) && !s.withinTexel(b,c,128,0.1f64);
}
fn test_strided_envelope()->Bool {
    let points=[99f64,-2f64,3f64,4f64,50f64,40f64,6f64,-1f64,2f64,88f64,77f64];
    let box=s.envelope(points,1,11,5,8,3,0.015f64);
    return box.valid && box.first==8 && box.count==3 && box.center.x==2f64 && box.center.y==1f64 &&
        box.center.z==3f64 && box.radius.x==4.015f64 && box.radius.y==2.015f64 && box.radius.z==1.015f64 &&
        !s.envelope(points,1,10,5,0,1,0f64).valid && !s.envelope(points,1,11,0,0,1,0f64).valid;
}

fn test_stable_projection()->Bool {
    let a=overhead();
    let v=s.volume(r.point(0.125f64,5f64,-0.125f64),16f64,s.absent(),a,128,0f64,true);
    let q=s.project(v,r.point(4.25f64,1f64,-8.25f64));
    let cached=s.volume(r.zero(),16f64,a,s.axes(r.point(0.001f64,1f64,0f64)),128,0.5f64,false);
    return v.center.x==0.25f64 && v.center.z== -0.25f64 && q.x==0.25f64 && q.y==0.5f64 &&
        q.z== -0.25f64 && cached.basis.light.x==0f64;
}
fn test_caster_runs()->Bool {
    let v=s.volume(r.zero(),2f64,s.absent(),overhead(),128,0f64,false);
    let a=s.envelope([2.002f64,0f64,0f64],0,3,3,3,6,0f64);
    let b=s.Box{..a,first:9,center:r.point(0f64,0f64,2.003f64)};
    let c=s.Box{..a,first:15};
    let d=s.Box{..a,first:21};
    let spans=s.runs([a,b,c,d],v,[0f64,1f64,-1f64]);
    let automatic=s.runs([a,b,c,d],v,[]);
    return s.inLight(a,v) && !s.inLight(b,v) && s.inLight(b,s.Volume{..v,basis:s.absent()}) &&
        length(spans)==4 && spans.at_or(0,0)==3 && spans.at_or(1,0)==12 && spans.at_or(2,0)==21 &&
        spans.at_or(3,0)==6 && length(automatic)==4 && automatic.at_or(1,0)==6 && automatic.at_or(3,0)==12;
}
fn settings()->s.Filter {return s.Filter{strength:0.8f64,radius:1f64,bias:0.065f64,sx:0f64,sy:0f64};}
fn test_cross_and_plane()->Bool {
    let grid=s.Grid{width:3,height:3};
    let data=[1f64,0f64,1f64,1f64,0.48f64,0.5f64,1f64,1f64,1f64];
    let f=settings();
    let v=s.volume(r.zero(),1f64,s.absent(),overhead(),128,0f64,false);
    let plane=s.Plane{y:0f64,tolerance:0.2f64,left:-1f64,nearZ:-1f64,right:1f64,farZ:1f64};
    return near(s.filtered(data,grid,r.zero(),1f64,f),0.84f64) &&
        near(s.filtered(data,grid,r.zero(),1f64,s.Filter{..f,sx:0.3f64}),0.68f64) &&
        near(s.filtered(data,grid,r.zero(),2f64,s.Filter{..f,radius:0f64}),0.2f64) &&
        near(s.surface(data,grid,v,r.point(0f64,0.1f64,0f64),f,plane),0.84f64) &&
        s.surface(data,grid,v,r.point(0f64,0.21f64,0f64),f,plane)==1f64 &&
        s.filtered(data,grid,r.point(0f64,0f64,1f64),1f64,f)==1f64;
}
fn test_depth_words()->Bool {
    let w=s.pack(0.25f64,0.75f64,7,0f64);
    let grid=s.Grid{width:3,height:1};
    let empty=s.packCell([1f64,0.5f64,0.25f64],0f64,0,grid,0,0);
    return w==118472512 && near(s.foreignDepth(w,0),1024f64/4095f64) &&
        near(s.foreignDepth(w,7),3071f64/4095f64) && near(s.foreignDepth(w,8),1024f64/4095f64) &&
        s.foreignDepth(empty,0)==1f64 && s.back(empty)==1024f64/4095f64;
}
fn test_foreign_and_edges()->Bool {
    let w=s.pack(0f64,1f64,4,0f64);
    let grid=s.Grid{width:1,height:1};
    let f=s.Filter{..settings(),bias:0.038f64,radius:2f64};
    return s.clean([w],grid,r.zero(),16f64,f,4,true)==1f64 &&
        near(s.clean([w],grid,r.zero(),16f64,f,3,true),0.2f64) &&
        near(s.clean([w],grid,r.point(0f64,0f64,0.94f64),16f64,f,0,false),0.6f64) &&
        near(s.clean([w,s.pack(1f64,1f64,1,1f64)],s.Grid{width:2,height:1},r.zero(),16f64,settings(),0,false),0.6f64);
}

// moon-shadows.js direction(0.76), angle -0.9. The receiver uses the same
// right/up/light ordering as the three caster matrix columns.
fn test_slate_direction()->Bool {
    let b=s.axes(r.point(-0.7833269096274834f64,0.65f64,0.6216099682706644f64));
    return near(b.right.x,0.6216099682706644f64) && b.right.y==0f64 && near(b.right.z,0.7833269096274834f64) &&
        near(b.up.x,0.42690404045488517f64) && near(b.up.y,0.838443616300637f64) &&
        near(b.up.z,-0.33877019132149705f64) && near(b.light.x,-0.6567754468536695f64) &&
        near(b.light.y,0.5449883505954141f64) && near(b.light.z,0.5211849097253801f64);
}
fn test_tent_and_halo()->Bool {
    let a=s.pack(1f64,1f64,0,0f64);
    let b=s.pack(0f64,1f64,1,1f64);
    let grid=s.Grid{width:5,height:5};
    let data=[a,a,a,a,a,a,a,a,a,a,a,a,b,a,a,a,a,a,a,a,a,a,a,a,a];
    let narrow=s.clean(data,grid,r.zero(),16f64,s.Filter{..settings(),radius:2f64},0,false);
    let wide=s.clean(data,grid,r.zero(),16f64,s.Filter{..settings(),radius:1.65f64},0,true);
    return near(narrow,1f64-0.8f64*0.63f64) && near(wide,0.8f64);
}

// rendering/shadow-volume.js receiverGLSL and sprite-surfaces.js:
// a grazing normal uses the 0.20 incidence floor; exactly side-on is flat.
fn test_receiver_bias_and_slope()->Bool {
    let f=s.receiver(0.8f64,1f64,None).fold(fn(v)=>v,fn(e)=>s.Filter{..settings(),bias:0f64});
    let n=s.slope(f,overhead(),r.point(0.4f64,-0.1f64,0.6f64));
    let side=s.slope(f,overhead(),r.point(1f64,0f64,0f64));
    return f==settings() && near(n.sx,-2f64) && near(n.sy,3f64) && side==f &&
        s.receiver(1f64,0f64,Some(0f64)).fold(fn(v)=>v.bias==0f64,fn(e)=>false) &&
        s.receiver(1f64,0f64,Some(-1f64)).fold(fn(v)=>false,fn(e)=>e=="Invalid directional shadow bias") &&
        s.receiver(1f64,0f64,Some(f64_from_bits(9218868437227405312))).fold(fn(v)=>false,fn(e)=>true);
}
fn test_clamped_receiver_cross()->Bool {
    let q=r.point(-0.8f64,0f64,0f64);
    let g=s.Grid{width:2,height:1};
    let f=s.Filter{..settings(),bias:0f64,sx:1f64};
    // UV x=.1, clamped left and center sample x=.25, right x=.75.
    return near(s.filtered([0.7f64,0.99f64],g,q,1f64,f),0.84f64) &&
        near(s.filtered([0.6f64,0.99f64],g,q,1f64,f),0.2f64) &&
        s.filtered([0.6f64,0.99f64],g,q,1f64,s.Filter{..f,radius:0f64})==1f64;
}
