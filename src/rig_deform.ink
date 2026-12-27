module Studio.RigDeform;

import "rig.ink" as r;
import "animation_motion.ink" as ik;
import "geometry_math.ink" as m;
import "animation_contact_surfaces.ink" as contacts;
import "js_math.ink" as math;

// KIT.deform.squash normalizes once when it creates the map. Keep that
// map affine so it can carry an entire part, its sockets and brush frame.
// KIT.deform.squash
pub fn warp(pivot:r.Point,axis:r.Point,factor:f64,keep:Bool,shift:r.Point)->r.Transform {
    return r.pivot(m.stretch(m.unit(axis),factor,keep),pivot,r.add(pivot,shift));
}
// SlatePartDeformation.after reads contiguous joint rows as columns.
// It transforms each column of the local map, then stores that vector
// as a row. The translation goes through the same column read.
pub fn after(base:r.Transform,local:r.Transform)->r.Transform {
    return r.Transform{axes:r.multiply(r.transpose(local.axes),base.axes),
        offset:r.add(base.offset,r.apply(r.transpose(base.axes),local.offset))};
}
pub fn stretch(p:r.Point,t:r.Transform,weight:f64)->r.Point {
    return m.lerp(p,r.place(t,p),weight);
}
// The joint centre follows the full displacement. Its own stretch is
// independent, so a rigid skull can follow an elastic chest.
pub fn joint(bone:r.Transform,rest:r.Point,pivot:r.Point,axis:r.Point,
    factor:f64,shift:r.Point,influence:f64)->r.Transform {
    let dir=m.unit(axis);
    let map=r.pivot(m.stretch(dir,factor,true),pivot,r.add(pivot,shift));
    let at=r.place(map,r.place(bone,rest));
    let local=m.stretch(dir,r.mix(1f64,factor,influence),true);
    return r.pivot(r.multiply(local,bone.axes),rest,at);
}
// Hex's aim uses the ordinary cross-product solve until the two axes
// nearly oppose each other. At a half-turn choose a stable perpendicular.
fn align(a:r.Point,b:r.Point)->r.Matrix {
    if r.dot(a,b)> -0.98f64 {return m.aim(a,b);}
    let swing=contacts.swing(a,b,r.pi());
    return m.rot(swing.axis,swing.radians);
}
// Fit a previously posed segment to two new joint positions. This is a
// correction in pose space: r.world(bone,delta.axes,delta.offset) preserves
// the authored twist while the planted endpoint stays attached.
pub fn fit(oldStart:r.Point,oldEnd:r.Point,start:r.Point,end:r.Point)->r.Transform {
    let from=r.sub(oldEnd,oldStart);
    let to=r.sub(end,start);
    let unit=m.unit(from);
    let along=m.len(to)/r.max(0.001f64,m.len(from));
    let radial=1f64/sqrt(r.max(0.001f64,along));
    let a=m.stretch(unit,along/radial,false);
    let scale=r.axes(r.scale(a.x,radial),r.scale(a.y,radial),r.scale(a.z,radial));
    return r.pivot(r.multiply(align(unit,m.unit(to)),scale),oldStart,start);
}

// Positional pole, in the same frame as the sockets. An unreachable
// target stretches both links proportionally while leaving bend room.
pub fn reachJoint(start:r.Point,end:r.Point,pole:r.Point,upper:f64,lower:f64,margin:f64)->r.Point {
    let delta=r.sub(end,start);
    let length=m.len(delta);
    let dir=m.unit(delta);
    let scale=r.max(1f64,(length+margin)/r.max(1e-5f64,upper+lower));
    let a=upper*scale;
    let b=lower*scale;
    let distance=r.max(m.abs(a-b)+1e-5f64,r.min(a+b-1e-5f64,length));
    let along=(a*a-b*b+distance*distance)*0.5f64/distance;
    let side=r.sub(pole,start);
    let guide=if m.abs(dir.x)<0.87f64 {r.point(1f64,0f64,0f64)} else {r.point(0f64,0f64,1f64)};
    let fallback=m.unit(r.cross(dir,r.cross(guide,dir)));
    let up=m.norm(m.mad(side,dir,-r.dot(side,dir)),fallback);
    return m.mad(m.mad(start,dir,along),up,sqrt(r.max(0f64,a*a-along*along)));
}
// Carry a rigid sleeve between two sockets. Preserve its cross-section
// even when the new link exceeds the length of the original sculpt.
pub fn swingLink(base:r.Point,tip:r.Point,start:r.Point,end:r.Point)->r.Transform {
    let a=r.sub(tip,base);
    let b=r.sub(end,start);
    let u=m.unit(a);
    let v=m.norm(b,u);
    let scale=m.len(b)/r.max(1e-9f64,m.len(a));
    let axes=r.multiply(align(u,v),m.stretch(u,scale,false));
    return r.pivot(axes,base,start);
}

