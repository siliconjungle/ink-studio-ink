module Studio.SandHeat;
import "sand_state.ink" as st;

// kq-sandbox.js, heat pass. Phase comparisons use the JS number t,
// whereas subsequent neighbours read the rounded Float32Array lane.
record Heat {s:st.Live,t:f64,warm:Bool,}

fn finish(s:st.Live,i:u32,t:f64,change:f64,hold:Bool,target:f64)->Heat {
    let dt=if hold && t<target {target-t} else {change};
    let value=t+dt;
    return Heat{s:st.heat(s,i,value),t:value,warm:dt>0.8f64 || dt< -0.8f64};
}

// Run once per interior cell, including air and wall, in traversal order.
// N6 visits -x,+x,-z,+z,-y,+y and all six differences use the same t.
pub fn conduct(s:st.Live,i:u32)->Heat {
    let field=s.spec.field;
    let amb=field.amb;
    let body=st.row(s.spec,s.material.at_or(i,1));
    let t=s.temp.at_or(i,amb);
    var acc:f64=0f64;
    for dir in 0..6 {
        let j=st.neighbor(field.n,i,dir);
        let other=st.row(s.spec,s.material.at_or(j,1));
        let tj=s.temp.at_or(j,amb);
        if !(other.airy==1 && tj<amb+30f64 && tj>amb-30f64) {
            let k=if other.cond<body.cond {other.cond} else {body.cond};
            let scale=if body.state==4 && other.airy!=0 {0.1f64} else {1f64};
            acc=acc+k*(tj-t)*scale;
        }
    }
    let ambient=body.state==0 || body.state==5;
    let dt=if ambient {acc*0.16f64+(amb-t)*0.003f64} else {acc*0.16f64};
    if body.state==0 && t>amb+40f64 {
        let up=i+field.n.x*field.n.z;
        let cooler=s.temp.at_or(up,amb);
        if s.material.at_or(up,1)==0 && cooler<t-10f64 {
            let roll=st.roll(s);
            if roll.value<0.5f64 {
                // Exchange only heat. No material swaps, stamps or wakes.
                let lifted=st.heat(roll.s,up,t+dt);
                return finish(lifted,i,cooler,0f64,body.hold,body.temp);
            }
            return finish(roll.s,i,t,dt,body.hold,body.temp);
        }
    }
    return finish(s,i,t,dt,body.hold,body.temp);
}
