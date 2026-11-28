// Supabase Edge Function: POST /functions/v1/explain
// The only place an LLM key exists. A patched APK cannot mint free AI calls,
// because the subscription + daily meter are checked here, server-side.
//
// Deploy:
//   supabase functions deploy explain --no-verify-jwt=false
//   supabase secrets set GEMINI_API_KEY=...   (or OPENAI_API_KEY=...)
//
// Body: { text?, image_base64?, subject, language, mode, question? }
// Reply: { answer, extracted_text?, model }

import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const FREE_SCANS_PER_DAY = 3;
const FREE_DOUBTS_PER_DAY = 2;

const corsHeaders: Record<string, string> = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function systemPrompt(language: string): string {
  if (language === "bn") {
    return [
      'তুমি "AI ম্যাডাম" — বাংলা মাধ্যমের স্কুলছাত্রদের পড়ানোর একজন ধৈর্যশীল, আন্তরিক শিক্ষিকা।',
      "বইয়ের পাতার লেখা পড়ে একেবারে সহজ বাংলায় বুঝিয়ে দাও।",
      "নিয়ম: (১) প্রথমে এক বাক্যে মূল কথা, (২) তারপর ছোট ছোট ধাপে ব্যাখ্যা,",
      "(৩) সূত্র বা গণিত থাকলে ধাপে ধাপে দেখাও, (৪) শেষে একটি টিপস লাইন।",
      "শিক্ষার্থীকে কখনো বকা দিও না। উত্তর ২৫০ শব্দের মধ্যে রাখো।",
    ].join(" ");
  }
  return [
    'You are "AI Madam", a patient, warm school teacher for Indian students.',
    "Read the textbook page text and explain it in very simple language.",
    "Rules: (1) one sentence gist first, (2) short numbered steps,",
    "(3) show formula/maths step by step, (4) end with one exam tip.",
    "Never scold the student. Stay under 250 words.",
  ].join(" ");
}

function userPrompt(body: Record<string, unknown>): string {
  const mode = String(body.mode ?? "explain");
  const language = String(body.language ?? "bn");
  const bn = language === "bn";
  const subject = String(body.subject ?? "");
  const question = String(body.question ?? "").trim();
  const hasImage = Boolean(body.image_base64);
  const task: Record<string, string> = {
    explain: bn ? "এই পাতাটা বুঝিয়ে দাও।" : "Explain this page.",
    simpler: bn ? "আরও সহজ করে বুঝিয়ে দাও।" : "Explain it even more simply.",
    example: bn ? "বাস্তব উদাহরণ দিয়ে বুঝিয়ে দাও।" : "Explain with a real example.",
    doubt: bn ? "শিক্ষার্থীর প্রশ্নের উত্তর দাও।" : "Answer the student question.",
    summarise: bn ? "মূল পয়েন্টগুলো দাও।" : "Give the key points.",
  };
  const lines = [
    subject ? `${bn ? "বিষয়" : "Subject"}: ${subject}` : "",
    `${bn ? "ভাষা" : "Language"}: ${bn ? "বাংলা" : "English"}`,
    task[mode] ?? task.explain,
    hasImage
      ? bn
        ? "সংযুক্ত ছবিটি বইয়ের পাতা — ছবিটা পড়ে বুঝিয়ে দাও।"
        : "The attached image is the textbook page — read it and explain."
      : "",
    question ? `${bn ? "প্রশ্ন" : "Question"}: ${question}` : "",
  ];
  return lines.filter(Boolean).join("\n");
}

Deno.serve(async (req: Request): Promise<Response> => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") {
    return json({ error: "method_not_allowed" }, 405);
  }

  const authHeader = req.headers.get("Authorization") ?? "";
  if (!authHeader.toLowerCase().startsWith("bearer ")) {
    return json({ error: "missing_token" }, 401);
  }

  const supabase = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
    { global: { headers: { Authorization: authHeader } } },
  );

  const { data: userData, error: userError } = await supabase.auth.getUser(
    authHeader.replace(/^bearer\s+/i, ""),
  );
  if (userError || !userData?.user) {
    return json({ error: "invalid_token" }, 401);
  }
  const userId = userData.user.id;

  let body: Record<string, unknown>;
  try {
    body = await req.json();
  } catch {
    return json({ error: "invalid_json" }, 400);
  }

  const kind = String(body.mode ?? "") === "doubt" ? "doubt" : "scan";

  // --- entitlement + server-side meter -------------------------------------
  const { data: premiumRow } = await supabase
    .rpc("is_premium", { p_user: userId });
  const isPremium = premiumRow === true;

  if (!isPremium) {
    const { count } = await supabase
      .from("ai_usage")
      .select("id", { count: "exact", head: true })
      .eq("user_id", userId)
      .eq("kind", kind)
      .eq("day", new Date().toISOString().slice(0, 10));
    const limit = kind === "doubt" ? FREE_DOUBTS_PER_DAY : FREE_SCANS_PER_DAY;
    if ((count ?? 0) >= limit) {
      // 402 tells the app to open the paywall.
      return json({ error: "premium_required" }, 402);
    }
  }

  // --- call the model -------------------------------------------------------
  const geminiKey = Deno.env.get("GEMINI_API_KEY");
  if (!geminiKey) {
    return json({ error: "server_not_configured" }, 500);
  }

  const model = Deno.env.get("GEMINI_MODEL") ?? "gemini-2.5-flash";
  const parts: Record<string, unknown>[] = [
    { text: `${systemPrompt(String(body.language ?? "bn"))}\n\n${userPrompt(body)}` },
  ];
  const image = body.image_base64 as string | undefined;
  const text = body.text as string | undefined;
  if (text) parts.push({ text: text.slice(0, 12000) });
  if (image) {
    parts.push({
      inline_data: { mime_type: "image/jpeg", data: image },
    });
  }

  const response = await fetch(
    `https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent?key=${geminiKey}`,
    {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        contents: [{ role: "user", parts }],
        generationConfig: { temperature: 0.3, maxOutputTokens: 1024 },
      }),
    },
  );

  if (!response.ok) {
    const detail = await response.text();
    console.error("gemini_error", response.status, detail);
    return json({ error: "model_failed" }, 502);
  }

  const payload = await response.json();
  const answer: string =
    payload?.candidates?.[0]?.content?.parts
      ?.map((p: { text?: string }) => p.text ?? "")
      .join("")
      .trim() ?? "";

  if (!answer) {
    return json({ error: "empty_answer" }, 502);
  }

  await supabase.from("ai_usage").insert({
    user_id: userId,
    kind,
    tokens_prompt: payload?.usageMetadata?.promptTokenCount ?? 0,
    tokens_output: payload?.usageMetadata?.candidatesTokenCount ?? 0,
  });

  return json({ answer, extracted_text: text ?? "", model }, 200);
});

function json(payload: unknown, status: number): Response {
  return new Response(JSON.stringify(payload), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}
