import { randomUUID } from 'node:crypto'
import { UserQuestionError } from '@deepseek-ai/dsh-user-questions'

const cancelled=()=>new UserQuestionError('Question closed','ASK_CANCELLED')

function formatQuestion(q,i,count) {
  const choices=q.options??[]
  const head=count>1?'（'+(i+1)+'/'+count+'）':''
  return [head+q.question,...choices.map((o,j)=>(j+1)+'. '+o.label+(o.description?'  '+o.description:'')),
    choices.length ? (q.multiSelect?'回复编号（可多选，用逗号分隔）或直接输入答案。':'回复编号或直接输入答案。') : '请在输入栏回答。'].join('\n')
}

function answer(q,text) {
  const choices=q.options??[]
  const label=choices.find(o=>o.label===text)
  if(label)return {id:q.id,selected:[label.label]}
  if(choices.length && /^\d+(?:[,，、\s]+\d+)*$/u.test(text)) {
    const ids=[...new Set(text.split(/[,，、\s]+/u).map(Number))]
    if((q.multiSelect || ids.length===1) && ids.every(i=>i>=1 && i<=choices.length))
      return {id:q.id,selected:ids.map(i=>choices[i-1].label)}
  }
  return {id:q.id,selected:[],custom:text}
}

// User-written answers go to the exact waiting question. They never grant a permission.
export function interactive(ctx,s) {
  let waiting,permission
  function cancel(){
    waiting?.resolve(null)
    permission?.resolve('dismiss')
  }
  function reply(text){
    if (!waiting || !waiting.active()) return false
    waiting.resolve(text)
    return true
  }
  function decision({id,choice}){
    if(permission && permission.id===id && ['allow','deny','dismiss'].includes(choice))
      permission.resolve(choice)
  }
  ctx.on('user-questions/request',async(req,next)=>{
    const call=s.asking
    if (!s.agent || req.agent!==s.agent || !call || call.name!=='ask_user_question' ||
        !req.questions?.length || req.questions.some(q=>q.intent)) return next()
    const active=()=>s.asking===call && call.fresh() && !req.signal?.aborted
    if (waiting || !active()) throw cancelled()
    const answers=[]
    for(const [i,q] of req.questions.entries()) {
      const text=formatQuestion(q,i,req.questions.length)
      if(text.length>32000 || !active())throw cancelled()
      const {promise,resolve}=Promise.withResolvers()
      const item=waiting={resolve,active}
      const abort=()=>resolve(null)
      req.signal?.addEventListener('abort',abort,{once:true})
      try {
        if(!s.ui.send({type:'say',text,final:true}))throw cancelled()
        const response=await promise
        if(!active() || !response)throw cancelled()
        answers.push(answer(q,response))
      } finally {
        if(waiting===item)waiting=null
        req.signal?.removeEventListener('abort',abort)
      }
    }
    return {answers}
  },{prepend:true})

  // Harness owns sandbox policy. Present the exact call only if it requests
  // an extra grant. No fallback approval or remembered permission.
  ctx.on('approval/request',async(req,next)=>{
    if (!s.agent || req.agent!==s.agent) return next()
    const call=s.basicCalls.get(req.callId)
    if (!call || call.name!==req.toolName || call.agent!==req.agent || permission ||
        s.executing || !call.fresh() || req.signal?.aborted) return 'unavailable'
    const active=()=>s.basicCalls.get(req.callId)===call && call.fresh() && !req.signal?.aborted
    const reason=req.displayReason?.zh || req.reason || req.displayReason?.en || ''
    const detail=(reason?reason+'\n\n':'')+JSON.stringify(call.args,null,2)
    if(detail.length>16000 || /[\u202a-\u202e\u2066-\u2069]/u.test(detail))return 'unavailable'
    const id=randomUUID()
    const {promise,resolve}=Promise.withResolvers()
    permission={id,resolve}
    const abort=()=>resolve('dismiss')
    req.signal?.addEventListener('abort',abort,{once:true})
    try{
      if(!s.ui.send({type:'permission',id,kind:'notice',title:'允许 '+call.name+' 本次超出沙箱限制执行吗？',
        detail,allow:'仅允许一次',deny:'拒绝'}))return 'unavailable'
      const choice=await promise
      if(!active() || choice==='dismiss')return 'cancelled'
      return choice==='allow'?'allowed-once':'rejected'
    }finally{
      req.signal?.removeEventListener('abort',abort)
      permission=null
      s.ui.send({type:'permissionEnd',id})
    }
  },{prepend:true})
  return {cancel,reply,decision}
}
