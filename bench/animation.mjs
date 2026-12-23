// Each setup takes the same public toolkit. No prepared state, mutable pose,
// callbacks or buffers are shared between the reference and the port.
const zeros=[0,0,0],axis=[0,1,0],dt=1/60;
const track=i=>[Math.sin(i*.021),.9+.2*Math.cos(i*.032),.33*Math.cos(i*.05)];
const setup=(label,fn,minSamples=32)=>[label,({KIT})=>fn(KIT),{minSamples}];

export function workloads(add){
  add(...setup('Animation / routed stage and repaint',K=>{
    const stage=K.stage({count:64,data:new Float32Array(64*16),pal:[0]});
    stage.useTimeDomains(K.timeDomains.create({domains:{simulation:{step:1/120}}}));
    stage.add({update(dt,t,s){s.repaintAll([1,2,3,4,5,6,7,8]);},
      paint(i,c,s){c[0]=.25;c[1]=s.time%1;c[2]=i/8;}},{domain:'simulation'});
    return i=>{stage.update(dt,dt*i);return stage.D[23]+stage.time;};
  },128));
  add(...setup('Animation / stage ray and rest grid',K=>{
    const N=600,D=new Float32Array(16*N),stage={N,base:D.slice(),D};
    for(let i=0;i<N;i++){
      D.set([(i%20)*.12,Math.floor(i/20)*.1,1,1],i*16);
      stage.base.set(D.subarray(i*16,i*16+4),i*16);
    }
    const g=K.grid(stage,.25);
    return i=>{
      const x=i%20*.12;
      let value=K.pick(stage,[x,.7,0],[0,0,1])?.t??0;
      g.near(x,.7,1,.19,(_,d)=>{value+=d;});
      return value;
    };
  }));
  add(...setup('Animation / cage preview and strain',K=>{
    const mesh=K.sceneMeshes.create({id:'sheet',positions:[0,0,0,1,0,0,0,1,0],indices:[0,1,2],
      uvs:[0,0,1,0,0,1],materials:[{id:'ink',color:0x283a65}]});
    const actor=K.deform.hybridCage({count:0,data:new Float32Array(0),meshes:[mesh]},
      {mesh:'sheet',size:[3,3,2],bounds:{min:[0,0,-.5],max:[1,1,.5]}});
    return i=>actor.preview({format:'ink-studio/hybrid-cage-pose',version:1,id:'lift',cage:'sheet',
      moves:[{handle:'1:1:1',offset:[0,0,.1*Math.sin(i*.06)]}]}).report.cells.minDeterminant;
  }));
  add(...setup('Animation / retargeted shoulder and root',K=>{
    const rig=size=>({puppet:{parts:{root:{pivot:zeros},arm:{pivot:axis},hand:{pivot:[size,1,.2]}}}});
    const profile={root:'root',roles:{root:{},arm:{aim:'hand'},hand:{marker:true}},scaleChains:[['root','arm','hand']]};
    const clip=K.anim.clip({dur:1,tracks:{'root.pos':[[0,zeros],[1,[1,0,.2]]],'arm.rot':[[0,zeros],[1,[70,120,220]]]}});
    const motion=K.anim.retarget.create({profile,source:rig(.7),target:rig(.85),clip});
    return i=>{const pose=motion.sample((i%60)*dt);return pose.arm.rot[1]+pose.root.pos[0];};
  },128));
  add(...setup('Animation / looped timeline scrub',K=>{
    const world={anim:{},cam:{yaw:0,target:zeros}},puppet={anim:world.anim,parts:{body:{}},setPoseSampler(){}};
    const clip=K.anim.clip({dur:1,tracks:{'body.pos':[[0,zeros],[.25,axis],[.75,zeros],[1,axis]]}});
    const shot=K.anim.timeline.create({world,puppet,clip});
    shot.set({loop:{start:.7,end:.4,wraps:true},stage:'spline'});
    return i=>shot.sample(shot.timeAt(i*dt)).body.pos[1];
  },128));
  add(...setup('Animation / pose history and ghost models',K=>{
    const builder={P:[[0,0,0],[100,67,153]],count:()=>5,iso(){}};
    const fx=K.anim.motionFx.create(builder,{duration:1,capacity:24,effects:[
      {id:'after',kind:'trail',keys:[[0,1],[1,.6]],copies:4},
      {id:'reach',kind:'stretch',keys:[[0,0],[.5,.7],[1,0]]}]});
    const data=new Float32Array(29*16);
    for(let j=0;j<5;j++)data.set([0,.1*j,0,.7,.1,0,0,86,.1,0,.1],16*j);
    const world={data,count:29},actor=K.puppet(world,{parts:{body:{ids:[0,1,2,3,4]}}});
    fx.bind(world,actor,(t,p)=>{p.pose.body={pos:[t,t*t,.05]};});
    return i=>fx.apply((i%60+1)*dt).emitted+data[16*5];
  }));
  add(...setup('Animation / spiral splat pages',K=>{
    const builder={P:[[0,0,0],[224,97,53]],count:()=>0,iso(){}};
    const stage={N:288,D:new Float32Array(288*16),rows:new Uint8Array(1)};
    const fx=K.frameSplats(builder,stage.N,(draw,dt,time)=>draw.vortex(zeros,{segments:96,phase:time}));
    fx.bind(stage);
    return i=>{fx.update(dt,i*dt,stage);return stage.D[0]+stage.D[287*16+4];};
  }));
  add(...setup('Animation / interrupted state fades',K=>{
    const state=x=>({schema:{lift:'positive',yaw:'radians',pos:'vector'},loop:true,keys:[
      {time:0,value:{lift:x,yaw:2.9,pos:zeros}},{time:.8,value:{lift:1,yaw:-2.9,pos:axis}}]});
    const graph=K.anim.stateGraph.create({states:{a:state(2),b:state(.5)},initial:'a',
      transitions:[{from:'a',to:'b',after:.3,blend:.4},{from:'b',to:'a',after:.3,blend:.4}]});
    const player=graph.instantiate();
    let t=0;
    return ()=>{const {lift,yaw,pos}=player.advance(t+=dt).values;return lift+yaw+pos[1];};
  },128));
  add(...setup('Animation / banked convoy with wheelbase',K=>{
    const route=K.anim.route({length:Math.PI*2,closed:true,
      at:d=>({p:[Math.sin(d),.12*Math.sin(2*d),Math.cos(d)]})},{
      bank:{gain:.6},speed:1.5,acceleration:1,stops:[{at:2,duration:.3}]});
    const train={count:3,spacing:.52,wheelbase:.28};
    return i=>route.vehicles(i*dt,train).reduce((sum,v)=>sum+v.p[0]+v.matrix[3]+v.speed,0);
  }));
  add(...setup('Animation / clip sequence travel loop',K=>{
    const walk=K.anim.clip({dur:1,tracks:{'root.pos':[[0,zeros],[1,[.85,0,.25],'linear']]}});
    const plan=K.anim.sequence.create({clips:{walk},root:'root',alignment:'root',
      steps:[{id:'start',clip:'walk',ease:'in-sine'},{id:'end',clip:'walk',ease:'out-sine'}]});
    return i=>plan.sample(i*dt,null,{mode:'travel-loop'}).root.pos[0];
  },128));
  add(...setup('Animation / motion review findings',K=>{
    const probe={id:'foot',part:'foot',point:zeros,foot:true};
    const puppet={pose:{},parts:{foot:{P:K.M.id(),frame:[]}},solve(){return this;},point(){return this.pose.foot.pos;}};
    const clip=K.anim.clip({dur:1,loop:true,tracks:{'foot.pos':[[0,zeros],[1,[.08,0,0],'linear']]}});
    return ()=>K.anim.motionReview.create({height:1,puppet,probes:[probe],clip}).findings.length;
  }));
  add(...setup('Animation / mirrored pose blending',K=>{
    const shelf=K.anim.poseShelf.create({pairs:[['left','right']]});
    shelf.save('reach',{left:{pos:[.1,.7,.05],rot:[-171,24,40],scale:[.9,1,1]},body:{stretch:.9}});
    const base={right:{pos:zeros,rot:[170,0,0],scale:1}};
    return i=>{
      const result=shelf.apply('reach',{base,mirror:true,weight:(i%100)/100});
      return result.right.pos[0]+result.right.rot[0];
    };
  },128));
  add(...setup('Animation / fractional frame and sample clock',K=>{
    const take=K.timeDomains.take({fps:{numerator:30000,denominator:1001},simulationRate:60,sampleRate:48000});
    return i=>{
      const frame=take.at(i%1000000);
      return frame.tick+frame.endSample-frame.firstSample;
    };
  },128));
  add(...setup('Animation / parent clocks, cues and fixed steps',K=>{
    const clocks=K.timeDomains.create({domains:{animation:{parent:'simulation',fps:24},camera:{parent:'animation'}}});
    return i=>{
      if(i%30===0)clocks.hold('animation',.05);
      clocks.advance(dt);
      return clocks.read('simulation').tick+clocks.read('camera').sampleTime;
    };
  },128));
  add(...setup('Animation / creature skin weights and joint poses',K=>{
    const r=K.creature({norm:K.V.norm},{}),points=Array.from({length:5},(_,i)=>[0,.25*i,.1*i]);
    const tail=r.spine('tail',points);
    points.forEach((_,i)=>r.bone('tail#'+i));
    r.bind({count:0,data:new Float32Array(0)});
    return i=>{
      const pose=points.map(([x,y,z],j)=>[x+.15*Math.sin(i*.012+j*.15),y,z]);
      const tangent=tail.pose(pose),weights=r.modelWeights('tail',track(i));
      return weights[0][1]+tangent[0]+tail.JT[4].at(axis)[2];
    };
  }));
  add(...setup('Animation / dissolve displacement and scale',K=>{
    const out=new Float32Array(4);
    return i=>K.dissolve.at(i,(i%90)/100,.7,-.2,out)[0]+out[3];
  }));
  add(...setup('Animation / creature cutaway material sampling',K=>{
    const field=K.rot({n3:(x,y,z)=>.5+.25*Math.sin(x+y+z)},{pick:()=>3},
      [[.2,1,0,.35],[.5,1,.1,.25,.45,.14]],[3]);
    const skin=field.skin({tex:()=>1}),under=field.under({tex:()=>2},.3);
    return i=>skin.tex(...track(i),1,.3,0,0)+under.tex(...track(i),1,.3,0,0);
  }));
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
  add(...setup('Animation / camera impulse and handheld motion',K=>{
    const camera=K.cameraImpulses;
    const player=camera.create({seed:52,impulses:[camera.preset('crash',{id:'thud',time:.1,
      source:[2,.4,-1],lever:[.1,.3,.6]})],handheld:[{id:'walk',octaves:4}]});
    return i=>{
      const view=player.sample(i%60*dt);
      return view.translation[1]+view.rotation[2]+view.activeCount;
    };
  }));
  add(...setup('Animation / events across a looping clip',K=>{
    const clip={dur:1,loop:true,cues:Array.from({length:16},(_,j)=>[j/16,'beat'+j])};
    return i=>K.anim.animationEvents.between(clip,i*dt,i*dt+.15).length;
  }));
  add(...setup('Animation / masked rotation and position blend',K=>{
    const layer={parts:['head'],values:{head:{rot:[-179,150,-2],pos:[.2,.8,-.1]}}};
    return i=>{
      const pose={head:{rot:[179,-80,90],pos:[0,.9,0]}};
      K.anim.motionLayers.mix(pose,layer,0,(i%60)/60,1);
      return pose.head.rot[0]+pose.head.pos[1];
    };
  }));
  add(...setup('Animation / authored action tracks',K=>{
    const options={along:[.7,.15,-.8],gain:.8,d:-1};
    return i=>{
      const tracks=K.acts.tracks(K.acts.KINDS[i%K.acts.KINDS.length],options);
      return tracks['body.pos'][1][1][0]+tracks['body.stretch'][1][1]+tracks['body.rot'][1][1][2];
    };
  }));
  add(...setup('Animation / reaction queue and body gesture',K=>{
    const player=K.acts.emotes();
    return i=>{
      if(i%90===0)player.trigger(i%180===0?'nervous':'proud',{enqueue:true,intensity:.9});
      const frame=player.update(dt),accent=K.acts.accent(frame);
      return accent.headTilt+accent.bodyY+(frame?.age||0);
    };
  },128));
  add(...setup('Animation / action clock and impact hold',K=>{
    let clock=K.acts.clock('chop');
    return ()=>{
      if(clock.finished)clock=K.acts.clock('chop');
      const events=clock.advance(dt);
      return clock.phase()+clock.hold+events.length;
    };
  },256));
  add(...setup('Animation / state transitions and blended pose',K=>{
    const actor=K.anim.animationGraph.create({
      clips:{
        idle:{dur:.5,loop:true,events:[{time:.4,name:'go'}],tracks:{'head.rot':[[0,[179,0,0]]]}},
        stride:{dur:.5,events:[{time:.1,name:'foot'}],tracks:{'head.rot':[[0,[-179,0,0]]]}}
      },
      layers:[{id:'body',entry:'still',states:[{id:'still',clip:'idle'},{id:'walk',clip:'stride'}],
        transitions:[{from:'still',to:'walk',on:'go'},{from:'walk',to:'still',exitTime:.9}]}],
      eventBindings:{foot:[{type:'sound',cue:'step'}]}
    });
    return ()=>{
      const frame=actor.advance(dt);
      return actor.pose().head.rot[0]+frame.events.length+frame.layers[0].elapsed;
    };
  },64));
  add(...setup('Animation / landmark positions and Jacobians',K=>{
    const control={from:[[0,0],[1,0],[1,1],[0,1]],to:[[-.1,0],[1,.3],[1.2,.9],[-.2,1.1]]};
    const map=K.procedural.motionDeformation.map3D(control,{chart:{u:[.7,0,.1],v:[.3,1,.25]}});
    return i=>{
      const p=track(i),m=map.jacobian(p);
      return map(p)[0]+m[0]+m[4]+m[8];
    };
  }));
  add(...setup('Animation / rig solve, reach and skinning',K=>{
    const points=[[0,.4,0],[.07,1,.1],[.55,1,.05],[1,1,.05]],data=new Float32Array(points.length*16);
    const names=['body','upper','fore','hand'];
    const parts=Object.fromEntries(names.map((name,i)=>{
      data.set(points[i],i*16);
      return [name,{pivot:points[i],parent:names[i-1],ids:[i],pieces:[points[i]]}];
    }));
    const rig=K.puppet({count:points.length,data},{parts});
    return i=>{
      rig.clear();
      rig.pose.body={rot:[0,8*Math.sin(.03*i),0]};
      const error=rig.reach('upper','fore',points[3],track(i),{effector:'hand',pole:axis});
      rig.flush();
      return error+rig.bones[45];
    };
  }));
  add(...setup('Animation / corrective brush and gradient',K=>{
    const kernel=K.poseCorrectives.kernel;
    const strokes=kernel.brush(Array.from({length:12},(_,j)=>({at:track(9*j),radius:1.5,move:[.02,-.01,.05]})));
    return i=>{
      const field=kernel.sculpt(track(i),strokes);
      return field?field.delta[0]+field.change[4]:0;
    };
  },128));
  add(...setup('Animation / camera relative elbow sector',K=>{
    const pivots=[[0,.5,0],[.08,1,.1],[.55,1.17,.05],[.98,1,.05]],data=new Float32Array(pivots.length*16);
    const names=['body','upper','fore','hand'];
    const parts=Object.fromEntries(names.map((name,i)=>{
      data.set(pivots[i],i*16);
      return [name,{pivot:pivots[i],parent:names[i-1],ids:[i],pieces:[pivots[i]]}];
    }));
    const rig=K.puppet({count:pivots.length,data},{parts}).flush();
    rig.viewPoses.set({format:'ink-studio/view-poses',version:1,anchor:'body',
      chains:{arm:{upper:'upper',lower:'fore',wrist:'hand',point:[1.02,1,.05]}},
      sectors:[{id:'front',yaw:0,width:180,elbows:{arm:46}}]});
    return i=>{
      const {report}=rig.viewPoses.sample({ortho:true,back:[Math.sin(i*.02),.05,1]});
      return report.elbows.arm.to[0]+report.contacts.arm.error;
    };
  }));
}
