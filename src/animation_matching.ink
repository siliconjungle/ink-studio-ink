module StudioAnimationMatching;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "js_math.ink" as math;

record V {x:f64,z:f64,}
record Rig {homes:List<V>,time:f64,reach:f64,lift:f64,lead:f64,speedScale:f64,poseScale:f64,}
record Index {speeds:List<f64>,angles:List<f64>,samples:List<f64>,components:List<f64>,size:u32,}
record Direction {yaw:f64,axis:V,base:u32,cost:f64,}
record Goal {turn:Direction,speed:f64,velocity:V,cost:f64,}
record SampleCost {phase:f64,lift:f64,ease:f64,index:u32,cost:f64,}
record Winner {found:Bool,foot:u32,phase:f64,heading:f64,velocity:V,goal:V,score:f64,}
record Query {phase:f64,feet:List<r.Point>,eligible:List<u32>,velocity:V,goal:V,heading:f64,}
record Match {foot:u32,phase:f64,heading:f64,landing:V,score:f64,}
fn v(x:f64,z:f64)->V {return V{x:x,z:z};}
fn add(a:V,b:V)->V {return v(a.x+b.x,a.z+b.z);}
fn sub(a:V,b:V)->V {return v(a.x-b.x,a.z-b.z);}
fn scale(a:V,k:f64)->V {return v(a.x*k,a.z*k);}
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
// A direction is shared by every speed pair and every foot. Bake just its
// goal axis and each phase's velocity and swing axes. Crossing the host ABI
// with all speed pairs expanded would copy thousands of poses every turn.
pub fn bake(speeds:List<f64>,angles:List<f64>,phases:u32)->Index {
    let samples=buffer_fill(phases,0f64).freeze().map_indexed(fn(i)=>fn(x)=>f64_from_u32(i)/f64_from_u32(phases));
    var axes:Buffer<f64>=Buffer.empty();
    for yaw in angles {
        axes=axes.push(m.sin(yaw)).push(m.cos(yaw));
        for t in samples {
            let velocity=yaw*t*0.35f64;
            let swing=yaw*t*0.55f64;
            axes=axes.push(m.sin(velocity)).push(m.cos(velocity)).push(m.sin(swing)).push(m.cos(swing));
        }
    }
    return Index{speeds:speeds,angles:angles,samples:samples,components:axes.freeze(),
        size:length(speeds)*length(speeds)*length(angles)*phases};
}
fn axis_at(axes:List<f64>,i:u32)->V {
    return v(axes.at_or(i,0f64),axes.at_or(i+1,0f64));
}
fn direction(index:Index,heading:f64,i:u32,yaw:f64)->Direction {
    let base=i*(2+length(index.samples)*4);
    return Direction{yaw:yaw,axis:axis_at(index.components,base),base:base+2,cost:(1f64-m.cos(yaw-heading))*3.5f64};
}
fn goals(index:Index,q:Query,scaleFactor:f64)->List<Goal> {
    let turns=index.angles.map_indexed(fn(i)=>fn(yaw)=>direction(index,q.heading,i,yaw));
    var out:Buffer<Goal>=Buffer.empty();
    for speed in index.speeds {
        for turn in turns {
            let velocity=scale(turn.axis,speed);
            let cost=norm2(sub(velocity,q.goal))*12f64*scaleFactor;
            out=out.push(Goal{turn:turn,speed:speed,velocity:velocity,cost:cost});
        }
    }
    return out.freeze();
}
fn sample_cost(t:f64,phase:f64,lift:f64,i:u32)->SampleCost {
    let delta=t-phase;
    let shape=4f64*t*(1f64-t);
    return SampleCost{phase:t,lift:lift*(shape*shape),ease:r.smooth(t),index:i*4,cost:delta*delta*15f64};
}
fn score_pose(a:Rig,q:Query,foot:u32,error:f64,room:f64,swing:V,t:SampleCost)->f64 {
    let slide=room*(0.65f64-1.5f64*t.phase);
    var total:f64=error;
    var i:u32=0;
    for home in a.homes {
        let expect=if i==foot {r.point(home.x+swing.x,t.lift,home.z-room+swing.z)}
            else {r.point(home.x,0f64,home.z+slide)};
        let delta=r.sub(expect,q.feet.at_or(i,r.zero()));
        total=total+r.dot(delta,delta)*a.poseScale*(if i==foot {1f64} else {0.65f64});
        i=i+1;
    }
    return total;
}
fn scan(a:Rig,axes:List<f64>,q:Query,foot:u32,speed:f64,goal:Goal,samples:List<SampleCost>,start:Winner)->Winner {
    let room=speed*a.time*0.48f64;
    let reach=room+goal.speed*a.time*0.53f64;
    var best:Winner=start;
    for t in samples {
        if !best.found || t.cost+goal.cost+goal.turn.cost<best.score {
            let base=goal.turn.base+t.index;
            let velocity=scale(axis_at(axes,base),speed);
            let error=t.cost+norm2(sub(velocity,q.velocity))*a.speedScale+goal.cost+goal.turn.cost;
            if !best.found || error<best.score {
                let swing=scale(axis_at(axes,base+2),reach*t.ease);
                let score=score_pose(a,q,foot,error,room,swing,t);
                if !best.found || score<best.score {
                    best=Winner{found:true,foot:foot,phase:t.phase,heading:goal.turn.yaw,
                        velocity:velocity,goal:goal.velocity,score:score};
                }
            }
        }
    }
    return best;
}
pub fn search(a:Rig,index:Index,q:Query)->Match {
    let targets=goals(index,q,a.speedScale);
    // KIT.motionMatching searches only planted entries at a new step.
    let phases=if q.phase==0f64 {[0f64]} else {index.samples};
    let samples=phases.map_indexed(fn(i)=>fn(t)=>sample_cost(t,q.phase,a.lift,i));
    var best:Winner=Winner{found:false,foot:0,phase:0f64,heading:0f64,velocity:v(0f64,0f64),goal:v(0f64,0f64),score:0f64};
    // All omitted terms are nonnegative. Keep the reference scan order and
    // addition order so exact ties still select the first eligible row.
    for i in q.eligible {
        for speed in index.speeds {
            for goal in targets {
                if !best.found || goal.cost+goal.turn.cost<best.score {
                    best=scan(a,index.components,q,i,speed,goal,samples,best);
                }
            }
        }
    }
    let home=a.homes.at_or(best.foot,v(0f64,0f64));
    let carry=add(scale(best.velocity,0.30f64),scale(best.goal,0.70f64));
    let travel=add(scale(carry,a.time*(1f64-best.phase)),scale(best.goal,a.time*a.lead));
    let landing=add(rotate(home,best.heading*0.84f64),travel);
    return Match{foot:best.foot,phase:best.phase,heading:best.heading,score:best.score,landing:landing};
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
    return m.abs(signed(heading-previous))>=turn || math.hypot(goal.x-last.x,goal.z-last.z)>=speed;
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
