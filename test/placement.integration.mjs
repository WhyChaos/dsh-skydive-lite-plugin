import test from 'node:test'
import assert from 'node:assert/strict'
import {checkSay, displayDetails, matchesPlacement, saySchema, sides} from '../src/placement.mjs'
import {checkMark, drawRequest, confirmedStyles} from '../src/marks.mjs'
import {panelPrompt, priorPresentation} from '../src/tools.mjs'

test('the panel prompt explains interruption, visibility and bubble placement',()=>{
  assert.match(panelPrompt,/悬浮栏.*可插话或停止/)
  assert.match(panelPrompt,/看得到桌面.*看不到普通回复/)
  assert.match(panelPrompt,/正下方 bottom_center/)
  assert.match(panelPrompt,/position.*point.*mark.*side/)
})

test('one bubble can stand alone, follow a mark, or use one of nine screen presets or the bar',()=>{
  const valid=a=>assert.equal(checkSay({text:'测试',...a}),undefined)
  const invalid=a=>assert.ok(checkSay({text:'测试',...a}))
  valid({})
  assert.equal(saySchema.properties.position.enum.length,10)
  for(const position of saySchema.properties.position.enum) valid({position})
  for(const point of [[0,0],[999,999],[650,222]])valid({point})
  for(const side of sides)valid({mark:32,side})
  for(const point of [[0],[-1,0],[1000,0],[1,2,3],[0.5,1],[true,30],null])invalid({point})
  for(const a of [{mark:33},{mark:0},{mark:1.5},{mark:'1'},{mark:1,side:'wrong'},{position:'wrong'},
    {position:'center',point:[1,1]},{point:[0,0],mark:2},{mark:1,position:'bar'},{group:'abc'},
    {point:[5,5],side:'left'},{side:'right'},{frame:'f0'}])invalid(a)
})

test('screen or mark placement must be acknowledged with the measured point or side',()=>{
  const req={position:'bottom_center'}
  const info={marks:0,anchor:'screen',position:'bottom_center',point:[500,965],adjusted:true,secret:'ignore'}
  assert.deepEqual(displayDetails(info),{bubble:'screen',position:req.position,point:info.point,adjusted:true,visibleMarks:0})
  assert.ok(matchesPlacement(req,displayDetails(info)))
  for(const bad of [{anchor:'bar'},{point:[1,-20]},{position:'top_center'},{point:null}])
    assert.ok(!matchesPlacement(req,displayDetails({...info,...bad})))
  const moved={anchor:'target',mark:1,marks:2,side:'below'}
  assert.ok(matchesPlacement({mark:1,side:'right'},displayDetails(moved)))
  assert.ok(!matchesPlacement({mark:2},displayDetails(moved)))
  assert.ok(!matchesPlacement({mark:1},displayDetails({...moved,side:'invalid'})))
  assert.ok(!matchesPlacement({mark:1},displayDetails({...moved,marks:0})))
  assert.match(priorPresentation({...info,page:1,pages:1}),/500,965/)
  assert.doesNotMatch(priorPresentation({...info,page:1,pages:1,point:['ignore',0]}),/ignore/)
})

test('each drawn note is checked separately and only its number and measured side reach context',()=>{
  const m={shape:'underline',text:'私密字样',side:'right',box:[30,50,100,80]}
  const a={frame:'f1',marks:[m,{...m,side:'left',box:[30,450,100,480]}]}
  assert.equal(checkMark(a,'f1'),undefined)
  for(const extra of [{side:'wrong'},{text:''},{text:'  '},{text:undefined}])
    assert.ok(checkMark({frame:'f1',...m,...extra},'f1'))
  const req=drawRequest(a,{windowId:'test',bounds:{x:0,y:0,width:600,height:310}},1)
  assert.deepEqual(req.marks.map(v=>v.side),['right','left'])
  const rendered=req.marks.map(({text,...rest})=>rest)
  rendered[1].side='below'
  const status={ok:true,marks:2,count:2,rendered}
  assert.equal(confirmedStyles(req,status)[0].count,2)
  assert.deepEqual(displayDetails(status).notes,[{mark:1,side:'right'},{mark:2,side:'below'}])
  assert.match(priorPresentation(status),/2处有文字/)
  for(const side of [undefined,'私密字样']) {
    rendered[0].side=side
    assert.equal(confirmedStyles(req,status),undefined)
    assert.doesNotMatch(JSON.stringify([displayDetails(status),priorPresentation(status)]),/私密字样/)
  }
})
