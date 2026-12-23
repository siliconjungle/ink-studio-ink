module StudioMediaGesture;
import "portmedia_models.ink" as g;
import "js_math.ink" as m;
import "js_number.ink" as n;

fn word(v:f64)->u32 {return u32_from_f64(v).fold(fn(x)=>x,fn(unit)=>0);}
fn clamp(x:f64)->f64 {return m.min(1f64,m.max(0f64,x));}
fn random(state:u32)->u32 {
    let x=word_xor(state,wrapping_shl(state,13));
    let y=word_xor(x,wrapping_shr(x,17));
    return word_xor(y,wrapping_shl(y,5));
}
fn signed(x:u32)->f64 {return f64_from_u32(x)/2147483648f64-1f64;}
fn seed(units:List<f64>,key:f64)->u32 {
    var h:f64=n.unsigned_right(key,0f64);
    for unit in units {h=m.imul(n.bit_xor(h,unit),16777619f64);}
    return if h==0f64 {1779033703} else {n.uint32(h)};
}
record Mode {a:f64,b:f64,y:f64,z:f64,gain:f64,}
fn mode(rate:f64,hz:f64,t60:f64,gain:f64)->Mode {
    let c=g.coefficients(rate,hz,t60);
    return Mode{a:c.a,b:c.b,y:0f64,z:0f64,gain:gain};
}
fn resonators(rows:List<List<f64>>,rate:f64,breath:Bool)->List<Mode> {
    return rows.map(fn(row)=>mode(rate,row.at_or(0,0f64),row.at_or(1,0f64),
        if breath {row.at_or(2,0f64)*6.283185307179586f64*m.min(row.at_or(0,0f64),rate*0.45f64)/rate}
        else {row.at_or(2,0f64)}));
}
record Rings {modes:List<Mode>,sum:f64,}
fn excite(modes:List<Mode>,x:f64)->Rings {
    var sum:f64=0f64;
    var out:Buffer<Mode>=Buffer.empty();
    for v in modes {
        let y=g.ring(x,v.a,v.y,v.b,v.z);
        sum=sum+v.gain*y;
        out=out.push(Mode{a:v.a,b:v.b,y:y,z:v.y,gain:v.gain});
    }
    return Rings{modes:out.freeze(),sum:sum};
}
record Settings {rate:f64,frames:f64,pitchStart:f64,pitchEnd:f64,voice:f64,roughTail:f64,throat:f64,
    speed:f64,pressure:f64,body:f64,grain:f64,hardness:f64,decay:f64,strike:f64,}
