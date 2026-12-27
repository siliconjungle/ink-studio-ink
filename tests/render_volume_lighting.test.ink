module Studio.RenderVolumeLightingTests;

import "../src/render_volume_lighting.ink" as vol;
import "../src/rig.ink" as r;

fn close(a:f64,b:f64)->Bool {return r.max(a-b,b-a)<1e-7f64;}
fn pointClose(a:r.Point,b:r.Point)->Bool {return r.magnitude(r.sub(a,b))<1e-7f64;}
fn cube(size:f64)->vol.Grid {return vol.grid(r.zero(),r.point(size,size,size),1f64,1.6f64);}
fn dab(p:r.Point)->vol.Caster {return vol.Caster{position:p,cov:r.diagonal(0f64,0f64,0f64),alpha:1f64,tag:0};}
fn light()->vol.Lamp {
    return vol.Lamp{position:r.point(2f64,0f64,0f64),reach:4f64,power:2f64,radius:0.5f64,shadow:0.75f64,clearance:0f64};
}

fn test_covariance_normal()->Bool {
    let c=vol.covariance(r.point(3f64,0f64,0f64),r.point(1f64,0f64,2f64));
    let n=vol.dabNormal(c,r.point(1f64,-1f64,1f64));
    // (trace I - C)^4 has diagonal (3^4,5^4,4^4).
    return pointClose(n,r.unit(r.point(81f64,-625f64,256f64))) &&
        pointClose(vol.dabNormal(r.diagonal(0f64,0f64,0f64),r.zero()),r.point(0f64,1f64,0f64)) &&
        pointClose(vol.normal(c,r.point(0f64,0f64,-0.6f64)),r.point(0f64,0f64,-1f64));
}
fn test_off_diagonal()->Bool {
    let c=vol.covariance(r.point(1f64,0.4f64,0f64),r.point(1f64,0f64,0.3f64));
    let n=vol.dabNormal(c,r.point(1f64,0f64,0f64));
    let a=0.9f64*0.9f64*0.9f64*0.9f64;
    let b=1.7f64*1.7f64*1.7f64*1.7f64;
    return pointClose(n,r.unit(r.point(a+b,a-b,0f64)));
}
fn test_grid_and_flags()->Bool {
    let g=vol.grid(r.zero(),r.point(0.1f64,5f64,290f64),1f64,1.6f64);
    let d=dab(r.zero());
    return g.nx==4 && g.ny==8 && g.nz==256 && vol.casterKind(d)==1 &&
        vol.casterKind(vol.Caster{..d,tag:12})==2 && vol.casterKind(vol.Caster{..d,tag:13})==2 &&
        vol.casterKind(vol.Caster{..d,tag:131072})==0 && vol.casterKind(vol.Caster{..d,tag:16})==0 &&
        vol.casterKind(vol.Caster{..d,alpha:0.99f64})==0;
}
fn test_center_and_mip()->Bool {
    let d=dab(r.point(1.5f64,0.5f64,0.5f64));
    let f=vol.build(cube(4f64),[d,d,d]);
    // A single saturated R8 texel averages to 32 and then 4.
    return length(f.words)==17 && f.words.at_or(0,0)==65280 &&
        f.words.at_or(16,0)==4 && vol.at(f,d.position)==1f64 &&
        close(vol.at(f,r.point(1f64,1f64,1f64)),0.125f64) &&
        close(vol.sample(f,d.position,true),4f64/255f64);
}
fn test_clamp_and_empty_space()->Bool {
    let d=dab(r.point(3.5f64,3.5f64,3.5f64));
    let f=vol.build(cube(4f64),[d,d]);
    let face=r.point(4f64,4f64,4f64);
    let empty=vol.unlit();
    return f.words.at_or(15,0)==3221225472 && close(vol.at(f,face),192f64/255f64) &&
        vol.at(f,r.point(4.01f64,4f64,4f64))==0f64 &&
        vol.bake(f,face,r.point(0f64,-1f64,0f64),2f64,empty,empty).contact==0f64;
}
fn test_extended_dab()->Bool {
    let d=dab(r.point(1.5f64,1.5f64,1.5f64));
    let f=vol.build(cube(4f64),[vol.Caster{..d,cov:r.diagonal(1f64,1f64,1f64)}]);
    // Equal variances select the Y column, with one tap on either side.
    return close(vol.at(f,r.point(1.5f64,0.5f64,1.5f64)),96f64/255f64) &&
        close(vol.at(f,r.point(1.5f64,2.5f64,1.5f64)),96f64/255f64) &&
        vol.at(f,r.point(2.5f64,1.5f64,1.5f64))==0f64;
}
fn test_visibility()->Bool {
    let a=r.point(0.5f64,0.5f64,0.5f64);
    let b=r.point(3.5f64,0.5f64,0.5f64);
    let d=dab(r.point(1.5f64,0.5f64,0.5f64));
    let solid=vol.build(cube(4f64),[d]);
    let soft=vol.Field{..solid,grid:vol.Grid{..solid.grid,dark:0.8765625f64}};
    // 96/255 * 0.8765625 = 0.33, the midpoint of the attenuation curve.
    return vol.visible(solid,a,b,0.4f64)==0f64 && vol.visible(solid,a,a,0.4f64)==1f64 &&
        close(vol.visible(soft,a,b,0.4f64),0.5f64) &&
        vol.visible(solid,r.point(9f64,8f64,8f64),r.point(9f64,8f64,9f64),0f64)==1f64;
}
fn test_contact_and_cache()->Bool {
    let g=cube(8f64);
    let solid=vol.finish(g,buffer_fill(128,4294967295));
    let p=r.point(4f64,4f64,4f64);
    let n=r.point(0f64,1f64,0f64);
    let off=vol.unlit();
    let first=vol.Lamp{..light(),position:r.point(4f64,3f64,4f64)};
    let second=vol.Lamp{..first,clearance:4f64};
    let q=vol.bake(solid,p,n,1f64,first,second);
    return q.contact==1f64 && q.first==0f64 && q.second==1f64 &&
        vol.cacheWord(q)==4294902015 && vol.cacheWord(vol.bake(solid,p,n,0f64,off,off))==4294967040;
}
fn test_lamp_and_steps()->Bool {
    let c=r.diagonal(0.4253f64,1f64,1f64);
    let q=vol.Cache{contact:0.5f64,first:0f64,second:1f64};
    return close(vol.lamp(r.zero(),c,light(),1f64,false),0.5f64) &&
        close(vol.lamp(r.zero(),c,light(),0f64,false),0.125f64) &&
        close(vol.lamp(r.zero(),c,light(),1f64,true),0.36f64) &&
        close(vol.shadeSteps(q,0,1f64,0.48f64,3f64),0.72f64) &&
        vol.shadeSteps(q,2,1f64,0.48f64,3f64)==0f64;
}
fn test_screen_pattern()->Bool {
    let ref:List<u32>=[0,8,2,10,12,4,14,6,3,11,1,9,15,7,13,5];
    var ok:Bool=true;
    for i in 0..16 {
        let threshold=vol.bayer(4+(i & 3),wrapping_shr(i,2));
        ok=ok && threshold*16f64-0.5f64==f64_from_u32(ref.at_or(i,0));
    }
    return ok;
}
fn test_metadata_normals()->Bool {
    let c=r.diagonal(3f64,1f64,2f64);
    let neutral=vol.normalWord(r.zero());
    let n=vol.normal(c,vol.decodeNormal(neutral));
    return neutral==0x808080 && pointClose(n,vol.normal(c,r.zero())) &&
        vol.normalWord(r.point(-1f64,0f64,1f64))==0xff7f00 &&
        close(vol.decodeNormal(0xff7f00).x,-1f64);
}
fn test_mip_row_and_slice_order()->Bool {
    // 12 x 4 x 8 produces six coarse bytes with a partially filled
    // second word. Only the last coarse cell should contain occupancy.
    let g=vol.grid(r.zero(),r.point(12f64,4f64,8f64),1f64,1f64);
    let f=vol.build(g,[dab(r.point(11.5f64,3.5f64,7.5f64))]);
    return length(f.words)==98 && f.words.at_or(96,1)==0 && f.words.at_or(97,0)==512 &&
        close(vol.sample(f,r.point(10f64,2f64,6f64),true),2f64/255f64) &&
        close(vol.sample(f,r.point(8f64,2f64,6f64),true),1f64/255f64);
}
fn test_refresh_and_ranges()->Bool {
    let start=vol.refreshRows(4097,512,9999,4,false,3);
    let step=vol.refreshRows(4097,512,9999,start.next,true,3);
    let last=vol.refreshRows(4097,512,9999,7,true,3);
    return start.first==1 && start.end==9 && start.next==1 &&
        step.first==1 && step.end==4 && step.next==4 &&
        last.first==7 && last.end==9 && last.next==1 &&
        vol.receives(5,1,3,5,6) && !vol.receives(3,1,3,5,6);
}
fn test_light_order_and_air()->Bool {
    let c=r.diagonal(0.4253f64,1f64,1f64);
    let q=vol.Cache{contact:0f64,first:0f64,second:1f64};
    let lamps=[light(),light(),light()];
    let a=vol.evaluate(r.zero(),c,lamps,q,0,1f64,false,false,4f64,true);
    let b=vol.evaluate(r.zero(),c,lamps,q,0,1f64,false,false,4f64,false);
    let air=vol.evaluate(r.zero(),c,lamps,q,0,0.4f64,false,true,4f64,false);
    return close(a.sum,1.125f64) && a.lit==1f64 && a.steps==3 && b.steps==1 &&
        air.sum==0f64 && close(air.lit,0.75f64) &&
        vol.airCoverage(0.42f64,6f64,0.9f64,0.5f64,false)==0f64 &&
        vol.airCoverage(0.42f64,6f64,0.9f64,0.5f64,true)==0.5f64;
}
fn test_lit_mist()->Bool {
    let white=r.point(1f64,1f64,1f64);
    let pocket=vol.Mist{center:r.zero(),extent:white,density:0.3f64,grain:0.7f64};
    let initial=vol.Scatter{rgb:r.zero(),transmission:1f64};
    let glow=vol.mistLamp(r.zero(),light(),white,0.5f64);
    let a=vol.mistStep(initial,white,0.5f64,2f64,1f64);
    let rgb=vol.mistColor(white,a,0.8f64,5f64,0.5f64);
    return close(vol.mistDensity(r.zero(),pocket,0f64),0.135f64) &&
        vol.mistDensity(white,pocket,0f64)==0f64 &&
        close(glow.x,0.25f64/1.65f64) && close(a.transmission,0.3678794411714423f64) &&
        close(rgb.z,1f64+0.8f64*a.transmission);
}