// Little-endian surface binding: four unsigned 16-bit joint indices,
// followed by four unsigned 16-bit weights. The sum need not be 65535.
record Binding {j01:u32,j23:u32,w01:u32,w23:u32,}
fn unpack(a:u32,b:u32)->List<u32> {
    return [a & 65535,wrapping_shr(a,16),b & 65535,wrapping_shr(b,16)];
}
pub fn skin(palette:List<r.Transform>,binding:Binding)->r.Transform {
    let indices=unpack(binding.j01,binding.j23);
    let weights=unpack(binding.w01,binding.w23);
    let identity=r.Transform{axes:r.identity(),offset:r.zero()};
    var x:r.Point=r.zero();
    var y:r.Point=r.zero();
    var z:r.Point=r.zero();
    var offset:r.Point=r.zero();
    var total:f64=0f64;
    for i in 0..4 {
        let index=indices.at_or(i,0);
        let w=f64_from_u32(weights.at_or(i,0));
        if w>0f64 && index<length(palette) {
            let b=palette.at_or(index,identity);
            x=m.mad(x,b.axes.x,w);
            y=m.mad(y,b.axes.y,w);
            z=m.mad(z,b.axes.z,w);
            offset=m.mad(offset,b.offset,w);
            total=total+w;
        }
    }
    if total==0f64 {return identity;}
    let k=1f64/total;
    return r.Transform{axes:r.axes(r.scale(x,k),r.scale(y,k),r.scale(z,k)),offset:r.scale(offset,k)};
}
// Apply the inverse transpose of the blended linear rows. Opposing bones
// may collapse an axis, in which case retain the source normal.
pub fn normal(t:r.Transform,n:r.Point)->r.Point {
    if r.dot(n,n)==0f64 || m.abs(m.det(t.axes))<=1e-10f64 {return n;}
    return contacts.normal(t.axes,n);
}

// A paint dab is attached after skinning and cloth displacement. UV is
// the two packed 12-bit barycentric coordinates from the authored splat.
record Anchor {point:r.Point,normal:r.Point,area2:f64,}
pub fn anchor(a:r.Point,b:r.Point,c:r.Point,uv:u32,lift:f64)->Anchor {
    let u=f64_from_u32(uv & 4095)/4095f64;
    let v=f64_from_u32(wrapping_shr(uv,12) & 4095)/4095f64;
    let ab=r.sub(b,a);
    let ac=r.sub(c,a);
    let cross=r.cross(ab,ac);
    let area=m.len(cross);
    let n=r.scale(cross,1f64/r.max(area,1e-8f64));
    let point=m.mad(m.mad(m.mad(a,ab,u),ac,v),n,lift);
    return Anchor{point:point,normal:n,area2:area};
}

