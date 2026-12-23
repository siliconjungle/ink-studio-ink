module Studio.AnimationControl;
import "rig.ink" as r;
import "js_number.ink" as number;
import "js_math.ink" as math;

// The public character state is writable between frames. Group its fields
// by the systems that update them, keeping one snapshot throughout a tick.
record Body {
    x:f64,y:f64,z:f64,vx:f64,vy:f64,vz:f64,face:f64,ground:Bool,gh:f64,wet:f64,
    climb:Bool,climbT:f64,ctop:f64,grab:Bool,
}
record Combat {
    atk:f64,cast:f64,connected:Bool,struck:Bool,slammed:Bool,
    slam:f64,slamY:f64,slamT:f64,slamE:f64,slamOK:Bool,
    hitT:f64,vuln:f64,hp:f64,dead:f64,fat:f64,goo:f64,
}
record Drive {
    dash:f64,dashAge:f64,dfx:f64,dfz:f64,land:f64,landK:f64,launch:f64,turnAge:f64,
    freeze:f64,jbuf:f64,coy:f64,cut:Bool,crouch:f64,dir:f64,auto:f64,autoStep:f64,
}
record Wall {
    wnx:f64,wnz:f64,wallT:f64,wallLock:f64,lastWall:f64,wrunWall:f64,
    wrun:f64,wrunN:f64,wdir:f64,sliding:f64,
}
record Flight {
    leap:f64,lsp:f64,lfx:f64,lfz:f64,leapE:Bool,wjE:Bool,djOK:Bool,djUsed:f64,djE:Bool,jE:Bool,
}
record Controls {
    move:f64,mz:f64,run:Bool,jump:Bool,dash:Bool,attack:Bool,cast:Bool,auto:Bool,
    face:f64,hasFace:Bool,keep:Bool,held:Bool,released:Bool,full:Bool,ice:Bool,air:f64,rush:f64,
}
record Spec {
    walk:f64,run:f64,dash:f64,jump:f64,style:String,lunge:f64,wind:f64,strike:f64,height:f64,
    cast:Bool,castWind:f64,boltSpeed:f64,goo:Bool,
}
record Shot {active:Bool,x:f64,y:f64,z:f64,vx:f64,vz:f64,life:f64,}
record Effect {spark:Bool,n:u32,x:f64,y:f64,z:f64,spread:f64,up:f64,}
record Frame {
    b:Body,a:Combat,d:Drive,w:Wall,g:Flight,bolt:Shot,newBolt:Bool,q:Controls,
    fx:f64,fz:f64,busy:Bool,events:List<Effect>,frozen:Bool,
}
fn fallback(value:f64,other:f64)->f64 {return if number.truthy(value) {value} else {other};}
fn puff(n:u32,x:f64,spread:f64,up:f64)->Effect {
    return Effect{spark:false,n:n,x:x,y:0f64,z:0f64,spread:spread,up:up};
}
fn spark(shot:Shot)->Effect {
    return Effect{spark:true,n:5,x:shot.x,y:shot.y,z:shot.z,spread:0f64,up:0f64};
}
pub fn striking(a:Combat,wind:f64,strike:f64)->Bool {
    return a.atk>=wind && a.atk<wind+strike && !a.connected;
}
fn face(f:Frame)->Frame {
    let q=f.q;
    let length=math.hypot(q.move,q.mz);
    let input=if length>1f64 {Controls{..q,move:q.move/length,mz:q.mz/length}} else {q};
    var yaw:f64=f.b.face;
    if !f.busy && f.d.dash<=0f64 {
        if input.hasFace {yaw=input.face;}
        else {if number.truthy(input.move)||number.truthy(input.mz) {yaw=math.atan2(input.mz,input.move);}}
    }
    return Frame{..f,q:input,b:Body{..f.b,face:yaw},fx:math.cos(yaw),fz:math.sin(yaw)};
}
fn begin(f:Frame)->Frame {
    let b=f.b;
    var a:Combat=f.a;
    if a.slam>0f64 && (b.ground||b.climb||a.hitT>0f64) {a=Combat{..a,slam:0f64};}
    if f.q.attack && !f.busy && a.hitT<=0.1f64 && !number.truthy(a.slam) {
        if a.slamOK && !b.ground && !b.climb && b.y-b.gh>1f64 {
            return Frame{..f,a:Combat{..a,slam:1f64,slamT:0.15f64,slamY:b.y},
                d:Drive{..f.d,dash:0f64},b:Body{..b,vx:b.vx*0.25f64,vz:b.vz*0.25f64}};
        }
        a=Combat{..a,atk:0f64,connected:false,struck:false,slammed:false};
    }
    return Frame{..f,a:a};
}
fn hang(f:Frame,s:Spec,dt:f64)->Frame {
    let a=f.a;
    if a.slam>0f64 {
        let t=if a.slam==1f64 {a.slamT-dt} else {a.slamT};
        let state=if a.slam==1f64 && t<=0f64 {2f64} else {a.slam};
        let vy=if a.slam!=1f64 {math.min(f.b.vy,-30f64)} else {if t<=0f64 {-30f64} else {1.2f64}};
        return Frame{..f,b:Body{..f.b,vy:vy},a:Combat{..a,slam:state,slamT:t},
            q:Controls{..f.q,move:0f64,mz:0f64,jump:false,dash:false}};
    }
    if f.q.cast && !f.busy && s.cast && !f.bolt.active && a.hitT<=0.1f64 {
        return Frame{..f,a:Combat{..a,cast:0f64}};
    }
    return f;
}
fn interrupt(q:Controls,ground:Bool)->Controls {
    return Controls{..q,move:if ground {0f64} else {q.move},jump:false,dash:false};
}
fn melee(f:Frame,s:Spec,dt:f64)->Frame {
    if !(f.a.atk>=0f64) {return f;}
    let t=f.a.atk+dt;
    let hit=!f.a.struck && t>=s.wind;
    let slam=s.style=="pound" && !f.a.slammed && t>s.wind+s.strike;
    let amount=s.lunge*(if s.style=="thrust" {1.9f64} else {if s.style=="spin"||s.style=="pound" {0.5f64} else {1f64}});
    let b=if hit {Body{..f.b,vx:f.b.vx+f.fx*amount,vz:f.b.vz+f.fz*amount}} else {f.b};
    let events=if slam {f.events.concat([puff(8,b.x+f.fx*0.4f64,2f64,1.2f64)])} else {f.events};
    let a=Combat{..f.a,atk:if t>s.wind+s.strike+0.2f64 {-1f64} else {t},struck:f.a.struck||hit,slammed:f.a.slammed||slam};
    return Frame{..f,b:b,a:a,events:events,d:if slam {Drive{..f.d,freeze:0.04f64}} else {f.d},
        q:if f.q.keep {f.q} else {interrupt(f.q,b.ground)}};
}
fn cast(f:Frame,s:Spec,dt:f64)->Frame {
    if !(f.a.cast>=0f64) {return f;}
    let t=f.a.cast+dt;
    let launch=f.a.cast<s.castWind && t>=s.castWind;
    let a=Combat{..f.a,cast:if t>s.castWind+0.22f64 {-1f64} else {t},fat:if launch {0f64} else {f.a.fat}};
    let active=Frame{..f,a:a,q:interrupt(f.q,f.b.ground)};
    if !launch {return active;}
    let b=f.b;
    let shot=Shot{active:true,x:b.x+f.fx*0.45f64,z:b.z+f.fz*0.45f64,y:b.y+s.height*0.55f64,
        vx:f.fx*s.boltSpeed,vz:f.fz*s.boltSpeed,life:0.85f64};
    return Frame{..active,bolt:shot,newBolt:true,b:Body{..b,vx:b.vx-f.fx*1.5f64,vz:b.vz-f.fz*1.5f64},
        events:f.events.concat([spark(shot)])};
}
fn bolt(f:Frame,dt:f64)->Frame {
    let p=f.bolt;
    if !p.active {return f;}
    let life=p.life-dt;
    return Frame{..f,bolt:Shot{..p,x:p.x+p.vx*dt,z:p.z+p.vz*dt,life:life,active:!(life<=0f64)}};
}

