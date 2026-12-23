import {copyJSON} from './portmedia-catalog.mjs';
const check=(ok,msg)=>{if(!ok)throw new RangeError(msg);};
const serial=JSON.stringify;
const roundQuestions=['identity','groove','replay'];
const units=text=>Array.from({length:text.length},(_,i)=>text.charCodeAt(i));
function publish(value){
  if(value&&typeof value==='object'&&!Object.isFrozen(value)){
    for(const item of Object.values(value))publish(item);
    Object.freeze(value);
  }
  return value;
}
export const ballotPaths=['performanceBallot.archive','listeningRound.archive','listeningRound.keep','listeningRound.calibrationVotes'];
export function installBallots({kernels,plain,id,int,register,audio}){
  const fields=(x,keys)=>plain(x)&&Object.keys(x).every(k=>keys.includes(k));
  const clone=x=>copyJSON(plain,x);
  const stamp=value=>'ballot-'+kernels().signature(units(serial(value))).map(n=>n.toString(36)).join('-');
  function digest(samples,quantize){
    const I=kernels();
    let value=2166136261;
    const bytes=new DataView(new ArrayBuffer(8));
    for(let i=0;i<samples.length;i+=8192){
      const data=Array.from(samples.slice(i,i+8192)),words=[];
      for(const v of quantize?I.excerpt(data):data){
        bytes.setFloat64(0,v,true);
        words.push(bytes.getUint32(0,true),bytes.getUint32(4,true));
      }
      value=I.checksum(words,value);
    }
    return value.toString(36);
  }
  function archive(key,vote,excerpts,stages){
    const flexible=!!stages,kind=flexible?'ink-studio/listening-round-ballot':'ink-studio/performance-ballot';
    const questions=flexible?roundQuestions:['identity','replay'];
    const {test,map}=key??{},I=kernels();
    const options=I.labels(Array.isArray(test?.labels)?test.labels.length:4,flexible);
    check(fields(key,['format','version','test','map'])&&key.format===kind+'-key'&&key.version===1&&test?.format===kind&&
      test.version===1&&int(test.sampleRate,8000,96000)&&id(test.id)&&int(options.length,2,4)&&serial(test.labels)===serial(options)&&
      Array.isArray(test.questions)&&serial(test.questions.map(row=>row.id))===serial(questions)&&fields(map,questions)&&fields(excerpts,questions),
      'Use the private key and audio from a blind ballot');
    const {token,...info}=test;
    check(token===stamp([info,map])&&fields(vote,['token','listener','answers'])&&vote.token===token&&
      id(vote.listener)&&fields(vote.answers,questions)&&Object.keys(vote.answers).length,'Supply answers and a listener ID for this blind ballot');
    const expected=serial([...(stages??['current','source','performance','arrangement'])].sort());
    for(const {id:q,frames} of test.questions){
      check(int(frames,1,3e6)&&fields(excerpts[q],options)&&fields(map[q],options)&&options.every(k=>{
        const row=map[q][k];
        return fields(row,['stage','variant','change','audioHash','playback','sessionHash'])&&id(row.stage)&&
          typeof row.audioHash==='string'&&(!flexible||typeof row.sessionHash==='string');
      })&&serial(Object.values(map[q]).map(x=>x.stage).sort())===expected,'Excerpt labels must match the private key');
      for(const k of options){
        const clip=audio(excerpts[q][k]);
        check(clip.sampleRate===test.sampleRate&&clip.channels===2&&clip.samples.length===2*frames&&
          digest(clip.samples,true)===map[q][k].audioHash,'The audio no longer matches this ballot');
      }
    }
    const answers=Object.fromEntries(Object.entries(vote.answers).map(([q,row])=>{
      check(fields(row,['choices','reason'])&&Array.isArray(row.choices)&&int(row.choices.length,1,options.length)&&
        new Set(row.choices).size===row.choices.length&&Array.from(row.choices).every(k=>options.includes(k))&&
        typeof row.reason==='string'&&row.reason.trim()&&row.reason.length<=2000,
        'Choose a favorite or tied favorites and write what you heard');
      const {labels:choices,tie}=I.choice(options,row.choices);
      return [q,{choices,tie,reason:row.reason.trim(),versions:choices.map(label=>({label,...map[q][label]}))}];
    }));
    return publish({format:kind+'-record',version:1,test:clone(test),listener:vote.listener,answers});
  }
  function round(key,submission,clips){
    check(fields(key,['format','version','series','parent','assets','stages','ballot','seal'])&&
      key.format==='ink-studio/listening-round-key'&&key.version===1&&id(key.series)&&Array.isArray(key.stages)&&
      int(key.stages.length,2,4)&&key.stages[0]==='reference'&&key.stages.every(id)&&new Set(key.stages).size===key.stages.length,
      'Choose a private listening round key');
    const {seal,...body}=key;
    check(stamp(body)===seal,'Listening round key contents have changed');
    const accepted=archive(key.ballot,submission,clips,key.stages);
    const excerpts=Object.fromEntries(Object.entries(key.ballot.map).map(([q,labels])=>[q,
      Object.fromEntries(Object.entries(labels).map(([k,v])=>[k,v.audioHash]))]));
    const saved={...accepted,format:'ink-studio/listening-round-record',series:key.series,parent:key.parent,excerpts,submission:clone(submission)};
    return publish({...saved,seal:stamp(saved)});
  }
  function keep(key,submission,clips,session,choice,assets={}){
    const review=round(key,submission,clips);
    check(fields(choice,['question','candidate'])&&roundQuestions.includes(choice.question)&&id(choice.candidate),
      'Choose a ballot question and one of its favored candidates');
    const {question,candidate}=choice,answer=review.answers[question],ties=answer?.versions.map(v=>v.stage);
    const chosen=answer?.versions[kernels().candidate(ties,candidate)-1];
    const bank=()=>Object.keys(assets).sort().map(name=>{
      const pcm=audio(assets[name]);
      return [name,pcm.sampleRate,pcm.channels,pcm.samples.length,digest(pcm.samples,false)];
    });
    check(chosen&&stamp(['session',candidate,session])===chosen.sessionHash&&key.assets===stamp(bank()),
      'Recover the exact favored session and source assets');
    const {token}=review.test,{series,parent,listener}=review;
    const decision={format:'ink-studio/critique-decision',version:1,id:'round-'+stamp([token,question,listener]),
      title:chosen.change.slice(0,160),tags:kernels().tags(question,series),reason:answer.reason,question,listener,token,series,parent,
      candidate,label:chosen.label,sessionHash:chosen.sessionHash,audioHash:chosen.audioHash,
      ranges:review.test.questions.find(x=>x.id===question).sequence.map(x=>x.range),ties};
    return publish({session:clone(session),decision,next:{series,parent:{token,candidate,sessionHash:chosen.sessionHash}}});
  }
  function calibrationVotes(key,records){
    check(Array.isArray(key?.cases)&&key.cases.length<=32&&Array.isArray(records)&&records.length<=512,
      'Choose listener cases and archived listening ballots');
    for(const row of records){
      const {seal,...body}=row??{};
      check(body.format==='ink-studio/listening-round-record'&&body.version===1&&stamp(body)===seal,'Use verified listening round records');
    }
    return Object.fromEntries(key.cases.flatMap(row=>{
      if(row.kind!=='preference'||!roundQuestions.includes(row.criterion)||!Array.isArray(row.excerptHashes)||row.channels!==2)return [];
      const ids=new Map();
      function intern(v){
        if(!ids.has(v))ids.set(v,ids.size);
        return ids.get(v);
      }
      const [left,right]=row.excerptHashes;
      const pair={left:intern(left),right:intern(right),rate:intern(row.sampleRate)};
      const rows=records.map(r=>({listener:intern(r.listener),rate:intern(r.test.sampleRate),
        excerpts:Object.values(r.excerpts[row.criterion]??{}).map(intern),
        votes:(r.answers[row.criterion]?.versions??[]).map(x=>intern(x.audioHash))}));
      const votes=kernels().votes(pair,rows,ids.size);
      return votes.length?[[row.id,votes]]:[];
    }));
  }
  const performance=(key,vote,audio)=>archive(key,vote,audio);
  const methods=[performance,round,keep,calibrationVotes];
  ballotPaths.forEach((path,i)=>register(path,methods[i],false));
  return {recordListeningRound:({key,ballot,audio,token})=>({value:round(key,{...ballot,token},audio)}),
    recordPerformanceBallot:({key,ballot,audio,token})=>({value:performance(key,{token,...ballot},audio)})};
}
