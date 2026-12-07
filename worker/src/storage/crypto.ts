import { z } from "zod";

const AES_GCM_KEY_BYTES = 32;
const AES_GCM_IV_BYTES = 12;

const EncryptedEnvelopeSchema = z.object({
  v: z.literal(1),
  alg: z.literal("A256GCM"),
  iv: z.string().min(1),
  ct: z.string().min(1),
});

function bytesToBase64(bytes: Uint8Array): string {
  let binary = "";
  for (const byte of bytes) {
    binary += String.fromCharCode(byte);
  }
  return btoa(binary);
}

function base64ToBytes(encoded: string): Uint8Array<ArrayBuffer> {
  const binary = atob(encoded);
  const buffer = new ArrayBuffer(binary.length);
  const bytes = new Uint8Array(buffer);
  for (let i = 0; i < binary.length; i += 1) {
    bytes[i] = binary.charCodeAt(i);
  }
  return bytes;
}

async function importAesKey(base64Key: string): ReturnType<typeof crypto.subtle.importKey> {
  const keyBytes = base64ToBytes(base64Key.trim());
  if (keyBytes.byteLength !== AES_GCM_KEY_BYTES) {
    throw new Error(
      `TOKEN_ENCRYPTION_KEY must decode to ${String(AES_GCM_KEY_BYTES)} bytes (AES-256), got ${String(keyBytes.byteLength)}`,
    );
  }
  return crypto.subtle.importKey("raw", keyBytes, { name: "AES-GCM" }, false, [
    "encrypt",
    "decrypt",
  ]);
}

export async function encryptJson(payload: unknown, base64Key: string): Promise<string> {
  const key = await importAesKey(base64Key);
  const iv = crypto.getRandomValues(new Uint8Array(AES_GCM_IV_BYTES));
  const plaintext = new TextEncoder().encode(JSON.stringify(payload));
  const ciphertext = await crypto.subtle.encrypt({ name: "AES-GCM", iv }, key, plaintext);

  return JSON.stringify({
    v: 1,
    alg: "A256GCM",
    iv: bytesToBase64(iv),
    ct: bytesToBase64(new Uint8Array(ciphertext)),
  });
}

export async function decryptJson(rawEnvelope: string, base64Key: string): Promise<unknown> {
  const parsed: unknown = JSON.parse(rawEnvelope);
  const envelope = EncryptedEnvelopeSchema.parse(parsed);
  const key = await importAesKey(base64Key);
  const iv = base64ToBytes(envelope.iv);
  const ciphertext = base64ToBytes(envelope.ct);

  const decrypted = await crypto.subtle.decrypt({ name: "AES-GCM", iv }, key, ciphertext);
  const jsonText = new TextDecoder().decode(decrypted);
  return JSON.parse(jsonText);
}
