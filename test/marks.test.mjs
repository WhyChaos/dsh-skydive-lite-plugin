import test from 'node:test'
import assert from 'node:assert/strict'
import {checkMark,drawRequest,keepsDrawing,palette,shapes,markSchema,hexColor,confirmedStyles,stylesFor,markDescription} from '../src/marks.mjs'

const frame={windowId:'2806',bounds:{x:116,y:33,width:1280,height:820}}
const front={...frame,bundleId:'com.deepseek.dsh',pid:55390}
const marks=[[33,71,115,106],[686,583,753,618],[34,627,92,660]].map(box=>({shape:'circle',box,text:''}))
const group='2'
const blue={color:'#1A6BFF'}
test('the three original marks can be emitted together or successively, with frame and group identity owned by the host',()=>{
  const arg={frame:'f2',marks}
  assert.equal(checkMark(arg,'f2'),undefined)
  const batch=drawRequest(arg,frame,2)
  assert.deepEqual(batch,{type:'mark',group,...frame,marks:marks.map(m=>({...m,...blue}))})
  for(const m of marks){
    const call={frame:'f2',...m}
    assert.equal(checkMark(call,'f2'),undefined)
    assert.deepEqual(drawRequest(call,frame,2),{type:'mark',group,...frame,...m,...blue})
  }
  assert.ok(checkMark(arg,'f3'))
  assert.notEqual(drawRequest(arg,frame,3).group,batch.group)
})

test('reject invalid batches atomically, including attempts to supply another frame or override a window',()=>{
  const arg={frame:'f2',marks}
  const m=marks[0]
  for(const extra of [{shape:'click'},{frame:'f3'},{windowId:'1234'},{action:'click'},{group:'3'},
    {box:[1,1,1,1]},{box:[-1,2,999,999]},{text:'a\nb'},{text:42},{box:[1,2,3,Infinity]}])
    assert.ok(checkMark({...arg,marks:[m,{...m,...extra}]},'f2'))
  for(const extra of [{marks:[]},{marks:null},{marks:new Array(33).fill(m)},{...m},{marks:[null]},{marks:[{marks}]}])
    assert.ok(checkMark({...arg,...extra},'f2'))
})

test('same-window screenshots and reads keep all circles while gestures and changed targets retire them',()=>{
  const shown={...front,group}
  for(const method of ['screenshot','getState','listWindows']) {
    assert.equal(keepsDrawing(shown,method,front),true)
    for(const diff of [{windowId:'2807'},{pid:1},{bundleId:'different'},{bounds:{...front.bounds,width:770}}])
      assert.equal(keepsDrawing(shown,method,{...front,...diff}),false)
  }
  for(const method of ['click','drag','scroll','activate','pressKey','getApp'])
    assert.equal(keepsDrawing(shown,method,front),false)
})

