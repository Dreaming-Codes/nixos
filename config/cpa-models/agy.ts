// Prints AGY_LLM_GATEWAY_MODELS for the Antigravity CLI: one entry per
// reasoning effort of each model. The first entry is Antigravity's default
// model, so the first model's default effort leads.
//
// Antigravity offers reasoning efforts only for models listed once per effort
// as "<id>-<effort>", and the patched CPA reads that id as "<id>(<effort>)".
//
// usage: bun agy.ts <model>...
import { fetchModels } from "./catalog.ts"

// The effort suffixes Antigravity groups into one model.
const variantEfforts = ["low", "medium", "high", "xhigh", "max"]
const defaultEffort = "high"
// Antigravity drops gateway models past 32, counting each effort variant.
const slots = 32

const catalog = await fetchModels()
const entries = process.argv.slice(2).flatMap((id) => {
  const efforts = variantEfforts.filter((e) => catalog.find((m) => m.id === id)?.efforts.includes(e))
  if (efforts.length < 2) return [id]
  efforts.sort((a, b) => Number(b === defaultEffort) - Number(a === defaultEffort))
  return efforts.map((e) => `${id}-${e}`)
})
console.log(entries.slice(0, slots).join(","))
