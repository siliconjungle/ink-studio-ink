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

// InkVolumeLighting.create, ee23e527e767bd90a47edc8a817c6774dbfd7a83.
// The pinned command trace has a single occupied cell (57, density 96)
// and a receiver in each of two 512-column rows. Both rows take shadows,
// only the first takes contact. The gaps stay neutral.
fn sampler()->vol.Lighting {
    return vol.createWith(vol.Units{volume:25,normal:26,air:27});
}
fn receiverDab()->vol.Caster {
    return vol.Caster{..dab(r.point(1.5f64,1.5f64,1.5f64)),cov:r.diagonal(0.01f64,0.01f64,0.01f64)};
}
fn probeWorld(count:u32)->vol.Scene {
    let d=receiverDab();
    let caster=vol.Caster{..d,position:r.point(1.5f64,3.5f64,1.5f64)};
    let empty=vol.Caster{..dab(r.zero()),alpha:0f64};
    var data:Buffer<vol.Caster>=buffer_fill(count,empty);
    var normals:Buffer<r.Point>=buffer_fill(count,r.zero());
    data=data.set(4,d).set(6,caster);
    normals=normals.set(0,r.point(-2f64,1.5f64,0f64)).set(1,r.point(f64_from_bits(9221120237041090560),0f64,0f64));
    normals=normals.set(2,r.identity().z).set(4,r.identity().y);
    if count>512 {
        data=data.set(512,d);
        normals=normals.set(512,r.identity().y);
    }
    return vol.Scene{..scene(),dabs:data.freeze(),normals:normals.freeze(),bindings:[],bones:[]};
}
fn probeOptions()->vol.Options {
    let a=vol.Run{first:4,end:5};
    return vol.Options{..options(),cast:[vol.Run{first:6,end:7}],refresh:3,air:[],reach:1.1f64,strength:0f64,steps:2f64,
        contact:[a],shadow:[a,vol.Run{first:512,end:513}]};
}
fn signals()->vol.Sources {
    let lamp=vol.lampSource(r.point(1f64,2f64,3f64),4f64,0.25f64);
    let a=vol.lampSource(r.point(1.5f64,0.5f64,1.5f64),8f64,2f64);
    let b=vol.lampSource(r.point(2.1f64,3.1f64,4.1f64),4.4f64,0.5f64);
    let mist=vol.fog([vol.mist(lamp.position,r.point(2f64,1f64,3f64))]);
    return vol.Sources{lamps:[lamp],dynamic:Some([a,b]),shapes:[Some(vol.Shape{radius:0.7f64,shadow:0.45f64,clearance:0.2f64})],
        animatedShapes:Some([Some(vol.Shape{radius:0f64,shadow:0.75f64,clearance:0f64}),None,Some(vol.shape(0.8f64,0.65f64))]),
        mist:Some(mist),animatedMist:None,scatter:Some(r.point(6f64,3f64,1.3f64)),
        strands:Some(vol.Strands{sun:lamp.position,shade:true})};
}
fn view(s:vol.Lighting,w:vol.Scene,off:vol.Disabled,f:vol.Sources)->vol.Picture {
    return vol.picture(s,w,probeOptions(),off,f,[0,0x404040,0x202020]);
}
fn word(s:vol.Lighting,i:u32)->u32 {return vol.cacheWord(vol.cacheAt(s,i));}
fn test_load_uploads_neutral_padded_texture_and_typed_metadata()->Bool {
    let w=probeWorld(7);
    let s=vol.load(sampler(),w,probeOptions(),vol.enabled());
    return s.units==vol.Units{volume:25,normal:26,air:27} && s.normals.take(3)==[0x7f3e81,0x808080,0xff7f7f] &&
        s.tick==0 && length(s.rows)==1 && length(s.rows.at_or(0,[]))==512 && word(s,4)==0xffffff00 &&
        word(s,511)==0xffffff00 && s.volume.fold(fn(f)=>vol.value(f.words,57)==96,fn(u)=>false);
}
fn test_animated_shape_slots_and_custom_units()->Bool {
    let v=view(sampler(),probeWorld(7),vol.enabled(),signals());
    let b=v.pass.lamps.at_or(1,vol.unlit());
    return v.cacheUnit==26 && v.pass.cache && v.pass.fdn.take(3)==[0,2,2] && length(v.shapes)==8 &&
        v.pass.strength==0f64 && v.pass.steps==2f64 && v.pass.reach==1.1f64 &&
        b.position==r.point(2.0999999046325684f64,3.0999999046325684f64,4.099999904632568f64) &&
        b.reach==4.400000095367432f64 && b.radius==0.20000000298023224f64 && b.clearance==0.30000001192092896f64 &&
        v.shapes.at_or(2,vol.shape(0f64,0f64)).radius==0.800000011920929f64 &&
        v.strands.shade && v.strands.sun==r.point(1f64,2f64,3f64) && v.scatter==r.point(6f64,3f64,1.3f64);
}
fn test_mist_uses_animation_lamps_independently_of_dynamic()->Bool {
    let f=vol.Sources{..signals(),dynamic:Some([])};
    let w=probeWorld(7);
    let v=view(sampler(),w,vol.enabled(),f);
    let empty=view(v.next,w,vol.enabled(),vol.Sources{..f,animatedMist:Some(vol.fog([])),animatedShapes:Some([])});
    let hidden=view(v.next,w,vol.Disabled{..vol.enabled(),mist:true},f);
    return length(v.pass.lamps)==0 && v.wants && length(v.clouds.mists)==1 && length(v.clouds.lamps)==1 &&
        v.clouds.lamps.map(fn(g)=>g.color)==[r.point(0.25f64,0.1550000011920929f64,0.0625f64)] &&
        !empty.wants && length(empty.clouds.lamps)==0 && !hidden.wants && length(hidden.clouds.lamps)==0 &&
        empty.shapes.at_or(0,vol.shape(0f64,0f64)).radius==0.20000000298023224f64;
}
fn test_fallback_shapes_and_live_disable()->Bool {
    let f=vol.Sources{..signals(),dynamic:None,animatedShapes:None};
    let w=probeWorld(7);
    let v=view(sampler(),w,vol.enabled(),f);
    let hidden=view(v.next,w,vol.Disabled{..vol.enabled(),contact:true,shadows:true},f);
    let a=v.pass.lamps.at_or(0,vol.unlit());
    return length(v.pass.lamps)==1 && a.power==0.25f64 && a.radius==0.699999988079071f64 &&
        a.shadow==0.44999998807907104f64 && a.clearance==0.20000000298023224f64 &&
        hidden.pass.cache && hidden.pass.reach==0f64 && hidden.pass.steps==0f64 &&
        hidden.shapes.at_or(0,vol.shape(1f64,1f64)).shadow==0f64 && word(hidden.next,4)==0xffffff00;
}
fn test_reload_drops_cache_and_dispose_is_terminal()->Bool {
    let w=probeWorld(7);
    let v=view(sampler(),w,vol.enabled(),signals());
    let fresh=vol.Scene{..w,light:21};
    let settings=vol.Sources{..vol.sources(),strands:Some(vol.Strands{..vol.strands(),shade:false})};
    let b=vol.picture(vol.input(v.next,8,4),fresh,vol.defaults(7),vol.enabled(),settings,[]);
    let dead=vol.dispose(b.next);
    return b.next.width==8 && b.next.height==4 && b.cacheUnit==27 && !b.pass.cache &&
        b.next.volume==None && length(b.next.rows)==0 && b.scatter==r.zero() && !b.strands.shade &&
        b.strands.sun==r.point(-0.4f64,0.8f64,0.4f64) && vol.dispose(dead)==dead &&
        vol.prepare(dead,w,probeOptions(),vol.enabled())==dead && !vol.active(dead,w);
}

