module Studio.AirflowGridCheck;
import "../src/render_airflow.ink" as air;
import "std:render" as r;
import "std:depth" as d;

fn frame()->d.SizedFrame {
    let pass=r.Pass{vertex:"screen",fragment:"checkAir",topology:r.Topology.Triangles,
        blend:false,bindings:[],attachments:[r.clear("surface",0xff0000ff)],draw:r.direct(3,1)};
    return d.SizedFrame{textures:[],passes:[d.layer(pass,d.Depth.Disabled)]};
}
graphics {
    @vertex @builtin(position)
    fn screen(@builtin(vertex_index) i:u32)->Vec4<f32> {
        let xy=Vec2<f32>(f32((i<<1u)&2u),f32(i&2u));
        return Vec4<f32>(2.0*xy-Vec2<f32>(1.0),0.0,1.0);
    }
    // Compare against direct, independently rounded node velocities.
    // Green checks saturation, sign, edges and both ends of the interval.
    @fragment @location(0)
    fn checkAir(@builtin(position) p:Vec4<f32>)->Vec4<f32> {
        let uv=Vec2<f32>(f32(u32(p.x)%32u),f32(u32(p.y)%32u))/32.0;
        let t=f32((u32(p.x)>>5u)%17u)/16.0;
        let v=Vec2<f32>(2.0,-2.0);
        let a=air.airCell(Vec4<f32>(0.0,1.0,2.0,3.0),v,4.0);
        let b=air.airCell(Vec4<f32>(3.0,2.0,1.0,0.0),v,4.0);
        let pair=air.AirInterval(a,b);
        let result=air.sampleAir(pair,uv,t,4.0);
        let still=Vec2<f32>(128.0,128.0);
        let moving=Vec2<f32>(191.0,64.0);
        let high=Vec2<f32>(255.0,0.0);
        let first=mix(mix(still,moving,uv.x),high,uv.y);
        let second=mix(high,mix(moving,still,uv.x),uv.y);
        let expected=mix(first,second,t)*(8.0/255.0)-Vec2<f32>(4.0);
        let wave=air.airWave(1.0,0.5,4.0,0.0);
        if abs(wave-1.5)>0.00001 || length(result-expected)>0.00001 {
            return Vec4<f32>(1.0,0.0,0.0,1.0);
        }
        return Vec4<f32>(0.0,1.0,0.0,1.0);
    }
}
