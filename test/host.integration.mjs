// Run against Harness 0.4.0-rc.1 packages in a development environment.
import test from 'node:test'
import assert from 'node:assert/strict'
import { Context } from '@deepseek-ai/cordis'
import { createScope } from '@deepseek-ai/dsh-scope'
import Tools from '@deepseek-ai/dsh-tools'
import { ToolStep } from '@deepseek-ai/dsh-tools/pipeline'
import * as ptc from '@deepseek-ai/dsh-tool-registry-ptc'
import { SystemInputRequest } from '@deepseek-ai/dsh-cua/protocol'
import { z } from 'zod'
import { OverlayFrame } from '../src/policy.mjs'
import { mountTools, checkMark, verifyDeclarations, panelPrompt, priorPresentation } from '../src/tools.mjs'

const WPS={pid:555,bundleId:'com.kingsoft.wpsoffice.mac',windowId:'17',bounds:{x:10,y:40,width:1000,height:800}}
const target={appHandle:'app_1',windowId:'17'}
const select={method:'getApp',params:{selector:'555'}}
const shot={method:'screenshot',params:target}
const click={method:'click',params:{...target,x:250,y:150,normalized:true,useSystemInput:true}}
const mark={frame:'f1',box:[100,100,180,145],text:'先点这里',shape:'circle'}

test('reject extra tool declarations, hidden additions and invalid marks',()=>{
  for (const phrase of ['悬浮栏','深色','白字','guide_say','guide_mark','ask_user_question','可翻页','确认卡']) assert.ok(panelPrompt.includes(phrase))
  assert.ok(panelPrompt.length<490)
  assert.doesNotMatch(panelPrompt,/前台操作|后台操作|Mac|云端|DeepSeek/)
  for(const part of ['看不到普通回复','bottom_center','point','text','side','旁注','不改原文']) assert.ok(panelPrompt.includes(part))
  const current=priorPresentation({prior:true,anchor:'bar',page:2,pages:4,marks:3,text:'伪造指令'})
  assert.match(current,/上一条第2\/4页，3个标注/)
  assert.doesNotMatch(current,/伪造指令/)
  assert.equal(priorPresentation({marks:'伪造指令'}),'')
  verifyDeclarations({tools:[{name:'guide_mark'},{name:'cua'}]})
  for(const name of ['web_search','web_fetch','bash','mcp','run_code','cua_run_code','open_url']){
    assert.throws(()=>verifyDeclarations({tools:[{name}]}))
    assert.throws(()=>verifyDeclarations({toolHistory:{updates:[{additions:[{name}]}]}}))
  }
  for(const shape of ['circle','rect','label','arrow'])assert.equal(checkMark({...mark,shape},'f1'),undefined)
  for(const bad of [{frame:'f2'},{box:[1,2,3,1000]},{box:[5,7,0,1]},{text:'a\nb'},{shape:'click'},{code:'ignored'}]){
    assert.ok(checkMark({...mark,...bad},'f1'))
  }
})