record Stream {rng:u32,modes:List<Mode>,x:f64,y:f64,z:f64,data:Buffer<f64>,peak:f64,}
fn init(key:u32,modes:List<Mode>)->Stream {
    return Stream{rng:key,modes:modes,x:0f64,y:0f64,z:0f64,data:Buffer.empty(),peak:0f64};
}
fn advance(s:Stream,rng:u32,r:Rings,x:f64,y:f64,z:f64,value:f64)->Stream {
    return Stream{rng:rng,modes:r.modes,x:x,y:y,z:z,data:s.data.push(value),peak:m.max(s.peak,m.abs(value))};
}
fn breath(p:Settings,c:g.Shape_breath_rate_0,i:f64,s:Stream)->Stream {
    let u=i/p.frames;
    let cloud=random(s.rng);
    let next=random(cloud);
    let air=s.x+(signed(cloud)-s.x)*c.airWeight;
    let drift=s.y+(signed(next)-s.y)*c.driftWeight;
    let fray=p.roughTail*clamp((u-0.61f64)/0.31f64);
    let cycle=s.z+g.breath_pitchStart(p.pitchStart,p.pitchEnd,u,drift)/p.rate;
    let phase=cycle-floor(cycle);
    let v=g.breath_phase(phase,air,signed(cloud),p.voice,fray);
    let r=excite(s.modes,v.excite);
    return advance(s,next,r,air,drift,phase,g.breath_envelope(g.breath_i(i,p.rate,u),v.excite,r.sum,fray,v.turbulence));
}
fn scrape(p:Settings,friction:f64,i:f64,s:Stream)->Stream {
    let next=random(s.rng);
    let r=signed(next);
    let contact=g.scrape_u(i/p.frames,p.speed,p.grain,r,p.rate);
    let texture=s.x+(r-s.x)*friction;
    let slip=s.y+contact.increment;
    let strike=if slip>=1f64 {(0.15f64+0.85f64*m.abs(r))*p.pressure*0.22f64} else {0f64};
    let drag=s.z+(texture-s.z)*m.min(1f64,1200f64/p.rate);
    let rings=excite(s.modes,g.scrape_strike(strike,p.pressure,texture,drag,p.grain)*contact.contact);
    let value=g.scrape_contact(contact.contact,rings.sum,texture,p.pressure,strike);
    return advance(s,next,rings,texture,if slip>=1f64 {slip-1f64} else {slip},drag,value);
}
fn metal_modes(p:Settings,key:u32)->Stream {
    var rng:u32=key;
    var i:f64=0f64;
    var modes:Buffer<Mode>=Buffer.empty();
    for ratio in g.metal_ratios() {
        rng=random(rng);
        let v=g.metal_ratio(ratio,i,p.body,p.strike,p.hardness,p.rate,signed(rng));
        if v.hz<p.rate*0.46f64 {
            modes=modes.push(mode(p.rate,v.hz,p.decay/(1f64+i*0.48f64),v.gain));
        }
        i=i+1f64;
    }
    return init(rng,modes.freeze());
}
fn metal(p:Settings,duration:f64,i:f64,s:Stream)->Stream {
    let next=if i<duration {random(s.rng)} else {s.rng};
    let hit=g.metal_i(i,duration,signed(next));
    let r=excite(s.modes,hit);
    return advance(s,next,r,0f64,0f64,0f64,g.metal_u(i/p.frames,r.sum,hit,duration,p.hardness));
}
fn generate(model:String,key:u32,p:Settings)->Stream {
    let count=word(p.frames);
    if model=="breath" {
        let c=g.breath_rate(p.rate);
        let start=init(key,resonators(g.breath_throat(p.throat),p.rate,true));
        return repeat_until(count,start,fn(s)=>false,fn(i)=>fn(s)=>breath(p,c,f64_from_u32(i),s));
    }
    if model=="scrape" {
        let friction=g.scrape_grain(p.grain,p.rate);
        let start=init(key,resonators(g.scrape_body(p.body),p.rate,false));
        return repeat_until(count,start,fn(s)=>false,fn(i)=>fn(s)=>scrape(p,friction,f64_from_u32(i),s));
    }
    let duration=g.metal_rate(p.rate,p.hardness);
    return repeat_until(count,metal_modes(p,key),fn(s)=>false,fn(i)=>fn(s)=>metal(p,duration,f64_from_u32(i),s));
}
record Tap {delay:u32,left:f64,right:f64,}
fn history(data:List<f64>,rate:f64)->List<f64> {
    let damping=1f64-m.exp(-6.283185307179586f64*1700f64/rate);
    var wall:f64=0f64;
    var values:Buffer<f64>=Buffer.empty();
    for x in data {
        wall=wall+(x-wall)*damping;
        values=values.push(wall);
    }
    return values.freeze();
}
fn reflect(data:List<f64>,rate:f64,room:f64)->List<f64> {
    if room==0f64 {return [];}
    let taps=g.room_taps().map(fn(t)=>Tap{delay:word(n.round(t.at_or(0,0f64)*rate)),left:t.at_or(1,0f64),right:t.at_or(2,0f64)});
    let wall=history(data,rate);
    var i:u32=0;
    var out:Buffer<f64>=Buffer.empty();
    for x in data {
        let dry=x*(0.73f64-room*0.30f64);
        var left:f64=dry;
        var right:f64=dry;
        for t in taps {
            if i>=t.delay {
                let echo=wall.at_or(i-t.delay,0f64)*room;
                left=left+echo*t.left;
                right=right+echo*t.right;
            }
        }
        let fade=clamp(f64_from_u32(length(data)-i)/(rate*0.012f64));
        out=out.push(left*fade).push(right*fade);
        i=i+1;
    }
    return out.freeze();
}
record Sound {direct:List<f64>,room:List<f64>,}
pub fn synth(model:String,units:List<f64>,key:f64,p:Settings,room:f64)->Sound {
    let stream=generate(model,seed(units,key),p);
    let gain=m.min(4f64,0.78f64/(if stream.peak==0f64 {1f64} else {stream.peak}));
    let data=stream.data.freeze().map(fn(x)=>x*gain);
    return Sound{direct:data,room:reflect(data,p.rate,room)};
}
