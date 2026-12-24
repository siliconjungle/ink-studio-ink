module Studio.RenderSplatsTests;
import "../src/render_splats.ink" as splats;
import "../src/rig.ink" as rig;

fn near(a:f64,b:f64)->Bool {return a-b<0.000000001f64 && b-a<0.000000001f64;}
fn surface()->splats.Surface {return splats.Surface{alpha:1f64,projection:0f64,crisp:true,body:false};}
fn empty()->splats.Rectangle {return splats.Rectangle{x:0,y:0,width:0,height:0,offset:0};}

fn test_upload_actor_span()->Bool {
    let plan=splats.upload512(32768,510,1541);
    let a=plan.rectangles.at_or(0,empty());
    let b=plan.rectangles.at_or(1,empty());
    let c=plan.rectangles.at_or(2,empty());
    return plan.valid && length(plan.rectangles)==3 &&
        a.x==2040 && a.y==0 && a.width==8 && a.height==1 && a.offset==8160 &&
        b.x==0 && b.y==1 && b.width==2048 && b.height==2 && b.offset==8192 &&
        c.x==0 && c.y==3 && c.width==20 && c.height==1 && c.offset==24576;
}
fn test_upload_boundaries()->Bool {
    let blank=splats.upload512(128,7,7);
    let full=splats.upload(224,0,14,7);
    let edge=splats.upload(224,10,14,7);
    return blank.valid && length(blank.rectangles)==0 && length(full.rectangles)==1 &&
        full.rectangles.at_or(0,empty()).height==2 && length(edge.rectangles)==1 &&
        edge.rectangles.at_or(0,empty()).width==16 && !splats.upload(224,0,14,0).valid &&
        !splats.upload512(223,0,14).valid && !splats.upload512(224,14,13).valid &&
        !splats.upload512(4294967295,0,268435456).valid;
}
fn test_jacobian_and_clamped_slopes()->Bool {
    let a=rig.point(4f64,1f64,0.5f64);
    let b=rig.point(2f64,-0.25f64,1f64);
    let cam=rig.point(10f64,-1f64,-2f64);
    let o=splats.covariance(a,b,cam,rig.identity(),4f64,4f64,2f64,true);
    let p=splats.covariance(a,b,cam,rig.identity(),4f64,4f64,2f64,false);
    // dx = (1,0,1.3), dy = (0,1,-0.5) after the horizontal clamp.
    return o.xx==16f64 && o.xy==4f64 && o.yy==8f64 &&
        near(p.xx,6.99f64) && near(p.xy,-0.225f64) && near(p.yy,2.5f64);
}
fn test_solid_trim_and_correlation()->Bool {
    let p=splats.project(splats.Conic{xx:3.75f64,xy:1f64,yy:1.75f64},0.25f64,surface(),true);
    return p.valid && near(p.halfX,3.5702868979504436f64) && near(p.axes.extent,1.416412238186475f64) &&
        near(p.axes.xx,2.83282447637295f64) && p.axes.xy==0f64 && near(p.axes.yx,0.7082061190932376f64) &&
        near(p.axes.yy,1.8737372680948987f64) && near(splats.gaussian(p.q,1f64,1f64,1f64),0.751477293075286f64);
}
fn test_tall_soft_dab()->Bool {
    let s=splats.Surface{..surface(),alpha:0.2f64};
    let p=splats.project(splats.Conic{xx:2f64,xy:-1f64,yy:4f64},0f64,s,true);
    return p.valid && p.halfY==6f64 && near(p.axes.extent,2.8165492560274754f64) &&
        near(p.axes.xx,3.725944443406345f64) && near(p.axes.xy,-1.408274628013738f64) &&
        p.axes.yx==0f64 && near(p.axes.yy,5.633098512054951f64) &&
        near(splats.gaussian(p.q,1f64,1f64,s.alpha),0.11294362440155187f64);
}
fn test_box_guards()->Bool {
    let singular=splats.Conic{xx:1f64,xy:1f64,yy:1f64};
    let bad=splats.ellipse(singular,surface(),7f64,4f64);
    let broad=splats.project(splats.Conic{xx:1000000f64,xy:0f64,yy:1f64},0f64,splats.Surface{..surface(),body:true},false);
    return !splats.project(singular,0f64,surface(),false).valid && bad.extent==8f64 &&
        bad.xx==7f64 && bad.yy==4f64 && bad.xy==0f64 && bad.yx==0f64 &&
        broad.valid && broad.axes.extent==8f64 && broad.axes.xx==2048f64 && broad.axes.yy==3f64;
}
fn test_body_and_projection_thresholds()->Bool {
    let q=splats.Conic{xx:1f64,xy:0f64,yy:1f64};
    let soft=splats.Surface{..surface(),alpha:0.02f64};
    let projected=splats.Surface{..soft,projection:1.5f64};
    let body=splats.Surface{..surface(),body:true};
    return near(splats.ellipse(q,soft,3f64,3f64).extent,1.818880944224219f64) &&
        near(splats.ellipse(q,projected,3f64,3f64).extent,3.022970562748477f64) &&
        splats.ellipse(q,body,2f64,2f64).extent==8f64 &&
        splats.ellipse(q,surface(),2f64,2f64).extent<2f64 &&
        near(splats.opacity(0.8f64,projected,false),0.75f64) &&
        splats.opacity(0.5f64,body,true)==0.5f64;
}
fn test_three_sigma_and_crisp_edges()->Bool {
    let q=splats.Conic{xx:1f64,xy:0f64,yy:1f64};
    let faded=splats.Surface{..surface(),projection:-0.25f64};
    return near(splats.gaussian(q,0f64,3f64,1f64),0.011108996538242306f64) &&
        splats.gaussian(q,0f64,3.0001f64,1f64)==0f64 &&
        splats.opacity(0.5f64,surface(),true)==0f64 &&
        splats.opacity(0.501f64,faded,true)==0.75f64 &&
        near(splats.opacity(0.5f64,surface(),false),0.495f64);
}

