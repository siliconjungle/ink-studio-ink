module Studio.RenderContactGrid;
import "rig.ink" as rig;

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
pub fn pin(x:f64,y:f64,z:f64,dx:f64,dz:f64,span:f64,width:f64,opacity:f64)->List<Pin> {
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
pub fn finish(items:List<Body>,pins:List<Pin>,players:u32,custom:f64)->Grid {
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
        // In an unwritten slot both inverse lengths are infinite.
        // JS converts (-Infinity + j) & 15 to strip zero on both axes.
        // Keep the bit for custom detail. Normal zero opacity is inert.
        if p==zero() {
            rows=rows.push(Strip{left:0,top:0,across:1,down:1,bit:wrapping_shl(1,j)});
        } else {
            let r=extent(p,custom);
            if !(r>0f64 && is_finite(r+p.x+p.z+p.y+p.opacity)) {ok=false;}
            else {rows=rows.push(stamp(p.x,p.z,r,j));}
        }
        j=j+1;
    }
    if !ok {return invalid;}
    return Grid{valid:true,cells:pack(items,rows.freeze(),players)};
}
pub fn mask(grid:Grid,x:f64,z:f64)->u32 {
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
    // Receivers with interpolated local coordinates already know the
    // shape. Grid receivers encode the same shape in the opacity sign.
    fn contactProjectedPin(uv:Vec2<f32>,gap:f32,strength:f32,box:bool)->f32 {
        return contactFalloff(uv,gap,abs(strength),0.012,0.045,select(0.136,0.22,box),box);
    }
    fn contactPin(uv:Vec2<f32>,gap:f32,opacity:f32)->f32 {
        return contactProjectedPin(uv,gap,opacity,opacity<0.0);
    }
    fn contactDisc(uv:Vec2<f32>,gap:f32,radius:f32,strength:f32,player:f32,load:f32)->f32 {
        let core=mix(mix(0.07,0.61,player),0.018,load);
        let start=0.11+0.08*player;
        let edge=0.28+radius*0.14+0.09*player;
        return contactFalloff(uv,gap,strength*(1.0-0.56*load),core,start,edge,false);
    }
    fn contactCell(point:Vec3<f32>)->Vec2<u32> {
        return Vec2<u32>(Vec2<i32>(floor(point.xz*0.5)))&Vec2<u32>(15u,15u);
    }
    fn contactBits(column:Vec4<f32>,strip:Vec4<f32>)->u32 {
        return u32(column.y)&u32(strip.z);
    }
    fn contactBodyShade(point:Vec3<f32>,bladeHeight:f32,body:Vec4<f32>,cell:Vec4<f32>,pressure:f32)->f32 {
        let uv=(point.xz-body.xz)/body.w;
        if dot(uv,uv)>=1.0 {return 0.0;}
        return contactDisc(uv,point.y-bladeHeight-body.y,body.w,cell.x,cell.w,select(0.0,pressure,cell.w>0.0));
    }
    fn contactDetailShade(point:Vec3<f32>,bladeHeight:f32,foot:Vec4<f32>,axes:Vec4<f32>)->f32 {
        let d=point.xz-foot.xz;
        return contactPin(Vec2<f32>(dot(axes.xy,d),dot(axes.zw,d)),point.y-bladeHeight-foot.y,foot.w);
    }
    fn contactCombined(radial:f32,detail:f32)->f32 {
        return radial+(1.0-radial)*detail;
    }

    // KIT.rendering.contactGrid.shader. No binding declarations: the
    // caller supplies the three vec4 arrays uploaded by finishSlots.
    fn contactMask(point:Vec3<f32>,cells:Array<Vec4<f32>,16>)->u32 {
        let at=contactCell(point);
        return contactBits(cells[at.x],cells[at.y]);
    }
    // A host detail snippet runs before the ordinary pin projection.
    // For each replaced pin i, set bit i in overrides and supply its
    // shade, including zero for a rejected receiver. An unhandled pin
    // (even one with opacity below -1) retains the default box falloff.
    fn contactShadeWith(point:Vec3<f32>,bladeHeight:f32,rows:Array<Vec4<f32>,12>,
        cells:Array<Vec4<f32>,16>,pins:Array<Vec4<f32>,24>,overrides:u32,values:Array<f32,12>)->f32 {
        let bits=contactMask(point,cells);
        if bits==0u {return 0.0;}
        var bodies=bits&4095u;
        var darkest=0.0;
        for (var i=0u;bodies!=0u;i++) {
            let enabled=bodies&1u;
            bodies=bodies>>1u;
            if enabled!=0u {
                let pressure=cells[12u+(i&3u)].x;
                darkest=max(darkest,contactBodyShade(point,bladeHeight,rows[i],cells[i],pressure));
            }
        }
        var patches=bits>>12u;
        if patches==0u {return darkest;}
        var local=0.0;
        for (var i=0u;patches!=0u;i++) {
            let enabled=patches&1u;
            patches=patches>>1u;
            if enabled!=0u {
                if (overrides&(1u<<i))!=0u {
                    local=max(local,values[i]);
                } else {
                    local=max(local,contactDetailShade(point,bladeHeight,pins[i],pins[i+12u]));
                }
            }
        }
        return contactCombined(darkest,local);
    }
    fn contactShade(point:Vec3<f32>,bladeHeight:f32,rows:Array<Vec4<f32>,12>,
        cells:Array<Vec4<f32>,16>,pins:Array<Vec4<f32>,24>)->f32 {
        return contactShadeWith(point,bladeHeight,rows,cells,pins,0u,Array<f32,12>());
    }
}