fn auto(f:Frame,dt:f64)->Frame {
    if !f.q.auto {return f;}
    let d=f.d;
    let i=d.autoStep;
    let durations=[2f64,1.5f64,0f64,1f64,0f64,0.5f64,0.9f64,1.6f64,0f64,0.9f64];
    let turn=math.abs(f.b.x)>5.4f64-1.2f64 && math.sign(f.b.x)==d.dir && f.b.ground;
    let dir=if turn {-d.dir} else {d.dir};
    let move=if i==7f64||i==9f64 {0f64} else {dir};
    let jump=i==2f64||i==8f64;
    let time=if jump||i==4f64 {9f64} else {d.auto+dt};
    let advance=time>=durations.at_or(number.uint32(i),0f64);
    let drive=Drive{..d,dir:dir,turnAge:if turn {0f64} else {d.turnAge},auto:if advance {0f64} else {time},
        autoStep:if advance {number.remainder(i+1f64,10f64)} else {i}};
    return Frame{..f,d:drive,q:Controls{..f.q,move:move,run:i==1f64||i==3f64||i==5f64,
        jump:f.q.jump||jump,dash:f.q.dash||i==4f64}};
}
fn approach(f:Frame,s:Spec,move:f64,v:f64,dt:f64)->f64 {
    let wade=if f.b.wet>0f64 {1f64-math.min(0.45f64,f.b.wet*0.9f64)} else {1f64};
    let speed=fallback(f.q.rush,if f.q.run {s.run} else {s.walk});
    let target=move*speed*wade;
    let ice=if target*v<0f64 {10f64} else {if math.abs(target)>math.abs(v) {8f64} else {4.5f64}};
    let ground=if f.q.ice {ice} else {42f64};
    let air=if f.a.hitT>0f64||f.w.wallLock>0f64 {8f64} else {f.q.air};
    let acc=if f.b.ground {ground} else {air};
    return v+math.sign(target-v)*math.min(math.abs(target-v),acc*dt);
}
fn dash(f:Frame,s:Spec,dt:f64)->Frame {
    let trigger=f.q.dash && f.d.dash<=0f64 && f.d.dashAge>0.45f64;
    let start=if trigger {Drive{..f.d,dash:0.22f64,dashAge:-0.06f64,dfx:f.fx,dfz:f.fz,freeze:0.045f64}} else {f.d};
    let d=Drive{..start,dashAge:start.dashAge+dt};
    let a=if trigger && s.goo {Combat{..f.a,goo:0.6f64}} else {f.a};
    if d.dash>0f64 && d.dashAge>=0f64 {
        let left=d.dash-dt;
        let speed=s.dash*(if left>0.05f64 {1f64} else {0.45f64});
        let vx=if left<=0f64 {d.dfx*s.run*0.7f64} else {d.dfx*speed};
        let vz=if left<=0f64 {d.dfz*s.run*0.7f64} else {d.dfz*speed};
        let events=if left<=0f64 && f.b.ground {f.events.concat([puff(5,f.b.x+d.dfx*0.3f64,1.2f64,1f64)])} else {f.events};
        return Frame{..f,b:Body{..f.b,vx:vx,vz:vz,vy:0f64},a:a,d:Drive{..d,dash:left},events:events};
    }
    let vx=if d.dash<=0f64 {approach(f,s,f.q.move,f.b.vx,dt)} else {f.b.vx};
    return Frame{..f,b:Body{..f.b,vx:vx},d:d,a:a};
}

