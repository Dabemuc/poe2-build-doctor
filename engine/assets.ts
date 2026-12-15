const signatures = {
  wasm: 0x0061736d,
  bundle: 0x504b0304,
}

export async function decodeEngineAsset(bytes: ArrayBuffer, kind: keyof typeof signatures) {
  // Vite marks .gz files as HTTP-encoded, so Fetch may have already decompressed them.
  const gzip = bytes.byteLength >= 2 && new DataView(bytes).getUint16(0) === 0x1f8b
  const decoded = gzip
    ? await new Response(new Blob([bytes]).stream().pipeThrough(new DecompressionStream('gzip'))).arrayBuffer()
    : bytes

  if (decoded.byteLength < 4 || new DataView(decoded).getUint32(0) !== signatures[kind]) {
    throw new Error(`The downloaded engine ${kind} file is invalid.`)
  }
  return decoded
}
