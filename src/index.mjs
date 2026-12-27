import { randomUUID } from 'node:crypto'
import { mkdtemp, rmdir } from 'node:fs/promises'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { installModelSelection } from '@deepseek-ai/dsh-agent'
import { mountBasics, basicNames } from './basics.mjs'
import { interactive } from './interactive.mjs'
import { approvals } from './approval.mjs'
import { lazyPanel } from './bridge.mjs'
import { OverlayFrame, pointerRegion } from './policy.mjs'
import { mountTools, installPrompt, verifyDeclarations, priorPresentation } from './tools.mjs'

export const name='dsh-skydive-lite-plugin'
export const inject=['agents','agentPresets','agentDefaultModel','sessionController','tools','systemPrompt','llm','subprocess','connection']
export function apply(ctx) {
  if (process.platform!=='darwin' || process.arch!=='arm64') throw Error('Skydive Lite Plugin 需要 Apple 芯片 Mac。')
  const ui=lazyPanel(ctx.subprocess)
  const app=start(ctx,ui)
  // Harness routes this only for its authenticated owner, on its existing
  // connection. No local server, arbitrary commands or model-callable entry.
  ctx.connection.fetch.register({
    path:'/api/skydive-lite-plugin.toggle',methods:['POST'],requestBody:'buffered',
    async fetch(){
      try {
        return Response.json({visible:await ui.toggle()},{headers:{'cache-control':'no-store'}})
      } catch {
        return Response.json({error:'无法启动悬浮栏，请检查本地插件安装。'},{status:503})
      }
    }
  })
  ctx.connection.fetch.register({
    path:'/api/skydive-lite-plugin.status',methods:['GET'],requestBody:'buffered',
    async fetch(request){
      const after=new URL(request.url).searchParams.get('after')
      const status=await app.observe(after,request.signal)
      return Response.json(status,{headers:{'cache-control':'no-store'}})
    }
  })
  ctx.effect(()=>()=>app.dispose())
}

function displayError(code) {
  if (/auth|401|403|credential|api.key/i.test(code)) return '请在 Harness 中检查登录和模型授权。'
  if (/image|modalit/i.test(code)) return '当前模型不能读图，请在 Harness 中选择支持图片的模型。'
  if (/quota|rate.limit|429|balance/i.test(code)) return '当前模型暂时不可用，请检查额度或稍后重试。'
  return '本轮未完成，请检查 Harness 的模型、网络或授权。'
}

