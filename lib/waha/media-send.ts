/**
 * Plano de envio de mídia WAHA por tipo de mensagem (Onda 2). Puro — o
 * WahaClient executa. sendVoice: WhatsApp só aceita OGG/OPUS; convert:true
 * pede conversão ao WAHA (contingência NOWEB Core registrada no plano).
 */
import { urlDoSupabaseNoServidor } from "@/lib/supabase/url-do-servidor";

export interface OutboundMedia {
  url: string;
  mime: string;
  filename?: string | null;
  caption?: string | null;
}

export interface WahaSendPlan {
  endpoint: "sendImage" | "sendVideo" | "sendVoice" | "sendFile";
  payload: Record<string, unknown>;
}

export interface WahaMediaNetwork {
  publicSupabaseUrl?: string;
  serverSupabaseUrl?: string;
}

/** O link público serve ao navegador; o WAHA baixa pelo endereço interno do Supabase. */
export function urlDaMidiaParaWaha(url: string, network: WahaMediaNetwork): string {
  const publica = network.publicSupabaseUrl?.trim().replace(/\/+$/, "");
  if (!publica || !network.serverSupabaseUrl?.trim()) return url;

  // Só o link assinado do NOSSO Storage muda. URL externa e URL pública comum
  // continuam intactas; a assinatura e o caminho são preservados byte a byte.
  if (!url.startsWith(`${publica}/storage/v1/object/sign/`)) return url;
  const interna = urlDoSupabaseNoServidor(network.serverSupabaseUrl, publica);
  return interna === publica ? url : interna + url.slice(publica.length);
}

export function wahaSendPlanFor(kind: string, media: OutboundMedia, network: WahaMediaNetwork = {}): WahaSendPlan {
  const file: Record<string, unknown> = { url: urlDaMidiaParaWaha(media.url, network), mimetype: media.mime };
  if (media.filename) file.filename = media.filename;

  switch (kind) {
    case "image":
      return { endpoint: "sendImage", payload: { file, ...(media.caption ? { caption: media.caption } : {}) } };
    case "video":
      return {
        endpoint: "sendVideo",
        payload: { file, convert: true, ...(media.caption ? { caption: media.caption } : {}) },
      };
    case "audio":
      return { endpoint: "sendVoice", payload: { file, convert: true } };
    default:
      return { endpoint: "sendFile", payload: { file, ...(media.caption ? { caption: media.caption } : {}) } };
  }
}
