module StudioCellTexture;
import "portcolor_texraised.ink" as r;
import "js_math.ink" as m;
import "js_number.ink" as n;

fn sub(a:List<f64>,b:List<f64>)->List<f64> {
    return [a.at_or(0,0f64)-b.at_or(0,0f64),a.at_or(1,0f64)-b.at_or(1,0f64),a.at_or(2,0f64)-b.at_or(2,0f64)];
}
record Site {point:List<f64>,distance:f64,id:f64,}
fn site(x:f64,y:f64,z:f64,jitter:f64,seed:f64,slot:u32)->Site {
    let index=f64_from_u32(slot);
    let a=floor(x)+(floor(index/9f64)-1f64);
    let b=floor(y)+(n.remainder(floor(index/3f64),3f64)-1f64);
    let c=floor(z)+(n.remainder(index,3f64)-1f64);
    let u=a+0.5f64+(r.h3(a,b,c,seed+1f64)-0.5f64)*jitter;
    let v=b+0.5f64+(r.h3(a,b,c,seed+2f64)-0.5f64)*jitter;
    let w=c+0.5f64+(r.h3(a,b,c,seed+3f64)-0.5f64)*jitter;
    let dist=m.hypot_all([u-x,v-y,w-z]);
    return Site{point:[u,v,w],distance:dist,id:r.h3(a,b,c,seed+4f64)};
}
fn separation(x:f64,y:f64,z:f64,a:List<f64>,b:List<f64>)->f64 {
    let d=sub(a,b);let size=m.hypot_all(d);
    let mx=(a.at_or(0,0f64)+b.at_or(0,0f64))/2f64;
    let my=(a.at_or(1,0f64)+b.at_or(1,0f64))/2f64;
    let mz=(a.at_or(2,0f64)+b.at_or(2,0f64))/2f64;
    return m.abs(r.dot([x-mx,y-my,z-mz],d)/(if n.truthy(size) {size} else {1f64}));
}
record Nearest {f1:f64,f2:f64,id:f64,closest:u32,}
fn consider(state:Nearest,cell:Site,slot:u32)->Nearest {
    if cell.distance<state.f1 {
        return Nearest{f1:cell.distance,f2:state.f1,id:cell.id,closest:slot};
    }
    if cell.distance<state.f2 {
        return Nearest{f1:state.f1,f2:cell.distance,id:state.id,closest:state.closest};
    }
    return state;
}
fn nearest(cells:List<Site>)->Nearest {
    var state:Nearest=Nearest{f1:9f64,f2:9f64,id:0f64,closest:27};
    var slot:u32=0;
    for cell in cells {state=consider(state,cell,slot);slot=slot+1;}
    return state;
}
fn boundary(x:f64,y:f64,z:f64,cells:List<Site>,closest:u32)->f64 {
    let center=cells.at_or(closest,Site{point:[],id:0f64,distance:0f64}).point;
    var edge:f64=9f64;var index:u32=0;
    for cell in cells {
        if index!=closest {edge=m.min(edge,separation(x,y,z,cell.point,center));}
        index=index+1;
    }
    return edge;
}
pub fn voronoi(px:f64,py:f64,pz:f64,scale:f64,jitter:f64,seed:f64,mode:String)->List<f64> {
    let x=px*scale;let y=py*scale;let z=pz*scale;
    var cells:Buffer<Site>=Buffer.empty();
    for slot in 0..27 {cells=cells.push(site(x,y,z,jitter,seed,slot));}
    let sites=cells.freeze();
    let state=nearest(sites);
    if mode=="id" {return [state.id];}
    if mode=="f2" {return [state.f2];}
    if mode!="edge" {return [state.f1];}
    if state.closest==27 {return [];}
    return [boundary(x,y,z,sites,state.closest)];
}