const make=(shape,extra={})=>({frame:'f1',shape,box:[33,90,155,110],...extra})
test('the advertised single and multi style menus match all 13 validated shapes',()=>{
  const single=markSchema.properties, multi=single.marks.items.properties
  assert.deepEqual(single.shape.enum,Object.keys(shapes))
  assert.equal(single.shape.enum.length,13)
  for(const k of Object.keys(multi))assert.deepEqual(multi[k],single[k])
  for(const shape of single.shape.enum) {
    assert.ok(markDescription.includes('='+shape))
    const entry=shape==='path'?{frame:'f1',shape,points:[[150,90],[80,175],[5,30]]}:make(shape,{text:'示例'})
    assert.equal(checkMark(entry,'f1'),undefined)
    const normalized=drawRequest(entry,frame,1)
    assert.equal(normalized.shape,shape)
    assert.equal(normalized.color,shape==='label'?'#FFFFFF':shape==='highlight'?palette.yellow:palette.blue)
  }
})
test('named colours, Chinese aliases, hex shorthand and label foreground/background stay distinct',()=>{
  assert.equal(Object.keys(palette).length,12)
  for(const [name,hex] of Object.entries(palette)){
    assert.equal(hexColor(name.toUpperCase()),hex)
    assert.equal(hexColor(hex.toLowerCase()),hex)
    assert.equal(drawRequest(make('underline',{color:name}),frame,4).color,hex)
    assert.ok(markSchema.properties.color.description.includes(name))
  }
  assert.equal(hexColor('红色'),palette.red)
  assert.equal(hexColor('#3cb'),'#33CCBB')
  const tag=drawRequest(make('label',{text:'格式',color:'#FF7',background:'#048'}),frame,4)
  assert.equal(tag.color,'#FFFF77')
  assert.equal(tag.background,'#004488')
  assert.equal(drawRequest(make('label',{text:'2',background:'white'}),frame,4).color,'#000000')
  for (const v of ['#12345678','url(a)','colour','#12','',null,{},2,'__proto__','rgba()','#uuu','red\n'])
    assert.ok(checkMark(make('circle',{color:v}),'f1'))
  assert.ok(checkMark(make('circle',{background:'purple'}),'f1'))
})
test('one stroke can be horizontal, vertical, reversed or a path, never a zero-length point',()=>{
  for(const shape of ['underline','double_underline','wavy_underline','line','arrow']){
    assert.equal(checkMark(make(shape,{box:[3,100,70,100]}),'f1'),undefined)
    assert.ok(checkMark(make(shape,{box:[3,100,3,100]}),'f1'))
  }
  for(const shape of ['line','arrow'])assert.equal(checkMark(make(shape,{box:[80,100,80,1]}),'f1'),undefined)
  const path={frame:'f1',shape:'path',points:[[12,50],[24,70]]}
  for(const points of [[],[[2,3],[2,3]],[[1,2,3],[4,5]],[[1000,0],[1,1]],[[5,1.5],[5,0]],Array(65).fill([0,1])])
    assert.ok(checkMark({...path,points},'f1'))
  assert.ok(checkMark({...path,box:[1,2,3,4]},'f1'))
  assert.ok(checkMark(make('line',{points:path.points}),'f1'))
  assert.ok(checkMark(make('rect',{box:[3,100,70,100]}),'f1'))
})
test('a seven underline receipt cannot silently be replaced with boxes, counts, different geometry or different colors',()=>{
  const rows=Array.from({length:7},(_,i)=>({shape:'underline',color:'red',box:[30,10+100*i,150,43+100*i]}))
  const arg={frame:'f1',replace:true,marks:rows}
  assert.equal(checkMark(arg,'f1'),undefined)
  const msg=drawRequest(arg,frame,2)
  const result={ok:true,marks:7,count:7,rendered:structuredClone(msg.marks)}
  assert.deepEqual(confirmedStyles(msg,result),[{shape:'underline',color:palette.red,count:7}])
  for(const bad of [{ok:false},{rendered:null},{marks:6},{count:6},{rendered:[]}]){
    assert.equal(confirmedStyles(msg,{...result,...bad}),undefined)
  }
  for(const bad of [{shape:'rect'},{color:'#000000'},{box:[1,2,3,4]},{background:'#FFFFFF'}]){
    const other=structuredClone(result)
    Object.assign(other.rendered[2],bad)
    assert.equal(confirmedStyles(msg,other),undefined)
  }
  assert.ok(checkMark({...arg,marks:[rows[1],rows[1]]},'f1'))
  assert.ok(checkMark({...arg,replace:'yes'},'f1'))
  assert.ok(checkMark({...arg,marks:[...rows,{...rows[0],color:'invalid'}]},'f1'))
})
test('mixed receipts expose only typed style information and count across calls',()=>{
  const items=[{shape:'label',color:'#FFFFFF',background:'#000000',text:'private'},
    {shape:'underline',color:palette.red,text:'ignored'},{shape:'line',color:palette.red}]
  assert.equal(stylesFor(items).length,3)
  assert.doesNotMatch(JSON.stringify(stylesFor(items)),/private|ignored/)
  assert.equal(stylesFor([{shape:'__proto__',color:'#111111'}]),undefined)
  assert.equal(stylesFor([{shape:'circle',color:'payload'}]),undefined)
})
