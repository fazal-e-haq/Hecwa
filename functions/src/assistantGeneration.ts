import type { Content, GenerateContentConfig } from "@google/genai";
import { pcmToWavBuffer } from "./wavHelper";

// No automatic HTTP retries: these two attempts share the mobile caller's deadline.
export async function generateWithFallback<T>(
  models: [string, string], timeouts: [number, number],
  generate: (model: string, config: GenerateContentConfig) => Promise<T>,
) {
  for (let i = 0; i < models.length; i++) {
    const modelUsed = models[i];
    try {
      const result = await generate(modelUsed, {
        httpOptions: { timeout: timeouts[i], retryOptions: { attempts: 1 } },
        abortSignal: AbortSignal.timeout(timeouts[i]),
      });
      return { modelUsed, result };
    } catch (error) {
      // Never try a different model after a provider safety block. Do not
      // include provider errors in logs or callable errors (may contain PHI).
      if (error instanceof BlockedGeneration) break;
    }
  }
  return null;
}

class BlockedGeneration extends Error {}

export function checkCompletion(finishReason?: string, blockReason?: string) {
  if (blockReason || (finishReason && !["STOP", "MAX_TOKENS", "OTHER"].includes(finishReason))) {
    throw new BlockedGeneration();
  }
  if (finishReason !== "STOP") throw new Error("Incomplete response");
}

export function speechContents(text: string, language: string): Content[] {
  // Gemini 3.8 reads the entire text field verbatim, including instructions.
  return [{ role: "user", parts: [{
    text, speechMetadata: {
      style: `Warm, conversational ${language}, at a steady pace. Articulate medicine names, numbers and units clearly.`,
    },
  }] }];
}

export function speechAudio(data?: string, mimeType?: string) {
  const bytes = Buffer.from(data ?? "", "base64");
  if (!bytes.length || bytes.length > 6 * 1024 * 1024) throw new Error("Invalid audio length");
  if (bytes.length > 44 && bytes.toString("ascii", 0, 4) === "RIFF" && bytes.toString("ascii", 8, 12) === "WAVE") {
    return { audioBase64: bytes.toString("base64"), mimeType: "audio/wav" };
  }
  const mime = (mimeType ?? "").toLowerCase();
  if (/^audio\/(?:mpeg|mp3)\b/.test(mime) &&
      (bytes.toString("ascii", 0, 3) === "ID3" || (bytes[0] === 255 && (bytes[1] & 224) === 224))) {
    return { audioBase64: bytes.toString("base64"), mimeType: "audio/mpeg" };
  }
  if (!/^audio\/(?:l16|pcm)\b/.test(mime) || bytes.length % 2 !== 0) throw new Error("Invalid audio format");
  const rate = Number(mime.match(/\brate=(\d+)/)?.[1] ?? 24000);
  if (![16000, 24000, 44100, 48000].includes(rate)) throw new Error("Unsupported audio rate");
  return { audioBase64: pcmToWavBuffer(bytes, rate).toString("base64"), mimeType: "audio/wav" };
}
