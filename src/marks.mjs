import { sides } from './placement.mjs'
// The tool schema, short model instructions and validation share this vocabulary.
export const shapes = Object.freeze({
  underline:'下划线',double_underline:'双下划线',wavy_underline:'波浪线',highlight:'高亮',
  strike:'删除线',circle:'椭圆',rect:'圆角框',arrow:'箭头',line:'直线',
  check:'对勾',cross:'叉号',label:'文字标签',path:'自由折线'
})
export const palette = Object.freeze({
  blue:'#1A6BFF',red:'#ED3349',orange:'#FF851B',yellow:'#FFD43B',green:'#10A568',
  teal:'#009B98',cyan:'#0AB6E8',purple:'#8853F5',pink:'#F43E97',gray:'#707784',
  black:'#000000',white:'#FFFFFF'
})
const zh={蓝:'blue',红:'red',橙:'orange',黄:'yellow',绿:'green',青:'teal',天蓝:'cyan',
  紫:'purple',粉:'pink',灰:'gray',黑:'black',白:'white'}
const rgb=/^#[0-9A-F]{6}$/
export function hexColor(v){
  if(typeof v!=='string'||v.length>16)return
  const s=v.toLowerCase()
  const name=s.replace(/色$/,'')
  const k=Object.hasOwn(zh,name)?zh[name]:s
  if(Object.hasOwn(palette,k))return palette[k]
  if(/^#[a-f\d]{3}$/i.test(s))return '#'+[...s.slice(1)].map(c=>c+c).join('').toUpperCase()
  if(rgb.test(s.toUpperCase()))return s.toUpperCase()
}
function contrast(hex){
  const [r,g,b]=hex.slice(1).match(/../g).map(p=>parseInt(p,16)/255)
    .map(v=>v<=.04045?v/12.92:Math.pow((v+.055)/1.055,2.4))
  return .2126*r+.7152*g+.0722*b>.179 ? '#000000' : '#FFFFFF'
}
const point={type:'integer',minimum:0,maximum:999}
const colorDescription=Object.keys(palette).join(', ')+' 或 #RRGGBB / #RGB'
const shapeHelp=Object.entries(shapes).map(([id,name])=>name+'='+id).join('，')
export const markDescription='在刚观察的窗口按用户指定形状和颜色叠加临时标注。'+shapeHelp+'。下划线传完整文字框 box。多处用 marks，每项可用 text 和 side 在旁边写不同说明。回执 notes 给出文字所在的标注序号和实际方向。核对 styles 和 count 后再说明，失败或不支持要如实告知。'
const fields={
  shape:{type:'string',enum:Object.keys(shapes),description:'精确使用指定样式。按要求选择，check 仅用于画对勾。'},
  box:{type:'array',items:point,minItems:4,maxItems:4,
    description:'窗口千分坐标 [左,上,右,下]，左上角为原点，传完整目标。line/arrow 改为 [起点x,起点y,终点x,终点y]。path 仅传 points。'},
  points:{type:'array',minItems:2,maxItems:64,items:{type:'array',minItems:2,maxItems:2,items:point},
    description:'仅 path，依次连接 2 至 64 个 [x,y] 窗口千分坐标。'},
  color:{type:'string',description:colorDescription+'。线条默认蓝色，高亮默认半透明黄色，标签默认白字。'},
  background:{type:'string',description:'仅 label 的底色，默认深色。取值同 color。'},
  text:{type:'string',maxLength:80,description:'紧贴该标注的独立短注，纯文本，最多 80 字。label 必填，其他形状可选。多条同时显示。'},
  side:{type:'string',enum:sides,description:'text 相对目标的位置。可省略，空间不足时自动避让。'}
}
export const markSchema={
  type:'object',additionalProperties:false,required:['frame'],
  properties:{
    frame:{type:'string',description:'Latest frame ID returned by getState or screenshot'},
    ...fields,
    replace:{type:'boolean',description:'默认追加。同一轮需完全重画时设为 true，验证成功后再替换。'},
    marks:{type:'array',description:'同时画多处，每项独立设置形状和颜色。不可再传顶层 shape、box 等。',
      minItems:1,maxItems:32,items:{type:'object',additionalProperties:false,required:['shape'],properties:fields}}
  }
}
const record=v=>v!==null && typeof v==='object' && !Array.isArray(v)
const coords=(v,n)=>Array.isArray(v) && v.length===n && v.every(x=>Number.isInteger(x)&&x>=0&&x<1000)
const isUnderline=shape=>shape==='underline'||shape==='double_underline'||shape==='wavy_underline'
function checkItem(m){
  if(!record(m) || !Object.keys(m).every(k=>Object.hasOwn(fields,k)))return '标注包含未知字段。'
  const {shape,box,points,text=''}=m
  if(typeof shape!=='string'||!Object.hasOwn(shapes,shape))return '不支持该形状。'+shapeHelp+'。'
  if(('color' in m && !hexColor(m.color)) || ('background' in m && (shape!=='label'||!hexColor(m.background))))
    return '颜色可用 '+colorDescription+'。只有 label 支持 background。'
  if(shape==='path'){
    if('box' in m || !Array.isArray(points)||points.length<2||points.length>64||!points.every(p=>coords(p,2)) ||
       !points.some(p=>p[0]!==points[0][0]||p[1]!==points[0][1])) return 'path 只传 points，至少两个不同的 [x,y]，最多 64 点。'
  }else{
    if('points' in m||!coords(box,4))return '请提供 0 至 999 之间的四个整数 box。仅 path 可用 points。'
    const [x,y,u,v]=box
    if(shape==='arrow'||shape==='line' ? x===u&&y===v : u<=x||v<y||v===y&&!isUnderline(shape))
      return '请给出完整目标 box。直线和箭头的两个端点不能相同。'
  }
  if(typeof text!=='string'||((shape==='label'||text.length>0)&&!text.trim())||text.length>80||
     /[\u0000-\u001f\u007f\u202a-\u202e\u2066-\u2069]/u.test(text))return 'label 必须有文字。说明限单行 80 个字符。'
  if('side' in m && (!text || !sides.includes(m.side))) return 'side 需要配合 text 使用，可选 above、below、left、right。'
}
export function checkMark(arg,frame) {
  if (!frame || !record(arg) || arg.frame!==frame) return '请先观察当前窗口，使用最新的 frame。'
  const {frame:_,replace,...spec}=arg
  if(replace!==undefined&&typeof replace!=='boolean')return 'replace 必须是布尔值。'
  if (!Object.hasOwn(spec,'marks'))return checkItem(spec)
  if (Object.keys(spec).length!==1 || !Array.isArray(spec.marks) || !spec.marks.length || spec.marks.length>32)
    return '请把 1 至 32 个有效标注放在 marks 数组内，统一使用同一个 frame。'
  const seen=new Set()
  for(const [i,m] of spec.marks.entries()){
    const err=checkItem(m)
    if(err)return 'marks['+i+'] '+err
    const key=JSON.stringify(m.box??m.points)
    if(seen.has(key))return '同批目标重复，请合并后再画。'
    seen.add(key)
  }
}

function styleFor(m){
  const chosen=hexColor(m.color), bg=hexColor(m.background)
  if(m.shape==='label'){
    const background=bg??(chosen && contrast(chosen)==='#FFFFFF'?'#FFFFFF':'#16181D')
    return {shape:m.shape,color:chosen??contrast(background),background}
  }
  return {shape:m.shape,color:chosen??(m.shape==='highlight'?palette.yellow:palette.blue)}
}
const drawing=m=>({...styleFor(m),...(m.points ? {points:m.points}:{box:m.box}),text:m.text??'',...(m.side?{side:m.side}:{})})
export function drawRequest(arg,frame,rev) {
  const marks=arg.marks ? {marks:arg.marks.map(drawing)} : drawing(arg)
  return {type:'mark',group:String(rev),...frame,...(arg.replace?{replace:true}:{}),...marks}
}

// Never trust a bare count, an old helper or a different style. Only forward
// known keys, canonical hex colors and counts to the model, never label text.
export function stylesFor(items){
  if(!Array.isArray(items)||items.length>32)return
  const styles=[]
  for(const item of items){
    if(!record(item)||typeof item.shape!=='string'||!Object.hasOwn(shapes,item.shape)||
       typeof item.color!=='string'||!rgb.test(item.color))return
    const {shape,color,background}=item
    if(shape==='label'?typeof background!=='string'||!rgb.test(background):background!==undefined)return
    const existing=styles.find(s=>s.shape===shape&&s.color===color&&s.background===background)
    if(existing)existing.count++
    else styles.push({shape,color,...(background?{background}:{}),count:1})
  }
  return styles
}
export function confirmedStyles(msg,reply){
  const items=reply?.rendered
  if(reply?.ok!==true||!Array.isArray(items)||!items.length||items.length!==reply.count||
    reply.marks!==reply.count)return
  const styles=stylesFor(items)
  if(!styles)return
  const requested=msg.marks??[msg]
  if(msg.replace&&items.length!==requested.length)return
  for(const m of requested){
    if(!items.some(v=>v.shape===m.shape && v.color===m.color && v.background===m.background &&
      (m.text ? sides.includes(v.side) : v.side===undefined) &&
      JSON.stringify(v.points??v.box)===JSON.stringify(m.points??m.box)))return
  }
  return styles
}

export const observesOnly=method=>['screenshot','getState','listWindows','getCapabilities','listApps','findApps','listActions','getActionSchema'].includes(method)

export function keepsDrawing(marked,method,front) {
  if (!marked || !front || !observesOnly(method)) return false
  return marked.windowId===front.windowId && marked.pid===front.pid && marked.bundleId===front.bundleId &&
    ['width','height'].every(k=>marked.bounds[k]===front.bounds?.[k])
}