// Retain the upload layout across frames. Counts only select a prefix
// when finishing. Writing a new slot never mutates the last strip masks.
record Contacts {rows:List<f32>,strength:List<f32>,cells:List<f32>,pins:List<f32>,load:List<f32>,}
fn blank(n:u32)->List<f32> {return buffer_fill(n,0.0).freeze();}
pub fn create()->Contacts {return Contacts{rows:blank(48),strength:blank(12),cells:blank(64),pins:blank(96),load:blank(4)};}
fn replace(v:List<f32>,i:u32,part:List<f32>)->List<f32> {return v.take(i).concat(part).concat(v.drop(i+length(part)));}
fn four(x:f64,y:f64,z:f64,w:f64)->List<f32> {return [f32_from_f64(x),f32_from_f64(y),f32_from_f64(z),f32_from_f64(w)];}
pub fn setBody(c:Contacts,i:u32,b:Body)->Contacts {
    if i>=12 {return c;}
    let load=if i<4 {replace(c.load,i,[f32_from_f64(b.pressure)])} else {c.load};
    return Contacts{..c,rows:replace(c.rows,4*i,four(b.x,b.y,b.z,b.radius)),load:load,
        strength:replace(c.strength,i,[f32_from_f64(b.strength)])};
}
record Write {next:Contacts,accepted:Bool,}
pub fn setPin(c:Contacts,i:u32,x:f64,y:f64,z:f64,dx:f64,dz:f64,span:f64,width:f64,opacity:f64)->Write {
    let found=pin(x,y,z,dx,dz,span,width,opacity);
    if i>=12 || length(found)==0 {return Write{next:c,accepted:false};}
    let p=found.at_or(0,zero());
    let centers=replace(c.pins,4*i,four(p.x,p.y,p.z,p.opacity));
    let pins=replace(centers,48+4*i,four(p.ux,p.uz,p.vx,p.vz));
    return Write{next:Contacts{..c,pins:pins},accepted:true};
}
fn read(v:List<f32>,i:u32)->f64 {return f64_from_f32(v.at_or(i,0.0));}
fn bodyAt(c:Contacts,i:u32)->Body {
    let j=i*4;
    return Body{x:read(c.rows,j),y:read(c.rows,j+1),z:read(c.rows,j+2),radius:read(c.rows,j+3),
        strength:read(c.strength,i),pressure:read(c.load,i)};
}
fn pinAt(v:List<f32>,i:u32)->Pin {
    let j=i*4;
    return Pin{x:read(v,j),y:read(v,j+1),z:read(v,j+2),opacity:read(v,j+3),
        ux:read(v,j+48),uz:read(v,j+49),vx:read(v,j+50),vz:read(v,j+51)};
}
pub fn finishSlots(c:Contacts,count:u32,pinCount:u32,players:u32,customRadius:f64)->Result<Contacts,String> {
    if count>12 || pinCount>12 || players>count || players>4 {return Err("Contact grid capacity exceeded");}
    let bodies=c.strength.take(count).map_indexed(fn(i)=>fn(v)=>bodyAt(c,i));
    let pins=c.pins.take(pinCount).map_indexed(fn(i)=>fn(v)=>pinAt(c.pins,i));
    let grid=finish(bodies,pins,players,customRadius);
    if !grid.valid {return Err("Invalid contact geometry");}
    return Ok(Contacts{..c,cells:grid.cells});
}

