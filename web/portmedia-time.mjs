// Portable timecodes use arbitrary-precision integers. Keep their BigInt
// representation at the host boundary, including subnormal decimal inputs.
// Only issued frames require access to the Studio clock's private registry.
const safe=Number.MAX_SAFE_INTEGER;
function fraction(n,d){
  let a=n<0n?-n:n,b=d;
  while(b)[a,b]=[b,a%b];
  return [n/a,d/a];
}
export function mediaTimecode(I,original){
  function read(value){
    if(Number.isFinite(value)){
      const [mantissa,exponent='0']=String(value).split('e');
      const [whole,part='']=mantissa.split('.');
      const units=BigInt(whole+part),power=Number(exponent)-part.length;
      return power>=0?[units*10n**BigInt(power),1n]:fraction(units,10n**BigInt(-power));
    }
    if(value&&Object.keys(value).every(k=>k==='numerator'||k==='denominator')){
      const {numerator:n,denominator:d}=value;
      if(typeof n==='number'&&typeof d==='number'&&I.valid_ratio(n,d)||
          typeof n==='string'&&typeof d==='string'&&/^-?(0|[1-9]\d{0,127})$/.test(n)&&/^[1-9]\d{0,127}$/.test(d))
        return fraction(BigInt(n),BigInt(d));
    }
    throw new TypeError('Expected finite seconds or an integer numerator and positive denominator');
  }
  function seconds([n,d]){
    if(Number.isFinite(Number(n))&&Number.isFinite(Number(d)))return Number(n)/Number(d);
    const shift=x=>BigInt(Math.max(0,x.toString(2).length-55));
    const abs=n<0n?-n:n,a=shift(abs),b=shift(d);
    return (n<0n?-1:1)*Number(abs>>a)/Number(d>>b)*2**Number(a-b);
  }
  function index(n){
    if(n>safe||n< -safe)throw new RangeError('Timecode index exceeds safe integer range');
    return Number(n);
  }
  return {read,seconds,index,
    compare:([a,b],[c,d])=>a*d<c*b?-1:a*d>c*b?1:0,
    add:([a,b],[c,d])=>fraction(a*d+c*b,b*d),
    sub:([a,b],[c,d])=>fraction(a*d-c*b,b*d),
    mul:([a,b],[c,d])=>fraction(a*c,b*d),
    div:([a,b],[c,d])=>fraction(a*d,b*c),
    roundDown:([n,d])=>n/d-BigInt(n<0n&&n%d!==0n),
    requireFrame:frame=>original('KIT.procedural.takeTime.requireFrame')(frame)
  };
}
