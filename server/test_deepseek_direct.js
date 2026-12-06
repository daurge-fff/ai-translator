// Direct provider check. The key always comes from the environment — never
// hardcode it, and never commit a real key.
//
//   DEPLOY_API_KEY=... node test_deepseek_direct.js
//
import axios from 'axios';
import dotenv from 'dotenv';

dotenv.config();

const API_BASE = (process.env.DEPLOY_API_BASE || 'https://api-cdn.deploy.com/api/v1').replace(/\/+$/, '');
const MODEL = process.env.DEPLOY_MODEL || 'deepseek-ai/deepseek-v4.1-flash-1017';

async function testProviderDirect() {
  const apiKey = process.env.DEPLOY_API_KEY;
  if (!apiKey) {
    console.error('DEPLOY_API_KEY is not set. Export it before running this script.');
    process.exit(1);
  }

  try {
    const response = await axios.post(`${API_BASE}/chat/completions`, {
      model: MODEL,
      messages: [{ role: 'user', content: 'Hello' }],
      max_completion_tokens: 100,
      reasoning_effort: process.env.DEPLOY_REASONING_EFFORT || 'none',
    }, {
      headers: {
        Authorization: `Bearer ${apiKey.trim()}`,
        'Content-Type': 'application/json',
      },
      timeout: 60000,
    });
    console.log('PROVIDER DIRECT RESPONSE:', response.data);
  } catch (err) {
    console.error('PROVIDER DIRECT ERROR:', err.response?.status, err.response?.data || err.message);
  }
}

testProviderDirect();
