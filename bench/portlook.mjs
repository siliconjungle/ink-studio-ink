// Each implementation owns its buffers and prepared callbacks. Frame creation
// is excluded from sampling cases and included in the two construction cases.
const sequence=(n,f)=>Array.from({length:n},(_,i)=>f(i));
const positions=()=>sequence(256,i=>[(i%16)/8-1,(i>>4)/8-1,(i%3)*.03]);
const bytes=(n,seed)=>Uint8Array.from({length:n},(_,i)=>(seed+37*i+(i>>3))&255);

export function workloads(add){
  add('portlook/paint along eight brush paths',({SurfaceLook:S})=>{
    const points=positions(),read=S.shadowBandPaint.prepare(sequence(8,i=>({
      points:points.slice(i*32,i*32+24),radius:.24,softness:.52,bias:i/4-1
    })));
    return i=>read(points[i&255]);
  });
  add('portlook/layered surface shading',({SurfaceLook:S})=>{
    const prepared=S.prepare({normal:{type:'waves',amplitude:.13},layers:{
      coat:{type:'specular',roughness:[.2,.45],rotation:.15,color:'#fcf1da'},
      glaze:{type:'film',strength:.28,thickness:470,variation:22},
      rim:{type:'sheen',strength:.4,color:'#fcda99'}
    }});
    const samples=positions().map((position,i)=>({position,normal:[0,1,0],view:[position[0],1,.4],time:i/24,footprint:.02}));
    const rgb=[.23,.46,.18],out=[0,0,0,1,0];
    return i=>S.shade(prepared,samples[i&255],rgb,out)[i%3];
  },{minSamples:16});
  add('portlook/16 by 16 semantic mip chain',({SemanticTextureMipmaps:M})=>{
    const source={width:16,height:16,pigment:bytes(1024,8),normal:bytes(1024,10),roughness:bytes(256,12)};
    return i=>M.build(source).levels[3].rgba[i&15];
  },{minSamples:4});
  add('portlook/trilinear texel sampling',({SemanticTextureMipmaps:M})=>{
    const chain=M.build({width:16,height:16,pigment:bytes(1024,5),normal:bytes(1024,6),emission:bytes(768,7)});
    return i=>{
      const s=M.sample(chain,(i&15)/15,((i>>4)&15)/15,1+(i%31)/8);
      return s.coverage+s.roughness+s.emission[0]+s.normal[2];
    };
  });
  add('portlook/subdivided painted atlas face',({SpriteSurface:S})=>{
    const paint=(x,y)=>((x*16+y)*65793)&0xffffff;
    return i=>{
      const builder=S.make(16,16);
      builder.face([0,0,0],[1,0,0],[0,1,0],16,16,paint,{projection:{subdivisions:4}});
      const atlas=builder.finish();
      return atlas.pixels[i&255]+atlas.vertices[i%atlas.vertices.length];
    };
  },{minSamples:4});
  add('portlook/palette sampling with protected swatches',({SpriteSurface:S})=>{
    const pixels=bytes(1024,17),region={x:0,y:0,width:16,height:16};
    const rule={palette:[0x223344,0x88aacc,0xffaa22],protect:[0xffaa22]};
    const atlas={width:16,height:16,pixels,vertices:new Float32Array(15),
      paletteSampling:[{first:0,end:3,region,rule}]};
    const {sample}=S.samplingPlan(atlas)[0].filter;
    return i=>sample((i&15)+.5,((i>>4)&15)+.5,2,.75,-.25,3)??-1;
  });
  add('portlook/meadow sprites',({KIT:{sprite}})=>i=>{
    const set=sprite.set('meadow',{n:8,pal:[3,7,12],seed:1+(i&255)});
    return set.reduce((sum,s)=>sum+s.w+s.h+s.cells[0],0);
  },{minSamples:8});
  add('portlook/onion skin compositing',({KIT:{sprite:{celPreview:P}}})=>{
    const frames=sequence(4,i=>bytes(1024,37*i));
    return i=>P.onion(frames[i&3],frames[(i+3)&3],frames[(i+1)&3])[i&1023];
  },{minSamples:8});
}
