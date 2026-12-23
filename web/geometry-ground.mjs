import {numberValue} from './numeric-values.mjs';

export function bindGround(I,S,fbm){
  function add(height,variable,sample,mat,o){
    const sd=(x,y,z)=>numberValue(I.distance(+y,+height(x,z),variable));
    return S.add({bc:[0,0,0],br:1e9,sd,sample},mat,o);
  }
  S.ground=(mat,o)=>{
    o=o||{};
    const y0=o.y||0,h=o.h||null,height=h||(()=>y0);
    const radius=+(o.rad||8),edge=o.edge===undefined?.16:+o.edge;
    const settings={cx:+(o.cx||0),cz:+(o.cz||0),squash:+(o.zs||1),radius,edge};
    function sample(emit){
      const disc={...settings,res:+this.res};
      let cursor=I.groundStart(disc);
      while(!cursor.done){
        const page=I.ground(disc,cursor);
        for(const {point,radius:distance,noise} of page.points){
          const value=fbm(noise.x,noise.y,noise.z,3);
          if(!I.keep(radius,edge,distance,+value))continue;
          const {x,y:z}=point;
          if(!o.keep||o.keep(x,z))emit(x,height(x,z),z);
        }
        cursor=page.state;
      }
    }
    return add(height,!!h,sample,mat,o);
  };
  S.terrain=(mat,o)=>{
    const height=o.h;
    function sample(emit){
      const patch={x0:+o.x0,x1:+o.x1,z0:+o.z0,z1:+o.z1,res:+this.res};
      let cursor=I.terrainStart(patch);
      while(!cursor.done){
        const page=I.terrain(patch,cursor);
        for(const {x,y:z} of page.points)if(!o.keep||o.keep(x,z))emit(x,height(x,z),z);
        cursor=page.state;
      }
    }
    return add(height,true,sample,mat,o);
  };
}