// One compact probe validates the imported stage and R8 storage layout
// independently of any of the renderer's application bindings.
graphics {
    @vertex @builtin(position)
    fn volumeProbe(@builtin(vertex_index) i:u32)->Vec4<f32> {
        let cov=vol.volumeCovariance(Vec3<f32>(1.0,0.0,0.0),Vec3<f32>(0.4,0.0,1.0));
        let n=vol.volumeNormal(cov,vol.volumeDecodeNormal(0x808080u));
        return Vec4<f32>(n,f32(i)+1.0);
    }
    @fragment @location(0)
    fn volumeLight(@builtin(position) pixel:Vec4<f32>)->Vec4<f32> {
        let grid=vol.VolumeField(Vec3<f32>(0.0,0.0,0.0),Vec3<u32>(8u,8u,8u),1.0,1.6);
        let first=vol.VolumeLamp(Vec3<f32>(2.0,3.0,1.0),4.0,1.0,0.2,1.0,0.1);
        let second=vol.VolumeLamp(Vec3<f32>(3.0,2.0,1.0),3.0,0.7,0.5,0.4,0.1);
        let cov=vol.volumeCovariance(Vec3<f32>(1.0,0.0,0.0),Vec3<f32>(0.4,0.0,1.0));
        let n=vol.volumeDabNormal(cov,Vec3<f32>(0.0,1.0,0.0));
        let cache=vol.volumeBake(grid,pixel.xyz,n,0.36,first,second);
        let share=vol.volumeLamp(pixel.xyz,cov,first,cache.y,false);
        let dark=vol.volumeShadeSteps(cache,0u,1.0,0.48,3.0);
        let threshold=vol.volumeBayer(u32(pixel.x),u32(pixel.y));
        let density=vol.volumeMistDensity(pixel.xyz,Vec4<f32>(1.0,0.0,0.0,0.3),Vec4<f32>(2.0,2.0,2.0,0.7),0.0);
        let light=vol.volumeMistLamp(pixel.xyz,first,Vec3<f32>(1.0,0.62,0.25),cache.y);
        let cloud=vol.volumeMistStep(Vec4<f32>(0.0,0.0,0.0,1.0),light,density,0.2,0.25);
        let hops=vol.volumeLighterSteps(pixel.xyz,share,3.0,false);
        let base=Vec3<f32>(share,dark,f32(hops));
        let rgb=vol.volumeMistColor(base,cloud,1.0,5.0,threshold);
        return Vec4<f32>(rgb,vol.volumeAirCoverage(cache.z,6.0,0.9,threshold,true));
    }
}

