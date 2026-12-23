export function vectors(K,{typed,choose,need,binary,literal,vectorTypes,binaryOps,clamp}){
  const width=type=>type==='number'?1:Number(type.at(-1));
  function layout(node,type,append){
    const leading=type==='vec2'?'number':'vec'+(width(type)-1);
    const pair=literal(node,'operands',append?[leading,'number']:[type,type]);
    const allowed=append?['number',...vectorTypes]:['number',type];
    if(!Array.isArray(pair)||pair.length!==2||!Array.from(pair).every(t=>allowed.includes(t)))
      throw new TypeError('Function vector operands need two literal socket types');
    if(append?width(pair[0])+width(pair[1])!==width(type):!pair.includes(type))
      throw new TypeError('Function vector operands do not produce the declared '+type);
    const authored=[node.inputs,node.params].some(obj=>Object.hasOwn(obj??{},'operands'));
    return {a:pair[0],b:pair[1],...(authored&&{operands:'array<string>'})};
  }
  function swizzle(node,type){
    const pattern=literal(node,'pattern');
    const keys=['xyzw','rgba','stpq'].find(k=>typeof pattern==='string'&&pattern.length>=1&&pattern.length<=4&&
      [...pattern].every(letter=>k.includes(letter)));
    if(!keys)throw new TypeError('Function swizzle needs one to four literal components from xyzw, rgba, or stpq');
    const indices=[...pattern].map(c=>keys.indexOf(c));
    if(indices.some(i=>i>=width(type)))throw new RangeError('Function swizzle reads a component outside '+type);
    return typed(indices.length===1?'number':'vec'+indices.length,{a:type,pattern:'string'},
      ({a})=>indices.length===1?a[indices[0]]:indices.map(i=>a[i]));
  }
  function normalize(a){
    const max=K.scale(a);
    if(!max)throw new RangeError('Function cannot normalize a zero vector');
    const scaled=a.map(v=>K.divide(v,max)),length=K.norm(scaled);
    return scaled.map(v=>K.divide(v,length));
  }
  function along(a,b,reflect){
    const axis=normalize(b);
    function project(values){
      const amount=K.dot(values,axis);
      return values.map((v,i)=>K.along(v,axis[i],amount,reflect));
    }
    const direct=project(a);
    if(direct.every(Number.isFinite))return direct;
    const scale=K.scale(a);
    return project(a.map(v=>K.divide(v,scale))).map(v=>K.multiply(v,scale));
  }
  const lane=(a,i)=>Array.isArray(a)?a[i]:a;
  return function vector(node){
    const type=node.type;
    need(type,vectorTypes,'fn.vector');
    const labels=[...'xyzw'].slice(0,width(type)),unary={a:type};
    const variants={
      compose:typed(type,Object.fromEntries(labels.map(k=>[k,'number'])),args=>labels.map(k=>args[k])),
      splat:typed(type,{a:'number'},({a})=>labels.map(()=>a)),
      append:()=>typed(type,layout(node,type,true),({a,b})=>[].concat(a,b)),
      swizzle:()=>swizzle(node,type),
      component:typed('number',{a:type,index:'integer'},component),
      scale:typed(type,{a:type,factor:'number'},({a,factor})=>a.map(v=>K.multiply(v,Number(factor)))),
      dot:typed('number',binary(type),({a,b})=>K.dot(a,b)),
      length:typed('number',unary,({a})=>K.norm(a)),
      distance:typed('number',binary(type),({a,b})=>K.norm(a.map((v,i)=>K.subtract(v,b[i])))),
      normalize:typed(type,unary,({a})=>normalize(a)),
      project:typed(type,binary(type),({a,b})=>along(a,b,false)),
      reflect:typed(type,binary(type),({a,b})=>along(a,b,true)),
      clamp:typed(type,{a:type,min:'number',max:'number'},({a,min,max})=>a.map(v=>clamp(v,min,max))),
      lerp:typed(type,{...binary(type),t:'unitScalar'},({a,b,t})=>a.map((v,i)=>K.lerp(v,Number(b[i]),Number(t))))
    };
    for(const op of ['negate','abs'])variants[op]=typed(type,unary,({a})=>a.map(v=>K[op](v)));
    for(const op of ['add','subtract','multiply','divide','min','max','modulo','power'])
      variants[op]=()=>typed(type,layout(node,type,false),({a,b})=>
        labels.map((_,i)=>binaryOps[op](lane(a,i),lane(b,i))));
    if(type==='vec3')variants.cross=typed(type,binary(type),({a,b})=>K.cross(a,b));
    return choose(node,'fn.vector',variants,'compose');
  };
}
export function component({a,index}){
  if(index<0||index>=a.length)throw new RangeError('Function component index is out of range');
  return a[index];
}
