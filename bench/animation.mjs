// Each setup takes the same public toolkit. No prepared state, mutable pose,
// callbacks or buffers are shared between the reference and the port.
const zeros=[0,0,0],axis=[0,1,0],dt=1/60;
const track=i=>[Math.sin(i*.021),.9+.2*Math.cos(i*.032),.33*Math.cos(i*.05)];
const setup=(label,fn,minSamples=32)=>[label,({KIT})=>fn(KIT),{minSamples}];

export function workloads(add){
  add(...setup('Animation / two-bone IK',K=>i=>{
    const {mid,tip}=K.ik2(zeros,track(i),.58,.52,axis);
    return mid[1]+tip[0];
  },512));
  add(...setup('Animation / six-joint spine drive',K=>{
    const spine=K.spine([[0,0,0],[.1,.4,.2],[.2,.75,.1],[0,1,.4]],6);
    return i=>{
      spine.wish(0,0,0,0);
      for(let k=1;k<=6;k++)spine.wish(k,.03*Math.cos(i*.04+k),.2*k,.04*k);
      spine.lay(0,6);
      return spine.P[6][0]+spine.P[3][2];
    };
  }));
  add(...setup('Animation / two joints and 256 splats',K=>{
    const N=256,base=Float32Array.from({length:16*N},(_,j)=>j%17/16);
    const stage={N,base,D:base.slice(),rows:new Uint8Array(1),physicsOwned:new Uint8Array(N),W:{count:N}};
    const indices=Array.from({length:128},(_,j)=>j),rig=K.rig.fromGroups(stage,{body:indices,head:indices.map(j=>j+128)});
    return i=>{
      const turn=K.M.rot(axis,.6*Math.sin(i*.1));
      rig.set('body',turn,zeros,track(i));
      rig.child('head','body',turn,axis);
      rig.apply();
      return stage.D[0]+stage.D[16*196+2];
    };
  }));
  add(...setup('Animation / gait over sloping terrain',K=>{
    const gait=K.gait({feet:[{home:[.22,.35]},{home:[-.22,.35],group:1},
      {home:[.22,-.35],group:1},{home:[-.22,-.35]}],ground:(x,z)=>.08*x+.13*z});
    return i=>{
      gait.update(dt,{p:track(i),v:[.9,-.6],yaw:i*.02});
      return gait.height+gait.steps;
    };
  }));
  add(...setup('Animation / motion matching search and contact update',K=>{
    const gait=K.motionMatching.bind({feet:[{home:[.2,0]},{home:[-.2,0],group:1}],
      motionMatching:true,ground:(x,z)=>.07*Math.sin(x+z)});
    return i=>{
      gait.update(dt,{p:[.03*i,.15,.3*Math.sin(i*.05)],v:[1.8,.13],yaw:.018*i,
        intent:{v:i%8>=5?[1,2]:[1,-1]}});
      return gait.height+gait.steps;
    };
  }));
  add(...setup('Animation / 3-channel clip with follow and additive layers',K=>{
    const clip=K.anim.clip({id:'move',dur:1.2,loop:true,tracks:{
      'hip.rot':[[0,[0,0,0]],[.5,[5,17,4],'smooth'],[1.2,[0,0,0]]],
      'head.pos':[[0,[.3,1,.5]],[.65,[.3,1.2,.8]],[1.2,[.3,1,.5]]],
      'tail.stretch':[[0,1],[.4,.6],[1.2,1]]
    },parents:{tail:'hip'},tools:{follow:[{part:'tail',preset:'loose'}],layers:[
      {values:{head:{rot:[5,-8,7]}},weight:.75},
      {values:{tail:{stretch:1.1}},weight:.3,driver:{part:'hip',ch:'rot.y',from:0,to:30}}
    ]}});
    return i=>{
      const pose=clip.sample(i*dt);
      return pose.head.pos[1]+pose.tail.stretch+pose.head.rot[0];
    };
  },128));
  add(...setup('Animation / exact spring and Bezier easing',K=>i=>{
    const t=K.anim.ease((i%120)/120,'bezier',[.25,.1,.25,1]);
    const [x,v]=K.anim.spring(.2,.1,t,dt,26,.65);
    return x+v;
  },512));
  add(...setup('Animation / body deformation and Jacobian',K=>{
    const body=K.deform.body({base:[0,.1,0],height:1.4,stretch:.13,bend:[.2,.18],twist:.07});
    return i=>{
      const p=track(i);
      return body(p)[0]+K.deform.jac(body,p)[0];
    };
  },128));
  add(...setup('Animation / secondary motion on a nine-point rope',K=>{
    const rope=K.rope(Array.from({length:9},(_,j)=>[.1*j,1-.14*j,.09*j]),{stiff:.18});
    return i=>rope.step(dt,track(i))[8][1];
  }));
  add(...setup('Animation / layered presentation cues',K=>{
    const cues=['shake','flash','pan','slow','zoom','impact'].map((type,j)=>K.anim.cue(type,type,j*.05));
    return i=>{
      const s=K.anim.present({dur:1,cues},(i%60)/60);
      return s.x+s.y+s.animTime+s.rotation+s.scale+s.overlays.length;
    };
  },128));
}