fn leap(f:Frame,s:Spec,dt:f64)->Frame {
    let b=f.b;
    let buffer=if f.q.jump {0.2f64} else {math.max(0f64,f.d.jbuf-dt)};
    let coyote=if b.ground {0.17f64} else {math.max(0f64,f.d.coy-dt)};
    let d=Drive{..f.d,jbuf:buffer,coy:coyote};
    if buffer>0f64 && d.dash>0f64 && d.dashAge>=0f64 && (b.ground||coyote>0f64) &&
        f.a.hitT<=0f64 && !b.climb && !number.truthy(f.a.slam) {
        let g=Flight{..f.g,leap:1.1f64,lsp:s.dash*0.96f64,lfx:d.dfx,lfz:d.dfz,leapE:true};
        return Frame{..f,g:g,b:Body{..b,vy:s.jump*0.76f64,ground:false},
            d:Drive{..d,dash:0f64,jbuf:0f64,coy:0f64,cut:true,launch:0f64},
            events:f.events.concat([puff(5,b.x,1.2f64,1f64)])};
    }
    return Frame{..f,d:d};
}
fn glide(f:Frame,s:Spec,dt:f64)->Frame {
    if !(f.g.leap>0f64) {return f;}
    let time=f.g.leap-dt;
    if (f.b.ground && time<0.95f64)||f.b.climb||f.a.hitT>0f64||number.truthy(f.a.slam)||
        f.d.dash>0f64||(f.w.wallT>0f64 && time<0.9f64) {
        return Frame{..f,g:Flight{..f.g,leap:0f64}};
    }
    let speed=math.max(s.run,f.g.lsp-2f64*dt);
    return Frame{..f,g:Flight{..f.g,leap:time,lsp:speed},
        b:Body{..f.b,vx:f.g.lfx*speed,vz:f.g.lfz*speed}};
}
fn wall_clock(f:Frame,dt:f64)->Frame {
    let time=math.max(0f64,fallback(f.w.wallT,0f64)-dt);
    let lock=math.max(0f64,fallback(f.w.wallLock,0f64)-dt);
    let w=Wall{..f.w,wallT:time,wallLock:lock};
    // Wall headings are quantized to [-6,6]. -1000 encodes a cleared key.
    if f.b.ground {return Frame{..f,w:Wall{..w,lastWall:-1000f64,wrunWall:-1000f64,wrun:0f64,wrunN:0f64}};}
    return Frame{..f,w:w};
}
fn kick(f:Frame,s:Spec)->Frame {
    let w=f.w;
    let d=f.d;
    if d.jbuf>0f64 && !f.b.ground && d.coy<=0f64 && w.wallT>0f64 && w.wallLock<=0f64 &&
        !f.b.climb && d.dash<=0f64 && f.a.hitT<=0f64 && d.crouch<=0f64 {
        let angle=math.atan2(w.wnz,w.wnx);
        let key=number.round(angle/(r.pi()/4f64));
        if key!=w.lastWall {
            let b=Body{..f.b,vy:s.jump*0.97f64,vx:w.wnx*7.6f64,vz:w.wnz*7.6f64,face:angle,grab:false};
            return Frame{..f,b:b,w:Wall{..w,lastWall:key,wallLock:0.16f64,wallT:0f64},
                d:Drive{..d,jbuf:0f64,cut:true,launch:0f64},g:Flight{..f.g,wjE:true,djUsed:0f64}};
        }
    }
    return f;
}
fn second_jump(f:Frame,s:Spec)->Frame {
    let d=f.d;
    if f.b.ground||f.b.climb {return Frame{..f,g:Flight{..f.g,djUsed:0f64}};}
    if d.jbuf>0f64 && f.g.djOK && !(f.g.djUsed>0f64) && d.coy<=0f64 && f.w.wallT<=0f64 &&
        d.dash<=0f64 && f.a.hitT<=0f64 && d.crouch<=0f64 && !number.truthy(f.a.slam) {
        return Frame{..f,b:Body{..f.b,vy:s.jump*0.93f64,grab:false},
            d:Drive{..d,jbuf:0f64,cut:false,launch:0f64},g:Flight{..f.g,djE:true,djUsed:1f64}};
    }
    return f;
}
fn jump(f:Frame,s:Spec,dt:f64)->Frame {
    let b=f.b;
    var d:Drive=f.d;
    if d.jbuf>0f64 && (b.ground||(d.coy>0f64 && b.vy<=0f64)) && d.crouch<=0f64 && d.dash<=0f64 {
        d=Drive{..d,crouch:0.001f64,jbuf:0f64,coy:0f64};
    }
    if d.crouch>0f64 {
        d=Drive{..d,crouch:d.crouch-dt};
        if d.crouch<=0f64 {
            let vy=s.jump*(if b.wet>0f64 {0.8f64} else {1f64});
            return Frame{..f,b:Body{..b,vy:vy,ground:false},d:Drive{..d,launch:0f64,cut:false,coy:0f64},
                g:Flight{..f.g,jE:true},events:f.events.concat([puff(4,b.x,0.8f64,0.8f64)])};
        }
    }
    return Frame{..f,d:d};
}
fn cut(f:Frame)->Frame {
    if f.q.released && !f.d.cut && !f.b.ground && f.b.vy>3f64 && f.a.hitT<=0f64 && f.d.launch>0.05f64 {
        return Frame{..f,b:Body{..f.b,vy:f.b.vy*0.5f64},d:Drive{..f.d,cut:true}};
    }
    return f;
}
fn wall_start(f:Frame,tx:f64,tz:f64)->Frame {
    let w=f.w;
    let b=f.b;
    if w.wrun>0f64 {
        if b.ground||b.climb||w.wallT<=0f64||!f.q.held||f.a.hitT>0f64||f.d.dash>0f64 {
            return Frame{..f,w:Wall{..w,wrun:0f64}};
        }
        return f;
    }
    let along=f.q.move*tx+f.q.mz*tz;
    let key=number.round(math.atan2(fallback(w.wnz,0f64),fallback(w.wnx,0f64))*2f64);
    let attempts=fallback(w.wrunN,0f64);
    if !b.ground && !b.climb && w.wallT>0f64 && f.q.held && f.d.jbuf<=0f64 && math.abs(along)>0.5f64 &&
       f.d.dash<=0f64 && f.a.hitT<=0f64 && !number.truthy(f.a.slam) && b.vy<7f64 && w.wrunWall!=key && attempts<2f64 {
        let next=Wall{..w,wrun:0.95f64,wrunWall:key,wdir:if along>0f64 {1f64} else {-1f64},wrunN:attempts+1f64};
        if attempts==0f64 {
            return Frame{..f,w:next,b:Body{..b,vy:math.max(b.vy,2.4f64)},g:Flight{..f.g,djUsed:0f64}};
        }
        return Frame{..f,w:next};
    }
    return f;
}
fn wall_run(f:Frame,s:Spec,dt:f64)->Frame {
    let tx=fallback(-f.w.wnz,0f64);
    let tz=fallback(f.w.wnx,0f64);
    let x=wall_start(f,tx,tz);
    let w=x.w;
    if !(w.wrun>0f64) {return x;}
    let speed=math.max(s.run*1.08f64,math.min(11f64,math.hypot(x.b.vx,x.b.vz)));
    let vy=math.max(-1.4f64,x.b.vy+23f64*dt*0.84f64);
    let up=if vy>1.5f64 {vy+(1.5f64-vy)*math.min(1f64,dt*14f64)} else {vy};
    let b=Body{..x.b,vx:tx*w.wdir*speed-w.wnx*1.6f64,vz:tz*w.wdir*speed-w.wnz*1.6f64,
        vy:up,face:math.atan2(tz*w.wdir,tx*w.wdir)};
    return Frame{..x,b:b,w:Wall{..w,wrun:w.wrun-dt,sliding:0.1f64}};
}
fn landing(f:Frame)->Frame {
    let hard=-f.b.vy;
    let slam=f.a.slam==2f64;
    let impact=math.max(0.3f64,math.min(1f64,(fallback(f.a.slamY,f.b.gh)-f.b.gh)/4f64));
    let a=if slam {Combat{..f.a,slamE:impact,slam:0f64}} else {f.a};
    let b=Body{..f.b,y:f.b.gh,vy:0f64,ground:true,vx:if slam {0f64} else {f.b.vx},vz:if slam {0f64} else {f.b.vz}};
    let d=Drive{..f.d,land:0f64,landK:if slam {1f64} else {r.sat(hard/9f64)},
        freeze:if hard>13f64 {0.05f64} else {f.d.freeze}};
    let event=puff(if hard>5f64 {8} else {4},b.x,1.6f64,1.1f64);
    return Frame{..f,a:a,b:b,d:d,events:f.events.concat([event])};
}
fn gravity_scale(f:Frame)->f64 {
    if f.b.vy>1.3f64 {return 1f64;}
    if f.b.vy> -1.3f64 && f.q.full && !f.d.cut {return 0.6f64;}
    return if f.b.vy>0f64 {1f64} else {1.42f64};
}
fn fall(f:Frame,dt:f64)->Frame {
    if f.b.ground||f.b.climb||(f.d.dash>0f64 && f.d.dashAge>=0f64) {return f;}
    let v=f.b.vy-23f64*dt*gravity_scale(f);
    let sliding=f.w.wallT>0f64 && v< -2.6f64 && f.q.move*f.w.wnx+f.q.mz*f.w.wnz< -0.3f64;
    let vy=if sliding {-2.6f64} else {v};
    let b=Body{..f.b,vy:vy,y:f.b.y+vy*dt};
    let next=Frame{..f,b:b,w:if sliding {Wall{..f.w,sliding:0.1f64}} else {f.w}};
    return if b.y<=b.gh {landing(next)} else {next};
}
fn strafe(f:Frame,s:Spec,dt:f64)->Frame {
    if f.d.dash>0f64 && f.d.dashAge>=0f64 {return f;}
    let move=if (f.a.atk>=0f64||f.a.cast>=0f64) && !f.q.keep {0f64} else {f.q.mz};
    return Frame{..f,b:Body{..f.b,vz:approach(f,s,move,f.b.vz,dt)}};
}
pub fn step(b:Body,a:Combat,d:Drive,w:Wall,g:Flight,shot:Shot,q:Controls,s:Spec,dt:f64)->Frame {
    let input=Frame{b:b,a:a,d:d,w:w,g:g,bolt:shot,newBolt:false,q:q,fx:0f64,fz:0f64,
        busy:a.atk>=0f64||a.cast>=0f64,events:[],frozen:d.freeze>0f64};
    if input.frozen {
        return Frame{..input,d:Drive{..d,freeze:d.freeze-dt,jbuf:if q.jump {0.2f64} else {d.jbuf}}};
    }
    if a.dead>=0f64 {return Frame{..input,a:Combat{..a,dead:a.dead+dt},b:Body{..b,vx:0f64}};}
    let attack=melee(hang(begin(face(input)),s,dt),s,dt);
    let walk=dash(auto(bolt(cast(attack,s,dt),dt),dt),s,dt);
    let air=wall_clock(glide(leap(walk,s,dt),s,dt),dt);
    let jumps=cut(jump(second_jump(kick(air,s),s),s,dt));
    return strafe(fall(wall_run(jumps,s,dt),dt),s,dt);
}

