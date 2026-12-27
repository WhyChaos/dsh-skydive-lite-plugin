import test from 'node:test'
import assert from 'node:assert/strict'
import { interactive } from '../src/interactive.mjs'

function setup(){
  const listeners={}, events=[],controller=new AbortController()
  let fresh=true
  const agent={}
  const call={name:'bash',agent,id:'id-1',args:{command:'echo example'},fresh:()=>fresh}
  const s={agent,basicCalls:new Map([[call.id,call]]),asking:{name:'ask_user_question',fresh:()=>fresh},
    ui:{send(msg){events.push(msg);return true}}}
  const ui=interactive({on(key,fn){listeners[key]=fn}},s)
  const ask=(questions,extra={})=>listeners['user-questions/request']({agent,questions,signal:controller.signal,...extra},()=>42)
  const approve=(extra={})=>listeners['approval/request']({agent,callId:call.id,toolName:call.name,signal:controller.signal,...extra},()=>42)
  return {ask,approve,ui,events,controller,stale(){fresh=false}}
}
const single={id:'type',question:'显示哪个？',options:[{label:'红色'},{label:'蓝色'}]}
const multi={...single,id:'multi',multiSelect:true}
const free={id:'name',question:'给它起个名字？'}
test('a question can collect choices, multiple selections and typed text in order',async()=>{
  const {ask,ui,events}=setup()
  const task=ask([single,multi,free])
  assert.match(events[0].text,/2. 蓝色/)
  assert.equal(ui.reply('2'),true)
  await Promise.resolve()
  assert.match(events[1].text,/可多选/)
  ui.reply('1，2')
  await Promise.resolve()
  assert.match(events[2].text,/起个名字/)
  ui.reply('我的测试')
  assert.deepEqual(await task,{answers:[
    {id:'type',selected:['蓝色']},{id:'multi',selected:['红色','蓝色']},
    {id:'name',selected:[],custom:'我的测试'}]})
  assert.equal(ui.reply('1'),false)
})
test('question adapter leaves CUA, approvals, and other sessions alone',async()=>{
  const {ask,events}=setup()
  assert.equal(await ask([{...single,intent:{kind:'approval'}}]),42)
  assert.equal(await ask([single],{agent:{}}),42)
  assert.equal(events.length,0)
})
test('stop or Host cancellation rejects the outstanding question and any late answer',async()=>{
  for(const abort of [true,false]){
    const {ask,controller,ui}=setup()
    const task=ask([single])
    if(abort)controller.abort()
    else ui.cancel()
    await assert.rejects(task,{code:'ASK_CANCELLED'})
    assert.equal(ui.reply('1'),false)
  }
})
test('a sandbox decision needs a live identity, the exact tool, and a separate human click',async()=>{
  const {approve,ui,events}=setup()
  assert.equal(await approve({agent:{}}),42)
  assert.equal(await approve({toolName:'write'}),'unavailable')
  assert.equal(await approve({callId:'other'}),'unavailable')
  assert.equal(events.length,0)
  const task=approve()
  assert.equal(ui.reply('允许'),false)
  assert.match(events[0].detail,/echo example/)
  ui.decision({id:'other',choice:'allow'})
  ui.decision({id:events[0].id,choice:'deny'})
  assert.equal(await task,'rejected')
  const next=approve()
  ui.decision({id:events[0].id,choice:'deny'})
  ui.decision({id:events[2].id,choice:'allow'})
  assert.equal(await next,'allowed-once')
  assert.equal(events.at(-1).type,'permissionEnd')
})
test('cancellation, expiry and stale replies never approve a sandbox action',async()=>{
  for(const mode of ['stale','abort','stop']){
    const {approve,controller,stale,ui,events}=setup()
    const task=approve()
    if(mode==='stale')stale()
    else if(mode==='abort')controller.abort()
    else ui.cancel()
    ui.decision({id:events[0].id,choice:'allow'})
    assert.equal(await task,'cancelled')
  }
})
