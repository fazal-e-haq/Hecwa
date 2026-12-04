import { readFile } from 'node:fs/promises';

const options = await readFile(new URL('../lib/firebase_options.dart', import.meta.url), 'utf8');
const apiKey = options.match(/static const FirebaseOptions web = FirebaseOptions\(\s*apiKey: '([^']+)'/s)?.[1];
if (!apiKey) throw new Error('Web Firebase API key was not found.');

async function post(url, body, token) {
  const response = await fetch(url, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
    },
    body: JSON.stringify(body),
    signal: AbortSignal.timeout(40000),
  });
  const result = await response.json();
  if (!response.ok) {
    throw new Error(`HTTP ${response.status} ${result.error?.status ?? 'request_failed'}`);
  }
  return result;
}

const authUrl = `https://identitytoolkit.googleapis.com/v1/accounts`;
const callableUrl = 'https://us-central1-hecwa-ai.cloudfunctions.net/sehatAssistantChat';
const photoUrl = 'https://us-central1-hecwa-ai.cloudfunctions.net/resolveFoodPhoto';
const user = await post(`${authUrl}:signUp?key=${apiKey}`, { returnSecureToken: true });

try {
  for (const [label, message] of [
    ['biology', 'How do mitochondria make ATP?'],
    ['clinician', 'What does a cardiologist do and when should someone see one?'],
    ['public_search', 'search WHO dengue prevention'],
  ]) {
    const start = Date.now();
    try {
      const wire = await post(callableUrl, {
        data: { message, language: 'en', history: [] },
      }, user.idToken);
      const answer = wire.result ?? wire.data ?? {};
      const useful = typeof answer.reply === 'string' &&
        answer.reply.trim().length > 25 &&
        answer.offTopicDeclined !== true &&
        !/couldn.t answer|requires an internet connection|can only help/i.test(answer.reply) &&
        (label === 'biology' ? /ATP|energy|mitochondri/i.test(answer.reply) : true) &&
        (label === 'clinician' ? /cardiolog|heart/i.test(answer.reply) : true);
      const grounded = answer.searchStatus === 'grounded' &&
        Array.isArray(answer.sources) && answer.sources.length > 0;
      const passed = label === 'public_search' ? grounded : useful;
      console.log(`${label}=${passed ? 'PASS' : 'FAIL'} ms=${Date.now() - start}` +
        (label === 'public_search' ? ` status=${answer.searchStatus ?? 'missing'} sources=${answer.sources?.length ?? 0}` : ''));
      if (!passed) process.exitCode = 1;
    } catch (error) {
      console.log(`${label}=FAIL ${error.message}`);
      process.exitCode = 1;
    }
  }
  for (const query of ['apple fruit', 'moong daal', 'spinach']) {
    try {
      const wire = await post(photoUrl, { data: { query } }, user.idToken);
      const photo = wire.result ?? wire.data ?? {};
      const valid = typeof photo.imageUrl === 'string' && photo.imageUrl.startsWith('https://');
      let imageLoads = false;
      if (valid) {
        const imageResponse = await fetch(photo.imageUrl, { method: 'GET', signal: AbortSignal.timeout(12000) });
        imageLoads = imageResponse.ok && (imageResponse.headers.get('content-type') ?? '').startsWith('image/');
        await imageResponse.body?.cancel();
      }
      console.log(`food_photo_${query.replaceAll(' ', '_')}=${valid && imageLoads ? 'PASS' : 'FAIL'} source=${photo.source ?? 'none'} image_http=${imageLoads ? 'ok' : 'failed'}${imageLoads ? '' : ` url=${photo.imageUrl ?? ''}`}`);
      if (!valid || !imageLoads) process.exitCode = 1;
    } catch (error) {
      console.log(`food_photo_${query.replaceAll(' ', '_')}=FAIL ${error.message}`);
      process.exitCode = 1;
    }
  }
} finally {
  try {
    await post(`${authUrl}:delete?key=${apiKey}`, { idToken: user.idToken });
    console.log('test_account_cleanup=PASS');
  } catch {
    console.log('test_account_cleanup=FAIL');
    process.exitCode = 1;
  }
}
