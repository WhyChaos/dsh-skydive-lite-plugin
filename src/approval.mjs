import { randomUUID } from 'node:crypto'
import { UserQuestionError } from '@deepseek-ai/dsh-user-questions'

const cancelled = () => new UserQuestionError('Computer use question closed','ASK_CANCELLED')

function card(q,call) {
  if (!q || q.multiSelect || !Array.isArray(q.options)) return
  if (q.id==='cua-first-use' && call.method==='getApp' && !q.intent &&
      q.question==='New feature: computer use' && q.detail?.startsWith('DeepSeek Harness can now operate desktop apps for you.') &&
      q.options.length===1 && q.options[0]?.label==='Got it') {
    return {kind:'notice', title:'首次使用自动电脑操作',
      detail:'Harness 需要辅助功能和屏幕录制权限。应用访问和系统键鼠会单独请求授权。点停止键可中止操作，权限可在插件设置中管理。',
      allow:'知道了',deny:'取消'}
  }
  const a=q.intent
  if (a?.kind!=='approval' || a.approve!=='Allow for this session' || a.reject!=='Deny' ||
      ![a.approve,a.reject].every(label=>q.options.some(o=>o.label===label))) return
  const buttons={allow:'本会话允许',deny:'拒绝'}
  if (q.id==='cua-app-access' && call.method==='getApp') {
    const name=a.subject?.name
    if (typeof name!=='string' || !name.trim() || name.length>100 || /[\p{Cc}\p{Cf}]/u.test(name)) return
    return {kind:'app', title:'允许操作「'+name+'」吗？',
      detail:'仅本次会话。允许 Harness 启动、读取、截图并操作此应用。',...buttons}
  }
  if (q.id==='cua-system-input' && call.system && !a.subject && a.display?.question?.zh && a.display?.detail?.zh) {
    return {kind:'system',title:a.display.question.zh,detail:a.display.detail.zh,...buttons}
  }
}

// Only one human reply can settle the exact pending question. The Host owns
// the deadline, the choice labels, and the grant. No remembered choices here.
export function approvals(ctx,s,stop) {
  let pending
  function decision({id,choice}) {
    if (!pending || pending.id!==id || !['allow','deny','dismiss'].includes(choice)) return
    pending.resolve(choice)
  }
  function cancel() { pending?.resolve('dismiss') }
  ctx.on('user-questions/request',async(req,next)=>{
    const call=s.executing
    if (!s.agent || req.agent!==s.agent || !call || req.questions?.length!==1) return next()
    const q=req.questions[0], view=card(q,call)
    if (!view) return next()
    const active=()=>s.executing===call && call.fresh() && !req.signal?.aborted
    if (!active() || pending || s.accessError) throw cancelled()
    const id=randomUUID()
    const {promise,resolve}=Promise.withResolvers()
    pending={id,resolve}
    const abort=()=>resolve('dismiss')
    req.signal?.addEventListener('abort',abort,{once:true})
    let answer
    try {
      if (!s.ui.send({type:'permission',id,...view})) abort()
      answer=await promise
    } finally {
      req.signal?.removeEventListener('abort',abort)
      pending=null
      s.ui.send({type:'permissionEnd',id})
    }
    if (!active()) {
      if (call.fresh() && req.signal?.reason?.code==='ASK_TIMED_OUT') {
        s.accessError='授权已超时。请重新发送指令。'
      }
      throw cancelled()
    }
    if (view.kind==='notice') {
      if (answer!=='allow') { void stop(); throw cancelled() }
      return {answers:[{id:q.id,selected:[q.options[0].label]}]}
    }
    if (answer==='allow') {
      // A person may have switched windows while considering the question.
      if (!await call.unchanged() || !active()) {
        if (call.fresh()) s.accessError='前台窗口已变化，授权已取消。请切回目标窗口后重试。'
        throw cancelled()
      }
    } else {
      s.accessError=answer==='dismiss' ? '已取消授权。' :
        view.kind==='system' ? '本会话已拒绝系统键鼠操作。' : '已拒绝访问该应用。'
      if (answer==='dismiss') throw cancelled()
    }
    const selected=answer==='allow' ? q.intent.approve : q.intent.reject
    return {answers:[{id:q.id,selected:[selected]}]}
  },{prepend:true})
  return {decision,cancel}
}