// Secondary motion uses a moving target. Interpolate it across substeps
// before integrating the velocity, then remove only outward travel.
record Spring {stiffness:f64,friction:f64,step:f64,limit:f64,reset:f64,}
record Follow {point:r.Point,target:r.Point,velocity:r.Point,}
pub fn cloth()->Spring {
    return Spring{stiffness:150f64,friction:13f64,step:0.008f64,limit:0.17f64,reset:0.85f64};
}
pub fn pin(target:r.Point)->Follow {
    return Follow{point:target,target:target,velocity:r.zero()};
}
pub fn lag(s:Follow)->r.Point {return r.sub(s.point,s.target);}
fn integrate(s:Follow,aim:r.Point,h:f64,tune:Spring)->Follow {
    let pull=r.scale(r.sub(aim,s.point),tune.stiffness);
    let force=m.mad(pull,s.velocity,-tune.friction);
    let velocity=m.mad(s.velocity,force,h);
    return Follow{point:m.mad(s.point,velocity,h),velocity:velocity,target:aim};
}
pub fn follow(s:Follow,target:r.Point,dt:f64,tune:Spring)->Follow {
    if m.dist(s.target,target)>tune.reset || tune.limit<=0f64 {return pin(target);}
    if dt<=0f64 || !is_finite(dt) || tune.step<=0f64 {return s;}
    let steps=r.max(1f64,ceil(dt/tune.step));
    let h=dt/steps;
    let state=repeat_until(m.unsigned(steps),s,fn(v)=>false,fn(i)=>fn(v)=>
        integrate(v,m.lerp(s.target,target,f64_from_u32(i+1)/steps),h,tune));
    let delta=r.sub(state.point,target);
    let size=m.len(delta);
    if size<=tune.limit {return Follow{..state,target:target};}
    let offset=r.scale(delta,tune.limit/size);
    let outward=r.max(0f64,r.dot(state.velocity,offset)/(tune.limit*tune.limit));
    return Follow{point:r.add(target,offset),target:target,velocity:m.mad(state.velocity,offset,-outward)};
}
// Both ramps start at the impulse. Their overlap softens the contact peak.
pub fn impulse(age:f64,attack:f64,decay:f64)->f64 {
    return r.smooth(age/attack)*(1f64-r.smooth(age/decay));
}
pub fn relax(value:f64,target:f64,rate:f64,dt:f64)->f64 {
    return r.mix(value,target,1f64-math.exp(-rate*dt));
}