graphics {
    record Dab {
        @builtin(position) position:Vec4<f32>,
        @location(0) tint:Vec4<f32>,
        @location(1) delta:Vec2<f32>,
        @location(2) conic:Vec3<f32>,
    }
    @vertex
    fn dabVertex(@builtin(vertex_index) i:u32)->Dab {
        let cam=splats.splatPoint(Vec3<u32>(i,0u,4294959104u),4096.0);
        let t1=Vec4<f32>(3.75,1.0,0.0,16711680.0);
        let tint=splats.splatColor(Vec4<f32>(cam,1.0),t1);
        let cov=splats.splatCovariance(t1.xyz,Vec3<f32>(1.75,0.0,1.0),cam,
            Vec3<f32>(1.0,0.0,0.0),Vec3<f32>(0.0,1.0,0.0),Vec3<f32>(0.0,0.0,1.0),
            Vec2<f32>(640.0,360.0),2.0,false);
        let p=splats.splatProject(cov,0.25,tint.w,0.0,1.0,true);
        let axes=splats.inkEllipse(p.q,tint.w,0.0,1.0,false,p.halfSize);
        let corner=Vec2<f32>(f32(i&1u),f32((i>>1u)&1u))*2.0-Vec2<f32>(1.0,1.0);
        let d=splats.splatOffset(axes.axes,corner);
        return Dab(Vec4<f32>(d/Vec2<f32>(320.0,180.0),0.5,1.0),tint,d,p.q);
    }
    @fragment @location(0)
    fn dabFragment(v:Dab)->Vec4<f32> {
        let g=splats.splatGaussian(v.conic,v.delta,v.tint.w);
        let a=splats.splatOpacity(g,v.tint.w,0.0,1.0,false,false);
        if a<0.004 {discard;}
        return Vec4<f32>(v.tint.xyz*a,a);
    }
}
