// A screen point belongs to the display with the editor. It is not a CUA
// window coordinate and never needs an observation or input authorization.
export const positions = ['bar','top_left','top_center','top_right','center_left','center',
  'center_right','bottom_left','bottom_center','bottom_right']
export const sides = ['above','below','left','right']
const validPoint = p => Array.isArray(p) && p.length===2 && p.every(v=>Number.isInteger(v) && v>=0 && v<=999)
const validIndex = i => Number.isInteger(i) && i>=1 && i<=32
export const saySchema = {
  type:'object',additionalProperties:false,required:['text'],
  properties:{
    text:{type:'string',minLength:1,maxLength:2000},
    position:{type:'string',enum:positions,description:'bar 在输入栏旁。其余为输入栏所在屏幕的九个方位，如正下方 bottom_center。'},
    point:{type:'array',minItems:2,maxItems:2,items:{type:'integer',minimum:0,maximum:999},
      description:'屏幕任意位置的气泡中心 [x,y]，可用区左上角 [0,0]，右下角 [999,999]。不是窗口坐标。'},
    mark:{type:'integer',minimum:1,maximum:32,description:'紧贴当前第几个可见标注，从 1 开始，可配 side。'},
    side:{type:'string',enum:sides,description:'仅与 mark 合用，指定气泡在该标注的哪一侧。省略则自动选。'}
  }
}
export const sayDescription='在桌面显示一条可翻页的回复或进展，替换旧气泡，不等待用户或结束任务。指定位置时 position、point、mark 三选一，无需拖动输入栏。屏幕方位和坐标无需读屏。标注旁可用 mark 加 side。未指定时靠近输入栏或单个无说明的标注。以回执为准，边缘或遮挡时会避让。'

export function checkSay(a) {
  if (!a || typeof a.text!=='string' || !a.text.trim() || a.text.length>2000 ||
      /[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f\u202a-\u202e\u2066-\u2069]/u.test(a.text))
    return '请提供非空的气泡文字，最多 2000 个字符。'
  if (Object.keys(a).some(k=>!Object.hasOwn(saySchema.properties,k)) ||
      ['position','point','mark'].filter(k=>Object.hasOwn(a,k)).length>1)
    return '气泡定位可省略，或只选 position、point、mark 其中之一。'
  if ('position' in a && !positions.includes(a.position)) return '请使用工具列出的屏幕方位。'
  if ('point' in a && !validPoint(a.point)) return 'point 是可用屏幕上的两个 0 至 999 整数。'
  if ('mark' in a && !validIndex(a.mark)) return 'mark 是从 1 开始的标注编号。'
  if ('side' in a && (!a.mark || !sides.includes(a.side))) return 'side 仅可指定标注旁的方向。'
}

// Only return data the native renderer measured, never infer placement from a request.
export function displayDetails(r) {
  const d={}
  if (Number.isInteger(r.marks) && r.marks>=0 && r.marks<=32) d.visibleMarks=r.marks
  if (r.anchor==='bar' || r.anchor==='none') d.bubble=r.anchor
  if (r.anchor==='screen' && validPoint(r.point)) {
    d.bubble='screen'
    d.point=r.point
    if (positions.includes(r.position) && r.position!=='bar') d.position=r.position
    if (typeof r.adjusted==='boolean') d.adjusted=r.adjusted
  }
  if (r.anchor==='target') {
    d.bubble='target'
    if (validIndex(r.mark) && r.mark<=d.visibleMarks && sides.includes(r.side)) {
      d.mark=r.mark
      d.side=r.side
    }
  }
  if (d.visibleMarks && Array.isArray(r.rendered) && r.rendered.length===d.visibleMarks) {
    const notes=r.rendered.flatMap((v,i)=>sides.includes(v?.side)?[{mark:i+1,side:v.side}]:[])
    if (notes.length) d.notes=notes
  }
  return d
}

export function matchesPlacement(a,d) {
  if (a.mark) return d.bubble==='target' && a.mark===d.mark
  if (a.position==='bar') return d.bubble==='bar'
  if (a.position) return d.bubble==='screen' && d.position===a.position
  if (a.point) return d.bubble==='screen' && !d.position
  return d.bubble!=='none'
}