// rendering/volume-lighting.js ee23e527e767bd90a47edc8a817c6774dbfd7a83.
// Six authored splats, two rig matrices, one rotating refresh band.
fn scene()->vol.Scene {
    let a=dab(r.point(0.5f64,0.5f64,0.5f64));
    let b=vol.Caster{..dab(r.point(1.5f64,1.5f64,1.5f64)),tag:12};
    let c=dab(r.point(2f64,0.5f64,-2f64));
    let d=dab(r.point(2f64,0.5f64,-3f64));
    let e=dab(r.point(2f64,-31f64,-4f64));
    let bone=r.Transform{axes:r.identity(),offset:r.identity().x};
    return vol.Scene{world:1,light:2,dabs:[a,b,c,d,e,c],bindings:buffer_fill(6,vol.Binding{a:0,b:1,weight:0.25f64}).freeze(),
        bones:[bone,r.Transform{..bone,offset:r.point(3f64,0f64,0f64)}],normals:[]};
}
fn options()->vol.Options {
    return vol.Options{..vol.defaults(6),grid:Some(vol.grid(r.zero(),r.point(8f64,4f64,4f64),1f64,1.6f64)),
        sway:2f64,every:2,contact:[vol.Run{first:0,end:6}],air:[vol.Run{first:2,end:6}]};
}
fn firstFrame()->vol.Lighting {return vol.prepare(vol.create(),scene(),options(),vol.enabled());}
fn occupied(s:vol.Lighting,slot:u32)->Bool {
    return s.volume.fold(fn(f)=>vol.value(f.words,0)==96 && vol.value(f.words,slot)==96 &&
        vol.value(f.words,84-slot)==0,fn(u)=>false);
}
fn test_original_pose_refresh()->Bool {
    let a=firstFrame();
    let w=vol.Scene{..scene(),bones:[r.Transform{axes:r.identity(),offset:r.point(-1f64,0f64,0f64)},
        r.Transform{axes:r.identity(),offset:r.point(3f64,0f64,0f64)}]};
    let b=vol.prepare(a,w,options(),vol.enabled());
    let c=vol.prepare(b,w,options(),vol.enabled());
    return a.box.lo==r.zero() && a.box.hi==r.point(5f64,4f64,4f64) && a.moving==[1] &&
        occupied(a,43) && occupied(b,43) && occupied(c,41) && c.tick==3 && c.band.first==0 && c.band.end==1;
}
fn test_original_air_pass()->Bool {
    let s=firstFrame();
    let pass=vol.drawAir(s,scene(),vol.enabled(),r.identity().z,0f64,4,3);
    let off=vol.Disabled{..vol.enabled(),air:true};
    return pass.draw && pass.order==[3,2,5] && pass.next.width==4 && pass.next.height==3 &&
        vol.wants(s,scene(),vol.enabled(),[]) && !vol.wants(s,scene(),off,[]) &&
        !vol.drawAir(s,scene(),off,r.identity().z,0f64,2,2).draw;
}
fn test_original_palette_and_cache()->Bool {
    let pal:List<u32>=[0,0x202020,0x404040,0xff0000,0x990000,0x111111,0xcc1100,0x1100cc,0x070777,0xffffff];
    let s=firstFrame();
    let pass=vol.begin(s,scene(),vol.enabled(),[light()],pal);
    return pass.fdn.take(10)==[0,5,1,4,4,5,4,8,8,2] && pass.fdn.at_or(63,0)==63 &&
        pass.cache && pass.reach==0.36f64 && pass.strength==0.48f64 && pass.steps==3f64 &&
        vol.refresh(s,scene(),pass,6,0)==0xffffff00 && vol.refresh(s,scene(),pass,512,123)==123;
}
fn pockets()->vol.Clouds {
    let m=vol.mist(r.point(1f64,2f64,3f64),r.point(2f64,1f64,3f64));
    let f=vol.Fog{..vol.fog([m]),colors:[None,Some(r.identity().y)],reach:2f64};
    let b=vol.Lamp{..light(),position:r.point(1f64,1f64,2f64),reach:8f64,power:1f64};
    let c=vol.Lamp{..light(),position:r.point(1f64,2f64,2f64),reach:7f64,power:2f64};
    return vol.clouds(f,[light(),b,c]);
}
fn test_original_mist_packet()->Bool {
    let m=pockets();
    return m.center==r.point(1f64,2f64,3f64) && close(m.radius,3.741657386773941f64) &&
        m.steps==14 && m.levels==5f64 && m.dim==0.25f64 && m.gain==1f64 &&
        m.lamps.map(fn(v)=>v.light.reach)==[16f64,14f64] &&
        m.lamps.map(fn(v)=>v.color)==[r.identity().y,r.point(2f64,1.2400000095367432f64,0.5f64)] &&
        m.mists.map(fn(v)=>v.grain)==[0.699999988079071f64];
}
fn camera()->vol.Camera {
    return vol.Camera{eye:r.point(1f64,2f64,10f64),view:r.identity(),ortho:false,x:2f64,y:1f64,near:0f64,far:20f64};
}
fn test_ray_and_depth()->Bool {
    let m=pockets();
    let cut=vol.mistRay(camera(),m,0.5f64,0.5f64,0.1f64);
    let sky=vol.mistRay(camera(),m,0.5f64,0.5f64,0.999f64);
    let side=vol.mistRay(vol.Camera{..camera(),ortho:true},m,1f64,0.5f64,1f64);
    let base=r.point(0.4f64,0.5f64,0.6f64);
    return close(cut.first,7f64-sqrt(14f64)) && cut.end==2f64 && close(sky.end,7f64+sqrt(14f64)) &&
        side.origin.x==3f64 && side.dir.z== -1f64 && vol.march(None,cut,m,0f64,0.5f64,base)==base &&
        vol.march(None,sky,m,0f64,0.5f64,base)!=base;
}
fn test_air_after_mist()->Bool {
    let s=vol.input(firstFrame(),1,1);
    let a=vol.air([0,0xff0000],[r.zero(),r.identity().y],[r.zero(),r.identity().z]);
    let p=vol.Pixel{x:0,y:0,depth:1f64,base:r.zero(),air:r.point(0.5f64,0f64,0f64),alpha:0.5f64,auxBlue:0.4f64,auxAlpha:0.5f64};
    let dark=vol.Pixel{..p,auxBlue:0f64};
    return vol.composite(s,vol.enabled(),camera(),pockets(),a,0f64,p)==r.identity().z &&
        vol.compositeAir(a,dark,r.zero(),0.4f64)==r.identity().y &&
        vol.compositeAir(vol.Air{..a,blend:true},p,r.zero(),0.9f64)==r.point(0f64,0f64,0.5f64);
}
fn test_air_depth_and_premultiplication()->Bool {
    let pixel=vol.Pixel{x:0,y:0,depth:0.5f64,base:r.zero(),air:r.zero(),alpha:0f64,auxBlue:0f64,auxAlpha:0f64};
    let back=vol.airOver(pixel,r.identity().x,1f64,vol.airAlpha(0.2f64,0.5f64,0.5004f64,pixel.depth));
    let front=vol.airOver(back,r.identity().y,0f64,0.5f64);
    return close(vol.airAlpha(1f64,0.5f64,0f64,0.5f64),0.495f64) &&
        vol.airAlpha(1f64,1f64,0.500401f64,pixel.depth)==0f64 &&
        vol.airAlpha(0.2f64,0.0039f64,0f64,pixel.depth)==0f64 &&
        pointClose(front.air,r.point(64f64/255f64,128f64/255f64,0f64)) &&
        close(front.alpha,192f64/255f64) && front.auxBlue==front.air.x;
}
fn test_filtered_cast_and_reload()->Bool {
    let w=scene();
    let o=vol.Options{..options(),skip:[vol.Run{first:0,end:2}]};
    let a=vol.prepare(vol.create(),w,o,vol.enabled());
    let b=vol.prepare(a,vol.Scene{..w,light:0},o,vol.enabled());
    let c=vol.prepare(b,vol.Scene{..w,world:2},options(),vol.enabled());
    let dead=vol.dispose(vol.dispose(c));
    return length(a.moving)==0 && a.volume.fold(fn(f)=>vol.value(f.words,0)==0,fn(u)=>false) &&
        !vol.active(b,vol.Scene{..w,light:0}) && length(b.airIds)==0 && b.tick==0 && c.tick==1 && occupied(c,43) &&
        dead.released && !vol.active(dead,w) && vol.setup().air==19;
}
fn test_live_receiver_and_disabled_shadows()->Bool {
    let s=firstFrame();
    let l=vol.lampSource(r.point(2f64,0f64,0f64),4f64,2f64);
    let off=vol.Disabled{..vol.enabled(),contact:true,shadows:true};
    let pass=vol.begin(s,scene(),off,vol.lampsOf(None,[l]),[]);
    return vol.refresh(s,scene(),pass,0,0)==0xffffff00 && pass.reach==0f64 &&
        pass.lamps.at_or(0,vol.unlit()).shadow==0f64 && length(vol.lampsOf(Some([]),[l]))==0;
}