fn isRow(s:vol.Lighting,y:u32)->Bool {return s.band.first==y && s.band.end==y+1;}
// BAKE_FS on the single-cell probe has contact 0.08667258033856642,
// first lamp visibility 0.9727631858251206 and full second visibility.
// The byte channels are 22, 248, 255. The first dynamic light is then
// removed, leaving a stale green channel on row one for exactly a frame.
fn test_rolling_receiver_cache_retains_unvisited_rows()->Bool {
    let f=signals();
    let w=probeWorld(513);
    let a=view(sampler(),w,vol.enabled(),f).next;
    let off=vol.Sources{..f,dynamic:Some([]),animatedShapes:Some([]),animatedMist:Some(vol.fog([]))};
    let b=view(a,w,vol.enabled(),off).next;
    let c=view(b,w,vol.enabled(),vol.Sources{..f,dynamic:None,animatedShapes:None}).next;
    let d=view(c,w,vol.Disabled{..vol.enabled(),contact:true,shadows:true},f).next;
    let e=view(d,w,vol.enabled(),f).next;
    return length(a.rows)==2 && a.band.first==0 && a.band.end==2 && a.band.next==0 &&
        word(a,4)==0xfffff816 && word(a,512)==0xfffff800 &&
        word(a,0)==0xffffff00 && word(a,1023)==0xffffff00 && isRow(b,0) &&
        word(b,4)==0xffffff16 && word(b,512)==word(a,512) && isRow(c,1) && word(c,512)==0xffffff00 &&
        word(c,4)==word(b,4) && isRow(d,0) && word(d,4)==0xffffff00 &&
        word(d,512)==0xffffff00 && isRow(e,1) && word(e,4)==word(d,4) && word(e,512)==word(a,512);
}

