// Construct the same hierarchy independently for each implementation.
export function workloads(add){
  add('authoring/nested prefab placements and billboards',({KIT:{authoring:{scenePrefabs}}})=>{
    const instances={
      market:{transform:{translation:[7,2,-3],rotation:[.35,-.1,0],scale:1.25}},
      gate:{parent:'market',origin:[.2,1,0],transform:{translation:[1,0,2],rotation:[.12,0,.3]}},
      reflected:{mirror:{source:'gate',plane:{origin:[3,0,0],normal:[1,0,0]}}},
      sign:{parent:'reflected',billboard:{mode:'full',facing:'position',snapDegrees:15},origin:[0,1,0]},
      detail:{parent:'sign',transform:{translation:[.5,.25,0]}}
    };
    const views=Array.from({length:32},(_,i)=>({camera:{eye:[i*.25,4,8],right:[1,0,0],up:[0,1,0],back:[0,0,1]}}));
    return i=>{
      const world=scenePrefabs.placements(instances,views[i&31]);
      const p=world.get('detail').point([.5,1,.25]);
      return p[0]+p[1]+p[2];
    };
  });
}
