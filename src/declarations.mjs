import { NativeToolRegistry } from '@deepseek-ai/dsh-tool-registry-native'

// The DeepSeek adapter can lose top-level oneOf and advertise just {}.
// Project the Host's live declaration, including all of its method and
// target variants. Never invent a system-input option or replace execute().
const variants = v => v?.oneOf ?? v?.anyOf ?? [v]
function broadField(name, specs) {
  if (name==='value' || name==='argument') return {description:'A JSON value matching the chosen element or action.'}
  const choices=specs.flatMap(variants)
  const types=[...new Set(choices.map(c=>c.type).filter(Boolean))]
  if (!types.length) return {}
  const type=types.length===1?types[0]:types.every(t=>t==='integer'||t==='number')?'number':types
  const field={type}
  if(type==='array') field.items={type:'string'}
  if(choices.every(c=>c.enum || Object.hasOwn(c,'const')))
    field.enum=[...new Set(choices.flatMap(c=>c.enum ?? [c.const]))]
  // The Host gives normalized=false and normalized=true separate descriptions.
  // Keep both when the model adapter needs a single flat parameter.
  const description=name==='normalized'
    ? [...new Set(choices.map(v=>v.description).filter(Boolean))].join(' ')
    : choices.find(c=>c.description)?.description
  if(description) field.description=description
  return field
}

export function desktopSchema(schema) {
  const fields=new Map(), methods=[], signatures=[]
  for(const entry of variants(schema)) {
    const name=entry?.properties?.method?.const
    const params=entry?.properties?.params
    if (!name || !params) return {parameters:schema,usage:''}
    methods.push(name)
    const args=new Set()
    for (const v of variants(params)) {
      for(const [k,spec] of Object.entries(v.properties??{})) {
        if (!fields.has(k)) fields.set(k,[])
        fields.get(k).push(spec)
      }
      args.add((v.required??[]).join(','))
    }
    signatures.push(name+'('+[...args].join(' | ')+')')
  }
  const parameters={type:'object',additionalProperties:false,required:['method','params'],properties:{
    method:{type:'string',enum:methods},
    params:{type:'object',additionalProperties:false,properties:Object.fromEntries(
      [...fields].map(([k,specs])=>[k,broadField(k,specs)]))}
  }}
  return {parameters,usage:' Required params by method (use {} for none): '+signatures.join('; ')+'.'}
}

export function installDesktopRegistry(c,available) {
  const root=new NativeToolRegistry(),views=new WeakMap()
  const project=tool=>{
    if (tool?.name!=='cua') return tool
    if (!views.has(tool)) {
      const {parameters,usage}=desktopSchema(tool.parameters)
      views.set(tool,{...tool,description:tool.description+usage,parameters})
    }
    return views.get(tool)
  }
  c.tools.setRoot({
    register:root.register.bind(root),include:root.include.bind(root),
    get:(name,scope)=>available.includes(name)?project(root.get(name,scope)):undefined,
    getAll:scope=>root.getAll(scope).filter(t=>available.includes(t.name)).map(project)
  })
}
