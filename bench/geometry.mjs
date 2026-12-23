// Construct independent scenes per implementation and keep all immutable
// inputs outside the timed region. The construction cases include finish()
// because the JS API promises a complete owned mesh at that boundary.
const sequence=(n,f)=>Array.from({length:n},(_,i)=>f(i));
const inputs=()=>sequence(256,i=>[
  ((i*73)&255)/128-1, ((i*151+17)&255)/128-1, ((i*53+13)&255)/128-1
]);
const bounds=([x,y,z],r)=>({min:[x-r,y-r,z-r],max:[x+r,y+r,z+r]});

export function workloads(add){
  add('geometry/vector cross + dot',({KIT:{V}})=>{
    const points=inputs();
    return i=>V.dot(V.cross(points[i&255],points[(i+1)&255]),points[(i+19)&255]);
  },{minSamples:512});
  add('geometry/rotation + inverse point',({KIT:{procedural:{transforms:T}}})=>{
    const points=inputs();
    const frame=T.local({position:[.1,3,-1],scale:[.4,1.2,-.2],rotation:[.1,.4,.3]});
    return i=>T.inversePoint(frame,points[i&255])[i%3];
  });
  add('geometry/quaternion interpolation + rotation',({KIT:{Q}})=>{
    const a=Q.fromAxisAngle([1,0,0],.1),b=Q.fromAxisAngle([0,1,0],1.2);
    const points=inputs();
    return i=>Q.rotate(Q.slerp(a,b,(i&127)/128),points[i&255])[1];
  });
  add('spatial/point queries over 256 boxes',({KIT:{procedural:{spatial}}})=>{
    const points=inputs();
    const index=spatial.pointIndex(points.map((p,id)=>({id,bounds:bounds(p,.28)})));
    return i=>{
      let sum=0;
      index(points[i&255],row=>{sum+=row.id+1;return false;});
      return sum;
    };
  });
  add('spatial/overlap queries on 256 grid entries',({KIT:{world:{spatial}}})=>{
    const points=inputs(),grid=spatial.grid(.1);
    points.forEach((p,i)=>grid.add(p,i));
    const boxes=points.map(p=>bounds(p,.15));
    return i=>{
      let sum=0;
      const q=boxes[i&255];
      grid.overlap(q.min,q.max,id=>{sum+=id+1;});
      return sum;
    };
  });
  add('sculpt/four primitives and a subtractive box',kit=>{
    const S=kit.makeSculpt(kit.makeBuilder(184),{measureBounds:true});
    const material={r:[1,2,3]},group=S.grp(.15);
    S.ball([0,0,0],.92,material,group);
    S.ball([.7,.25,0],[.8,.6,1],material,group);
    S.torus([0,.62,0],.77,.23,material);
    S.lathe([0,-1,0],1,[.65,.25],material);
    S.box([-.2,.1,0],[.7,.5,.6],[4,5],{neg:true,rd:.1});
    S.ready();
    const samples=inputs();
    return i=>S.sdf(...samples[i&255]);
  });
  add('mesh/build 32 triangles',({KIT:{procedural:{geometry}}})=>{
    const points=inputs();
    return i=>{
      const builder=geometry.builder();
      for(let j=0;j<32;j++){
        const k=(i+j*3)&255;
        builder.triangle(points[k],points[(k+1)&255],points[(k+2)&255],{owner:'patch'});
      }
      const result=builder.finish();
      return result.positions.length+result.positions[0]+result.normals[2];
    };
  },{minSamples:8});
  add('sculpt/measure primitive and export bounds',kit=>{
    const S=kit.makeSculpt(kit.makeBuilder(184),{measureBounds:true});
    const points=inputs();
    for(let i=0;i<16;i++)S.ball(points[i],[.5,.2,.3],{r:[1]},{ax:i%2?S.AX:S.AZ,k:.2,bump:[.08,1]});
    return i=>{
      const tight=S.geometryBounds(),model=S.modelBounds((i&7)*.025);
      return tight.max[0]+tight.min[2]+model.min[1];
    };
  },{minSamples:8});
  add('mesh/distance field on a tetrahedron',({KIT:{mesh}})=>{
    const shape=mesh.make([0,0,0,1,0,0,.1,1,0,.3,.2,1],[0,1,2,0,2,3,1,2,3,0,1,3]);
    const field=mesh.field(shape,{cells:9}),points=inputs();
    return i=>field.sd(...points[i&255]);
  });
  add('surface/heightfield sampling 32 x 24',({TexturedSurface})=>{
    const surface=TexturedSurface.heightfield({
      segments:[32,24],bounds:[-1,1,-1,1],height:(x,z)=>x*x+z*x
    });
    const points=inputs();
    return i=>{
      const [x,,z]=points[i&255];
      return surface.height(x,z)+surface.sample(.5+x*.5,.5+z*.5).normal[1];
    };
  });
  for(const n of [2,64,1024]){
    add('masks/tapered brush '+n+' points',({KIT:{procedural:{masks}}})=>{
      const brush=masks.stroke({
        id:'mask',width:.16,softness:.07,points:sequence(n,i=>[2*i/(n-1)-1,.5*Math.sin(i*.08)]),
        radii:sequence(n,i=>.02+.09*((i*37)&127)/128)
      });
      const queries=inputs().map(([x,y])=>[x,y]);
      return i=>brush.weight(queries[i&255]);
    });
  }
  add('surface/periodic mask across a seam',({KIT:{procedural:P}})=>{
    const mask=P.surfaceMasks.compile([
      {points:[[.98,.1],[.1,.85],[.79,.13],[.08,.98]],width:.3,softness:.05},
      {points:[[1,1],[0,0]],operation:'erase',width:.1,softness:.2}
    ],{size:[3,2],topology:P.surface.topology({u:'periodic',v:'open'})});
    const queries=inputs().map(([x,y])=>[.5+x*.5,.5+y*.5]);
    return i=>mask.weight(...queries[i&255],.12);
  });
  add('terrain/terraced periodic slopes',({KIT:{procedural:{fields}}})=>{
    const field=fields.compile({type:'terrace',source:{type:'add',inputs:[
      {type:'periodic',axes:['x','z'],period:[2,null,2],scale:.2},
      {type:'axis',axis:'y',scale:.5}
    ]}},{seed:185});
    const points=inputs();
    return i=>{
      const hit=field.sample(...points[i&255]);
      return hit.value+hit.gradient[0]+hit.gradient[2];
    };
  });
  add('routes/arc-length frames on 128 sections',({KIT:{procedural:{routes}}})=>{
    const path=routes.polyline(sequence(129,i=>[i*.03,Math.sin(i*.08),Math.cos(i*.08)]));
    return i=>{
      const hit=path.sample((i&255)/255);
      return hit.point[1]+hit.side[2]+hit.normal[1];
    };
  });
  add('contours/march and connect 32 x 32 cells',({KIT:{procedural:{contours}}})=>{
    const options={bounds:{min:[-1,-1],max:[1,1]},cell:1/16};
    const field=(x,y)=>x*x+y*y;
    return i=>{
      const paths=contours.march(field,{...options,iso:.2+(i&31)/128});
      return paths.length+paths[0].points.length+paths[0].points[0][0];
    };
  },{minSamples:4});
  add('contacts/project against 512 segments',({KIT:{procedural:{contacts}}})=>{
    const index=contacts.field([sequence(513,i=>[i/256-1,Math.sin(i*.02),Math.cos(i*.04)])]);
    const points=inputs();
    return i=>{
      const hit=index.nearest(points[i&255]);
      return hit.arc+hit.distance+hit.tangent[1];
    };
  });
  add('links/sag and trim through 8 guides',({KIT:{world:{linkGeometry}}})=>{
    const points=sequence(9,i=>[i,i%2,Math.sin(i)]),down=[0,-1,0];
    const {spans,distance}=linkGeometry.measure(points);
    return i=>{
      const broken={segment:i&7,fraction:.5};
      const pieces=linkGeometry.paths(points,spans,distance,distance*1.25,down,broken,.025);
      return pieces.length+pieces[broken.segment].at(-1)[1];
    };
  },{minSamples:16});
  add('geometry/constrained Hermite fit',({KIT:{procedural:{geometry:{hermite}}}})=>{
    const points=inputs(),cell=bounds([0,0,0],1);
    const hits=sequence(256,i=>sequence(8,j=>({p:points[(i+j)&255],n:points[(i+31*j)&255]})));
    return i=>{
      const hit=hermite.fit(hits[i&255],cell,'dualContour');
      return hit.error+hit.point[0]+hit.normal[2];
    };
  },{minSamples:32});
  for(const method of ['dualContour','surfaceNets']){
    add('geometry/'+method+' signed sphere',({KIT:{procedural:{geometry}}})=>{
      const domain=bounds([0,0,0],1),normal=(x,y,z)=>[x,y,z];
      const field=(x,y,z)=>Math.hypot(x,y,z)-.72;
      return i=>{
        const result=geometry[method](field,domain,{cell:.25,iso:(i&31)/2048,normal});
        return result.points.length+result.triangles.length+result.errors[0];
      };
    },{minSamples:4});
  }
  add('geometry/balanced signed octree',({KIT:{procedural:{geometry}}})=>{
    const domain=bounds([0,0,0],1),field=(x,y,z)=>Math.hypot(x,y,z)-.68;
    return i=>{
      const tree=geometry.octree(field,domain,{maxDepth:3,iso:(i&31)/2048});
      return tree.leaves.length+tree.work.samples+tree.at(0,0,0);
    };
  },{minSamples:4});
  add('geometry/stitch adaptive voxel levels',({KIT:{procedural:{geometry}}})=>{
    const tree=geometry.octree((x,y,z)=>x-.1+.15*y+.05*z,bounds([0,0,0],1),{
      maxDepth:3,minDepth:1,normal:()=>[1,.15,.05],surfaceDepth:([x,y,z])=>x>0&&y<0&&z<0?3:1
    });
    return i=>{
      const mesh=geometry.stitchVoxelLevels(tree,{method:i&1?'dualContour':'surfaceNets'});
      return mesh.work.transitionFaces+mesh.triangles.length+mesh.errors[0];
    };
  },{minSamples:4});
  add('fields/measure 16 frequency bins',({KIT:{procedural:{fields:{spectral}}}})=>{
    const samples=Float32Array.from(sequence(512,i=>Math.sin(i*.115)+.33*Math.cos(i*.35)));
    const options={sampleRate:8000,frequencies:sequence(16,i=>i*200)};
    return i=>{
      const bin=spectral.analyze(samples,options)[i&15];
      return bin.amplitude+bin.phase;
    };
  },{minSamples:16});
  add('fields/Fourier gradient across 12 modes',({KIT:{procedural:{fields:{spectral}}}})=>{
    const terms=sequence(12,i=>({cycles:[1+i/3,-i/4],frequency:.3*i,kind:i%2?'standing':'traveling'}));
    const frame=spectral.fourier({terms}).frame(.43);
    return i=>frame.gradient('energy',(i&255)/256,((i*17)&255)/256)[0];
  },{minSamples:32});
  add('fields/disk membrane pressure and slope',({KIT:{procedural:{fields:{spectral}}}})=>{
    const frame=spectral.membrane({shape:'disk',modes:[{m:0,n:1},{m:1,n:2,angle:1.1}]}).frame(.57);
    return i=>{
      const x=(i&255)/256-.5,y=((i*33)&255)/256-.5;
      return frame.sample('signed',x,y)+frame.gradient('signed',x,y)[1];
    };
  },{minSamples:32});
  add('fields/sample a 32 by 24 plane',({KIT:{fieldViews}})=>{
    const field=fieldViews.source({type:'number',bounds:bounds([0,0,0],1),sample:(x,y,z)=>x*z+y});
    return i=>{
      const view=fieldViews.slice(field,{counts:[32,24],plane:{axis:'y',at:(i&127)/128}});
      return view.range[1]+view.values[i&127];
    };
  },{minSamples:8});
  add('fields/vector glyphs on 128 sites',({KIT:{fieldViews}})=>{
    const field=fieldViews.source({type:'vec3',bounds:bounds([0,0,0],1),sample:(x,y,z)=>[-z,y,x]});
    return i=>{
      const view=fieldViews.glyphs(field,{counts:[8,2,8],scale:.3+(i&31)/64});
      return view.range[1]+view.arrows[i&127].to[0];
    };
  },{minSamples:8});
  add('fields/seeded line integral convolution',({KIT:{fieldViews}})=>{
    const field=fieldViews.source({type:'vec3',bounds:bounds([0,0,0],1),sample:(x,y,z)=>[-z,y,x]});
    return i=>{
      const view=fieldViews.lic(field,{counts:[12,12],seed:i,length:.32});
      return view.range[1]+view.values[i&127];
    };
  },{minSamples:4});
  add('fields/relief over UV carrier',({KIT:{fieldOutputs}})=>{
    const output=fieldOutputs.create({bounds:{min:[0,0],max:[1,1]},channels:{height:{}},
      sample:(u,v)=>({height:Math.sin(u*6)*Math.cos(v*7)})});
    const carrier={sample:([u,v])=>({p:[u,0,v],n:[0,1,0]})};
    return i=>{
      const grid=output.relief('height',{carrier,segments:[8,8],scale:.1+(i&63)/128});
      return grid.points[31]+grid.triangles.length;
    };
  },{minSamples:8});
  add('fields/place 256 colored plane splats',({KIT:{fieldViews}})=>{
    const field=fieldViews.source({type:'number',bounds:bounds([0,0,0],1),sample:(x,y,z)=>x*z});
    const slice=fieldViews.slice(field,{counts:[16,16]});
    let count=0,sum=0;
    const builder={count:()=>count,dab(x,y,z,normal,u,width,height,depth,color,density){
      count++;
      sum+=x+z+color[0]*density+width+depth;
    }};
    return i=>{
      count=0;
      sum=0;
      const report=fieldViews.stamp(builder,slice,{style:{opacity:.5+(i&31)/64}});
      return sum+report.count;
    };
  },{minSamples:8});
  add('geometry/stream marching tetrahedra',({KIT:{procedural:{geometry}}})=>{
    const domain=bounds([0,0,0],1);
    return i=>{
      let checksum=0;
      const radius=.7+(i&31)/1024;
      const sampling=geometry.implicitTriangles(([x,y,z])=>Math.hypot(x,y,z)-radius,domain,
        {resolution:.25},(a,b,c,n)=>{checksum+=a[0]+b[1]+c[2]+n[0]*n[0];});
      return sampling.cells+checksum;
    };
  },{minSamples:4});
  add('fields/trace adaptive streamline',({KIT:{procedural:{motion}}})=>{
    const spin=(x,y,z,t)=>[-y,x,.03*Math.sin(t)];
    return i=>{
      const line=motion.streamline(spin,[.7,.1,0],{time:(i&31)/32,maxSteps:12,step:.2});
      return line.length+line.points.at(-1)[0];
    };
  },{minSamples:8});
  add('fields/obstacle wake vorticity',({KIT:{procedural:{motion}}})=>{
    const wake=motion.obstacleWake((x,y,z)=>Math.hypot(x,y,z)-.3);
    return i=>wake.vorticity(.35,.03,0,(i&255)/256)[1];
  },{minSamples:8});
  add('geometry/periodic signed distance volume',({KIT:{procedural:{geometry}}})=>{
    const mask=Uint8Array.from({length:16*12*4},(_,i)=>i%31===0);
    const options={size:[16,12,4],spacing:[.25,.4,.75],wrap:[true,false,true],signed:true};
    return i=>{
      const field=geometry.distanceTransform(mask,options),k=i%mask.length;
      return field.distance[k]+field.nearest[k];
    };
  },{minSamples:4});
  add('geometry/clip convex shell and order caps',({KIT:{procedural:{geometry}}})=>{
    const points=sequence(8,i=>[i&1?1:-1,i&2?1:-1,i&4?1:-1]);
    const faces=[[0,4,6,2],[1,3,7,5],[0,1,5,4],[2,6,7,3],[0,2,3,1],[4,5,7,6]]
      .map(row=>({points:row.map(id=>points[id])}));
    const planes=[{normal:[1,.5,0],offset:.2},{normal:[-.5,1,.5],offset:.6}];
    return i=>{
      planes[0].offset=.2+(i&15)/32;
      const shell=geometry.clipConvexFaces(faces,planes);
      return shell.length+shell.at(-1).points[0][0];
    };
  },{minSamples:8});
  add('geometry/trim a surface against terrain',({KIT:{procedural:{geometry}}})=>{
    const builder=geometry.builder();
    builder.quad([-1,-.6,-1],[1,.75,-1],[1,.3,1],[-1,-.7,1],{surface:'slope'});
    const mesh=builder.finish(),options={slopeBound:.3,resolution:.6};
    return i=>{
      const out=geometry.clipHeightMesh(mesh,(x,z)=>.2*x-.1*z+(i&7)/32,options);
      return out.positions.length+out.positions[0];
    };
  },{minSamples:4});
  add('geometry/triangulate polygon with a hole',({KIT:{procedural:{geometry}}})=>{
    const ring=(n,radius)=>sequence(n,i=>[radius*Math.cos(i*2*Math.PI/n),radius*Math.sin(i*2*Math.PI/n)]);
    const outlines=[ring(18,1),ring(9,.4)];
    return i=>{
      const result=geometry.triangulatePolygon(outlines);
      return result.triangles[i%result.triangles.length][1]+result.work.checks;
    };
  },{minSamples:4});
  add('geometry/sample curved surface with jitter',({KIT:{procedural:{geometry}}})=>{
    const sample=(u,v)=>[u,.07*Math.sin(6*u-v),v];
    return seed=>{
      let sum=0;
      const count=geometry.samplePatch({sample,seed,jitter:.6,curvature:.5,spacing:.29},
        ([x,y,z])=>{sum+=x+y*z;});
      return count+sum;
    };
  },{minSamples:4});
  add('geometry/hash seeded procedural keys',({KIT:{procedural:{data}}})=>{
    const key='terrain/嶺/patch-4/vegetation/ground';
    return i=>data.hash01(key,i);
  });
  add('geometry/sweep an inclined perimeter',({KIT:{procedural:{geometry}}})=>{
    const square=[[-1,-1],[1,-1],[1,1],[-1,1]];
    const pose={R:[.8,.12,-.6,.2,.9,-.1,.6,-.28,.8],t:[.3,1.2,-.6]};
    const perimeter=geometry.inclinedPerimeter(square,pose,{offset:.23,below:.4,above:.73,miterLimit:1.1});
    return i=>{
      const ring=perimeter.frame.prismFootprint(square,-1,2+(i&15)/16,{margin:.15,maxSides:7});
      return ring.length+ring[0][0];
    };
  },{minSamples:8});
  add('sculpt/trace a sampled distance field',({KIT:{procedural:{geometry}}})=>{
    const values=[];
    for(let z=-8;z<=8;z++)for(let y=-8;y<=8;y++)for(let x=-8;x<=8;x++)
      values.push(Math.hypot(x,y,z)/8-.7);
    const field=geometry.sampledSDF({origin:[-1,-1,-1],shape:[17,17,17],spacing:.125,values});
    return i=>{
      const ray={origin:[(i%31-15)/32,.2,2],direction:[0,0,-1]};
      const hit=field.raycast(ray);
      return hit.distance+hit.point[0];
    };
  },{minSamples:32});
  add('geometry/multi-source mesh paths',({KIT:{procedural:{geometry}}})=>{
    const points=Array.from({length:256},(_,i)=>[i%16,Math.sin(i*.2),i>>4]),faces=[];
    for(let i=0;i<240;i++)if(i%16!==15)faces.push([i,i+1,i+17,i+16]);
    return i=>{
      const paths=geometry.meshPaths({points,faces},{sources:[i&15,255]});
      return paths.distances[120]+paths.path(98).indices.length;
    };
  },{minSamples:8});
  add('geometry/blend joint influences',({KIT:{procedural:{geometry}}})=>{
    const points=Array.from({length:64},(_,i)=>[i%8,i>>3,0]),faces=[];
    for(let i=0;i<56;i++)if(i%8!==7)faces.push([i,i+1,i+9],[i,i+9,i+8]);
    const partTags=points.map(([x])=>x<4?'forearm':'hand');
    const weights=partTags.map(part=>[[part,1]]);
    const zones=[{a:'forearm',b:'hand',center:[3.5,3.5,0],radius:2}];
    return i=>{
      const skin=geometry.modelSkin.blend({points,faces,partTags},weights,zones,2+i%3);
      return skin[27][0][1]+skin[28][1][1];
    };
  },{minSamples:8});
  add('geometry/groom fur cards and locks',({KIT:{procedural:{geometry}}})=>{
    const mesh={points:[[0,0,0],[1,0,0],[1,1,0],[0,1,0]],faces:[[0,1,2],[2,3,0]]};
    const material={fur:{len:.3},r:[[.1,.2,.3],[1,1,1]]};
    const surface={surfaceAt:()=>({material,tag:'coat'})};
    return i=>{
      const coat=geometry.modelFur(mesh,surface,(x,y,z)=>Math.sin(x+y-z),v=>v,{maxLocks:12+i%4});
      return coat.at(-1).points.length+coat[0].points[0][0];
    };
  },{minSamples:8});
  add('geometry/query a swept cylinder section',({KIT:{procedural:{geometry}}})=>{
    const outline=[[-1,-1],[1,-1],[1,1],[.3,1],[.3,-.4],[-.3,-.4],[-.3,1],[-1,1]];
    const frame={R:[1,0,0,0,1,0,0,0,1],t:[0,0,0]};
    const cylinder={origin:[0,0,-1],cosine:[.9,0,0],sine:[0,.9,0],axis:[0,0,2]};
    const section=geometry.profileCylinderSection({outline,frame,span:[-.25,.5],cylinder});
    return i=>section.at((i%128)/128)[0]?.[1]??0;
  },{minSamples:32});
  add('geometry/fit exterior outlines',({KIT:{procedural:{geometry}}})=>{
    const outline=[[-1,-1],[1,-1],[1,1],[-1,1]];
    const band=Array.from({length:16},(_,i)=>[Math.cos(i*Math.PI/8),Math.sin(i*Math.PI/8)]);
    return i=>{
      const required=band.map(([x,y])=>[x+.35+(i%5)/50,y+.22]);
      const ring=geometry.fitExteriorOutline({outline,required});
      return ring.length+ring.at(-1)[0];
    };
  },{minSamples:8});
  add('geometry/sample a recessed profile',({KIT:{procedural:{geometry}}})=>{
    const outline=[[-1,-1],[1,-1],[1,1],[-1,1]],recess=[[-.4,-.3],[.4,-.3],[.4,.3],[-.4,.3]];
    const door=geometry.recessedProfile({outline,recess,center:null,span:[-.2,.2],inset:.14});
    return i=>{
      let checksum=0;
      door.sample(.12+(i%3)/100,([x,y,z])=>{checksum+=x*x+y*y+z*z;});
      return checksum;
    };
  },{minSamples:8});
  add('geometry/quadric error preview',({KIT:{procedural:{geometry}}})=>{
    const points=Array.from({length:64},(_,i)=>[i%8,i>>3,.25*Math.sin(i*.8)]),triangles=[];
    for(let i=0;i<56;i++)if(i%8!==7)triangles.push([i,i+1,i+9],[i,i+9,i+8]);
    return i=>{
      const result=geometry.simplifyQEM({points,triangles},{target:50+i%8});
      return result.work.maxError+result.work.collapsed;
    };
  },{minSamples:8});
  add('geometry/section a rotating 24-cell',({KIT:{procedural:{geometry:{fourD}}}})=>{
    const solid=fourD.cell24({radius:1.25});
    const frame=fourD.frame({normal:[1,.2,-.6,1],offset:.3});
    return i=>{
      const rotation=fourD.rotation([['xw',i*.01],['yz',i*.023]]);
      const slice=fourD.slice(solid,{frame,rotation});
      return slice.faces.length+slice.points[0][1];
    };
  },{minSamples:8});
  add('motion/trace through an editable grid',({KIT:{procedural:{motion}}})=>{
    const grid=motion.gridDomain({width:80,height:64,cell:.2,mask:(x,z)=>x<8||x>8.3||z<3});
    return i=>grid.trace(.1,.1,13,(i%96)/8);
  },{minSamples:32});
  add('fields/solve a masked boundary potential',({KIT:{procedural:{fields}}})=>{
    const field=fields.potential({width:22,height:16,cell:.1,mask:(x,z)=>x<1||x>1.2||z<.6});
    return i=>{
      const frame=field.solve({boundary:{xMin:0,xMax:1+i%3},tolerance:1e-6});
      return frame.stats.iterations+frame.sample('potential',.5,.4);
    };
  },{minSamples:8});
  add('sculpt/sample adjacent terrain patches',kit=>{
    const scene=kit.makeSculpt(kit.makeBuilder(184));
    const terrain=[-1,0].map(x0=>scene.terrain([1],{x0,x1:x0+1,z0:-1,z1:1,res:.1,
      h:(x,z)=>Math.sin(x*.4)+Math.cos(z*.6)}));
    return i=>{
      let sum=0;
      terrain[i%2].sample((x,y,z)=>{sum+=x+y+z;});
      return sum;
    };
  },{minSamples:8});
  add('sculpt/distance across voxel materials',kit=>{
    const S=kit.makeSculpt(kit.makeBuilder(184));
    const model=S.vox({front:['.ah/aha/.aa','aaa/aha/aaa'],key:{a:1,h:2},mirror:'xo',cell:.12});
    return i=>{
      const x=(i%96-48)*.007;
      return model[0].sd(x,.15,.02)+model[1].sd(x,.15,.02);
    };
  },{minSamples:32});
}