// Local Z, then X, then Y. A pivot in bind space stays fixed in the
// parent frame. Unlike after(), these transforms always store rows.
pub fn rotateAt(pin:r.Point,angles:r.Point)->r.Transform {
    let c=r.cos(angles.x);
    let s=r.sin(angles.x);
    let pitch=r.axes(r.point(1f64,0f64,0f64),r.point(0f64,c,-s),r.point(0f64,s,c));
    let axes=r.multiply(r.rotate_y(angles.y),r.multiply(pitch,r.rotate_z(angles.z)));
    return r.pivot(axes,pin,pin);
}
// AbbeyActors.part applies X, then Z, then Y in its parent's frame.
// A displacement is local to the parent, independent of the new turn.
pub fn partAt(parent:r.Transform,pin:r.Point,angles:r.Point,move:r.Point)->r.Transform {
    let pitch=rotateAt(r.zero(),r.point(angles.x,0f64,0f64)).axes;
    let axes=r.multiply(r.rotate_y(angles.y),r.multiply(r.rotate_z(angles.z),pitch));
    return chain(parent,r.pivot(axes,pin,r.add(pin,move)));
}
// AbbeyActors.fit rotates a rigid segment without scaling to the target.
pub fn aimAt(parent:r.Transform,a:r.Point,b:r.Point,start:r.Point,end:r.Point)->r.Transform {
    let turn=m.aim(m.unit(r.sub(b,a)),m.unit(r.sub(end,start)));
    return chain(parent,r.pivot(turn,a,start));
}
// SlateFormRig.sized and squash scale the bind axes before rotating.
// The target already includes any motion inherited from the parent.
pub fn sizedAt(pin:r.Point,target:r.Point,angles:r.Point,size:r.Point)->r.Transform {
    let turn=rotateAt(r.zero(),angles).axes;
    return r.pivot(r.multiply(turn,r.diagonal(size.x,size.y,size.z)),pin,target);
}
pub fn squashAt(pin:r.Point,target:r.Point,angles:r.Point,axis:r.Point,factor:f64)->r.Transform {
    let turn=rotateAt(r.zero(),angles).axes;
    return r.pivot(r.multiply(turn,m.stretch(m.unit(axis),factor,true)),pin,target);
}
fn guidedFrame(v:r.Point,guide:r.Point)->r.Matrix {
    let y=m.unit(v);
    let x=r.point(1f64,0f64,0f64);
    let fallback=if m.abs(y.x)<0.87f64 {x} else {r.point(0f64,0f64,1f64)};
    let z=m.norm(r.cross(guide,y),m.unit(r.cross(fallback,y)));
    return r.transpose(r.axes(r.cross(y,z),y,z));
}
fn limbFrame(v:r.Point)->r.Matrix {return guidedFrame(v,r.point(1f64,0f64,0f64));}
record AxisLink {basis:r.Matrix,size:f64,}
fn axisLink(points:List<r.Point>,i:u32,guide:r.Point)->AxisLink {
    let p=points.at_or(i,r.zero());
    let a=if i==0 {p} else {points.at_or(i-1,p)};
    let b=points.at_or(i+1,p);
    let size=if i+1==length(points) {m.dist(a,p)} else {m.dist(b,p)};
    return AxisLink{basis:guidedFrame(r.sub(b,a),guide),size:size};
}
record Ring {width:f64,twist:f64,}
fn bindLink(a:AxisLink,b:AxisLink,p:r.Point,q:r.Point,ring:Ring)->r.Transform {
    let stretch=m.clamp(b.size/r.max(0.0001f64,a.size),0.28f64,2.3f64);
    let radius=ring.width*math.pow(stretch,-0.36f64);
    let turned=if ring.twist==0f64 {b.basis} else {r.multiply(b.basis,r.rotate_y(ring.twist))};
    let frame=r.multiply(turned,r.diagonal(radius,stretch,radius));
    return r.pivot(r.multiply(frame,r.transpose(a.basis)),p,q);
}
// SlateFormRig.chain with unit width and zero twist. Parallel transport
// the guide independently on both paths, including the one-sided ends.
pub fn bendChain(parent:r.Transform,rest:List<r.Point>,path:List<r.Point>,guide:r.Point)->List<r.Transform> {
    return bendProfile(parent,rest,path,guide,[]);
}
// Transport the original guide, applying each ring's twist only after
// frame construction. Feeding twist forward accumulates unwanted roll.
pub fn bendProfile(parent:r.Transform,rest:List<r.Point>,path:List<r.Point>,guide:r.Point,rings:List<Ring>)->List<r.Transform> {
    if length(rest)<2 || length(path)!=length(rest) {return [];}
    var a:r.Point=guide;
    var b:r.Point=guide;
    var i:u32=0;
    var out:Buffer<r.Transform>=Buffer.empty();
    for pin in rest {
        let bind=axisLink(rest,i,a);
        let pose=axisLink(path,i,b);
        let local=bindLink(bind,pose,pin,path.at_or(i,pin),rings.at_or(i,Ring{width:1f64,twist:0f64}));
        a=r.transpose(bind.basis).x;
        b=r.transpose(pose.basis).x;
        out=out.push(chain(parent,local));
        i=i+1;
    }
    return out.freeze();
}
// SlateFormRig.reach. Anchor the weighted tip for each backward sweep
// and the shoulder for each forward sweep. The last tip can fall short
// when the chain cannot reach its goal.
pub fn reach(path:List<r.Point>,links:List<f64>,target:r.Point,weight:f64,iterations:u32)->List<r.Point> {
    if length(path)<2 || length(path)!=length(links)+1 {return path;}
    let n=length(links);
    let root=path.at_or(0,r.zero());
    let tip=m.lerp(path.at_or(n,root),target,r.sat(weight));
    var points:List<r.Point>=path;
    var sweep:u32=0;
    while sweep<iterations && sweep<256 limit 256 {
        let rev=projectLinks(points,links,tip,true);
        points=projectLinks(rev,links,root,false);
        sweep=sweep+1;
    }
    return points;
}
fn projectLinks(points:List<r.Point>,links:List<f64>,start:r.Point,backward:Bool)->List<r.Point> {
    var q:r.Point=start;
    var result:Buffer<r.Point>=Buffer.empty();
    result=result.push(q);
    var j:u32=length(links);
    for edge in links {
        j=j-1;
        let size=if backward {links.at_or(j,edge)} else {edge};
        let delta=r.sub(points.at_or(j,q),q);
        let axis=if r.dot(delta,delta)<1e-14f64 {r.point(0f64,1f64,0f64)} else {m.unit(delta)};
        q=m.mad(q,axis,size);
        result=result.push(q);
    }
    return result.freeze();
}
fn limbLink(a:r.Point,b:r.Point,c:r.Point,d:r.Point,scale:f64)->r.Transform {
    let axes=r.multiply(limbFrame(r.sub(d,c)),r.diagonal(1f64,scale,1f64));
    return r.pivot(r.multiply(axes,r.transpose(limbFrame(r.sub(b,a)))),a,c);
}
// SlateFormRig.limb without a post-solve warp. Work in metres so the
// extra 1.5 mm of extension clears the IK reach limit for small limbs.
pub fn limb(hip:r.Point,elbow:r.Point,wrist:r.Point,pole:r.Point,
    start:r.Point,goal:r.Point,rotation:r.Matrix)->List<r.Transform> {
    let u=m.dist(hip,elbow);
    let v=m.dist(elbow,wrist);
    let scale=r.max(1f64,(m.dist(start,goal)+0.0015f64)/r.max(1e-9f64,u+v));
    let k=ik.ik2(start,goal,u*scale,v*scale,pole);
    return [limbLink(hip,elbow,start,k.mid,scale),limbLink(elbow,wrist,k.mid,k.tip,scale),
        r.pivot(rotation,wrist,k.tip)];
}
pub fn chain(parent:r.Transform,local:r.Transform)->r.Transform {
    return r.world(local,parent.axes,parent.offset);
}

