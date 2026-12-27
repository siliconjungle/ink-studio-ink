module Studio.RenderContactGrid;

// The host chooses visible contacts and the height of their receivers.
// Two strips per cell, 12 radial contacts + 12 detailed footprints.
// Masks can be carried exactly through f32 uniform lanes.
record Body {x:f64,y:f64,z:f64,radius:f64,strength:f64,pressure:f64,}
record Pin {x:f64,y:f64,z:f64,opacity:f64,ux:f64,uz:f64,vx:f64,vz:f64,}
record Strip {left:u32,top:u32,across:u32,down:u32,bit:u32,}
record Grid {valid:Bool,cells:List<f32>,}
fn magnitude(x:f64)->f64 {return choose(x<0f64,-x,x);}
fn larger(x:f64,y:f64)->f64 {return choose(x>y,x,y);}
fn narrow(x:f64)->f64 {return f64_from_f32(f32_from_f64(x));}
fn hypot(x:f64,y:f64)->f64 {
    let a=larger(magnitude(x),magnitude(y));
    if a==0f64 {return 0f64;}
    let u=x/a;
    let v=y/a;
    return a*sqrt(u*u+v*v);
}
fn pin(x:f64,y:f64,z:f64,dx:f64,dz:f64,span:f64,width:f64,opacity:f64)->List<Pin> {
    if !(magnitude(opacity)>0.003f64 && span>=0.001f64 && width>=0.001f64 &&
        span<=32f64 && width<=32f64 && is_finite(x+y+z+dx+dz+span+width+opacity)) {return [];}
    let lengthAxis=hypot(dx,dz);
    let u=if lengthAxis<0.00001f64 {0f64} else {dx/lengthAxis};
    let v=if lengthAxis<0.00001f64 {1f64} else {dz/lengthAxis};
    return [Pin{x:narrow(x),y:narrow(y),z:narrow(z),opacity:narrow(opacity),
        ux:narrow(u/span),uz:narrow(v/span),vx:narrow(-v/width),vz:narrow(u/width)}];
}
fn zero()->Pin {
    return Pin{x:0f64,y:0f64,z:0f64,opacity:0f64,ux:0f64,uz:0f64,vx:0f64,vz:0f64};
}
fn empty()->Body {
    return Body{x:0f64,y:0f64,z:0f64,radius:0f64,strength:0f64,pressure:0f64};
}
fn whole(n:f64)->u32 {return u32_from_f64(n).fold(fn(v)=>v,fn(u)=>0);}
fn wrap(i:f64)->u32 {return whole(i-floor(i/16f64)*16f64);}
fn span16(n:f64)->u32 {return choose(n>=16f64,16,whole(n));}
fn stamp(x:f64,z:f64,r:f64,index:u32)->Strip {
    let left=floor((x-r)*0.5f64);
    let top=floor((z-r)*0.5f64);
    return Strip{left:wrap(left),top:wrap(top),across:span16(floor((x+r)*0.5f64)-left+1f64),
        down:span16(floor((z+r)*0.5f64)-top+1f64),bit:wrapping_shl(1,index)};
}
fn extent(p:Pin,custom:f64)->f64 {
    if custom>0f64 && p.opacity< -1f64 {return custom;}
    let a=hypot(p.ux,p.uz);
    let b=hypot(p.vx,p.vz);
    if !(a>0f64 && b>0f64) {return 0f64;}
    let x=1f64/a;
    let z=1f64/b;
    return choose(p.opacity<0f64,hypot(x,z),larger(x,z))+0.001f64;
}
fn row(v:u32)->f32 {return f32_from_f64(f64_from_u32(v));}
fn pack(items:List<Body>,marks:List<Strip>,players:u32)->List<f32> {
    var result:Buffer<f32>=Buffer.empty();
    for i in 0..16 {
        var across:u32=0;
        var down:u32=0;
        for s in marks {
            if ((16+i-s.left)&15)<s.across {across=across|s.bit;}
            if ((16+i-s.top)&15)<s.down {down=down|s.bit;}
        }
        let b=items.at_or(i,empty());
        // finish tests the Float32 strength lane, including underflow
        // during a fade. An inactive row must not write a player load.
        let active=narrow(b.strength)>0f64;
        let ground=if i>=12 && i<12+players {items.at_or(i-12,empty())} else {empty()};
        let gain=choose(narrow(ground.strength)>0f64,ground.pressure,0f64);
        let value=choose(active,b.strength,gain);
        result=result.push(f32_from_f64(value)).push(row(across)).push(row(down)).push(choose(active && i<players,1.0,0.0));
    }
    return result.freeze();
}
fn finish(items:List<Body>,pins:List<Pin>,players:u32,custom:f64)->Grid {
    let invalid=Grid{valid:false,cells:[]};
    if length(items)>12 || length(pins)>12 || players>4 || players>length(items) {return invalid;}
    var rows:Buffer<Strip>=Buffer.empty();
    var ok:Bool=true;
    var i:u32=0;
    for b in items {
        if narrow(b.strength)>0f64 {
            if !(is_finite(b.x+b.y+b.z+b.radius+b.strength+b.pressure) && b.radius>0f64) {ok=false;}
            else {rows=rows.push(stamp(narrow(b.x),narrow(b.z),narrow(b.radius)+0.001f64,i));}
        }
        i=i+1;
    }
    var j:u32=12;
    for p in pins {
        let r=extent(p,custom);
        if !(r>0f64 && is_finite(r+p.x+p.z+p.y+p.opacity)) {ok=false;}
        else {rows=rows.push(stamp(p.x,p.z,r,j));}
        j=j+1;
    }
    if !ok {return invalid;}
    return Grid{valid:true,cells:pack(items,rows.freeze(),players)};
}
fn mask(grid:Grid,x:f64,z:f64)->u32 {
    if !grid.valid {return 0;}
    let u=wrap(floor(x*0.5f64));
    let v=wrap(floor(z*0.5f64));
    return whole(f64_from_f32(grid.cells.at_or(4*u+1,0.0))) & whole(f64_from_f32(grid.cells.at_or(4*v+2,0.0)));
}

graphics {
    // A footprint can be projected onto a receiver mesh or sampled from
    // strip candidates. xy are distances in the caster's local half axes.
    fn contactFalloff(uv:Vec2<f32>,gap:f32,strength:f32,core:f32,start:f32,edge:f32,box:bool)->f32 {
        var r=dot(uv,uv);
        if box {
            let corner=max(abs(uv)-Vec2<f32>(0.54,0.54),Vec2<f32>(0.0,0.0));
            r=dot(corner,corner)/0.2116;
        }
        let receive=1.0-smoothstep(start,edge,abs(gap));
        return strength*receive*(1.0-smoothstep(core,1.0,r));
    }
    fn contactPin(uv:Vec2<f32>,gap:f32,opacity:f32)->f32 {
        let box=opacity<0.0;
        return contactFalloff(uv,gap,abs(opacity),0.012,0.045,select(0.136,0.22,box),box);
    }
    fn contactDisc(uv:Vec2<f32>,gap:f32,radius:f32,strength:f32,player:f32,load:f32)->f32 {
        let core=mix(mix(0.07,0.61,player),0.018,load);
        let start=0.11+0.08*player;
        let edge=0.28+radius*0.14+0.09*player;
        return contactFalloff(uv,gap,strength*(1.0-0.56*load),core,start,edge,false);
    }
    fn contactCombined(radial:f32,detail:f32)->f32 {
        return radial+(1.0-radial)*detail;
    }
}