// The splat shader uses quantized cache values at draw time. Check an
// isotropic receiver, a strand, an unshadowed neighbour and transparent
// air at the same point under a lamp one unit away with eight-unit reach.
fn shaded()->vol.Picture {
    let f=signals();
    let a=vol.lampSource(r.point(1.5f64,0.5f64,1.5f64),8f64,2f64);
    let o=vol.Options{..probeOptions(),strength:0.48f64};
    return vol.picture(sampler(),probeWorld(7),o,vol.enabled(),vol.Sources{..f,dynamic:Some([a])},[]);
}
fn test_receivers_apply_contact_and_visibility_only_in_live_ranges()->Bool {
    let v=shaded();
    let d=receiverDab();
    let lit=vol.shade(v,4,d,false,1.3f64,true);
    let strand=vol.shade(v,4,d,true,1.3f64,true);
    let outside=vol.shade(v,5,d,false,1.3f64,true);
    let ember=vol.shade(v,4,vol.Caster{..d,alpha:0.2f64,tag:131072},false,1.3f64,true);
    let unlit=vol.shade(v,4,vol.Caster{..d,tag:32},false,1.3f64,true);
    return close(lit.light.sum,1.056023624968473f64) && close(lit.darken,0.0828235294117647f64) &&
        close(strand.light.sum,1.0798014705882353f64) && close(outside.light.sum,1.07822231978763f64) &&
        outside.darken==0f64 && close(ember.light.lit,0.765625f64) && ember.darken==0f64 &&
        unlit.darken==0f64 && unlit.light.sum==0f64;
}
fn test_drawing_with_disabled_channels_ignores_still_cached_texels()->Bool {
    let v=shaded();
    let off=vol.Disabled{..vol.enabled(),contact:true,shadows:true};
    let pass=vol.begin(v.next,probeWorld(7),off,v.pass.lamps,[]);
    let hidden=vol.Picture{..v,pass:pass};
    let result=vol.shade(hidden,4,receiverDab(),false,1.3f64,true);
    return word(hidden.next,4)==0xfffff816 && vol.cacheWord(vol.receiver(hidden,4))==0xffffff00 &&
        close(result.light.sum,1.07822231978763f64) && result.darken==0f64;
}