// CPU counterpart of shader(prefix, detail). The optional detail evaluator
// receives the signed offset and height above the receiver before projection.
record Detail {foot:Pin,x:f64,z:f64,above:f64,}
fn disc(c:Contacts,i:u32,p:rig.Point)->f64 {
    let b=bodyAt(c,i);
    let x=(p.x-b.x)/b.radius;
    let z=(p.z-b.z)/b.radius;
    let squared=x*x+z*z;
    if squared>=1f64 {return 0f64;}
    let player=read(c.cells,4*i+3);
    let pressure=if player>0f64 {read(c.cells,48+4*(i&3))} else {0f64};
    let core=rig.mix(rig.mix(0.07f64,0.61f64,player),0.018f64,pressure);
    let edge=1f64-rig.smooth((squared-core)/(1f64-core));
    let start=0.11f64+0.08f64*player;
    let end=0.28f64+b.radius*0.14f64+0.09f64*player;
    let fade=1f64-rig.smooth((magnitude(p.y-b.y)-start)/(end-start));
    return read(c.cells,4*i)*edge*fade*(1f64-0.56f64*pressure);
}
fn patch(d:Detail)->f64 {
    let f=d.foot;
    let u=magnitude(f.ux*d.x+f.uz*d.z);
    let v=magnitude(f.vx*d.x+f.vz*d.z);
    let x=larger(0f64,u-0.54f64);
    let z=larger(0f64,v-0.54f64);
    let box=f.opacity<0f64;
    let squared=if box {(x*x+z*z)/0.2116f64} else {u*u+v*v};
    if squared>=1f64 {return 0f64;}
    let end=choose(box,0.22f64,0.136f64);
    let fade=1f64-rig.smooth((magnitude(d.above)-0.045f64)/(end-0.045f64));
    return magnitude(f.opacity)*fade*(1f64-rig.smooth((squared-0.012f64)/0.988f64));
}
fn evaluatePatch(f:Pin,p:rig.Point,detail:fn(Detail)->Option<f64>)->f64 {
    let d=Detail{foot:f,x:p.x-f.x,z:p.z-f.z,above:p.y-f.y};
    return detail(d).fold(fn(value)=>value,fn(u)=>patch(d));
}
pub fn shadeWith(c:Contacts,point:rig.Point,bladeHeight:f64,detail:fn(Detail)->Option<f64>)->f64 {
    let bits=mask(Grid{valid:true,cells:c.cells},point.x,point.z);
    if bits==0 {return 0f64;}
    let p=rig.Point{..point,y:point.y-bladeHeight};
    var dark:f64=0f64;
    for i in 0..12 {
        if (bits&wrapping_shl(1,i))!=0 {dark=larger(dark,disc(c,i,p));}
    }
    if bits<4096 {return dark;}
    let local=repeat_until(12,0f64,fn(v)=>false,fn(i)=>fn(v)=>
        if (bits&wrapping_shl(4096,i))==0 {v} else {larger(v,evaluatePatch(pinAt(c.pins,i),p,detail))});
    return dark+(1f64-dark)*local;
}
pub fn shade(c:Contacts,point:rig.Point,bladeHeight:f64)->f64 {return shadeWith(c,point,bladeHeight,fn(d)=>None);}
