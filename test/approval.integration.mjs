import test from 'node:test'
import assert from 'node:assert/strict'
import { approvals } from '../src/approval.mjs'

const approve='Allow for this session',reject='Deny'
const question={id:'cua-app-access',intent:{kind:'approval',approve,reject,
  subject:{name:'WPS Office'},remember:{approve:'Always allow',reject:'Always deny'}},
  options:[approve,reject,'Always allow','Always deny'].map(label=>({label}))}
function fixture() {
  let callback
  const events=[], ctrl=new AbortController()
  const s={agent:{},ui:{send(e){events.push(e);return true}},executing:{
    fresh:()=>true,method:'getApp',unchanged:async()=>true}}
  const auth=approvals({on(type,handler,options){
    assert.equal(type,'user-questions/request')
    assert.equal(options.prepend,true)
    callback=handler
  }},s,()=>{s.stopped=true})
  const ask=(replace={})=>callback({agent:s.agent,questions:[question],signal:ctrl.signal,...replace},()=>42)
  return {s,events,ctrl,auth,ask}
}
test('only exact pending app decisions count, and they never grant persistent access',async()=>{
  const {s,ask,events,auth}=fixture()
  assert.equal(await ask({agent:{}}),42)
  assert.equal(await ask({questions:[{id:'cua-app-access'}]}),42)
  assert.equal(await ask({questions:[question,question]}),42)
  s.executing.method='click'
  assert.equal(await ask(),42)
  s.executing.method='getApp'
  assert.equal(events.length,0)
  const task=ask()
  const [{id,title}]=events
  assert.match(title,/WPS Office/)
  auth.decision({id:'unknown',choice:'deny'})
  auth.decision({id,choice:'Always allow'})
  auth.decision({id,choice:'allow'})
  assert.deepEqual(await task,{answers:[{id:question.id,selected:[approve]}]})
  assert.deepEqual(events[1],{type:'permissionEnd',id})
  const next=ask()
  assert.notEqual(events[2].id,id)
  auth.decision({id,choice:'allow'})
  auth.decision({id:events[2].id,choice:'deny'})
  assert.deepEqual((await next).answers[0].selected,[reject])
  await assert.rejects(ask(),{code:'ASK_CANCELLED'})
})
test('withdrawn, expired, or switched windows cannot send an affirmative decision',async()=>{
  for(const action of ['cancel','timeout','switch','dismiss','supersede']) {
    const {s,events,auth,ctrl,ask}=fixture()
    const task=ask()
    const [{id}]=events
    if (action==='cancel') auth.cancel()
    if (action==='timeout') ctrl.abort({code:'ASK_TIMED_OUT'})
    if (action==='switch') s.executing.unchanged=async()=>false
    if (action==='dismiss') auth.decision({id,choice:'dismiss'})
    if (action==='supersede') s.executing.fresh=()=>false
    auth.decision({id,choice:'allow'})
    await assert.rejects(task,{code:'ASK_CANCELLED'})
    assert.deepEqual(events.at(-1),{type:'permissionEnd',id})
    if (action==='timeout') assert.match(s.accessError,/超时/)
  }
})
test('notice cancellation stops the run, and a notice cannot grant app access',async()=>{
  const {s,events,auth,ask}=fixture()
  const task=ask({questions:[{id:'cua-first-use',question:'New feature: computer use',
    detail:'DeepSeek Harness can now operate desktop apps for you.',options:[{label:'Got it'}]}]})
  auth.decision({id:events[0].id,choice:'deny'})
  await assert.rejects(task,{code:'ASK_CANCELLED'})
  assert.equal(s.stopped,true)
})