export function start(ctx,ui) {
  let closed=false, creating, handle, cwd, admission, retired=Promise.resolve()
  let revision=0, current, lastFailure=''
  const say=text=>ui.send({type:'say',text,final:true})
  // Wait on a state change instead of polling the Host every animation frame.
  // Expose two flags only, never task text, session identifiers or permissions.
  let visible=false,busy=false
  const listeners=new Set()
  const state=()=>!visible?'closed':busy?'running':'open'
  function update(show,working){
    const before=state()
    visible=show
    busy=visible && working
    if(state()!==before)for(const notify of [...listeners])notify()
  }
  async function observe(after,signal){
    if (!closed && after===state() && !signal.aborted && listeners.size<16)
      await new Promise(resolve=>{
        const finish=()=>{
          clearTimeout(timer)
          listeners.delete(finish)
          signal.removeEventListener('abort',finish)
          resolve()
        }
        const timer=setTimeout(finish,18000)
        listeners.add(finish)
        signal.addEventListener('abort',finish,{once:true})
      })
    return {visible,busy}
  }
  function status(working){
    update(visible,working)
    ui.send({type:'status',busy:working})
  }
  const s={
    agent:null,basicCalls:new Map(),overlay:new OverlayFrame(),ui,marked:false,mark:null,speak:null,cua:null,
    get rev(){return revision},
    get enabled(){return !closed && current?.claimed===true && current.rev===revision},
    front(focus=s.focus){return ui.request(focus ? {type:'front',focus} : {type:'front'})},
    clear(){s.marked=false;ui.send({type:'clear'})}
  }
  // Consume only pointer positions from our live native call. Never forward
  // key or text events from this or any other session to the overlay.
  ctx.on('cua/operation-prepare', async event=>{
    const call=s.executing
    if (!call || event.sessionId!==s.agent?.id || event.method!==call.method ||
        !event.windowId || event.input?.type!=='pointer' || !call.fresh()) return
    const front=await s.front().catch(()=>null)
    if (s.executing!==call || !call.fresh() || event.windowId!==front?.windowId) return
    const bounds=pointerRegion(event.input,front)
    if (!bounds || (call.reserved && Object.keys(bounds).every(k=>bounds[k]===call.reserved[k]))) return
    await ui.request({type:'avoid',bounds})
  })
  const auth=approvals(ctx,s,stop)
  const dialogue=interactive(ctx,s)
  function limit() {
    if (!s.agent || ctx.agents.get(s.agent.id)!==s.agent || ctx.agentPresets.composedPreset(s.agent.ctx)!=='ptc') throw Error('Desktop Agent unavailable')
    const all=ctx.tools.getAll(s.agent)
    if (!all.includes(s.mark) || !all.includes(s.speak) || all.some(t=>t!==s.mark && t!==s.speak && t!==s.cua && !basicNames.includes(t.name)) ||
        (s.cua && !all.includes(s.cua))) throw Error('Unexpected desktop tool registry')
  }
  async function create() {
    await retired
    if (closed) return
    cwd=await mkdtemp(join(tmpdir(),'skydive-lite-'))
    const defaults=ctx.agentDefaultModel
    handle=await ctx.agents.create({
      sessionId:randomUUID(), meta:{cwd,agentPreset:'ptc'},
      agentOptions:{
        get provider(){return defaults.currentSelection().provider},
        get model(){return defaults.currentSelection().model},
        get reasoningEffort(){return defaults.currentSelection().reasoningEffort}
      },
      setup:async ac=>{
        installModelSelection(ac)
        await ctx.agentPresets.mount(ac,'ptc')
        await mountTools(ac,s,basicNames)
        await mountBasics(ac)
      }
    })
    s.agent=handle.agent
    s.cua=ctx.tools.get('cua',s.agent)
    limit()
    await installPrompt(s)
  }
  function cancel() {
    if (!s.agent) return
    try { ctx.sessionController.cancel({sessionId:s.agent.id}) }
    catch { s.agent.cancel({kind:'user'}) }
  }
  // Cancel retains the official inbox. Discard our whole agent on explicit stop,
  // so no delayed steer or queued action can carry into a subsequent task.
  function retire() {
    const starting=creating
    creating=undefined
    const previous=retired
    retired=(async()=>{
      await previous
      try { await starting } catch {}
      const old=handle, directory=cwd
      handle=cwd=s.agent=s.cua=s.mark=s.speak=null
      try { await old?.dispose() } finally {
        if (directory) await rmdir(directory).catch(()=>{})
      }
    })().catch(()=>ctx.logger?.warn?.('Skydive Lite Plugin 会话清理未完成。'))
    return retired
  }
  function stop(note='已停止') {
    s.focus=undefined
    revision++
    auth.cancel()
    dialogue.cancel()
    current=null
    if (s.agent && ctx.agents.get(s.agent.id)===s.agent) ctx.get('goals')?.disarm(s.agent)
    s.overlay.clear()
    admission?.abort()
    s.clear()
    cancel()
    if (!closed && note) { status(false); say(note) }
    return retire()
  }
  function activeGoal(){
    if (!current?.claimed || !s.agent || closed) return false
    const goal=ctx.get('goals')?.get(s.agent)
    return goal?.phase==='active' && goal.activation==='armed'
  }
  function finish() {
    if (!current?.claimed) return
    // The Host may become idle between two rounds of a user goal. Keep
    // the Stop control live and let only Harness schedule the next round.
    if (activeGoal()) {
      if (!lastFailure && !s.accessError) return
      ctx.get('goals')?.disarm(s.agent)
    }
    auth.cancel()
    dialogue.cancel()
    current=null
    s.overlay.clear()
    status(false)
    if (s.accessError) {s.clear();say(s.accessError)}
    else if (lastFailure) {s.clear();say(lastFailure)}
  }
  function fail(err) {
    const code=err?.code || err?.name || 'UNKNOWN'
    ctx.logger?.warn?.('Skydive Lite Plugin 会话未启动 (%s)',String(code).slice(0,80))
    return stop(/tool registry|declaration/.test(err?.message) ? '工具配置发生变化，已阻止执行。请重新启用插件。' : displayError(String(code)))
  }
  async function submit(raw,before) {
    if (closed || typeof raw!=='string') return
    const text=raw.trim()
    if (!text) return
    if (/^(?:停止|停|停下|不要继续|取消|终止|stop|cancel)[。！! ]*$/i.test(text)) return stop()
    if (text.length>8000) return stop('一次最多输入 8000 个字符。')
    if (dialogue.reply(text)) return
    const rev=++revision
    auth.cancel()
    dialogue.cancel()
    s.accessError=''
    current={rev,requestId:randomUUID(),claimed:false}
    lastFailure=''
    s.focus=undefined
    s.overlay.clear()
    s.clear()
    status(true)
    try {
      if (!creating) creating=create()
      // Supply a foreground selector for deictic requests, never as a grant.
      const here=/当前|屏幕|桌面|窗口|圈出|标注|这里|这儿|这个|current|screen|highlight|circle/i.test(text)
      const [front]=await Promise.all([here?s.front().catch(()=>null):null,creating])
      if (closed || rev!==revision) return
      s.before=priorPresentation(before)
      s.foreground=front?.pid>0 ? '提交时前台 getApp selector='+JSON.stringify(String(front.pid)) : ''
      limit()
      admission=new AbortController()
      await ctx.sessionController.prompt({
        sessionId:s.agent.id, requestId:current.requestId, mode:s.agent.status==='running'?'steer':'queue',
        content:[{type:'text',text}]
      },admission.signal)
    } catch(err) {
      if (!closed && revision===rev) return fail(err)
    }
  }
  ctx.on('agent/pre-step',async({agent,messages},next)=>{
    if (agent!==s.agent) return next()
    if (!current || closed) return {kind:'reject'}
    const users=messages.filter(m=>m.source?.kind==='user')
    if (users.length) {
      if (users.at(-1).source.rpcId!==current.requestId) return {kind:'reject'}
      current.claimed=true
    }
    if (!current.claimed) return {kind:'reject'}
    limit()
    return next()
  })
  ctx.on('llm/stream',(req,next)=>{
    if (s.agent && req.sessionId===s.agent.id) {
      limit()
      verifyDeclarations(req,basicNames)
    }
    return next()
  })
  // Model content stays in Harness. Only explicit display tools produce model UI.
  ctx.on('session/event',(session,event)=>{
    if (session!==s.agent?.session || !current?.claimed) return
    if (event.type==='turn/end') {
      const reason=event.data.reason
      if (reason.kind==='aborted') { void stop(); return }
      if (reason.kind==='error') lastFailure=displayError(reason.error?.code)
      if (reason.kind==='blocked') lastFailure='本轮请求未获准执行。'
    }
  })
  ctx.on('goal/changed',({agent})=>{
    if (agent===s.agent && agent.status==='idle' && !activeGoal()) finish()
  })
  ctx.on('agent/status',({agent,status})=>{
    if (agent===s.agent && status==='idle') finish()
  })
  function dispose() {
    if (closed) return retired
    closed=true
    update(false,false)
    for(const notify of [...listeners])notify()
    const done=stop()
    ui.close()
    return done
  }
  ui.onEvent(event=>{
    if (closed) return
    if (event.type==='visibility') update(event.visible===true,busy)
    if (event.type==='close' || event.type==='disconnected') update(false,false)
    if (event.type==='submit') void submit(event.text,event.before)
    if (event.type==='decision') {auth.decision(event); dialogue.decision(event)}
    if (event.type==='marksCleared' && s.marked && event.group===s.marked.group) s.marked=false
    if (event.type==='stop') void stop()
    if (event.type==='disconnected' && !event.ready) ctx.logger?.warn?.('Skydive Lite Plugin 无法启动，请检查 macOS 对辅助程序的许可。')
    if (event.type==='close' || event.type==='disconnected') void stop(null)
  })
  return {submit,stop,dispose,observe}
}
