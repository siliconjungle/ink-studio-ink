module Studio.RenderAirflow;

// Open-air portion of WindField. Callers supply their local gust
// profile at all four corners and apply shelter at the point of use.
graphics {
    record AirCell {
        x:Vec4<f32>,z:Vec4<f32>,
    }
    record AirInterval {
        first:AirCell,second:AirCell,
    }
    fn airWave(time:f32,amplitude:f32,period:f32,phase:f32)->f32 {
        return 1.0+amplitude*sin(time*(6.283185307179586/period)+phase);
    }
    // Match the RGBA8 velocity field. Round and saturate the nodes before
    // either interpolation. Keep the bytes as exact integer-valued floats.
    fn airCell(gust:Vec4<f32>,velocity:Vec2<f32>,limit:f32)->AirCell {
        let zero=Vec4<f32>(0.0);
        let high=Vec4<f32>(255.0);
        let center=Vec4<f32>(128.0);
        let x=floor(clamp(center+gust*(velocity.x*255.0/(2.0*limit)),zero,high));
        let z=floor(clamp(center+gust*(velocity.y*255.0/(2.0*limit)),zero,high));
        return AirCell(x,z);
    }
    fn airWeights(uv:Vec2<f32>)->Vec4<f32> {
        let f=fract(uv);
        return Vec4<f32>((1.0-f.x)*(1.0-f.y),f.x*(1.0-f.y),(1.0-f.x)*f.y,f.x*f.y);
    }
    fn airVelocity(cell:AirCell,weights:Vec4<f32>,limit:f32)->Vec2<f32> {
        return Vec2<f32>(dot(cell.x,weights),dot(cell.z,weights))*((2.0*limit)/255.0)-Vec2<f32>(limit);
    }
    fn sampleAir(interval:AirInterval,uv:Vec2<f32>,fraction:f32,limit:f32)->Vec2<f32> {
        let weights=airWeights(uv);
        let a=airVelocity(interval.first,weights,limit);
        let b=airVelocity(interval.second,weights,limit);
        return mix(a,b,fraction);
    }
}
