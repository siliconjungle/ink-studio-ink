module StudioAnimationMatching;
import "rig.ink" as r;
import "geometry_math.ink" as m;

record V {x:f64,z:f64,}
record Rig {homes:List<V>,time:f64,reach:f64,lift:f64,lead:f64,speedScale:f64,poseScale:f64,}
record Row {
    phase:f64,heading:f64,velocity:V,goal:V,slide:f64,offset:r.Point,travel:V,
}
record Query {phase:f64,feet:List<r.Point>,eligible:List<u32>,velocity:V,goal:V,heading:f64,}
record Match {foot:u32,phase:f64,heading:f64,landing:V,score:f64,}
fn v(x:f64,z:f64)->V {return V{x:x,z:z};}
fn add(a:V,b:V)->V {return v(a.x+b.x,a.z+b.z);}
fn sub(a:V,b:V)->V {return v(a.x-b.x,a.z-b.z);}
fn scale(a:V,k:f64)->V {return v(a.x*k,a.z*k);}
fn direction(yaw:f64,speed:f64)->V {return v(m.sin(yaw)*speed,m.cos(yaw)*speed);}
pub fn rotate(p:V,yaw:f64)->V {
    let c=m.cos(yaw);
    let s=m.sin(yaw);
    return v(c*p.x+s*p.z,c*p.z-s*p.x);
}
pub fn signed(yaw:f64)->f64 {return m.atan2(m.sin(yaw),m.cos(yaw));}
fn norm2(a:V)->f64 {return a.x*a.x+a.z*a.z;}
pub fn rig(homes:List<V>,time:f64,reach:f64,lift:f64,lead:f64,maximum:f64)->Rig {
    let width=1f64/reach;
    let pace=1f64/maximum;
    return Rig{homes:homes,time:time,reach:reach,lift:lift,lead:lead,speedScale:pace*pace,
        poseScale:0.75f64*(width*width)/f64_from_u32(length(homes))};
}
// The index encodes the moving leg's offset and the planted legs' slide.
// Phases are shared across all feet. Do not duplicate every possible
// world-space pose for every eligible leg.
fn entry(a:Rig,speed:f64,goalSpeed:f64,yaw:f64,t:f64)->Row {
    let left=1f64-t;
    let velocity=direction(yaw*t*0.35f64,speed);
    let goal=direction(yaw,goalSpeed);
    let room=speed*a.time*0.48f64;
    let swing=direction(yaw*t*0.55f64,(room+goalSpeed*a.time*0.53f64)*m.ease("smooth",t));
    let shape=4f64*t*left;
    let carry=add(scale(velocity,0.30f64),scale(goal,0.70f64));
    return Row{phase:t,heading:yaw,velocity:velocity,goal:goal,slide:room*(0.65f64-1.5f64*t),
        offset:r.point(swing.x,a.lift*(shape*shape),-room+swing.z),
        travel:add(scale(carry,a.time*left),scale(goal,a.time*a.lead))};
}
pub fn bake(a:Rig,speeds:List<f64>,angles:List<f64>,phases:u32)->List<Row> {
    var rows:Buffer<Row>=Buffer.empty();
    for speed in speeds {
        for target in speeds {
            for turn in angles {
                for i in 0..16 {
                    if i<phases {
                        let phase=f64_from_u32(i)/f64_from_u32(phases);
                        rows=rows.push(entry(a,speed,target,turn,phase));
                    }
                }
            }
        }
    }
    return rows.freeze();
}
fn score_pose(a:Rig,row:Row,q:Query,foot:u32,error:f64)->f64 {
    var total:f64=error;
    var i:u32=0;
    for home in a.homes {
        let p=r.point(home.x,0f64,home.z);
        let expect=if i==foot {r.add(p,row.offset)} else {r.point(home.x,0f64,home.z+row.slide)};
        let delta=r.sub(expect,q.feet.at_or(i,r.zero()));
        total=total+r.dot(delta,delta)*a.poseScale*(if i==foot {1f64} else {0.65f64});
        i=i+1;
    }
    return total;
}
pub fn search(a:Rig,rows:List<Row>,q:Query)->Match {
    var first:Bool=true;
    var best:Match=Match{foot:0,phase:0f64,heading:0f64,landing:v(0f64,0f64),score:0f64};
    for i in q.eligible {
        for row in rows {
            let dt=row.phase-q.phase;
            let error=dt*dt*15f64+norm2(sub(row.velocity,q.velocity))*a.speedScale+
                norm2(sub(row.goal,q.goal))*12f64*a.speedScale+(1f64-m.cos(row.heading-q.heading))*3.5f64;
            if first || error<best.score {
                let score=score_pose(a,row,q,i,error);
                if first || score<best.score {
                    let home=a.homes.at_or(i,v(0f64,0f64));
                    let landing=add(rotate(home,row.heading*0.84f64),row.travel);
                    best=Match{foot:i,phase:row.phase,heading:row.heading,landing:landing,score:score};
                    first=false;
                }
            }
        }
    }
    return best;
}
pub fn landing(origin:V,at:V,goal:V,yaw:f64,time:f64,entry:f64,phase:f64)->V {
    let delta=scale(rotate(goal,-yaw),time*(entry-phase)*0.70f64);
    return add(origin,rotate(add(at,delta),yaw));
}
record Flight {duration:f64,tangent:r.Point,height:f64,phase:f64,}
record Sample {u:f64,p:r.Point,velocity:r.Point,elapsed:f64,done:Bool,}
pub fn flight(velocity:r.Point,time:f64,phase:f64,lift:f64)->Flight {
    let left=1f64-phase;
    let duration=time*left;
    return Flight{duration:duration,tangent:r.scale(velocity,duration),height:lift*(left*left),phase:phase};
}
// The old velocity at a mid-stride turn becomes the outgoing tangent.
// Both position and velocity settle exactly on the new foot contact.
pub fn advance(step:Flight,from:r.Point,to:r.Point,elapsed:f64,dt:f64)->Sample {
    let d=step.duration;
    let next=r.min(d,elapsed+dt);
    if next==d {return Sample{u:1f64,p:to,velocity:r.zero(),elapsed:d,done:true};}
    let t=next/d;
    let u=step.phase+(1f64-step.phase)*t;
    let t2=t*t;
    let shape=4f64*t*(1f64-t);
    let p=m.mad(m.lerp(from,to,t2*(3f64-2f64*t)),step.tangent,t*((1f64-t)*(1f64-t)));
    let v=m.mad(r.scale(r.sub(to,from),6f64*t*(1f64-t)/d),step.tangent,(1f64-4f64*t+3f64*t2)/d);
    return Sample{u:u,p:r.point(p.x,p.y+step.height*shape*shape,p.z),elapsed:next,done:false,
        velocity:r.point(v.x,v.y+step.height*8f64*shape*(1f64-2f64*t)/d,v.z)};
}
pub fn changed(heading:f64,previous:f64,goal:V,last:V,turn:f64,speed:f64)->Bool {
    return m.abs(signed(heading-previous))>=turn || sqrt(norm2(sub(goal,last)))>=speed;
}
pub fn eligible(offsets:List<f64>,reach:f64,changed:Bool,previous:f64)->List<u32> {
    var far:f64=0f64;
    for offset in offsets {far=r.max(far,offset);}
    if far<=reach && (!changed || far<=reach*0.32f64) {return [];}
    let threshold=r.max(reach*0.18f64,far-reach*0.36f64);
    var first:u32=0;
    var ids:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for offset in offsets {
        if offset>=threshold {
            first=i;
            if f64_from_u32(i)!=previous {ids=ids.push(i);}
        }
        i=i+1;
    }
    let answer=ids.freeze();
    return if length(answer)==0 {[first]} else {answer};
}
