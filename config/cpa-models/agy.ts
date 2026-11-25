// Prints AGY_LLM_GATEWAY_MODELS for the Antigravity CLI: the default model,
// then the other CLIProxyAPI models with its prefix. The first entry is
// Antigravity's default model.
//
// usage: bun agy.ts <default model>
import { fetchModels, providers } from "./catalog.ts"

const defaultModel = process.argv[2]
const provider = providers[defaultModel.split("/")[0] as keyof typeof providers]
const others = (await fetchModels()).filter((m) => m.provider === provider && m.id !== defaultModel).map((m) => m.id)
// Antigravity drops gateway models past 32.
console.log([defaultModel, ...others].slice(0, 32).join(","))
