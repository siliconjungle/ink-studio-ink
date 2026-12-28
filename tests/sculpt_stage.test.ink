module Studio.SculptStageTests;
import "../src/sculpt_stage.ink" as s;
import "../src/sculpt_capture.ink" as c;
import "../src/geometry_sdf.ink" as sdf;
import "../src/rig_bake.ink" as rig;
import "../src/rig.ink" as r;
import "../src/noise.ink" as noise;
import "../src/gaussian.ink" as g;
import "../src/splat_builder.ink" as b;
import "../src/play_fx.ink" as fx;

// ee23e527 builder.js, e1d8ce65 physics/character.js reservation and
// writeCovariance + bodyRows loop. Hash every Float32 word including the
// unrelated leading row, split motes, two ring slots and ground shadow.
fn builder()->b.Builder {
    let q=b.makeBuilder(8187,[2701120,1848870,3500854,8566098,14676164,4853018,11345718,16737396]);
    let ink=b.swatch(q.settings,0,0f64);
    return b.iso(q,r.zero(),0.001f64,ink);
}
fn spec()->s.Spec {
    return s.Spec{..s.defaults(s.Motes{dust:14,streak:10,blade:16,bolt:6}),
        rings:[s.Ring{count:2,width:0.04f64,color:4}],pmap:[0,2,1,3,4,5,7,6]};
}
fn points()->List<g.SkinPoint> {
    let p=g.SkinPoint{center:vec3(1.0,0.0,0.0),covariance0:vec3(0.25,0.0,0.0),
        covariance1:vec3(0.0625,0.0,0.015625),normal:vec3(1.0,0.0,0.0),joints:vec2(0,1),
        weight:0.5,shade:0.0,palette:vec4(1,3,0,0),tones:2,eye:true,alpha:3.0};
    return [p,g.SkinPoint{..p,joints:vec2(1,1),weight:0.0,palette:vec4(4,0,0,0),tones:1}];
}
fn pose()->s.Pose {
    let a=r.Bone{axis_x:vec3(1.0,0.0,0.0),axis_y:vec3(0.0,1.0,0.0),axis_z:vec3(0.0,0.0,1.0),offset:vec3(1.0,2.0,3.0)};
    let z=r.Bone{..a,axis_x:vec3(0.0,-1.0,0.0),axis_y:a.axis_x,offset:vec3(0.0,1.0,0.0)};
    let l=r.RigLight{sun:vec3(0.0,1.0,0.0),ambient:0.0,diffuse:1.0,blink:0.5};
    return s.Pose{bones:[a,z],light:l,hidden:[],flash:false,size:1.5,origin:vec3(1.0,1.0,1.0)};
}
fn digest(d:List<f32>)->u32 {
    let seed:u32=2166136261;
    return foldl(d,seed,fn(x)=>fn(h)=>(h^f32_bits(x))*16777619);
}
fn test_reserve()->Bool {
    let q=s.reserve(builder(),points(),[false,true],spec());
    return q.actor.first==1&&q.actor.layout==s.Layout{dust:2,streak:16,blade:26,bolt:42,rings:48,shadow:50,total:51}&&
        q.scene.count==52&&digest(b.finish(q.scene).data)==2903093689;
}
fn test_paint()->Bool {
    let q=s.reserve(builder(),points(),[false,true],spec());
    let a=q.actor;
    let p=pose();
    let f=s.publish(a,q.scene.data,p);
    let d=f.data.freeze();
    let blink=s.Pose{..p,flash:true};
    let flash=s.publish(a,buffer(d),blink);
    let lit=flash.data.freeze();
    let hidden=s.publish(a,buffer(lit),s.Pose{..blink,hidden:[true,true]});
    let end=hidden.data.freeze();
    return f.valid&&flash.valid&&hidden.valid&&d.at_or(21,0.0)==0.052734375&&
        d.at_or(23,0.0)==5420418.0&&lit.at_or(23,0.0)==7628031.0&&end.at_or(17,0.0)==-50.0&&
        digest(d)==1025435633&&digest(lit)==3536080899&&digest(end)==494161923;
}
// Original kn-effects.js K.dissolve.at, mirrored normal and grounded
// droplet. Death takes precedence over an unfinished arrival.
fn test_dissolve()->Bool {
    let q=s.reserve(builder(),points(),[false,true],spec());
    let a=q.actor;
    let life=s.Life{born:0.5f64,dead:-1f64,ground:1.96f64,mirror:true};
    let start=s.publishLife(a,q.scene.data,pose(),life).data.freeze();
    let mid=s.publishLife(a,buffer(start),pose(),s.Life{..life,dead:0.25f64}).data.freeze();
    let end=s.publishLife(a,buffer(mid),pose(),s.Life{..life,dead:0.95f64}).data.freeze();
    return digest(start)==187935146&&digest(mid)==558726512&&digest(end)==3012988472&&
        mid.at_or(17,0.0)==2.485&&end.at_or(17,0.0)==-50.0&&end.at_or(33,0.0)==-50.0;
}
fn test_bind_range()->Bool {
    let q=s.reserve(builder(),points(),[false,true],spec());
    let a=s.bind(q.actor,2);
    let f=s.publish(a,q.scene.data,pose());
    return !f.valid&&digest(f.data.freeze())==2903093689;
}
fn test_controller()->Bool {
    let q=s.reserve(builder(),points(),[false,true],s.Spec{..spec(),controllerOnly:true});
    let f=s.publish(q.actor,q.scene.data,pose());
    return q.actor.bodyRows==0&&q.actor.layout.dust==2&&f.valid&&digest(f.data.freeze())==2903093689;
}
// Original scene.js:1175-76 + KIT.play.fx with the palette extended
// through slot 14. Check both sides of the 512-splat upload boundary.
fn test_effect_page()->Bool {
    let a=builder();
    let palette=a.settings.palette.concat([0,0,0,0,0,0,16777215]);
    let q=b.Builder{..a,settings:b.Settings{..a.settings,palette:palette}};
    let hero=s.reserve(q,points(),[false,true],s.Spec{..spec(),controllerOnly:true});
    let pool=fx.fx(s.align(s.align(hero.scene,512),512),72);
    let world=b.finish(pool.scene);
    return pool.pool.start==512&&world.count==584&&digest(world.data)==441886497;
}
fn sculpt()->c.Sculpt {
    let sc=c.Sculpt{..c.makeSculpt(),res:0.055f64,aoR:0.07f64,aoK:1.3f64};
    let tag=rig.Binding{joints:vec2(1,2),blend:None,palette:vec4(2,2,3,0),tones:3,bias:0f64,alpha:1.0,eye:false};
    return c.add(sc,sdf.ball(r.zero(),None,r.point(0.1f64,0.05f64,0.06f64)),Some(tag),c.defaults());
}
fn test_compact_guest()->Bool {
    let q=builder();
    let before=q.settings.random;
    let guest=s.create(sculpt(),q,[],s.Spec{..spec(),controllerOnly:true,compactBody:true,emitRows:false});
    return guest.actor.layout.total==49&&guest.scene.count==1&&guest.scene.settings.random==before;
}
fn test_capture_to_scene()->Bool {
    let q=s.create(sculpt(),b.rr(builder(),0f64,1f64).next,[],spec());
    return q.actor.bodyRows==26&&q.scene.count==76&&q.actor.layout.dust==26&&
        noise.range(q.scene.settings.random,0f64,1f64).value==0.025103001855313778f64&&
        q.scene.data.at_or(23,0.0)==2504220.0;
}