// Pitch around a bind-space hinge in an already posed parent frame.
pub fn hingeX(parent:r.Transform,pin:r.Point,angle:f64)->r.Transform {
    return chain(parent,rotateAt(pin,r.point(angle,0f64,0f64)));
}

// Contiguous binary32 affine rows for a skin palette. Each joint
// occupies three vec4s with the translation in the final lane.
fn affineRow(out:Buffer<u32>,axis:r.Point,offset:f64)->Buffer<u32> {
    return out.push(f32_bits(f32_from_f64(axis.x))).push(f32_bits(f32_from_f64(axis.y)))
        .push(f32_bits(f32_from_f64(axis.z))).push(f32_bits(f32_from_f64(offset)));
}
pub fn paletteWords(joints:List<r.Transform>)->List<u32> {
    var out:Buffer<u32>=Buffer.empty();
    for bone in joints {
        out=affineRow(out,bone.axes.x,bone.offset.x);
        out=affineRow(out,bone.axes.y,bone.offset.y);
        out=affineRow(out,bone.axes.z,bone.offset.z);
    }
    return out.freeze();
}

// No resource bindings. A caller can use these maps on a baked XYZ
// stream or supply live rows from its own armature palette.
graphics {
    record RigRows {x:Vec4<f32>,y:Vec4<f32>,z:Vec4<f32>,}
    record RigAnchor {point:Vec3<f32>,normal:Vec3<f32>,area2:f32,}

    fn rigRotateAt(pin:Vec3<f32>,angles:Vec3<f32>)->RigRows {
        let a=cos(angles.x);
        let b=sin(angles.x);
        let c=cos(angles.y);
        let d=sin(angles.y);
        let e=cos(angles.z);
        let f=sin(angles.z);
        let x=Vec3<f32>(c*e+d*b*f,-c*f+d*b*e,a*d);
        let y=Vec3<f32>(a*f,a*e,-b);
        let z=Vec3<f32>(-d*e+c*b*f,d*f+c*b*e,c*a);
        return RigRows(Vec4<f32>(x,pin.x-dot(x,pin)),Vec4<f32>(y,pin.y-dot(y,pin)),Vec4<f32>(z,pin.z-dot(z,pin)));
    }
    fn rigChainRow(a:Vec4<f32>,b:RigRows)->Vec4<f32> {
        return a.x*b.x+a.y*b.y+a.z*b.z+Vec4<f32>(0.0,0.0,0.0,a.w);
    }
    fn rigChain(a:RigRows,b:RigRows)->RigRows {
        return RigRows(rigChainRow(a.x,b),rigChainRow(a.y,b),rigChainRow(a.z,b));
    }
    fn rigHingeX(parent:RigRows,pin:Vec3<f32>,angle:f32)->RigRows {
        let c=cos(angle);
        let s=sin(angle);
        let y=Vec4<f32>(0.0,c,-s,pin.y*(1.0-c)+pin.z*s);
        let z=Vec4<f32>(0.0,s,c,pin.z*(1.0-c)-pin.y*s);
        return rigChain(parent,RigRows(Vec4<f32>(1.0,0.0,0.0,0.0),y,z));
    }
    fn rigBlend(a:RigRows,b:RigRows,w:f32)->RigRows {
        return RigRows(mix(a.x,b.x,w),mix(a.y,b.y,w),mix(a.z,b.z,w));
    }
    fn rigSquash(point:Vec3<f32>,pivot:Vec3<f32>,axis:Vec3<f32>,factor:f32,keep:Bool)->Vec3<f32> {
        let size=length(axis);
        var dir=Vec3<f32>(0.0,1.0,0.0);
        if size>1e-9 {dir=axis/size;}
        var wide=1.0;
        if keep {wide=1.0/sqrt(max(0.05,factor));}
        let v=point-pivot;
        return pivot+v*wide+dir*((factor-wide)*dot(v,dir));
    }
    fn rigStretch(point:Vec3<f32>,pivot:Vec3<f32>,axis:Vec3<f32>,factor:f32,
        keep:Bool,shift:Vec3<f32>,weight:f32)->Vec3<f32> {
        return mix(point,rigSquash(point,pivot,axis,factor,keep)+shift,weight);
    }
    // The fitted hammer projects onto the axis before evaluating drag.
    // Splats use the same power curve at the six Jacobian samples.
    fn rigSmearWeight(behind:f32,extent:f32,power:f32)->f32 {
        return pow(clamp(behind/extent,0.0,1.0),power);
    }
    // Supply the unit axis and length from animation_deform.velocity.
    fn rigSmear(point:Vec3<f32>,front:Vec3<f32>,dir:Vec3<f32>,extent:f32,power:f32,size:f32)->Vec3<f32> {
        if size==0.0 {return point;}
        let lag=rigSmearWeight(dot(front-point,dir),extent,power);
        return point-dir*(size*lag);
    }
    fn rigLanes(lo:u32,hi:u32)->Vec4<u32> {
        return Vec4<u32>(lo&65535u,lo>>16u,hi&65535u,hi>>16u);
    }
    fn rigWeights(lo:u32,hi:u32)->Vec4<f32> {
        let q=rigLanes(lo,hi);
        return Vec4<f32>(f32(q.x),f32(q.y),f32(q.z),f32(q.w));
    }
    fn rigSkin(a:RigRows,b:RigRows,c:RigRows,d:RigRows,weights:Vec4<f32>)->RigRows {
        let total=weights.x+weights.y+weights.z+weights.w;
        if total<=0.0 {
            return RigRows(Vec4<f32>(1.0,0.0,0.0,0.0),Vec4<f32>(0.0,1.0,0.0,0.0),Vec4<f32>(0.0,0.0,1.0,0.0));
        }
        let w=weights/total;
        return RigRows(a.x*w.x+b.x*w.y+c.x*w.z+d.x*w.w,
            a.y*w.x+b.y*w.y+c.y*w.z+d.y*w.w,a.z*w.x+b.z*w.y+c.z*w.z+d.z*w.w);
    }
    fn rigPoint(b:RigRows,point:Vec3<f32>)->Vec3<f32> {
        let v=Vec4<f32>(point,1.0);
        return Vec3<f32>(dot(b.x,v),dot(b.y,v),dot(b.z,v));
    }
    fn rigNormal(b:RigRows,n:Vec3<f32>)->Vec3<f32> {
        let x=cross(b.y.xyz,b.z.xyz);
        let det=dot(b.x.xyz,x);
        if abs(det)<=1e-10 {return n;}
        let y=cross(b.z.xyz,b.x.xyz);
        let z=cross(b.x.xyz,b.y.xyz);
        let co=Vec3<f32>(dot(n,x),dot(n,y),dot(n,z));
        if dot(co,co)==0.0 {return n;}
        if det<0.0 {return -normalize(co);}
        return normalize(co);
    }
    fn rigAnchor(a:Vec3<f32>,b:Vec3<f32>,c:Vec3<f32>,uv:u32,lift:f32)->RigAnchor {
        let u=f32(uv&4095u)/4095.0;
        let v=f32((uv>>12u)&4095u)/4095.0;
        let ab=b-a;
        let ac=c-a;
        let perpendicular=cross(ab,ac);
        let area=length(perpendicular);
        let n=perpendicular/max(area,1e-8);
        return RigAnchor(a+ab*u+ac*v+n*lift,n,area);
    }
}
