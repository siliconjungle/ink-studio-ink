module Studio.WordShadowCheck;
import "../src/render_shadow_volume.ink" as basic;
import "std:render" as r;
import "std:depth" as d;

// Check both texture layouts on an odd grid with overlapping caster IDs.
fn layer(name:String)->d.SizedTexture {
    return d.fixed(name,67,53,r.TextureFormat.Rgba8Unorm);
}
fn image(slot:u32,name:String)->r.Binding {
    return r.Binding{slot:slot,source:name,resource:r.Resource.FloatTexture,vertex:false,fragment:true};
}
fn draw(entry:String,targets:List<r.Attachment>,reads:List<r.Binding>)->d.Pass {
    return d.layer(r.Pass{vertex:"screen",fragment:entry,topology:r.Topology.Triangles,blend:false,
        bindings:reads,attachments:targets,draw:r.direct(3,1)},d.Depth.Disabled);
}
fn frame()->d.SizedFrame {
    return d.SizedFrame{textures:[layer("front"),layer("next"),layer("packedFront"),layer("packedNext"),
        layer("bytes"),layer("words")],passes:[
        draw("closest",[r.clear("front",0xffffff00),r.clear("packedFront",0xffffff00)],[]),
        draw("foreign",[r.clear("next",0xffffff00),r.clear("packedNext",0xffffff00)],[]),
        draw("combine",[r.clear("bytes",0xffffff00),r.clear("words",0xffffff00)],
            [image(0,"front"),image(1,"next"),image(2,"packedFront"),image(3,"packedNext")]),
        draw("compareSamples",[r.clear("surface",0xff0000ff)],[image(4,"bytes"),image(5,"words")])]};
}
graphics {
    @group(0) @binding(0) texture firstLayer:Texture2D<f32>;
    @group(0) @binding(1) texture nextLayer:Texture2D<f32>;
    @group(0) @binding(2) texture firstWord:Texture2D<u32>;
    @group(0) @binding(3) texture nextWord:Texture2D<u32>;
    @group(0) @binding(4) texture rgbaMap:Texture2D<f32>;
    @group(0) @binding(5) texture wordMap:Texture2D<u32>;
    record Layers {
        @location(0) channels:Vec4<f32>,
        @location(1) word:u32,
    }
    @vertex @builtin(position)
    fn screen(@builtin(vertex_index) i:u32)->Vec4<f32> {
        let xy=Vec2<f32>(f32((i<<1u)&2u),f32(i&2u));
        return Vec4<f32>(2.0*xy-Vec2<f32>(1.0),0.0,1.0);
    }
    fn pattern(p:Vec4<f32>)->u32 {
        let seed=u32(p.x)+67u*u32(p.y);
        return (seed*747796405u+2891336453u)^(seed*7477u);
    }
    @fragment
    fn closest(@builtin(position) p:Vec4<f32>)->Layers {
        let seed=pattern(p);
        if seed%5u!=0u && p.x>=1.0 && p.y<52.0 {discard;}
        let z=basic.shadowFirst(seed);
        let who=1u+seed%255u;
        return Layers(basic.shadowLayer(z,who),basic.shadowDepthWord(z,who));
    }
    @fragment
    fn foreign(@builtin(position) p:Vec4<f32>)->Layers {
        let seed=pattern(p);
        let z=basic.shadowFirst(~seed);
        return Layers(basic.shadowLayer(z,1u),basic.shadowDepthWord(z,1u));
    }
    @fragment
    fn combine(@builtin(position) p:Vec4<f32>)->Layers {
        let cell=Vec2<i32>(p.xy);
        return Layers(basic.shadowCombine(firstLayer,nextLayer,cell),basic.shadowCombineWords(firstWord,nextWord,cell));
    }
    @fragment @location(0)
    fn compareSamples(@builtin(position) p:Vec4<f32>)->Vec4<f32> {
        let cell=Vec2<i32>(p.xy)%Vec2<i32>(67,53);
        let pair=basic.shadowRead(wordMap,cell);
        let bytes=basic.shadowWord(rgbaMap,cell);
        let seed=pattern(p);
        let center=(Vec2<f32>(cell)+Vec2<f32>(0.375,0.625))/Vec2<f32>(67.0,53.0);
        let q=Vec3<f32>(center*2.0-1.0,basic.shadowFirst(seed)*2.0-1.0);
        let slope=Vec2<f32>(0.25,-0.375);
        let owner=select(0u,pair>>24u,(u32(p.y)&1u)!=0u);
        let wide=(u32(p.x)&1u)!=0u;
        let a=basic.shadowSample(rgbaMap,q,slope,owner,wide,16.5,0.049,2.25,0.6);
        let b=basic.shadowSampleWords(wordMap,q,slope,owner,wide,16.5,0.049,2.25,0.6);
        if basic.shadowPairBytes(pair)!=bytes || a!=b {return Vec4<f32>(1.0,0.0,0.0,1.0);}
        return Vec4<f32>(0.0,1.0,0.0,1.0);
    }
}