record Clocks {vuln:f64,land:f64,launch:f64,turnAge:f64,}
pub fn clocks(vuln:f64,land:f64,launch:f64,turnAge:f64,dt:f64)->Clocks {
    return Clocks{vuln:if vuln>0f64 {vuln-dt} else {vuln},land:land+dt,launch:launch+dt,turnAge:turnAge+dt};
}
record Impact {b:Body,a:Combat,d:Drive,events:List<Effect>,}
pub fn hurt(b:Body,input:Combat,d:Drive,kx:f64,kz:f64,goo:Bool,gulp:Bool,mortal:Bool)->Impact {
    if input.dead>=0f64 {return Impact{b:b,a:input,d:d,events:[]};}
    let a=if goo {Combat{..input,goo:1f64}} else {input};
    if gulp && a.vuln<=0f64 {
        let next=Combat{..a,fat:a.fat+1f64,hitT:0.16f64};
        if next.fat>=3f64 {
            return Impact{b:Body{..b,face:math.atan2(-kz,-kx)},a:Combat{..next,cast:0f64,atk:-1f64,vuln:4f64},
                d:d,events:[]};
        }
        return Impact{b:b,a:next,d:d,events:[]};
    }
    let knocked=Body{..b,vx:kx*4.5f64,vz:kz*4.5f64,vy:3.2f64,y:math.max(b.y,b.gh+0.01f64),ground:false};
    let died=a.hp-1f64<=0f64 && mortal;
    let next=Combat{..a,hitT:0.22f64,atk:-1f64,cast:-1f64,hp:a.hp-1f64,dead:if died {0f64} else {a.dead}};
    return Impact{b:knocked,a:next,d:Drive{..d,dash:0f64},events:if died {[puff(12,b.x,2.4f64,1.8f64)]} else {[]}};
}
pub fn elevation(h:f64)->f64 {return if math.abs(h)<1e8f64 {h} else {0f64};}
pub fn respawn(b:Body,a:Combat,d:Drive,hp:f64)->Impact {
    return Impact{b:Body{..b,y:b.gh,vx:0f64,vy:0f64,vz:0f64,ground:true},
        a:Combat{..a,hp:hp,dead:-1f64,hitT:0f64},d:Drive{..d,launch:0f64},
        events:[puff(6,b.x,1.2f64,1.2f64)]};
}
pub fn settings(walk:f64,run:f64,jump:f64,dash:f64,style:String,lunge:f64,wind:f64,extra:f64,height:f64,
    cast:Bool,castWind:f64,boltSpeed:f64,goo:Bool)->Spec {
    var initial:f64=0.07f64;
    if style=="pound" {initial=0.26f64;}
    if style=="thrust" {initial=0.12f64;}
    if style=="spin" {initial=0.1f64;}
    if style=="peck" {initial=0.08f64;}
    return Spec{walk:walk,run:run,dash:dash,jump:jump,style:style,lunge:lunge,height:height,cast:cast,
        castWind:castWind,boltSpeed:boltSpeed,goo:goo,wind:fallback(wind,initial)+extra,
        strike:if style=="spin" {0.22f64} else {0.11f64}};
}
