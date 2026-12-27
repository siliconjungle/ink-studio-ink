module Studio.RenderLiveSurface;

// Fixed-budget point sampling of a pair of liveSurfaceNet.dab brushes.
// Work in brush space. Both radii and the second brush's union width
// are positive and expressed in the same units as the centres.
graphics {
    record LiveSample {p:Vec3<f32>,n:Vec3<f32>,}
    fn liveExit(a:f32,b:f32,c:f32)->f32 {
        return (sqrt(max(0.0,b*b-a*c))-b)/a;
    }
    fn liveBoundary(q:Vec3<f32>,v:Vec3<f32>)->f32 {
        return liveExit(dot(v,v),dot(v,q),dot(q,q)-1.0);
    }
    // xyz holds the analytic gradient of the scaled implicit distance.
    fn liveEllipsoid(q:Vec3<f32>,r:Vec3<f32>)->Vec4<f32> {
        let small=min(r.x,min(r.y,r.z));
        let s=length(q);
        return Vec4<f32>((small/max(s,0.000001))*q/r,small*(s-1.0));
    }
    fn liveDistance(a:f32,b:f32,k:f32)->f32 {
        let h=max(0.0,k-abs(a-b));
        return min(a,b)-h*h*(0.25/k);
    }
    fn liveBlend(a:Vec4<f32>,b:Vec4<f32>,k:f32)->Vec4<f32> {
        let t=clamp(0.5+0.5*(a.w-b.w)/k,0.0,1.0);
        return Vec4<f32>(mix(a.xyz,b.xyz,t),liveDistance(a.w,b.w,k));
    }
    // A common interior origin gives one outer crossing per direction.
    // Start at the farther analytic exit. Only the seam needs correction.
    fn livePair(n:Vec3<f32>,a:Vec3<f32>,ra:Vec3<f32>,b:Vec3<f32>,rb:Vec3<f32>,k:f32,second:bool)->LiveSample {
        let gap=b-a;
        let u=length(gap/ra);
        let v=length(gap/rb);
        if u*v>=u+v && u>0.0 {
            let r=select(ra,rb,second);
            return LiveSample(select(a,b,second)+n*r,normalize(n/r));
        }
        let o=a+gap*(v/max(u+v,0.000001));
        let x=(o-a)/ra;
        let y=(o-b)/rb;
        let da=n/ra;
        let db=n/rb;
        let t=max(liveBoundary(x,da),liveBoundary(y,db));
        let field=liveBlend(liveEllipsoid(x+da*t,ra),liveEllipsoid(y+db*t,rb),k);
        let p=o+n*t;
        if field.w>= -0.000001 {return LiveSample(p,normalize(field.xyz));}
        let q=p-field.xyz*(field.w/max(dot(field.xyz,field.xyz),0.01));
        let next=liveBlend(liveEllipsoid((q-a)/ra,ra),liveEllipsoid((q-b)/rb,rb),k);
        let hit=q-next.xyz*(next.w/max(dot(next.xyz,next.xyz),0.01));
        return LiveSample(hit,normalize(next.xyz));
    }
}