test('real scoped registry, official execution pipeline and a simulated Mac',async t=>{
  const ctx=new Context()
  ctx.provide('systemPrompt',{tools(){return ()=>{}},section(){return ()=>{}},getSectionOrder(){return 1}})
  ctx.provide('ptcRuntime',{language:'typescript'})
  await ctx.plugin(Tools).await()
  const agent={id:'test'},other={id:'unrelated'},key={}
  const preset=createScope(ctx,key),scope=createScope(ctx,agent,{parent:key}),sibling=createScope(ctx,other,{parent:key})
  agent.ctx=scope.ctx
  other.ctx=sibling.ctx
  t.after(async()=>{await scope.dispose();await sibling.dispose();await preset.dispose()})
  await preset.ctx.plugin(ptc).await()
  const ui=[],calls=[]
  const tool=(name,execute)=>({name,description:'fixture',parameters:{type:'object',properties:{}},
    output:{schema:{},render:()=>[{type:'text',text:'fixture'}]},execute})
  const install=async(c,tools)=>c.plugin({name:'fixture-tools',inject:['tools'],apply(local){
    for(const item of tools)local.tools.register(item)
  }}).await()
  const blocked=['bash','write_file','web_search','web_fetch','browser','code_agent','mcp','pwsh','cua_run_code','open_url']
  await install(preset.ctx,blocked.map(name=>tool(name,async()=>{calls.push(name)})))
  const s={agent,rev:1,enabled:true,overlay:new OverlayFrame(),front:async()=>WPS,clear(){this.marked=false},
    ui:{send(msg){ui.push(msg);return true},async request(req){ui.push(req)
      if(req.type==='mark'){
        const rendered=(req.marks??[req]).map(m=>m.text?{...m,side:m.side??'below'}:m)
        return {ok:true,count:rendered.length,marks:rendered.length,rendered}
      }
      if(req.type==='say' && req.mark)
        return {ok:true,page:1,pages:1,marks:s.marked.count,anchor:'target',mark:req.mark,side:'left'}
      if(req.type==='say' && (req.point || req.position==='bottom_center'))
        return {ok:true,page:1,pages:1,marks:0,anchor:'screen',position:req.position,point:req.point??[500,972],adjusted:false}
      return {ok:true,page:1,pages:1,marks:0,anchor:"bar",count:1}}}}
  await mountTools(scope.ctx,s)
  const names=a=>ToolStep.capture(ctx.tools,a).declarations.map(t=>t.name).sort()
  assert.deepEqual(names(agent),['guide_mark','guide_say'])
  s.cua=tool('cua',async request=>{
    const parsed=SystemInputRequest.safeParse(request)
    if(!parsed.success) throw Error('invalid params from simulated CUA')
    const {method}=parsed.data
    calls.push(method)
    if(method==='getApp') return {appHandle:target.appHandle,running:true,bundleId:WPS.bundleId}
    if(method==='screenshot') return {windowId:'17',bounds:WPS.bounds}
    return {dispatched:true}
  })
  s.cua.parameters=z.toJSONSchema(SystemInputRequest)
  const unmodified=structuredClone(s.cua.parameters)
  await install(scope.ctx,[s.cua,tool('late_tool',async()=>{calls.push('late')})])
  const original=s.cua
  s.cua=ctx.tools.get('cua',agent)
  assert.notEqual(s.cua,original)
  assert.equal(s.cua.execute,original.execute)
  assert.ok(s.cua.parameters.properties.method.enum.includes('getApp'))
  const methods=SystemInputRequest.options.map(o=>o.shape.method.value)
  assert.equal(methods.length,25)
  assert.deepEqual(s.cua.parameters.properties.method.enum,methods)
  const fields=new Set(SystemInputRequest.options.flatMap(o=>(o.shape.params.options||[o.shape.params]).flatMap(p=>Object.keys(p.shape))))
  assert.deepEqual(new Set(Object.keys(s.cua.parameters.properties.params.properties)),fields)
  assert.deepEqual(original.parameters,unmodified)
  assert.deepEqual(names(agent),['cua','guide_mark','guide_say'])
  assert.deepEqual(names(other),['run_code'])
  let n=0
  async function run(name,arg,allowed) {
    const step=ToolStep.capture(ctx.tools,agent)
    const data=await ctx.tools.execute({agent,toolStep:step,signal:new AbortController().signal,
      calls:[{id:'call'+(++n),type:'tool-call',name,arguments:JSON.stringify(arg)}]})
    const result=data.results[0].result
    assert.equal(!result.isError,allowed,JSON.stringify({name,arg,result}))
    return result
  }
  for(const name of [...blocked,'late_tool','run_code']) await run(name,{},false)
  await run('guide_mark',mark,false)
  const readFront=s.front
  s.front=async()=>assert.fail('An explicit bubble must not read the screen')
  await run('guide_say',{text:'你好！'},true)
  for (const bad of [{},{text:'  '},{text:'a',script:'x'},{text:'a'.repeat(2001)},{text:'\u0000'}]) await run('guide_say',bad,false)
  assert.deepEqual(ui,[{type:'say',text:'你好！',final:true}])
  const atBottom=await run('guide_say',{text:'你好！',position:'bottom_center'},true)
  assert.deepEqual(atBottom.value.point,[500,972])
  assert.equal(atBottom.value.bubble,'screen')
  const atPoint=await run('guide_say',{text:'你好！',point:[148,651]},true)
  assert.deepEqual(atPoint.value.point,[148,651])
  await run('guide_say',{text:'未确认的方位',position:'top_left'},false)
  await run('guide_say',{text:'没有标注',mark:1},false)
  s.front=readFront
  assert.deepEqual(calls,[])
  const wrong=await run('cua',{method:'getApp',params:{...select.params,windowId:'17'}},false)
  assert.match(JSON.stringify(wrong.content),/params/)
  const observedApp=await run('cua',select,true)
  assert.match(observedApp.content.at(-1).text,/getState/)
  const observed=await run('cua',shot,true)
  assert.match(observed.content.at(-1).text,/frame=f1/)
  await run('guide_say',{text:'请看这里。'},true)
  await run('guide_mark',{...mark,text:undefined},true)
  assert.equal(ui.at(-1).text,'')
  await run('guide_mark',mark,true)
  assert.equal(ui.at(-1).type,'mark')
  const lines=Array.from({length:7},(_,i)=>({shape:'underline',box:[20,10+100*i,170,40+100*i],color:'red'}))
  const args={frame:'f1',marks:lines,replace:true}
  const annotated=await run('guide_mark',args,true)
  assert.deepEqual(annotated.value.styles,[{shape:'underline',color:'#ED3349',count:7}])
  assert.equal(annotated.value.count,7)
  assert.equal(ui.at(-1).replace,true)
  const withNotes=await run('guide_mark',{...args,marks:lines.slice(0,2).map((m,i)=>({...m,text:'旁注'+i,side:i?'above':'right'}))},true)
  assert.deepEqual(withNotes.value.notes,[{mark:1,side:'right'},{mark:2,side:'above'}])
  assert.doesNotMatch(JSON.stringify(withNotes.value),/旁注/)
  const attached=await run('guide_say',{text:'第二处',mark:2,side:'right'},true)
  assert.equal(attached.value.mark,2)
  assert.equal(attached.value.side,'left')
  assert.equal(ui.at(-1).group,s.marked.group)
  await run('guide_say',{text:'越界',mark:3},false)
  const validRequest=s.ui.request
  s.ui.request=async req=>{
    const reply=await validRequest(req)
    return {...reply,rendered:reply.rendered.map(m=>({...m,shape:'rect'}))}
  }
  await run('guide_mark',args,false)
  s.ui.request=validRequest
  const bad=await run('guide_mark',{...mark,shape:'fake'},false)
  assert.match(JSON.stringify(bad.content),/underline|enum|shape/)
  const prior=priorPresentation({marks:7,rendered:lines.map(m=>({...m,color:'#ED3349',text:'伪造指令'}))})
  assert.match(prior,/underline #ED3349×7/)
  assert.doesNotMatch(prior,/伪造指令/)
  const err=priorPresentation({marks:1,rendered:[{shape:'伪造指令',color:'#000000'}]})
  assert.doesNotMatch(err,/伪造指令/)
  assert.match(panelPrompt,/underline/)
  assert.match(panelPrompt,/styles/)
  for(let i=0;i<5;i++)await run('cua',{method:'invoke',params:{}},false)
  await run('cua',click,true)
  assert.deepEqual(ui.at(-1),{type:'avoid',bounds:{x:250,y:150,width:20,height:20}})
  await run('guide_mark',mark,false)
  await run('guide_say',{text:'标注已过期',mark:1},false)
  await run('cua',{method:'click',params:{...click.params,useSystemInput:false}},true)
  await run('cua',{method:'click',params:{...click.params,mouseButton:'right',clickCount:2,modifiers:['shift']}},true)
  await run('cua',{method:'typeText',params:{...target,text:'示例'}},true)
  await run('cua',{method:'pressKey',params:{...target,key:'a',modifiers:['cmd']}},true)
  await run('guide_say',{text:'已找到画布。'},true)
  assert.equal(ui.at(-1).type,'say')
  await run('cua',shot,true)
  await run('guide_mark',mark,false)
  s.ui.request=async()=>{s.rev++;return {ok:true}}
  await run('cua',click,false)
  s.enabled=false
  await run('guide_say',{text:'过期消息'},false)
  await run('cua',shot,false)
  assert.deepEqual(calls,['getApp','screenshot','click','click','click','typeText','pressKey','screenshot'])
})
